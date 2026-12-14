import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

List<double?> nutrients(FoodSearchResult food) => [
  food.caloriesKcalPer100g,
  food.proteinGramsPer100g,
  food.fatGramsPer100g,
  food.carbohydrateGramsPer100g,
  food.fiberGramsPer100g,
];

FoodSearchResult result(
  List<double?> values, {
  FoodNutritionBasis basis = FoodNutritionBasis.unknown,
}) => FoodSearchResult(
  source: 'source',
  id: 'id',
  name: 'name',
  brand: 'brand',
  servingBasis: 'one cup',
  nutritionBasis: basis,
  caloriesKcalPer100g: values[0],
  proteinGramsPer100g: values[1],
  fatGramsPer100g: values[2],
  carbohydrateGramsPer100g: values[3],
  fiberGramsPer100g: values[4],
);

void main() {
  test(
    'each independently valid field, including zero and tiny values, is usable',
    () {
      for (var i = 0; i < 5; i++) {
        for (final value in [0.0, 1e-300, 12.5]) {
          final values = List<double?>.filled(5, null)..[i] = value;
          final food = result(values);
          expect(
            food.hasUsableNutrition,
            isTrue,
            reason: 'field $i value $value',
          );
          expect(nutrients(food.sanitized()), values);
        }
      }
    },
  );

  test('each invalid field becomes null and is not usable', () {
    for (var i = 0; i < 5; i++) {
      for (final value in [
        null,
        -1.0,
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        final values = List<double?>.filled(5, null)..[i] = value;
        final food = result(values);
        expect(
          food.hasUsableNutrition,
          isFalse,
          reason: 'field $i value $value',
        );
        final clean = food.sanitized();
        expect(nutrients(clean), everyElement(isNull));
        expect(clean.hasUsableNutrition, isFalse);
      }
    }
  });

  test(
    'sanitization preserves identity, metadata, basis, partial values and input',
    () {
      for (final basis in FoodNutritionBasis.values) {
        final food = result([
          double.nan,
          0,
          -1,
          1e-300,
          double.infinity,
        ], basis: basis);
        final clean = food.sanitized();
        expect(clean.source, food.source);
        expect(clean.id, food.id);
        expect(clean.name, food.name);
        expect(clean.brand, food.brand);
        expect(clean.servingBasis, food.servingBasis);
        expect(clean.nutritionBasis, basis);
        expect(nutrients(clean), [null, 0.0, null, 1e-300, null]);
        expect(clean.hasUsableNutrition, isTrue);
        expect(food.caloriesKcalPer100g!.isNaN, isTrue);
        expect(food.fatGramsPer100g, -1);
        expect(food.fiberGramsPer100g, double.infinity);
      }
    },
  );
  test('OFF preserves zero kcal and rejects invalid kJ fallback', () async {
    final source = OpenFoodFactsFoodSearchSource(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'hits': [
              {
                'code': 'zero',
                'product_name': 'Zero',
                'nutriments': {'energy-kcal_100g': 0, 'energy_100g': 418.4},
              },
              for (final value in ['-1', 'NaN', 'Infinity', '-Infinity'])
                {
                  'code': value,
                  'product_name': 'Invalid',
                  'nutriments': {'energy_100g': value},
                },
            ],
          }),
          200,
        ),
      ),
    );
    final foods = await source.search('food');
    expect(foods.first.caloriesKcalPer100g, 0);
    for (final food in foods.skip(1)) {
      expect(food.caloriesKcalPer100g, isNull);
    }
  });

  for (final classic in [false, true]) {
    test(
      'OFF ${classic ? 'classic' : 'searchalicious'} energy precedence and invalid fallbacks',
      () async {
        final cases = <(Map<String, Object?>, double?)>[
          ({'energy-kj_100g': 418.4}, 100),
          ({'energy-kcal_100g': 'NaN', 'energy-kj_100g': 836.8}, 200),
          (
            {
              'energy-kcal_100g': 42,
              'energy-kj_100g': 418.4,
              'energy_100g': 836.8,
            },
            42,
          ),
          ({'energy-kcal_100g': 0, 'energy-kj_100g': 418.4}, 0),
          ({'energy-kj_100g': 0, 'energy_100g': 418.4}, 0),
          ({'energy-kj_100g': 418.4, 'energy_100g': 836.8}, 100),
          ({'energy-kj_100g': -1, 'energy_100g': 418.4}, 100),
          ({'energy-kj_100g': 'NaN', 'energy_100g': 418.4}, 100),
          ({'energy-kj_100g': 'Infinity', 'energy_100g': 418.4}, 100),
          ({'energy-kj_100g': 'bad', 'energy_100g': 418.4}, 100),
          (
            {
              'energy-kcal_100g': -1,
              'energy-kj_100g': 'NaN',
              'energy_100g': -1,
            },
            null,
          ),
          ({}, null),
        ];
        final source = OpenFoodFactsFoodSearchSource(
          sessionCookie: classic ? () => 'fixture' : null,
          client: MockClient(
            (request) async => http.Response(
              jsonEncode({
                classic ? 'products' : 'hits': [
                  for (var i = 0; i < cases.length; i++)
                    {
                      'code': '$i',
                      'product_name': 'Food $i',
                      'nutriments': cases[i].$1,
                    },
                ],
              }),
              200,
            ),
          ),
        );
        final foods = await source.search('food');
        expect(foods, hasLength(cases.length));
        for (var i = 0; i < cases.length; i++) {
          final expected = cases[i].$2;
          expect(
            foods[i].caloriesKcalPer100g,
            expected == null ? isNull : closeTo(expected, 0.00001),
            reason: 'case $i',
          );
          expect(foods[i].nutritionBasis, FoodNutritionBasis.unknown);
        }
      },
    );

    test(
      'OFF ${classic ? 'classic' : 'primary'} uses valid kJ after invalid kcal',
      () async {
        final source = OpenFoodFactsFoodSearchSource(
          sessionCookie: classic ? () => 'fixture' : null,
          client: MockClient(
            (request) async => http.Response(
              jsonEncode({
                classic ? 'products' : 'hits': [
                  for (final value in ['-1', 'NaN', 'Infinity', '-Infinity'])
                    {
                      'code': value,
                      'product_name': 'Food',
                      'nutriments': {
                        'energy-kcal_100g': value,
                        'energy_100g': 418.4,
                      },
                    },
                ],
              }),
              200,
            ),
          ),
        );
        final foods = await source.search('food');
        expect(foods, hasLength(4));
        for (final food in foods) {
          expect(food.caloriesKcalPer100g, closeTo(100, 0.00001));
          expect(food.nutritionBasis, FoodNutritionBasis.unknown);
        }
      },
    );
  }
}

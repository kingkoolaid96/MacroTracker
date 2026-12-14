import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

void main() {
  test(
    'OFF endpoints preserve values with an unknown normalized dimension',
    () async {
      final products = [
        {
          'code': 'liquid',
          'product_name': 'Juice',
          'serving_size': '240 ml',
          'quantity': '1 l',
          'categories': 'Beverages',
          'nutrition_data_per': '100g',
          'nutriments': {
            'energy_100g': 418.4,
            'proteins_100g': 0,
            'fat_100g': null,
          },
        },
        {
          'code': 'solid',
          'product_name': 'Bread',
          'serving_size': '50 g',
          'quantity': '500 g',
          'categories': 'Bread',
          'nutrition_data_per': 'serving',
          'nutriments': {
            'energy-kcal_100g': 250,
            'energy_100g': 418.4,
            'proteins_100g': 8,
          },
        },
        {'code': 'empty', 'product_name': 'Unknown'},
      ];
      for (final classic in [false, true]) {
        final source = OpenFoodFactsFoodSearchSource(
          sessionCookie: classic ? () => 'fixture' : null,
          client: MockClient(
            (request) async => http.Response(
              jsonEncode({classic ? 'products' : 'hits': products}),
              200,
            ),
          ),
        );
        final foods = await source.search('food');
        expect(
          foods.map((f) => f.nutritionBasis),
          everyElement(FoodNutritionBasis.unknown),
        );
        expect(foods[0].caloriesKcalPer100g, closeTo(100, 0.00001));
        expect(foods[0].proteinGramsPer100g, 0);
        expect(foods[0].fatGramsPer100g, isNull);
        expect(foods[1].caloriesKcalPer100g, 250);
        expect(foods[1].proteinGramsPer100g, 8);
        expect(foods[2].caloriesKcalPer100g, isNull);
      }
    },
  );

  test('legacy callers default to mass and explicit volume is preserved', () {
    const mass = FoodSearchResult(source: 'fixture', id: '1', name: 'one');
    const volume = FoodSearchResult(
      source: 'fixture',
      id: '2',
      name: 'two',
      nutritionBasis: FoodNutritionBasis.per100ml,
      caloriesKcalPer100g: 42,
    );
    expect(mass.nutritionBasis, FoodNutritionBasis.per100g);
    expect(volume.nutritionBasis, FoodNutritionBasis.per100ml);
    expect(volume.caloriesKcalPer100g, 42);
  });
}

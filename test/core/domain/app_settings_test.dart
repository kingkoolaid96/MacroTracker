import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  group('AppSettings defaults', () {
    test(
      'leaves calorie goal unset and enables only default nutrient meters',
      () {
        final settings = AppSettings();
        expect(settings.calorieGoal, isNull);
        expect(settings.enabledNutrients, {
          Nutrient.protein,
          Nutrient.carbohydrates,
          Nutrient.fat,
        });
        expect(settings.nutrientGoals.keys, containsAll(Nutrient.values));
        expect(settings.nutrientGoals.values, everyElement(isNull));
      },
    );
  });

  group('AppSettings goals', () {
    test('stores independent goals for every nutrient', () {
      final settings = AppSettings(
        nutrientGoals: {
          Nutrient.fiber: 25,
          Nutrient.protein: 100,
          Nutrient.fat: 70,
          Nutrient.carbohydrates: 200,
        },
      );
      expect(settings.nutrientGoal(Nutrient.fiber), 25);
      expect(settings.nutrientGoal(Nutrient.protein), 100);
      expect(settings.nutrientGoal(Nutrient.fat), 70);
      expect(settings.nutrientGoal(Nutrient.carbohydrates), 200);
    });

    test('rejects negative and non-finite calorie goals', () {
      for (final invalid in [-1.0, double.nan, double.infinity]) {
        expect(() => AppSettings(calorieGoal: invalid), throwsArgumentError);
      }
    });

    test('rejects negative and non-finite nutrient goals', () {
      for (final invalid in [-1.0, double.nan, double.infinity]) {
        expect(
          () => AppSettings(nutrientGoals: {Nutrient.fiber: invalid}),
          throwsArgumentError,
        );
      }
    });

    test('can update one goal without changing other settings', () {
      final original = AppSettings(
        calorieGoal: 2000,
        nutrientGoals: {Nutrient.fiber: 25, Nutrient.fat: 60},
      );
      final updated = original.withNutrientGoal(Nutrient.fiber, 30);
      expect(updated.nutrientGoal(Nutrient.fiber), 30);
      expect(updated.nutrientGoal(Nutrient.fat), 60);
      expect(updated.calorieGoal, 2000);
      expect(original.nutrientGoal(Nutrient.fiber), 25);
    });
  });

  test(
    'preserves explicit legacy visibility even if it matches an old default',
    () {
      final settings = AppSettings.fromJson({
        'enabledNutrients': ['fat', 'fiber', 'protein'],
      });

      expect(settings.enabledNutrients, {
        Nutrient.fat,
        Nutrient.fiber,
        Nutrient.protein,
      });
    },
  );

  test('missing enabled nutrients uses fresh-install defaults', () {
    expect(
      AppSettings.fromJson({}).enabledNutrients,
      AppSettings.defaultEnabledNutrients,
    );
    expect(
      AppSettings.fromJson({'enabledNutrients': <String>[]}).enabledNutrients,
      isEmpty,
    );
  });

  test('round-trips explicit fiber, protein and fat with order and goals', () {
    final settings = AppSettings(
      calorieGoal: 1900,
      enabledNutrients: {Nutrient.fiber, Nutrient.protein, Nutrient.fat},
      nutrientOrder: [
        Nutrient.fiber,
        Nutrient.fat,
        Nutrient.protein,
        Nutrient.carbohydrates,
      ],
      nutrientGoals: {
        Nutrient.fiber: 31,
        Nutrient.protein: 125,
        Nutrient.fat: 65,
        Nutrient.carbohydrates: 220,
      },
    );
    expect(AppSettings.fromJson(settings.toJson()), settings);
  });

  test('preserves custom nutrient visibility during defaults migration', () {
    final settings = AppSettings.fromJson({
      'enabledNutrients': ['fiber', 'protein'],
    });

    expect(settings.enabledNutrients, {Nutrient.fiber, Nutrient.protein});
  });

  test('JSON round-trips settings and enum keyed goals', () {
    final settings = AppSettings(
      calorieGoal: 2100.5,
      enabledNutrients: {Nutrient.carbohydrates, Nutrient.fiber},
      nutrientGoals: {
        Nutrient.fiber: 28,
        Nutrient.protein: null,
        Nutrient.fat: 65.5,
        Nutrient.carbohydrates: 240,
      },
    );
    expect(AppSettings.fromJson(settings.toJson()), settings);
  });

  test('preserves a user-defined macro order in saved settings', () {
    final settings = AppSettings.fromJson({
      'enabledNutrients': ['fiber', 'protein', 'fat', 'carbohydrates'],
      'nutrientOrder': ['protein', 'fiber', 'carbohydrates', 'fat'],
    });

    expect(settings.toJson()['nutrientOrder'], [
      'protein',
      'fiber',
      'carbohydrates',
      'fat',
    ]);
  });

  test('JSON rejects invalid goal values', () {
    expect(
      () => AppSettings.fromJson({'calorieGoal': -5}),
      throwsFormatException,
    );
    expect(
      () => AppSettings.fromJson({
        'nutrientGoals': {'fiber': double.infinity},
      }),
      throwsFormatException,
    );
  });
}

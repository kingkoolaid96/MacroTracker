import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  group('DailyTotals', () {
    test('quick calorie additions affect calories but not nutrient totals', () {
      final day = DateTime(2026, 12, 2);
      final totals = DailyTotals.forDay(
        day,
        foods: [
          FoodLogEntry(
            id: 'food-1',
            date: day,
            name: 'Oats',
            nutrition: const NutritionValues(
              calories: 300,
              fiberG: 5,
              proteinG: 20,
              fatG: 7,
              carbsG: 30,
            ),
          ),
        ],
        calorieAdjustments: [
          CalorieAdjustment(id: 'quick-1', date: day, calories: 170),
        ],
      );

      expect(totals.calories, 470);
      expect(totals.nutrient(Nutrient.fiber).knownGrams, 5);
      expect(totals.nutrient(Nutrient.protein).knownGrams, 20);
      expect(totals.nutrient(Nutrient.fat).knownGrams, 7);
      expect(totals.nutrient(Nutrient.carbohydrates).knownGrams, 30);
    });

    test(
      'missing nutrient values are reported, not treated as measured zero',
      () {
        final day = DateTime(2026, 12, 2);
        final totals = DailyTotals.forDay(
          day,
          foods: [
            FoodLogEntry(
              id: 'food-1',
              date: day,
              name: 'Beans',
              nutrition: const NutritionValues(calories: 120, fiberG: 6),
            ),
            FoodLogEntry(
              id: 'food-2',
              date: day,
              name: 'Tea',
              nutrition: const NutritionValues(calories: 2),
            ),
          ],
        );

        final fiber = totals.nutrient(Nutrient.fiber);
        final protein = totals.nutrient(Nutrient.protein);
        expect(fiber.knownGrams, 6);
        expect(fiber.missingFoodCount, 1);
        expect(protein.knownGrams, 0);
        expect(protein.missingFoodCount, 2);
      },
    );

    test('entries from another calendar day are excluded', () {
      final day = DateTime(2026, 12, 2);
      final tomorrow = day.add(const Duration(days: 1));
      final totals = DailyTotals.forDay(
        day,
        foods: [
          FoodLogEntry(
            id: 'today',
            date: day,
            name: 'Lunch',
            nutrition: const NutritionValues(calories: 500),
          ),
          FoodLogEntry(
            id: 'tomorrow',
            date: tomorrow,
            name: 'Breakfast',
            nutrition: const NutritionValues(calories: 250),
          ),
        ],
        calorieAdjustments: [
          CalorieAdjustment(id: 'other-day', date: tomorrow, calories: 90),
        ],
      );

      expect(totals.calories, 500);
    });
  });
}

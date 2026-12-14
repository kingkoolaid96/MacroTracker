/// Nutrients the user can optionally display as gram-based daily meters.
enum Nutrient { fiber, protein, fat, carbohydrates }

/// Nutrition values for a single logged portion. Missing values stay null so
/// the UI can distinguish unknown data from a measured zero.
class NutritionValues {
  final double? calories;
  final double? fiberG;
  final double? proteinG;
  final double? fatG;
  final double? carbsG;

  const NutritionValues({
    this.calories,
    this.fiberG,
    this.proteinG,
    this.fatG,
    this.carbsG,
  });

  double? gramsFor(Nutrient nutrient) => switch (nutrient) {
    Nutrient.fiber => fiberG,
    Nutrient.protein => proteinG,
    Nutrient.fat => fatG,
    Nutrient.carbohydrates => carbsG,
  };
}

/// A user-named category belonging to one local calendar day.
class FoodCategory {
  final String id;
  final DateTime date;
  final String name;

  const FoodCategory({
    required this.id,
    required this.date,
    required this.name,
  });
}

/// The amount and unit actually logged, without implied conversions.
/// Nutrition on the entry remains authoritative; gramsPerUnit is optional
/// provenance only and must not be inferred from the unit label.
class FoodServingSnapshot {
  final double amount;
  final String unit;
  final double? gramsPerUnit;
  final String? sourceLabel;

  FoodServingSnapshot({
    required this.amount,
    required this.unit,
    this.gramsPerUnit,
    this.sourceLabel,
  }) {
    if (!amount.isFinite ||
        amount <= 0 ||
        unit.trim().isEmpty ||
        (gramsPerUnit != null &&
            (!gramsPerUnit!.isFinite || gramsPerUnit! <= 0))) {
      throw ArgumentError('Invalid food serving snapshot');
    }
  }
}

/// A food portion already logged for a calendar day.
class FoodLogEntry {
  final String id;
  final DateTime date;
  final String name;
  final NutritionValues nutrition;
  final String? categoryId;
  final FoodServingSnapshot? serving;

  const FoodLogEntry({
    required this.id,
    required this.date,
    required this.name,
    required this.nutrition,
    this.categoryId,
    this.serving,
  });
}

/// An independent calorie-only adjustment. It never contributes nutrients.
class CalorieAdjustment {
  final String id;
  final DateTime date;
  final double calories;

  const CalorieAdjustment({
    required this.id,
    required this.date,
    required this.calories,
  });
}

/// Known nutrient subtotal plus how many logged foods lacked that value.
class NutrientTotal {
  final double knownGrams;
  final int missingFoodCount;

  const NutrientTotal({
    required this.knownGrams,
    required this.missingFoodCount,
  });
}

/// Aggregates food and calorie-only entries for one local calendar day.
class DailyTotals {
  final double calories;
  final int missingFoodCaloriesCount;
  final Map<Nutrient, NutrientTotal> nutrientTotals;

  const DailyTotals._({
    required this.calories,
    required this.missingFoodCaloriesCount,
    required this.nutrientTotals,
  });

  factory DailyTotals.forDay(
    DateTime day, {
    Iterable<FoodLogEntry> foods = const [],
    Iterable<CalorieAdjustment> calorieAdjustments = const [],
  }) {
    final dayFoods = foods.where((entry) => _sameCalendarDay(entry.date, day));
    final dayAdjustments = calorieAdjustments.where(
      (entry) => _sameCalendarDay(entry.date, day),
    );
    final foodList = dayFoods.toList(growable: false);
    final adjustmentList = dayAdjustments.toList(growable: false);

    final nutrients = <Nutrient, NutrientTotal>{};
    for (final nutrient in Nutrient.values) {
      var knownGrams = 0.0;
      var missingFoodCount = 0;
      for (final food in foodList) {
        final grams = food.nutrition.gramsFor(nutrient);
        if (grams == null) {
          missingFoodCount++;
        } else {
          knownGrams += grams;
        }
      }
      nutrients[nutrient] = NutrientTotal(
        knownGrams: knownGrams,
        missingFoodCount: missingFoodCount,
      );
    }

    var calories = 0.0;
    var missingFoodCaloriesCount = 0;
    for (final food in foodList) {
      final foodCalories = food.nutrition.calories;
      if (foodCalories == null) {
        missingFoodCaloriesCount++;
      } else {
        calories += foodCalories;
      }
    }
    for (final adjustment in adjustmentList) {
      calories += adjustment.calories;
    }

    return DailyTotals._(
      calories: calories,
      missingFoodCaloriesCount: missingFoodCaloriesCount,
      nutrientTotals: Map.unmodifiable(nutrients),
    );
  }

  NutrientTotal nutrient(Nutrient nutrient) => nutrientTotals[nutrient]!;

  static bool _sameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

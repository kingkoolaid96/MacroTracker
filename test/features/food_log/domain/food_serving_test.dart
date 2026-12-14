import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/domain/food_serving.dart';

void main() {
  const values = NutritionValues(
    calories: 100,
    fiberG: 0,
    proteinG: 10,
    fatG: null,
    carbsG: 20,
  );
  test('mass portions scale per-100g nutrition without rounding', () {
    final result = nutritionForPer100Grams(
      values,
      const MassServing(1.5, MassUnit.ounce),
    );
    expect(result.nutrition!.calories, closeTo(1.5 * 28.349523125, 1e-12));
    expect(result.nutrition!.fiberG, 0);
    expect(result.nutrition!.fatG, isNull);
  });
  test('all standard mass units use exact conversion factors', () {
    for (final entry in {
      MassUnit.gram: 1.0,
      MassUnit.kilogram: 1000.0,
      MassUnit.ounce: 28.349523125,
      MassUnit.pound: 453.59237,
    }.entries) {
      expect(
        nutritionForPer100Grams(
          values,
          MassServing(1, entry.key),
        ).nutrition!.calories,
        closeTo(entry.value, 1e-10),
      );
    }
  });
  test('US volume units require explicit density and use exact constants', () {
    for (final entry in {
      VolumeUnit.milliliter: 1.0,
      VolumeUnit.liter: 1000.0,
      VolumeUnit.usFluidOunce: 29.5735295625,
      VolumeUnit.usCup: 236.5882365,
      VolumeUnit.usTablespoon: 14.78676478125,
      VolumeUnit.usTeaspoon: 4.92892159375,
    }.entries) {
      final portion = VolumeServing(0.5, entry.key);
      expect(
        nutritionForPer100Grams(values, portion).disabledReason,
        ServingDisabledReason.missingDensity,
      );
      final result = nutritionForPer100Grams(
        values,
        portion,
        density: const GramsPerMilliliter(2, provenance: 'label'),
      );
      expect(result.nutrition!.calories, closeTo(entry.value, 1e-10));
    }
  });
  test('named items require matching explicit gram equivalence', () {
    const item = ItemServing(1.5, 'bottle');
    expect(
      nutritionForPer100Grams(values, item).disabledReason,
      ServingDisabledReason.missingItemEquivalence,
    );
    expect(
      nutritionForPer100Grams(
        values,
        item,
        itemEquivalence: const GramsPerItem('pack', 40, provenance: 'label'),
      ).disabledReason,
      ServingDisabledReason.itemNameMismatch,
    );
    final result = nutritionForPer100Grams(
      values,
      item,
      itemEquivalence: const GramsPerItem(
        'bottle',
        40,
        provenance: 'package label',
      ),
    );
    expect(result.nutrition!.calories, 60);
    expect(result.nutrition!.proteinG, 6);
  });
  test('prior recorded portions multiply by count, not grams', () {
    final result = nutritionForPreviousPortion(
      values,
      const PreviousPortion(2.5),
    );
    expect(result.nutrition!.calories, 250);
    expect(result.nutrition!.proteinG, 25);
    expect(result.nutrition!.fiberG, 0);
    expect(result.nutrition!.fatG, isNull);
  });
  test('invalid amounts, equivalences and arithmetic return errors', () {
    for (final amount in [
      0.0,
      -1.0,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        nutritionForPer100Grams(
          values,
          MassServing(amount, MassUnit.gram),
        ).error,
        ServingError.invalidAmount,
      );
      expect(
        nutritionForPreviousPortion(values, PreviousPortion(amount)).error,
        ServingError.invalidAmount,
      );
      expect(
        nutritionForPer100Grams(
          values,
          const VolumeServing(1, VolumeUnit.usCup),
          density: GramsPerMilliliter(amount, provenance: 'label'),
        ).error,
        ServingError.invalidEquivalence,
      );
      expect(
        nutritionForPer100Grams(
          values,
          const ItemServing(1, 'pack'),
          itemEquivalence: GramsPerItem('pack', amount, provenance: 'label'),
        ).error,
        ServingError.invalidEquivalence,
      );
    }
    expect(
      nutritionForPer100Grams(values, const ItemServing(1, '')).error,
      ServingError.invalidItemName,
    );
    expect(
      nutritionForPer100Grams(
        values,
        const VolumeServing(1, VolumeUnit.usCup),
        density: const GramsPerMilliliter(1, provenance: ' '),
      ).error,
      ServingError.invalidEquivalence,
    );
    expect(
      nutritionForPer100Grams(
        values,
        const MassServing(double.maxFinite, MassUnit.kilogram),
      ).error,
      ServingError.nonFiniteResult,
    );
    expect(
      nutritionForPreviousPortion(
        const NutritionValues(calories: double.nan),
        const PreviousPortion(1),
      ).error,
      ServingError.invalidNutrition,
    );
    expect(
      nutritionForPreviousPortion(
        const NutritionValues(calories: -1),
        const PreviousPortion(1),
      ).error,
      ServingError.invalidNutrition,
    );
    expect(
      nutritionForPreviousPortion(
        const NutritionValues(calories: double.maxFinite),
        const PreviousPortion(2),
      ).error,
      ServingError.nonFiniteResult,
    );
  });

  test('all unknown nutrition remains unknown for either basis', () {
    const unknown = NutritionValues();
    final results = [
      nutritionForPer100Grams(unknown, const MassServing(50, MassUnit.gram)),
      nutritionForPreviousPortion(unknown, const PreviousPortion(0.5)),
    ];
    for (final result in results) {
      expect(result.isSuccess, isTrue);
      expect(result.disabledReason, isNull);
      expect(result.error, isNull);
      final nutrition = result.nutrition!;
      expect(nutrition.calories, isNull);
      expect(nutrition.fiberG, isNull);
      expect(nutrition.proteinG, isNull);
      expect(nutrition.fatG, isNull);
      expect(nutrition.carbsG, isNull);
    }
  });

  test('each invalid nutrient is rejected for either basis', () {
    final fields = <NutritionValues Function(double)>[
      (v) => NutritionValues(calories: v),
      (v) => NutritionValues(fiberG: v),
      (v) => NutritionValues(proteinG: v),
      (v) => NutritionValues(fatG: v),
      (v) => NutritionValues(carbsG: v),
    ];
    for (final field in fields) {
      for (final invalid in [-1.0, double.nan, double.infinity, double.negativeInfinity]) {
        final nutrition = field(invalid);
        final results = [
          nutritionForPer100Grams(nutrition, const MassServing(100, MassUnit.gram)),
          nutritionForPreviousPortion(nutrition, const PreviousPortion(1)),
        ];
        for (final result in results) {
          expect(result.error, ServingError.invalidNutrition);
          expect(result.nutrition, isNull);
          expect(result.disabledReason, isNull);
        }
      }
    }
  });

  test('blank equivalence names and provenance are invalid', () {
    for (final blank in ['', '  \t ']) {
      expect(
        nutritionForPer100Grams(
          values,
          const VolumeServing(1, VolumeUnit.milliliter),
          density: GramsPerMilliliter(1, provenance: blank),
        ).error,
        ServingError.invalidEquivalence,
      );
      expect(
        nutritionForPer100Grams(
          values,
          const ItemServing(1, 'bottle'),
          itemEquivalence: GramsPerItem(blank, 1, provenance: 'label'),
        ).error,
        ServingError.invalidEquivalence,
      );
      expect(
        nutritionForPer100Grams(
          values,
          const ItemServing(1, 'bottle'),
          itemEquivalence: GramsPerItem('bottle', 1, provenance: blank),
        ).error,
        ServingError.invalidEquivalence,
      );
    }
  });

  test('positive nutrient underflow fails instead of becoming zero', () {
    final fields = <NutritionValues Function(double)>[
      (v) => NutritionValues(calories: v),
      (v) => NutritionValues(fiberG: v),
      (v) => NutritionValues(proteinG: v),
      (v) => NutritionValues(fatG: v),
      (v) => NutritionValues(carbsG: v),
    ];
    for (final field in fields) {
      final nutrition = field(double.minPositive);
      final results = [
        nutritionForPer100Grams(nutrition, const MassServing(50, MassUnit.gram)),
        nutritionForPreviousPortion(nutrition, const PreviousPortion(0.5)),
      ];
      for (final result in results) {
        expect(result.error, ServingError.nonFiniteResult);
        expect(result.nutrition, isNull);
      }
    }
  });

  test('overflowing intermediates fail closed even with small density', () {
    final result = nutritionForPer100Grams(
      values,
      const VolumeServing(1e308, VolumeUnit.usCup),
      density: const GramsPerMilliliter(1e-308, provenance: 'measurement'),
    );
    expect(result.error, ServingError.nonFiniteResult);
    expect(result.nutrition, isNull);
  });
}

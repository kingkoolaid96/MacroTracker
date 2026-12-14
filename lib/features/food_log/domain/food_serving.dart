import '../../../core/domain/daily_totals.dart';

/// Exact international avoirdupois mass units (represented as doubles).
enum MassUnit { gram, kilogram, ounce, pound }

/// US customary volume units; these are not imperial or metric cups/spoons.
enum VolumeUnit {
  milliliter,
  liter,
  usFluidOunce,
  usCup,
  usTablespoon,
  usTeaspoon,
}

/// A measurable serving with a physical basis. Values are checked when used.
sealed class FoodServing {
  final double amount;
  const FoodServing(this.amount);
}

class MassServing extends FoodServing {
  final MassUnit unit;
  const MassServing(super.amount, this.unit);
}

class VolumeServing extends FoodServing {
  final VolumeUnit unit;
  const VolumeServing(super.amount, this.unit);
}

/// An amount of a named serving such as an each, bottle, pack, or slice.
class ItemServing extends FoodServing {
  final String name;
  const ItemServing(super.amount, this.name);
}

/// A multiplier of an already-recorded portion, not a mass or volume.
class PreviousPortion {
  final double count;
  const PreviousPortion(this.count);
}

/// Caller-supplied, verified density for this particular food. Provenance
/// describes its source (e.g. a product label or an explicit user measurement).
/// This module checks validity, not the truth of the caller's verification.
class GramsPerMilliliter {
  final double value;
  final String provenance;
  const GramsPerMilliliter(this.value, {required this.provenance});
}

/// Verified grams for exactly one named serving of this particular food.
/// [name] must exactly match the ItemServing name; no synonyms are inferred.
class GramsPerItem {
  final String name;
  final double value;
  final String provenance;
  const GramsPerItem(this.name, this.value, {required this.provenance});
}

/// A conversion is unavailable until the missing information is supplied.
enum ServingDisabledReason {
  missingDensity,
  missingItemEquivalence,
  itemNameMismatch,
}

/// Invalid input or an unrepresentable mathematical result, not a missing basis.
enum ServingError {
  invalidAmount,
  invalidItemName,
  invalidEquivalence,
  invalidNutrition,
  nonFiniteResult,
}

/// Exactly one of nutrition, disabledReason, or error is non-null.
class ServingResult {
  final NutritionValues? nutrition;
  final ServingDisabledReason? disabledReason;
  final ServingError? error;
  const ServingResult._({this.nutrition, this.disabledReason, this.error});
  const ServingResult._success(NutritionValues value)
    : this._(nutrition: value);
  const ServingResult._disabled(ServingDisabledReason reason)
    : this._(disabledReason: reason);
  const ServingResult._error(ServingError value) : this._(error: value);
  bool get isSuccess => nutrition != null;
}

bool _positive(double value) => value.isFinite && value > 0;

/// Scale nutrition known to be per 100 g. Mass is directly convertible; volume
/// and named items require a food-specific equivalence and its provenance.
/// No density is inferred, no display rounding is performed, and nulls remain
/// null. Arithmetic uses finite doubles: intermediate milliliters, grams,
/// scale factors, and positive nutrient results must remain representable and
/// nonzero. Overflow or underflow returns [ServingError.nonFiniteResult], even
/// when rearranging the calculation might produce a representable final value.
ServingResult nutritionForPer100Grams(
  NutritionValues values,
  FoodServing serving, {
  GramsPerMilliliter? density,
  GramsPerItem? itemEquivalence,
}) {
  if (!_positive(serving.amount)) {
    return const ServingResult._error(ServingError.invalidAmount);
  }
  double grams;
  switch (serving) {
    case MassServing():
      grams =
          serving.amount *
          switch (serving.unit) {
            MassUnit.gram => 1.0,
            MassUnit.kilogram => 1000.0,
            MassUnit.ounce => 28.349523125,
            MassUnit.pound => 453.59237,
          };
    case VolumeServing():
      if (density == null) {
        return const ServingResult._disabled(
          ServingDisabledReason.missingDensity,
        );
      }
      if (!_positive(density.value) || density.provenance.trim().isEmpty) {
        return const ServingResult._error(ServingError.invalidEquivalence);
      }
      final ml =
          serving.amount *
          switch (serving.unit) {
            VolumeUnit.milliliter => 1.0,
            VolumeUnit.liter => 1000.0,
            VolumeUnit.usFluidOunce => 29.5735295625,
            VolumeUnit.usCup => 236.5882365,
            VolumeUnit.usTablespoon => 14.78676478125,
            VolumeUnit.usTeaspoon => 4.92892159375,
          };
      if (!_positive(ml)) {
        return const ServingResult._error(ServingError.nonFiniteResult);
      }
      grams = ml * density.value;
    case ItemServing():
      if (serving.name.trim().isEmpty) {
        return const ServingResult._error(ServingError.invalidItemName);
      }
      if (itemEquivalence == null) {
        return const ServingResult._disabled(
          ServingDisabledReason.missingItemEquivalence,
        );
      }
      if (!_positive(itemEquivalence.value) ||
          itemEquivalence.name.trim().isEmpty ||
          itemEquivalence.provenance.trim().isEmpty) {
        return const ServingResult._error(ServingError.invalidEquivalence);
      }
      if (itemEquivalence.name != serving.name) {
        return const ServingResult._disabled(
          ServingDisabledReason.itemNameMismatch,
        );
      }
      grams = serving.amount * itemEquivalence.value;
  }
  if (!_positive(grams)) {
    return const ServingResult._error(ServingError.nonFiniteResult);
  }
  return _scale(values, grams / 100);
}

/// Multiply nutrition already recorded for one prior portion by a count. The
/// original portion's physical basis may be unknown and is never guessed.
/// The same finite-double representability limits as
/// [nutritionForPer100Grams] apply to the multiplier and scaled nutrients.
ServingResult nutritionForPreviousPortion(
  NutritionValues values,
  PreviousPortion serving,
) {
  if (!_positive(serving.count)) {
    return const ServingResult._error(ServingError.invalidAmount);
  }
  return _scale(values, serving.count);
}

ServingResult _scale(NutritionValues values, double factor) {
  if (!_positive(factor)) {
    return const ServingResult._error(ServingError.nonFiniteResult);
  }
  final inputs = [
    values.calories,
    values.fiberG,
    values.proteinG,
    values.fatG,
    values.carbsG,
  ];
  if (inputs.any((v) => v != null && (!v.isFinite || v < 0))) {
    return const ServingResult._error(ServingError.invalidNutrition);
  }
  final scaled = inputs
      .map((v) => v == null ? null : v * factor)
      .toList(growable: false);
  for (var i = 0; i < inputs.length; i++) {
    if (scaled[i] != null &&
        (!scaled[i]!.isFinite || (inputs[i]! > 0 && scaled[i] == 0))) {
      return const ServingResult._error(ServingError.nonFiniteResult);
    }
  }
  return ServingResult._success(
    NutritionValues(
      calories: scaled[0],
      fiberG: scaled[1],
      proteinG: scaled[2],
      fatG: scaled[3],
      carbsG: scaled[4],
    ),
  );
}

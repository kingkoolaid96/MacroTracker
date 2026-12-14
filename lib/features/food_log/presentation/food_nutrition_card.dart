import 'package:flutter/material.dart';

import '../../../core/domain/daily_totals.dart';
import '../../../core/theme/solar_tokens.dart';

/// Displays already-scaled nutrition without changing the values being saved.
class FoodNutritionCard extends StatelessWidget {
  const FoodNutritionCard({
    super.key,
    this.grams,
    this.amount,
    this.unit = 'g',
    this.previousPortion = false,
    required this.nutrition,
  }) : assert(grams != null || amount != null);

  final double? grams;
  final double? amount;
  final String unit;
  final bool previousPortion;
  final NutritionValues nutrition;

  String _format(double value) => value != 0 && value.abs() < 0.05
      ? value.toStringAsPrecision(2)
      : value.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final palette = SolarPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = [
      ('Calories', nutrition.calories, 'kcal', palette.calories),
      ('Protein', nutrition.proteinG, 'g', palette.protein),
      ('Carbs', nutrition.carbsG, 'g', palette.carbs),
      ('Fat', nutrition.fatG, 'g', palette.fat),
      ('Fiber', nutrition.fiberG, 'g', palette.fiber),
    ];
    final amountText = (amount ?? grams!).toString();
    final displayAmount = amountText.endsWith('.0')
        ? amountText.substring(0, amountText.length - 2)
        : amountText;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Nutrition for $displayAmount${previousPortion ? '×' : ''} $unit',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stacked =
                      constraints.maxWidth /
                          MediaQuery.textScalerOf(context).scale(1) <
                      200;
                  final label = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: entry.$4,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(entry.$1)),
                    ],
                  );
                  final value = Text(
                    entry.$2 == null
                        ? 'Unknown'
                        : '${_format(entry.$2!)} ${entry.$3}',
                    textAlign: stacked ? TextAlign.start : TextAlign.end,
                    style: Theme.of(context).textTheme.titleSmall,
                  );
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        label,
                        Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: value,
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: label),
                      Flexible(child: value),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

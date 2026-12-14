import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:macro_tracker/core/format/numeric_policy.dart';
import 'package:macro_tracker/core/theme/solar_tokens.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

import 'calorie_goal_ring.dart';

/// Stateless home dashboard: calorie progress plus caller-selected gram meters.
///
/// Selection and all mutations are owned by the caller. A nutrient goal is in
/// grams, and is never used to calculate calorie progress.
class HomeDashboard extends StatelessWidget {
  final DailyTotals totals;
  final double? calorieGoal;
  final Set<Nutrient> visibleNutrients;
  final List<Nutrient> nutrientOrder;
  final Map<Nutrient, double?> nutrientGoals;
  final VoidCallback? onEditCalorieGoal;
  final ValueChanged<Nutrient>? onEditNutrientGoal;
  final VoidCallback? onCustomizeMacros;

  const HomeDashboard({
    super.key,
    required this.totals,
    required this.calorieGoal,
    required this.visibleNutrients,
    this.nutrientOrder = AppSettings.defaultNutrientOrder,
    required this.nutrientGoals,
    this.onEditCalorieGoal,
    this.onEditNutrientGoal,
    this.onCustomizeMacros,
  });

  @override
  Widget build(BuildContext context) {
    final palette = SolarPalette.of(context);
    final orderedVisibleNutrients = nutrientOrder
        .where(visibleNutrients.contains)
        .toList();

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const Key('home-calorie-surface'),
              decoration: BoxDecoration(
                gradient: Theme.of(context).brightness == Brightness.dark
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [palette.card, palette.twilight],
                      )
                    : LinearGradient(
                        colors: [
                          Theme.of(context).colorScheme.surfaceContainerLow,
                          Theme.of(context).colorScheme.surfaceContainerHigh,
                        ],
                      ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: .45),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CalorieGoalRing(
                    consumedKcal: totals.calories,
                    goalKcal: calorieGoal,
                    hasIncompleteCalories: totals.missingFoodCaloriesCount > 0,
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: onEditCalorieGoal,
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(
                          calorieGoal == null
                              ? 'Set calorie goal'
                              : 'Edit calorie goal',
                        ),
                      )._withIdentifier('home-edit-calorie-goal'),
                    ],
                  ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Macros',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('home-macro-settings'),
                  tooltip: 'Choose macro bars',
                  onPressed: onCustomizeMacros,
                  icon: const Icon(Icons.tune, size: 18),
                ),
              ],
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final count = orderedVisibleNutrients.length;
                // Reserve card padding and the edit button in addition to the
                // actual, scaled label width. A nominal card width alone can
                // leave too little room for the label in the header row.
                final labelStyle = DefaultTextStyle.of(
                  context,
                ).style.merge(Theme.of(context).textTheme.labelMedium);
                var widestLabel = 0.0;
                for (final nutrient in orderedVisibleNutrients) {
                  final painter = TextPainter(
                    text: TextSpan(
                      text: _shortLabel(nutrient),
                      style: labelStyle,
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    locale: Localizations.maybeLocaleOf(context),
                  )..layout();
                  if (painter.width > widestLabel) widestLabel = painter.width;
                  painter.dispose();
                }
                final desiredWidth = (widestLabel + 16 + 48).clamp(
                  90.0,
                  double.infinity,
                );
                final columns = count == 0
                    ? 1
                    : ((constraints.maxWidth + 8) / (desiredWidth + 8))
                          .floor()
                          .clamp(1, count);
                final width =
                    (constraints.maxWidth - 8 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final nutrient in orderedVisibleNutrients)
                      SizedBox(
                        width: width,
                        child: _NutrientMeter(
                          nutrient: nutrient,
                          total: totals.nutrient(nutrient),
                          goalGrams: nutrientGoals[nutrient],
                          onEditGoal: onEditNutrientGoal,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NutrientMeter extends StatelessWidget {
  final Nutrient nutrient;
  final NutrientTotal total;
  final double? goalGrams;
  final ValueChanged<Nutrient>? onEditGoal;

  const _NutrientMeter({
    required this.nutrient,
    required this.total,
    required this.goalGrams,
    required this.onEditGoal,
  });

  @override
  Widget build(BuildContext context) {
    final hasUnknownFoods = total.missingFoodCount > 0;
    final hasGoal = goalGrams != null && goalGrams! > 0;
    final progress = hasGoal
        ? (total.knownGrams / goalGrams!).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final amountLabel = hasUnknownFoods
        ? '${_format(total.knownGrams)} g known · incomplete'
        : hasGoal
        ? '${_format(total.knownGrams)} / ${_format(goalGrams!)} g'
        : '${_format(total.knownGrams)} g · goal not set';
    final scheme = Theme.of(context).colorScheme;
    final palette = SolarPalette.of(context);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 120;
            final displayAmount = hasUnknownFoods
                ? compact
                      ? '${_format(total.knownGrams)}g + ?'
                      : amountLabel
                : !hasGoal && compact
                ? '${_format(total.knownGrams)}g'
                : hasGoal && compact
                ? '${_format(total.knownGrams)}/${_format(goalGrams!)}g'
                : amountLabel;
            final barColor = switch (nutrient) {
              Nutrient.carbohydrates => palette.carbs,
              Nutrient.fat => palette.fat,
              Nutrient.fiber => palette.fiber,
              Nutrient.protein => palette.protein,
            };

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _shortLabel(nutrient),
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: 'Edit ${_label(nutrient)} goal',
                      onPressed: onEditGoal == null
                          ? null
                          : () => onEditGoal!(nutrient),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                    )._withIdentifier('home-edit-${_slug(nutrient)}-goal'),
                  ],
                ),
                const SizedBox(height: 5),
                Semantics(
                  identifier: 'home-${_slug(nutrient)}-meter',
                  label: hasGoal && hasUnknownFoods
                      ? '${_label(nutrient)}: $amountLabel; progress based on known subtotal only'
                      : hasUnknownFoods && !hasGoal
                      ? '${_label(nutrient)}: $amountLabel; goal not set'
                      : '${_label(nutrient)}: $amountLabel',
                  value: hasGoal ? '${(progress * 100).truncate()}' : null,
                  role: hasGoal ? SemanticsRole.progressBar : null,
                  minValue: hasGoal ? '0' : null,
                  maxValue: hasGoal ? '100' : null,
                  excludeSemantics: true,
                  child: Container(
                    key: Key('home-${_slug(nutrient)}-track'),
                    padding: const EdgeInsets.all(1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color:
                            (Theme.of(
                                      context,
                                    ).extension<SolarPalette>()?.mutedText ??
                                    scheme.onSurface)
                                .withValues(alpha: .7),
                      ),
                    ),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(8),
                      value: hasGoal ? progress : 0,
                      backgroundColor: palette.sky,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  displayAmount,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

extension on Widget {
  Widget _withIdentifier(String identifier) =>
      Semantics(identifier: identifier, button: true, child: this);
}

String _format(double value) => formatWhole(value);

String _shortLabel(Nutrient nutrient) => switch (nutrient) {
  Nutrient.fiber => 'Fiber',
  Nutrient.protein => 'Protein',
  Nutrient.fat => 'Fat',
  Nutrient.carbohydrates => 'Carbs',
};

String _label(Nutrient nutrient) => switch (nutrient) {
  Nutrient.fiber => 'Fiber',
  Nutrient.protein => 'Protein',
  Nutrient.fat => 'Fat',
  Nutrient.carbohydrates => 'Carbohydrates',
};

String _slug(Nutrient nutrient) => switch (nutrient) {
  Nutrient.fiber => 'fiber',
  Nutrient.protein => 'protein',
  Nutrient.fat => 'fat',
  Nutrient.carbohydrates => 'carbohydrates',
};

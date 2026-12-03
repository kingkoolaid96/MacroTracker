import 'package:flutter/material.dart';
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
  final Map<Nutrient, double?> nutrientGoals;
  final VoidCallback? onEditCalorieGoal;
  final ValueChanged<Nutrient>? onEditNutrientGoal;
  final ValueChanged<Nutrient>? onToggleNutrient;
  final VoidCallback? onAddCalories;

  const HomeDashboard({
    super.key,
    required this.totals,
    required this.calorieGoal,
    required this.visibleNutrients,
    required this.nutrientGoals,
    this.onEditCalorieGoal,
    this.onEditNutrientGoal,
    this.onToggleNutrient,
    this.onAddCalories,
  });

  static const double quickAddCalories = 100;

  @override
  Widget build(BuildContext context) {
    const macroOrder = [Nutrient.carbohydrates, Nutrient.fat, Nutrient.protein];
    final visibleMacros = macroOrder.where(visibleNutrients.contains).toList();

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CalorieGoalRing(
                    consumedKcal: totals.calories,
                    goalKcal: calorieGoal,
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
                      OutlinedButton.icon(
                        onPressed: onAddCalories,
                        icon: const Icon(Icons.add),
                        label: const Text('Add calories'),
                      )._withIdentifier('home-quick-add-calories'),
                    ],
                  ),
                ],
              ),
            ),
            Row(
              children: [
                const Expanded(child: Text('Macros')),
                PopupMenuButton<Nutrient>(
                  tooltip: 'Choose macro bars',
                  icon: const Icon(Icons.tune, size: 18),
                  onSelected: onToggleNutrient,
                  itemBuilder: (context) => [
                    for (final nutrient in macroOrder)
                      CheckedPopupMenuItem<Nutrient>(
                        key: ValueKey('home-toggle-${_slug(nutrient)}'),
                        value: nutrient,
                        checked: visibleNutrients.contains(nutrient),
                        child: Text(_label(nutrient)),
                      ),
                  ],
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < visibleMacros.length; index++) ...[
                  if (index > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _NutrientMeter(
                      nutrient: visibleMacros[index],
                      total: totals.nutrient(visibleMacros[index]),
                      goalGrams: nutrientGoals[visibleMacros[index]],
                      onEditGoal: onEditNutrientGoal,
                    ),
                  ),
                ],
              ],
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

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
              Nutrient.carbohydrates => scheme.tertiary,
              Nutrient.fat => scheme.secondary,
              Nutrient.fiber || Nutrient.protein => scheme.primary,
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
                  label: '${_label(nutrient)}: $amountLabel',
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value: hasGoal ? progress : 0,
                    backgroundColor: scheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(barColor),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  displayAmount,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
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

String _format(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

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

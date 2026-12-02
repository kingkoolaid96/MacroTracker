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
  final VoidCallback? onAddFood;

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
    this.onAddFood,
  });

  static const double quickAddCalories = 100;

  @override
  Widget build(BuildContext context) {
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
            ),
            Row(
              children: [
                const Expanded(child: Text('Macros')),
                const Icon(Icons.tune, size: 18),
              ],
            ),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final nutrient in Nutrient.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(_label(nutrient)),
                        selected: visibleNutrients.contains(nutrient),
                        onSelected: onToggleNutrient == null
                            ? null
                            : (_) => onToggleNutrient!(nutrient),
                      )._withIdentifier('home-toggle-${_slug(nutrient)}'),
                    ),
                ],
              ),
            ),
            if (visibleNutrients.contains(Nutrient.fiber))
              _NutrientMeter(
                nutrient: Nutrient.fiber,
                total: totals.nutrient(Nutrient.fiber),
                goalGrams: nutrientGoals[Nutrient.fiber],
                onEditGoal: onEditNutrientGoal,
              ),
            for (final nutrient in const [
              Nutrient.protein,
              Nutrient.carbohydrates,
              Nutrient.fat,
            ])
              _NutrientMeter(
                nutrient: nutrient,
                total: totals.nutrient(nutrient),
                goalGrams: nutrientGoals[nutrient],
                onEditGoal: onEditNutrientGoal,
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onAddCalories,
                  icon: const Icon(Icons.add),
                  label: const Text('Add calories'),
                )._withIdentifier('home-quick-add-calories'),
                FilledButton.icon(
                  onPressed: onAddFood,
                  icon: const Icon(Icons.restaurant),
                  label: const Text('Add food'),
                )._withIdentifier('home-add-food'),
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

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _label(nutrient),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              Text(amountLabel),
              IconButton(
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Edit ${_label(nutrient)} goal',
                onPressed: onEditGoal == null
                    ? null
                    : () => onEditGoal!(nutrient),
                icon: const Icon(Icons.edit_outlined),
              )._withIdentifier('home-edit-${_slug(nutrient)}-goal'),
            ],
          ),
          Semantics(
            identifier: 'home-${_slug(nutrient)}-meter',
            label: '${_label(nutrient)}: $amountLabel',
            child: LinearProgressIndicator(
              minHeight: 5,
              value: hasGoal ? progress : null,
            ),
          ),
        ],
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

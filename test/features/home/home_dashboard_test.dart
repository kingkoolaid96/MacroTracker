import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_dashboard.dart';
import 'package:macro_tracker/features/home/presentation/widgets/calorie_goal_ring.dart';

void main() {
  final day = DateTime(2026, 12, 2);
  DailyTotals totals({
    double? calories = 850,
    double? protein = 42,
    double? fiber,
    double? fat = 14,
    double? carbs = 125,
  }) => DailyTotals.forDay(
    day,
    foods: [
      FoodLogEntry(
        id: 'meal',
        date: day,
        name: 'Meal',
        nutrition: NutritionValues(
          calories: calories,
          proteinG: protein,
          fiberG: fiber,
          fatG: fat,
          carbsG: carbs,
        ),
      ),
    ],
  );

  testWidgets(
    'shows exactly three compact macro bars directly below the calorie gauge',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeDashboard(
              totals: totals(),
              calorieGoal: 2000,
              visibleNutrients: const {},
              nutrientGoals: const {
                Nutrient.protein: 100,
                Nutrient.carbohydrates: 250,
                Nutrient.fat: 70,
              },
            ),
          ),
        ),
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
      expect(find.text('42 / 100 g'), findsOneWidget);
      expect(find.text('125 / 250 g'), findsOneWidget);
      expect(find.text('14 / 70 g'), findsOneWidget);
      expect(find.bySemanticsIdentifier('home-fiber-meter'), findsNothing);
      expect(
        tester.getSize(find.byType(CalorieGoalRing)).height,
        lessThanOrEqualTo(132),
      );
      expect(find.byType(FilterChip), findsNWidgets(4));
    },
  );

  testWidgets('shows macro gram meters independently of visibility selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(),
            calorieGoal: 2000,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {Nutrient.protein: 100},
          ),
        ),
      ),
    );

    expect(find.text('850 / 2000 kcal'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-protein-meter'), findsOneWidget);
    expect(find.text('42 / 100 g'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-fiber-meter'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
    expect(
      tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .first
          .value,
      0.42,
    );
  });

  testWidgets('unknown nutrient values display known subtotal as incomplete', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(protein: null),
            calorieGoal: null,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {Nutrient.protein: 100},
          ),
        ),
      ),
    );

    expect(find.text('0 / 100 g'), findsNothing);
    expect(find.text('0 g known · incomplete'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Protein.*incomplete')),
      findsOneWidget,
    );
  });

  testWidgets(
    'exposes goal, grams, selection, quick-add and add-food controls',
    (tester) async {
      Nutrient? editedNutrient;
      var editedCalories = 0;
      var toggledNutrient = 0;
      var calorieAdjustmentTriggered = 0;
      var addFood = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeDashboard(
              totals: totals(),
              calorieGoal: 2000,
              visibleNutrients: const {Nutrient.protein},
              nutrientGoals: const {Nutrient.protein: 100},
              onEditCalorieGoal: () => editedCalories++,
              onEditNutrientGoal: (nutrient) => editedNutrient = nutrient,
              onToggleNutrient: (nutrient) => toggledNutrient++,
              onAddCalories: () => calorieAdjustmentTriggered++,
              onAddFood: () => addFood++,
            ),
          ),
        ),
      );

      await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
      await tester.tap(find.bySemanticsIdentifier('home-edit-protein-goal'));
      expect(find.byType(FilterChip), findsNWidgets(4));
      await tester.tap(find.bySemanticsIdentifier('home-toggle-protein'));
      await tester.ensureVisible(
        find.bySemanticsIdentifier('home-quick-add-calories'),
      );
      await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
      await tester.ensureVisible(find.bySemanticsIdentifier('home-add-food'));
      await tester.tap(find.bySemanticsIdentifier('home-add-food'));

      expect(editedCalories, 1);
      expect(editedNutrient, Nutrient.protein);
      expect(toggledNutrient, 1);
      expect(calorieAdjustmentTriggered, 1);
      expect(addFood, 1);
    },
  );
}

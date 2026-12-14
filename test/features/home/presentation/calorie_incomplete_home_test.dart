import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/widgets/calorie_goal_ring.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_dashboard.dart';

void main() {
  testWidgets(
    'unknown calories are distinct from measured zero and mixed subtotals',
    (tester) async {
      final day = DateTime(2026, 12, 2);
      final semantics = tester.ensureSemantics();
      Future<void> show(List<double?> values, double? goal) async {
        final totals = DailyTotals.forDay(
          day,
          foods: [
            for (var i = 0; i < values.length; i++)
              FoodLogEntry(
                id: '$i',
                date: day,
                name: '$i',
                nutrition: NutritionValues(calories: values[i]),
              ),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HomeDashboard(
                totals: totals,
                calorieGoal: goal,
                visibleNutrients: const {},
                nutrientGoals: const {},
              ),
            ),
          ),
        );
      }

      String label() => tester
          .getSemantics(find.bySemanticsIdentifier('home-calorie-goal-ring'))
          .label;

      await show([null], null);
      expect(find.text('0 kcal'), findsOneWidget);
      expect(find.text('Known subtotal · incomplete'), findsOneWidget);
      expect(label(), contains('known subtotal'));
      expect(label(), contains('incomplete'));
      expect(label(), contains('goal not set'));
      expect(label(), isNot(contains('%')));

      await show([0], null);
      expect(find.text('0 kcal'), findsOneWidget);
      expect(find.text('Known subtotal · incomplete'), findsNothing);
      expect(label(), isNot(contains('incomplete')));

      await show([187.99, null], 200.9);
      expect(find.text('187 / 200 kcal'), findsOneWidget);
      expect(find.text('Known subtotal · incomplete'), findsOneWidget);
      expect(label(), contains('187'));
      expect(label(), contains('known subtotal'));
      expect(label(), contains('incomplete'));
      expect(
        tester.widget<CalorieGoalRing>(find.byType(CalorieGoalRing)).progress,
        closeTo(187.99 / 200.9, .000001),
      );
      semantics.dispose();
    },
  );
  testWidgets('incomplete subtotal remains visible at 320px and 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final day = DateTime(2026, 12, 2);
    final totals = DailyTotals.forDay(
      day,
      foods: [
        FoodLogEntry(
          id: 'x',
          date: day,
          name: 'x',
          nutrition: const NutritionValues(),
        ),
      ],
    );
    for (final goal in <double?>[null, 200.9]) {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: HomeDashboard(
              totals: totals,
              calorieGoal: goal,
              visibleNutrients: const {},
              nutrientGoals: const {},
            ),
          ),
        ),
      );
      final finder = find.text('Known subtotal · incomplete');
      expect(finder, findsOneWidget);
      final label = tester.getRect(finder);
      final ring = tester.getRect(find.byType(CalorieGoalRing));
      expect(label.left, greaterThanOrEqualTo(ring.left));
      expect(label.right, lessThanOrEqualTo(ring.right));
      expect(label.top, greaterThanOrEqualTo(ring.top));
      expect(label.bottom, lessThanOrEqualTo(ring.bottom));
      expect(tester.takeException(), isNull);
    }
  });
}

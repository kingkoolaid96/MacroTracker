import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/home/presentation/widgets/calorie_goal_ring.dart';

void main() {
  testWidgets('shows calorie intake against only the user-set calorie goal', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalorieGoalRing(consumedKcal: 850, goalKcal: 2000),
        ),
      ),
    );

    expect(find.text('850 / 2000 kcal'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('850 of 2000 kcal consumed')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets(
    'does not invent a calorie target when the user has not set one',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CalorieGoalRing(consumedKcal: 120, goalKcal: null),
          ),
        ),
      );

      expect(find.text('120 kcal'), findsOneWidget);
      expect(find.text('Set a calorie goal'), findsOneWidget);
    },
  );
}

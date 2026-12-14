import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/widgets/calorie_goal_ring.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_dashboard.dart';

void main() {
  testWidgets(
    'dashboard truncates totals and goals without truncating progress',
    (tester) async {
      final day = DateTime(2026, 12, 2);
      final totals = DailyTotals.forDay(
        day,
        foods: [
          FoodLogEntry(
            id: 'a',
            date: day,
            name: 'a',
            nutrition: const NutritionValues(calories: 187.99, proteinG: .7),
          ),
        ],
      );
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeDashboard(
              totals: totals,
              calorieGoal: 200.9,
              visibleNutrients: const {Nutrient.protein},
              nutrientGoals: const {Nutrient.protein: 2.9},
            ),
          ),
        ),
      );
      expect(find.text('187 / 200 kcal'), findsOneWidget);
      expect(find.text('<1 / 2 g'), findsOneWidget);
      expect(
        tester.widget<CalorieGoalRing>(find.byType(CalorieGoalRing)).progress,
        closeTo(187.99 / 200.9, .000001),
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        closeTo(.7 / 2.9, .000001),
      );
      expect(
        tester
            .getSemantics(find.bySemanticsIdentifier('home-protein-meter'))
            .label,
        contains('Protein: <1 / 2 g'),
      );
      expect(
        tester
            .getSemantics(find.bySemanticsIdentifier('home-protein-meter'))
            .value,
        '24',
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'fractional existing goals survive untouched save and another edit',
    (tester) async {
      final store = LocalMacroStore(_MemoryBox());
      store.saveSettings(
        AppSettings(
          calorieGoal: .9,
          enabledNutrients: {Nutrient.protein},
          nutrientGoals: {Nutrient.protein: .9},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
        ),
      );
      await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '0',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.loadSettings()!.calorieGoal, .9);
      await tester.tap(find.bySemanticsIdentifier('home-edit-protein-goal'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '0',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.loadSettings()!.nutrientGoal(Nutrient.protein), .9);
      await tester.tap(find.bySemanticsIdentifier('home-edit-protein-goal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '42');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.loadSettings()!.calorieGoal, .9);
      expect(store.loadSettings()!.nutrientGoal(Nutrient.protein), 42);
    },
  );
  testWidgets('invalid typed and pasted goal input is rejected with guidance', (
    tester,
  ) async {
    final store = LocalMacroStore(_MemoryBox());
    store.saveSettings(AppSettings(calorieGoal: 10));
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
      ),
    );
    await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
    await tester.pumpAndSettle();
    for (final invalid in ['10.5', '-12', '1e3', '123abc']) {
      await tester.enterText(find.byType(TextField), invalid);
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '10',
      );
      expect(find.text('Enter whole nonnegative digits only.'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(store.loadSettings()!.calorieGoal, 10);
      expect(find.text('Calorie goal'), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField), '42');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.loadSettings()!.calorieGoal, 42);
  });

  testWidgets('zero, small calorie and unknown macro retain distinctions', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 2);
    final semantics = tester.ensureSemantics();
    final totals = DailyTotals.forDay(
      day,
      foods: [
        FoodLogEntry(
          id: 'x',
          date: day,
          name: 'x',
          nutrition: const NutritionValues(
            calories: .7,
            proteinG: null,
            fatG: 0,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals,
            calorieGoal: .9,
            visibleNutrients: const {Nutrient.protein, Nutrient.fat},
            nutrientGoals: const {Nutrient.protein: 5, Nutrient.fat: 3},
          ),
        ),
      ),
    );
    expect(find.text('<1 / <1 kcal'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.bySemanticsIdentifier('home-calorie-goal-ring'))
          .label,
      contains('<1 of <1 kcal consumed'),
    );
    expect(
      tester
          .getSemantics(find.bySemanticsIdentifier('home-protein-meter'))
          .label,
      contains('incomplete'),
    );
    expect(
      tester.getSemantics(find.bySemanticsIdentifier('home-fat-meter')).label,
      contains('0 / 3 g'),
    );
    semantics.dispose();
  });
  testWidgets('large calorie values fit narrow screens with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(
          body: CalorieGoalRing(consumedKcal: 12345.99, goalKcal: 98765.99),
        ),
      ),
    );
    expect(find.text('12345 / 98765 kcal'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final rect = tester.getRect(find.text('12345 / 98765 kcal'));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(320));
  });
}

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> _data = {};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _data[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    _data[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

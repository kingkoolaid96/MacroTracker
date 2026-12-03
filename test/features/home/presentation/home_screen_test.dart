import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

void main() {
  late _MemoryBox box;
  late LocalMacroStore store;

  setUp(() {
    box = _MemoryBox();
    store = LocalMacroStore(box);
  });

  testWidgets('shows the three compact macro bars side by side on desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
      ),
    );

    final protein = tester.getRect(
      find.bySemanticsIdentifier('home-protein-meter'),
    );
    final carbohydrates = tester.getRect(
      find.bySemanticsIdentifier('home-carbohydrates-meter'),
    );
    final fat = tester.getRect(find.bySemanticsIdentifier('home-fat-meter'));

    for (final meter in [protein, carbohydrates, fat]) {
      expect(meter.width, lessThanOrEqualTo(180));
      expect((meter.top - protein.top).abs(), lessThan(1));
    }
    expect(carbohydrates.left, lessThan(fat.left));
    expect(fat.left, lessThan(protein.left));
    expect(find.text('Food log'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-fiber-meter'), findsNothing);
  });

  testWidgets('loads selected-day persisted totals into dashboard', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 2);
    store.saveSettings(
      AppSettings(
        calorieGoal: 2000,
        enabledNutrients: {Nutrient.protein},
        nutrientGoals: {Nutrient.protein: 100},
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'lunch',
        date: day,
        name: 'Lunch',
        nutrition: const NutritionValues(calories: 500, proteinG: 25),
      ),
    );
    store.addCalorieAdjustment(
      CalorieAdjustment(id: 'extra', date: day, calories: 50),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );

    expect(find.text('550 / 2000 kcal'), findsOneWidget);
    expect(find.text('25 / 100 g'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-protein-meter'), findsOneWidget);
    expect(find.text('Wed, Dec 2'), findsOneWidget);
  });

  testWidgets('shows only the Food log Add food control', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          store: store,
          initialDate: DateTime(2026, 12, 2),
          onAddFood: (_) async {},
        ),
      ),
    );
    expect(find.text('Add food'), findsOneWidget);
    expect(find.byKey(const Key('home-food-log-add')), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-add-food'), findsNothing);
  });

  testWidgets('shows selected-day food log entries below the dashboard', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 2);
    store.addFoodEntry(
      FoodLogEntry(
        id: 'today',
        date: day,
        name: 'Today food',
        nutrition: const NutritionValues(calories: 200),
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'tomorrow',
        date: day.add(const Duration(days: 1)),
        name: 'Tomorrow food',
        nutrition: const NutritionValues(calories: 300),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    expect(find.text('Food log'), findsOneWidget);
    expect(find.text('Today food'), findsOneWidget);
    expect(find.text('Tomorrow food'), findsNothing);
    expect(find.byTooltip('Edit Today food'), findsOneWidget);
    await tester.tap(find.byTooltip('Next day'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tomorrow food'), findsOneWidget);
    expect(find.text('Today food'), findsNothing);
  });

  testWidgets('prompts for a calorie-only adjustment on the selected day', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 2);
    store.addFoodEntry(
      FoodLogEntry(
        id: 'day-1',
        date: day,
        name: 'First',
        nutrition: const NutritionValues(calories: 200, proteinG: 4),
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'day-2',
        date: day.add(const Duration(days: 1)),
        name: 'Second',
        nutrition: const NutritionValues(calories: 300, proteinG: 5),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );

    await tester.tap(find.byTooltip('Next day'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('300 kcal'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('200 kcal'), findsOneWidget);
    await tester.ensureVisible(
      find.bySemanticsIdentifier('home-quick-add-calories'),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '75');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('275 kcal'), findsOneWidget);
    expect(find.text('4 g · goal not set'), findsOneWidget);
    expect(store.listCalorieAdjustments(), hasLength(1));
    expect(store.listCalorieAdjustments().single.calories, 75);
    expect(store.listCalorieAdjustments().single.date, day);
    expect(store.listFoodEntries(), hasLength(2));
  });

  testWidgets('rejects non-finite and non-positive calorie amounts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
      ),
    );
    await tester.ensureVisible(
      find.bySemanticsIdentifier('home-quick-add-calories'),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
    await tester.pump(const Duration(milliseconds: 300));

    for (final invalid in ['0', '-1', 'NaN', 'Infinity', 'abc']) {
      await tester.enterText(find.byType(TextField), invalid);
      await tester.tap(find.text('Add'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Enter a finite amount greater than 0.'),
        findsOneWidget,
      );
      expect(store.listCalorieAdjustments(), isEmpty);
    }
  });

  testWidgets('canceling a calorie adjustment leaves storage unchanged', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
      ),
    );
    await tester.ensureVisible(
      find.bySemanticsIdentifier('home-quick-add-calories'),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '50');
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(store.listCalorieAdjustments(), isEmpty);
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'reloads persisted food totals after returning from add-food flow',
    (tester) async {
      final day = DateTime(2026, 12, 2);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            store: store,
            initialDate: day,
            onAddFood: (_) async {
              await Future<void>.delayed(const Duration(milliseconds: 10));
              store.addFoodEntry(
                FoodLogEntry(
                  id: 'added-after-navigation',
                  date: day,
                  name: 'Meal',
                  nutrition: const NutritionValues(calories: 120, proteinG: 10),
                ),
              );
            },
          ),
        ),
      );

      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();

      expect(find.text('120 kcal'), findsOneWidget);
      expect(find.text('10 g · goal not set'), findsOneWidget);
    },
  );

  testWidgets(
    'edits goals, toggles nutrient visibility, and invokes explicit callbacks',
    (tester) async {
      final day = DateTime(2026, 12, 2);
      store.saveSettings(
        AppSettings(calorieGoal: 2000, enabledNutrients: {Nutrient.protein}),
      );
      DateTime? addedDate;
      var weightOpened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            store: store,
            initialDate: day,
            onAddFood: (date) async {
              addedDate = date;
            },
            onOpenWeightHistory: () => weightOpened = true,
          ),
        ),
      );

      await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField), '2100');
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(store.loadSettings()!.calorieGoal, 2100);

      await tester.tap(find.byTooltip('Choose macro bars'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('home-toggle-carbohydrates')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        store.loadSettings()!.enabledNutrients,
        contains(Nutrient.carbohydrates),
      );
      expect(
        find.bySemanticsIdentifier('home-carbohydrates-meter'),
        findsOneWidget,
      );
      expect(find.bySemanticsIdentifier('home-fiber-meter'), findsNothing);

      await tester.tap(find.bySemanticsIdentifier('home-edit-protein-goal'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField), '75');
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(store.loadSettings()!.nutrientGoal(Nutrient.protein), 75);

      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byTooltip('Weight history'));
      expect(addedDate, day);
      expect(weightOpened, isTrue);
    },
  );
}

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> _values = {};

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _values[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, String value) async {
    _values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

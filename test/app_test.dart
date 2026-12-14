import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

void main() {
  late _MemoryBox macroBox;
  late _MemoryBox weightBox;
  late LocalMacroStore macroStore;
  late WeightEntryStore weightStore;

  setUp(() {
    macroBox = _MemoryBox();
    weightBox = _MemoryBox();
    macroStore = LocalMacroStore(macroBox);
    weightStore = WeightEntryStore(weightBox);
  });

  testWidgets('app shell exposes updates from its injected controller', (
    tester,
  ) async {
    final gateway = _UpdateGateway();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
        updateController: controller,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('App updates'), findsOneWidget);
    expect(gateway.checks, 1);
    await tester.tap(find.byTooltip('App updates'));
    await tester.pumpAndSettle();
    expect(find.text('No newer release found.'), findsOneWidget);
  });

  testWidgets(
    'create a category while adding food and see it grouped on home',
    (tester) async {
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('New category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-category-name')),
        'Pregame Snack',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Banana',
      );
      await tester.enterText(find.byKey(const Key('calories-field')), '100');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      final category = macroStore.listFoodCategories(DateTime.now()).single;
      final group = find.byKey(Key('food-category-group-${category.id}'));
      await tester.ensureVisible(group);
      expect(
        find.descendant(of: group, matching: find.text('Pregame Snack')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: group, matching: find.text('Banana')),
        findsOneWidget,
      );
      expect(find.text('100 kcal'), findsOneWidget);
    },
  );

  testWidgets('launches dashboard and logs a manual food into its totals', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    expect(find.text('Log food'), findsOneWidget);

    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Lunch');
    await tester.enterText(find.byKey(const Key('calories-field')), '120');
    await tester.enterText(find.byKey(const Key('protein-field')), '10');
    await tester.tap(find.text('Add food'));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('120 kcal'), findsOneWidget);
    expect(find.text('10 g · goal not set'), findsOneWidget);
    expect(macroStore.listFoodEntries(), hasLength(1));
  });

  testWidgets('navigates from home to persisted weight history', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );

    await tester.tap(find.byTooltip('Weight history'));
    await tester.pumpAndSettle();

    expect(find.text('Weight history'), findsOneWidget);
    expect(
      find.text('No weight entries yet. Add your first weigh-in.'),
      findsOneWidget,
    );
  });
  testWidgets('diary route edits an entry and refreshes the home totals', (
    tester,
  ) async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    macroStore.addFoodEntry(
      FoodLogEntry(
        id: 'lunch',
        date: day,
        name: 'Lunch',
        nutrition: const NutritionValues(calories: 300, proteinG: 20),
      ),
    );

    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await tester.tap(find.byTooltip('Food diary'));
    await tester.pumpAndSettle();
    expect(find.text('Food diary'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);

    await tester.tap(find.byKey(const Key('edit-food-lunch')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('calories-field')), '450');
    await tester.enterText(find.byKey(const Key('protein-field')), '25');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(macroStore.listFoodEntries().single.nutrition.calories, 450);

    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('450 kcal'), findsOneWidget);
    expect(find.text('25 g · goal not set'), findsOneWidget);
  });
}

class _UpdateGateway implements UpdateGateway {
  int checks = 0;
  @override
  Future<UpdateCandidate?> check() async {
    checks++;
    return null;
  }

  @override
  Future<UpdateInstallResult> install(UpdateCandidate candidate) async =>
      UpdateInstallResult.installerStarted;
  @override
  Future<void> openInstallPermissionSettings() async {}
}

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> _values = {};

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _values[key] ?? defaultValue;

  @override
  Iterable<String> get values => _values.values;

  @override
  Iterable<dynamic> get keys => _values.keys;

  @override
  bool containsKey(dynamic key) => _values.containsKey(key);

  @override
  Future<void> put(dynamic key, String value) async => _values[key] = value;

  @override
  Future<void> delete(dynamic key) async => _values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

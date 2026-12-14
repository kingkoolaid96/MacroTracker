import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

void main() {
  late _MemoryBox box;
  late LocalMacroStore store;

  setUp(() {
    box = _MemoryBox();
    store = LocalMacroStore(box);
  });

  testWidgets('macro preferences fit at 320px with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
      ),
    );
    await tester.tap(find.byTooltip('Choose macro bars'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Customize macro bars'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'date navigation uses a rounded night surface and remains interactive',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
        ),
      );
      final container = tester.widget<Container>(
        find.byKey(const Key('home-date-surface')),
      );
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.gradient, isNotNull);
      expect(decoration.borderRadius, isNotNull);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pump();
      expect(find.text('Thu, Dec 3'), findsOneWidget);
    },
  );

  testWidgets(
    'home checks for app updates when an update controller is supplied',
    (tester) async {
      final gateway = _UpdateGateway();
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            store: store,
            initialDate: DateTime(2026, 12, 2),
            updateController: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('App updates'), findsOneWidget);
      expect(gateway.checks, 1);
    },
  );

  testWidgets('update button fits the home screen at a narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = UpdateController(_UpdateGateway());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: HomeScreen(
          store: store,
          initialDate: DateTime(2026, 12, 2),
          updateController: controller,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('App updates'), findsOneWidget);
  });

  testWidgets(
    'failed pending calorie save refreshes optimistic dashboard totals',
    (tester) async {
      final delayed = _FailingOptimisticFoodBox();
      final pendingStore = LocalMacroStore(delayed);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            store: pendingStore,
            initialDate: DateTime(2026, 12, 2),
            onAddFood: (_) async {},
          ),
        ),
      );
      await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '75');
      await tester.tap(find.text('Add'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      expect(find.text('75 kcal'), findsOneWidget);
      delayed.gate.completeError(StateError('disk error'));
      await tester.pumpAndSettle();
      expect(find.text('75 kcal'), findsNothing);
      expect(
        find.text('Could not save calories. Please try again.'),
        findsOneWidget,
      );
      expect(pendingStore.listFoodEntries(), isEmpty);
    },
  );

  testWidgets('pending calorie save does not double count after a reload', (
    tester,
  ) async {
    final delayed = _PendingFoodBox();
    final pendingStore = LocalMacroStore(delayed);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(
          store: pendingStore,
          initialDate: DateTime(2026, 12, 2),
          onAddFood: (_) async {},
        ),
      ),
    );
    await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '75');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('75 kcal'), findsOneWidget);
    expect(find.text('150 kcal'), findsNothing);
    expect(pendingStore.listFoodEntries(), hasLength(1));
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

  testWidgets('logs added calories as an editable removable food entry', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );

    await tester.ensureVisible(
      find.bySemanticsIdentifier('home-quick-add-calories'),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '75');
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(store.listCalorieAdjustments(), isEmpty);
    expect(store.listFoodEntries(), hasLength(1));
    expect(store.listFoodEntries().single.name, 'Added calories');
    expect(store.listFoodEntries().single.nutrition.calories, 75);
    expect(store.listFoodEntries().single.nutrition.proteinG, isNull);
    expect(find.text('Added calories'), findsOneWidget);
    expect(find.byTooltip('Edit Added calories'), findsOneWidget);
    expect(find.byTooltip('Delete Added calories'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Edit Added calories'));
    await tester.pump();
    await tester.tap(find.byTooltip('Edit Added calories'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('calories-field')), '90');
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.listFoodEntries().single.nutrition.calories, 90);

    await tester.ensureVisible(find.byTooltip('Delete Added calories'));
    await tester.pump();
    await tester.tap(find.byTooltip('Delete Added calories'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Delete Added calories from this day?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.listFoodEntries(), isEmpty);
    expect(store.listCalorieAdjustments(), isEmpty);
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
    expect(find.text('4 g known · incomplete'), findsOneWidget);
    expect(store.listCalorieAdjustments(), isEmpty);
    expect(store.listFoodEntries(), hasLength(3));
    final addedCalories = store.listFoodEntries().singleWhere(
      (entry) => entry.name == 'Added calories',
    );
    expect(addedCalories.nutrition.calories, 75);
    expect(addedCalories.nutrition.proteinG, isNull);
    expect(addedCalories.date, day);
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

  testWidgets('enables fiber and saves a reordered macro bar layout', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );

    await tester.tap(find.byTooltip('Choose macro bars'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('macro-enabled-fiber')), findsOneWidget);
    await tester.tap(find.byKey(const Key('macro-enabled-fiber')));
    await tester.drag(
      find.byKey(const Key('macro-order-handle-protein')),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final settings = store.loadSettings()!;
    expect(settings.enabledNutrients, contains(Nutrient.fiber));
    expect(settings.toJson()['nutrientOrder'], [
      'protein',
      'carbohydrates',
      'fat',
      'fiber',
    ]);
    final protein = tester.getRect(
      find.bySemanticsIdentifier('home-protein-meter'),
    );
    final carbohydrates = tester.getRect(
      find.bySemanticsIdentifier('home-carbohydrates-meter'),
    );
    expect(protein.left, lessThan(carbohydrates.left));
    expect(find.bySemanticsIdentifier('home-fiber-meter'), findsOneWidget);
  });

  testWidgets('saving a calorie goal survives the dialog exit animation', (
    tester,
  ) async {
    await _openCalorieGoalDialog(tester, store);
    await tester.enterText(find.byType(TextField), '1987');
    expect(await _dismissGoalDialogWithKeyboard(tester, 'Save'), isEmpty);
    expect(find.text('Calorie goal'), findsNothing);
    expect(store.loadSettings()!.calorieGoal, 1987);
    expect(find.text('0 / 1987 kcal'), findsOneWidget);
  });

  testWidgets('canceling a calorie goal survives the dialog exit animation', (
    tester,
  ) async {
    store.saveSettings(AppSettings(calorieGoal: 2000));
    await _openCalorieGoalDialog(tester, store);
    await tester.enterText(find.byType(TextField), '1987');
    expect(await _dismissGoalDialogWithKeyboard(tester, 'Cancel'), isEmpty);
    expect(find.text('Calorie goal'), findsNothing);
    expect(store.loadSettings()!.calorieGoal, 2000);
    expect(find.text('0 / 2000 kcal'), findsOneWidget);
  });

  testWidgets('clearing a calorie goal dismisses the dialog without errors', (
    tester,
  ) async {
    store.saveSettings(AppSettings(calorieGoal: 2000));
    await _openCalorieGoalDialog(tester, store);
    await tester.enterText(find.byType(TextField), '1987');
    expect(await _dismissGoalDialogWithKeyboard(tester, 'Clear'), isEmpty);
    expect(find.text('Calorie goal'), findsNothing);
    expect(store.loadSettings()!.calorieGoal, isNull);
    expect(find.text('Set calorie goal'), findsOneWidget);
  });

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
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('macro-enabled-carbohydrates')),
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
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

Future<void> _openCalorieGoalDialog(
  WidgetTester tester,
  LocalMacroStore store,
) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);

  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
    ),
  );
  await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
  await tester.pumpAndSettle();
  expect(find.text('Calorie goal'), findsOneWidget);
  expect(tester.takeException(), isNull);
}

Future<List<Object>> _dismissGoalDialogWithKeyboard(
  WidgetTester tester,
  String action,
) async {
  // A real keyboard changes the viewport while the popped route is still
  // animating out. A single long pump skips those intermediate rebuilds.
  tester.view.viewInsets = FakeViewPadding(bottom: 300);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  await tester.tap(find.text(action));

  final errors = <Object>[];
  for (final bottom in [300.0, 240.0, 180.0, 120.0, 60.0, 0.0]) {
    tester.view.viewInsets = FakeViewPadding(bottom: bottom);
    await tester.pump(const Duration(milliseconds: 16));
    final error = tester.takeException();
    if (error != null) errors.add(error);
  }
  await tester.pumpAndSettle();
  final settledError = tester.takeException();
  if (settledError != null) errors.add(settledError);
  return errors;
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

class _FailingOptimisticFoodBox extends _MemoryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    final previous = _values[key];
    _values[key] = value;
    if (key != 'foodEntries') return;
    try {
      await gate.future;
    } catch (_) {
      if (previous == null) {
        _values.remove(key);
      } else {
        _values[key] = previous;
      }
      rethrow;
    }
  }
}

class _PendingFoodBox extends _MemoryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    _values[key] = value;
    if (key == 'foodEntries') await gate.future;
  }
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

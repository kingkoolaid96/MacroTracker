import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_category_selector.dart';

class MemoryBox implements Box<String> {
  final _values = <dynamic, String>{};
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

class FailingBox extends MemoryBox {
  bool fail = true;
  @override
  Future<void> put(dynamic key, String value) async {
    if (fail && key == 'foodCategoriesState') throw StateError('write failed');
    await super.put(key, value);
  }
}

class DelayedBox extends MemoryBox {
  final gate = Completer<void>();
  bool first = true;
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodCategoriesState' && first) {
      first = false;
      await gate.future;
    }
    await super.put(key, value);
  }
}

class CommitThenThrowBox extends MemoryBox {
  bool failNext = false;
  @override
  Future<void> put(dynamic key, String value) async {
    await super.put(key, value);
    if (failNext && key == 'foodCategoriesState') {
      failNext = false;
      throw StateError('after commit');
    }
  }
}

class OperationBox extends MemoryBox {
  bool throwAfter = false;
  bool throwBefore = false;
  bool failRead = false;
  bool failReadAfter = false;
  String? failKey;
  Completer<void>? gate;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (failRead && (key == 'foodCategoriesState' || key == 'foodEntries')) {
      throw StateError('read failed');
    }
    return super.get(key, defaultValue: defaultValue);
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (key == failKey) {
      if (gate != null) await gate!.future;
      if (throwBefore) throw StateError('write failed');
      if (throwAfter) {
        await super.put(key, value);
        if (failReadAfter) failRead = true;
        throw StateError('committed then failed');
      }
    }
    await super.put(key, value);
  }
}

void main() {
  testWidgets('rename reports committed result after write error', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Rename category Breakfast'));
    await tester.tap(find.byTooltip('Rename category Breakfast'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('rename-category-name')),
      'Brunch',
    );
    box.failKey = 'foodCategoriesState';
    box.throwAfter = true;
    await tester.tap(find.text('Save category'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('change was saved, but an error occurred'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save category'),
          )
          .onPressed,
      isNull,
    );
    expect(store.listFoodCategories(day).first.name, 'Brunch');
  });
  testWidgets(
    'rename rejects empty and duplicate names without changing category',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      final day = DateTime(2026, 12, 2);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pump();
      final id = store.listFoodCategories(day).first.id;
      await tester.ensureVisible(find.byTooltip('Rename category Breakfast'));
      await tester.tap(find.byTooltip('Rename category Breakfast'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('rename-category-name')),
        '   ',
      );
      await tester.tap(find.text('Save category'));
      await tester.pump();
      expect(find.text('Enter a category name'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('rename-category-name')),
        '  lunch  ',
      );
      await tester.tap(find.text('Save category'));
      await tester.pump();
      expect(
        find.text('A category with this name already exists'),
        findsOneWidget,
      );
      expect(
        store.listFoodCategories(day).firstWhere((c) => c.id == id).name,
        'Breakfast',
      );
    },
  );
  testWidgets(
    'unverifiable deletion blocks retry and recovers after readback',
    (tester) async {
      final box = OperationBox();
      final store = LocalMacroStore(box);
      final day = DateTime(2026, 12, 2);
      await store.addFoodCategory(
        FoodCategory(id: 'a', date: day, name: 'Breakfast'),
      );
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'food',
          date: day,
          name: 'Oats',
          categoryId: 'a',
          nutrition: const NutritionValues(calories: 100),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pump();
      box.failKey = 'foodCategoriesState';
      box.throwAfter = true;
      box.failReadAfter = true;
      await tester.ensureVisible(find.byTooltip('Delete category Breakfast'));
      await tester.tap(find.byTooltip('Delete category Breakfast'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not verify category deletion'),
        findsWidgets,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Delete category'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      box.failRead = false;
      box.failReadAfter = false;
      box.throwAfter = false;
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Retry categories'));
      await tester.tap(find.text('Retry categories'));
      await tester.pumpAndSettle();
      expect(store.listFoodEntries().single.nutrition.calories, 100);
      expect(store.listFoodEntries().single.categoryId, isNull);
      expect(store.listFoodCategories(day).any((c) => c.id == 'a'), isFalse);
    },
  );
  testWidgets('unverifiable food edit locks retry without crashing', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'food',
        date: day,
        name: 'Original',
        nutrition: const NutritionValues(calories: 100),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Edit Original'));
    await tester.tap(find.byTooltip('Edit Original'));
    await tester.pumpAndSettle();
    box.failKey = 'foodEntries';
    box.throwAfter = true;
    box.failReadAfter = true;
    await tester.enterText(
      find.byKey(const Key('food-name-field')),
      'Committed',
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not verify the food'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save changes'),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
    box.failRead = false;
  });
  testWidgets('committed category delete reports error without retrying', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodCategory(
      FoodCategory(id: 'a', date: day, name: 'Breakfast'),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'food',
        date: day,
        name: 'Oats',
        categoryId: 'a',
        nutrition: const NutritionValues(calories: 100),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    box.failKey = 'foodCategoriesState';
    box.throwAfter = true;
    await tester.ensureVisible(find.byTooltip('Delete category Breakfast'));
    await tester.tap(find.byTooltip('Delete category Breakfast'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.categoryId, isNull);
    expect(store.listFoodEntries().single.nutrition.calories, 100);
    expect(store.listFoodCategories(day).any((c) => c.id == 'a'), isFalse);
    expect(
      find.textContaining('Category was deleted and foods preserved'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Delete category'),
          )
          .onPressed,
      isNull,
    );
  });
  testWidgets('unverifiable category creation blocks retry until readback', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    bool available = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodCategorySelector(
            store: store,
            date: day,
            selectedId: null,
            onChanged: (_) {},
            onAvailabilityChanged: (value) => available = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(available, isTrue);
    box.failKey = 'foodCategoriesState';
    box.throwAfter = true;
    box.failReadAfter = true;
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Snack',
    );
    await tester.tap(find.text('Create category'));
    await tester.pumpAndSettle();
    expect(available, isFalse);
    expect(find.text('Could not verify categories.'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('food-category-add')))
          .onPressed,
      isNull,
    );
    box.failRead = false;
    box.throwAfter = false;
    box.failReadAfter = false;
    await tester.tap(find.text('Retry categories'));
    await tester.pumpAndSettle();
    expect(available, isTrue);
    expect(
      store.listFoodCategories(day).where((c) => c.name == 'Snack'),
      hasLength(1),
    );
  });
  testWidgets('food edit commit then throw is reconciled and cannot retry', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'food',
        date: day,
        name: 'Original',
        nutrition: const NutritionValues(calories: 100),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Edit Original'));
    await tester.tap(find.byTooltip('Edit Original'));
    await tester.pumpAndSettle();
    box.failKey = 'foodEntries';
    box.throwAfter = true;
    await tester.enterText(
      find.byKey(const Key('food-name-field')),
      'Committed',
    );
    await tester.enterText(find.byKey(const Key('calories-field')), '200');
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.name, 'Committed');
    expect(
      find.textContaining('was saved, but an error occurred'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save changes'),
          )
          .onPressed,
      isNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('200 kcal'), findsOneWidget);
    expect(find.text('Committed'), findsOneWidget);
  });
  testWidgets('partial category delete reports moved foods and permits retry', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodCategory(
      FoodCategory(id: 'a', date: day, name: 'Breakfast'),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'food',
        date: day,
        name: 'Oats',
        categoryId: 'a',
        nutrition: const NutritionValues(calories: 100),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    box.failKey = 'foodCategoriesState';
    box.throwBefore = true;
    await tester.ensureVisible(find.byTooltip('Delete category Breakfast'));
    await tester.tap(find.byTooltip('Delete category Breakfast'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.categoryId, isNull);
    expect(store.listFoodCategories(day).any((c) => c.id == 'a'), isTrue);
    expect(
      find.textContaining('Foods were moved to Uncategorized'),
      findsOneWidget,
    );
    box.throwBefore = false;
    await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).any((c) => c.id == 'a'), isFalse);
    expect(store.listFoodEntries().single.nutrition.calories, 100);
  });
  testWidgets(
    'category selector tracks deletion through another store wrapper',
    (tester) async {
      final box = MemoryBox();
      final first = LocalMacroStore(box);
      final second = LocalMacroStore(box);
      final day = DateTime(2026, 12, 2);
      await first.ensureFoodCategoriesForDay(day);
      String? chosen = first.listFoodCategories(day).first.id;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  FoodDiaryScreen(store: first, selectedDate: day),
                  StatefulBuilder(
                    builder: (context, setState) => FoodCategorySelector(
                      store: second,
                      date: day,
                      selectedId: chosen,
                      onChanged: (id) => setState(() => chosen = id),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Delete category Breakfast'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
      await tester.pumpAndSettle();
      expect(chosen, isNull);
      expect(find.text('Uncategorized'), findsOneWidget);
    },
  );
  testWidgets('rename completing under a cover closes only its own dialog', (
    tester,
  ) async {
    final box = OperationBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Rename category Breakfast'));
    await tester.tap(find.byTooltip('Rename category Breakfast'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('rename-category-name')),
      'Brunch',
    );
    box.failKey = 'foodCategoriesState';
    box.gate = Completer<void>();
    await tester.tap(find.text('Save category'));
    await tester.pump();
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Cover route')),
      ),
    );
    await tester.pumpAndSettle();
    box.gate!.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Cover route'), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Rename category'), findsNothing);
    expect(find.text('Brunch'), findsOneWidget);
  });
  testWidgets('category rename notifies wrappers of the same box only', (
    tester,
  ) async {
    final shared = MemoryBox();
    final one = LocalMacroStore(shared);
    final two = LocalMacroStore(shared);
    final other = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    var sharedChanges = 0;
    var otherChanges = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                FoodDiaryScreen(
                  key: const Key('one'),
                  store: one,
                  selectedDate: day,
                ),
                FoodDiaryScreen(
                  key: const Key('two'),
                  store: two,
                  selectedDate: day,
                  onChanged: () => sharedChanges++,
                ),
                FoodDiaryScreen(
                  key: const Key('other'),
                  store: other,
                  selectedDate: day,
                  onChanged: () => otherChanges++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final button = find.descendant(
      of: find.byKey(const Key('one')),
      matching: find.byTooltip('Rename category Breakfast'),
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('rename-category-name')),
      'Brunch',
    );
    await tester.tap(find.text('Save category'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('two')),
        matching: find.text('Brunch'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('other')),
        matching: find.text('Breakfast'),
      ),
      findsOneWidget,
    );
    expect(sharedChanges, 1);
    expect(otherChanges, 0);
  });
  testWidgets('replacing the store reloads the Home day and totals', (
    tester,
  ) async {
    final first = LocalMacroStore(MemoryBox());
    final second = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    await second.addFoodEntry(
      FoodLogEntry(
        id: 'food',
        date: day,
        name: 'New store food',
        nutrition: const NutritionValues(calories: 123),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: first, initialDate: day),
      ),
    );
    await tester.pump();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: second, initialDate: day),
      ),
    );
    await tester.pump();
    expect(find.text('New store food'), findsOneWidget);
    expect(find.text('123 kcal'), findsOneWidget);
    expect(second.listFoodCategories(day).length, 3);
  });
  testWidgets('selector reconciles category committed before write failure', (
    tester,
  ) async {
    final box = CommitThenThrowBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    String? selected;
    String? error;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => FoodCategorySelector(
              store: store,
              date: day,
              selectedId: selected,
              onChanged: (id) => setState(() => selected = id),
              onErrorChanged: (message) => error = message,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    box.failNext = true;
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Snack',
    );
    await tester.tap(find.text('Create category'));
    await tester.pumpAndSettle();
    expect(
      store.listFoodCategories(day).where((c) => c.name == 'Snack').single.id,
      selected,
    );
    expect(error, contains('created'));
    expect(find.text('Snack'), findsOneWidget);
  });
  testWidgets('selector shows existing choice after initialization', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    await store.addFoodCategory(
      FoodCategory(id: 'a', date: day, name: 'Breakfast'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodCategorySelector(
            store: store,
            date: day,
            selectedId: 'a',
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Breakfast'), findsOneWidget);
    expect(find.text('Uncategorized'), findsNothing);
  });
  testWidgets('late initialization cannot replace the selected day', (
    tester,
  ) async {
    final box = DelayedBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.tap(find.byTooltip('Next day'));
    await tester.pump();
    expect(find.text('Thu, Dec 3'), findsOneWidget);
    box.gate.complete();
    await tester.pump();
    await tester.pump();
    expect(store.listFoodCategories(DateTime(2026, 12, 3)).length, 3);
    expect(find.text('Thu, Dec 3'), findsOneWidget);
    expect(find.text('Breakfast'), findsOneWidget);
  });
  testWidgets('rename controls fit narrow large-text layout', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalMacroStore(MemoryBox());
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
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Rename category Breakfast'));
    await tester.tap(find.byTooltip('Rename category Breakfast'));
    await tester.pumpAndSettle();
    expect(find.text('Rename category'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('deleting all defaults does not resurrect them and keeps food', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    await store.addFoodCategory(
      FoodCategory(id: 'old', date: day, name: 'Breakfast'),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'food',
        date: day,
        name: 'Oatmeal',
        categoryId: 'old',
        nutrition: const NutritionValues(calories: 125),
      ),
    );
    Widget home() => MaterialApp(
      home: HomeScreen(store: store, initialDate: day),
    );
    await tester.pumpWidget(home());
    await tester.pump();
    for (final name in ['Breakfast', 'Lunch', 'Dinner']) {
      await tester.ensureVisible(find.byTooltip('Delete category $name'));
      await tester.tap(find.byTooltip('Delete category $name'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
      await tester.pumpAndSettle();
    }
    expect(store.listFoodCategories(day), isEmpty);
    expect(store.listFoodEntries().single.categoryId, isNull);
    expect(store.listFoodEntries().single.nutrition.calories, 125);
    await tester.tap(find.byTooltip('Next day'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day), isEmpty);
    expect(find.text('Oatmeal'), findsOneWidget);
    expect(find.text('Uncategorized'), findsOneWidget);
  });
  testWidgets('stale food edit reports conflict instead of overwriting', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    final entry = FoodLogEntry(
      id: 'f',
      date: day,
      name: 'Original',
      nutrition: const NutritionValues(calories: 100),
    );
    await store.addFoodEntry(entry);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.byTooltip('Edit Original'));
    await tester.tap(find.byTooltip('Edit Original'));
    await tester.pumpAndSettle();
    await store.updateFoodEntry(
      FoodLogEntry(
        id: 'f',
        date: day,
        name: 'Concurrent',
        nutrition: const NutritionValues(calories: 100),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('food-name-field')),
      'Stale edit',
    );
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.name, 'Concurrent');
    expect(find.textContaining('changed'), findsOneWidget);
  });
  testWidgets('Home reports initialization failure and retries', (
    tester,
  ) async {
    final box = FailingBox();
    final store = LocalMacroStore(box);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: DateTime(2026, 12, 2)),
      ),
    );
    await tester.pump();
    expect(
      find.text('Could not load categories. Please try again.'),
      findsOneWidget,
    );
    box.fail = false;
    await tester.ensureVisible(find.text('Retry categories'));
    await tester.tap(find.text('Retry categories'));
    await tester.pump();
    expect(find.text('Breakfast'), findsOneWidget);
  });
  testWidgets('direct category selector initializes its day', (tester) async {
    final store = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodCategorySelector(
            store: store,
            date: day,
            selectedId: null,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(store.listFoodCategories(day).map((c) => c.name), [
      'Breakfast',
      'Lunch',
      'Dinner',
    ]);
  });
  testWidgets('renaming keeps the same category id on Home', (tester) async {
    final store = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    final id = store.listFoodCategories(day).first.id;
    await tester.ensureVisible(find.byTooltip('Rename category Breakfast'));
    await tester.tap(find.byTooltip('Rename category Breakfast'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('rename-category-name')),
      'Brunch',
    );
    await tester.tap(find.text('Save category'));
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).first.id, id);
    expect(store.listFoodCategories(day).first.name, 'Brunch');
    expect(find.text('Brunch'), findsOneWidget);
  });
  testWidgets('Home initializes defaults for each selected day', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    final day = DateTime(2026, 12, 2);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pump();
    expect(store.listFoodCategories(day).map((c) => c.name), [
      'Breakfast',
      'Lunch',
      'Dinner',
    ]);
    expect(find.text('Breakfast'), findsOneWidget);
    await tester.tap(find.byTooltip('Next day'));
    await tester.pump();
    await tester.pump();
    expect(store.listFoodCategories(DateTime(2026, 12, 3)).map((c) => c.name), [
      'Breakfast',
      'Lunch',
      'Dinner',
    ]);
  });
}

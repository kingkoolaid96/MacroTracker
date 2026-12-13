import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';

class _MemoryDiaryBox implements Box<String> {
  final items = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      items[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    items[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingDeleteBox extends _MemoryDiaryBox {
  bool failWrites = false;
  @override
  Future<void> put(dynamic key, String value) async {
    if (failWrites && key == 'foodEntries') throw StateError('disk error');
    items[key] = value;
  }
}

class _PendingDeleteBox extends _MemoryDiaryBox {
  final gate = Completer<void>();
  bool delay = false;
  @override
  Future<void> put(dynamic key, String value) async {
    if (delay && key == 'foodEntries') await gate.future;
    items[key] = value;
  }
}

class _DelayedDiaryBox extends _MemoryDiaryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries') await gate.future;
    items[key] = value;
  }
}

class _FailingDiaryBox implements Box<String> {
  @override
  String? get(dynamic key, {String? defaultValue}) => defaultValue;
  @override
  Future<void> put(dynamic key, String value) async =>
      throw StateError('disk error');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Box<String> box;
  late LocalMacroStore store;
  final selectedDate = DateTime(2026, 3, 14, 18);

  setUp(() {
    box = _MemoryDiaryBox();
    store = LocalMacroStore(box);
  });

  Future<void> pumpDiary(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDiaryScreen(store: store, selectedDate: selectedDate),
      ),
    );
  }

  testWidgets('category save failure is visible inside the diary dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDiaryScreen(
          store: LocalMacroStore(_FailingDiaryBox()),
          selectedDate: selectedDate,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('diary-add-food')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Breakfast',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Could not create category. Please try again.'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('back cannot hide a pending deletion failure', (tester) async {
    final box = _PendingDeleteBox();
    final local = LocalMacroStore(box);
    await local.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: selectedDate,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    box.delay = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      FoodDiaryScreen(store: local, selectedDate: selectedDate),
                ),
              ),
              child: const Text('Open diary'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open diary'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Food diary'), findsOneWidget);
    box.gate.completeError(StateError('disk error'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not delete food'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
  });

  testWidgets('failed food deletion is reported and the entry remains', (
    tester,
  ) async {
    final box = _FailingDeleteBox();
    final local = LocalMacroStore(box);
    await local.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: selectedDate,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    box.failWrites = true;
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDiaryScreen(store: local, selectedDate: selectedDate),
      ),
    );
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not delete food'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(local.listFoodEntries(), hasLength(1));
  });

  testWidgets('diary dialog cannot close while food is saving', (tester) async {
    final delayed = _DelayedDiaryBox();
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDiaryScreen(
          store: LocalMacroStore(delayed),
          selectedDate: selectedDate,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('diary-add-food')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Egg');
    await tester.enterText(find.byKey(const Key('calories-field')), '90');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Egg'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsNothing);
  });

  testWidgets('diary food save reports asynchronous storage failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDiaryScreen(
          store: LocalMacroStore(_FailingDiaryBox()),
          selectedDate: selectedDate,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('diary-add-food')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Egg');
    await tester.enterText(find.byKey(const Key('calories-field')), '90');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save food'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
  });

  testWidgets('a created category is visible after cancelling the food form', (
    tester,
  ) async {
    await pumpDiary(tester);
    await tester.tap(find.byKey(const Key('diary-add-food')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Morning Snack',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Morning Snack'), findsOneWidget);
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'previous day reaches the prior calendar day across daylight saving',
    (tester) async {
      await store.addFoodCategory(
        FoodCategory(
          id: 'dst-category',
          date: DateTime(2026, 3, 8),
          name: 'DST day',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: FoodDiaryScreen(
            store: store,
            selectedDate: DateTime(2026, 3, 9),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('DST day'), findsOneWidget);
    },
  );

  testWidgets('moves an existing food between that day categories', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 14);
    await store.addFoodCategory(
      FoodCategory(id: 'morning', date: day, name: 'Morning Snack'),
    );
    await store.addFoodCategory(
      FoodCategory(id: 'lunch', date: day, name: 'Lunch'),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
        categoryId: 'morning',
      ),
    );
    await pumpDiary(tester);
    await tester.tap(find.byKey(const Key('edit-food-apple')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lunch').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save changes'),
      180,
      scrollable: find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.categoryId, 'lunch');
    expect(
      find.descendant(
        of: find.byKey(const Key('food-category-group-lunch')),
        matching: find.text('Apple'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('groups foods under only the selected day categories', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 14);
    await store.addFoodCategory(
      FoodCategory(id: 'breakfast', date: day, name: 'Breakfast'),
    );
    await store.addFoodCategory(
      FoodCategory(id: 'pregame', date: day, name: 'Pregame Snack'),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'eggs',
        date: day,
        name: 'Eggs',
        nutrition: const NutritionValues(calories: 90),
        categoryId: 'breakfast',
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'banana',
        date: day,
        name: 'Banana',
        nutrition: const NutritionValues(calories: 80),
        categoryId: 'pregame',
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'juice',
        date: day,
        name: 'Juice',
        nutrition: const NutritionValues(calories: 60),
      ),
    );
    await pumpDiary(tester);
    final breakfast = find.byKey(const Key('food-category-group-breakfast'));
    expect(
      find.descendant(of: breakfast, matching: find.text('Breakfast')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfast, matching: find.text('Eggs')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfast, matching: find.text('Banana')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('food-category-group-pregame')),
        matching: find.text('Banana'),
      ),
      findsOneWidget,
    );
    expect(find.text('Uncategorized'), findsOneWidget);
    await tester.tap(find.byTooltip('Next day'));
    await tester.pumpAndSettle();
    expect(find.text('Breakfast'), findsNothing);
    expect(find.text('Pregame Snack'), findsNothing);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(find.text('Breakfast'), findsOneWidget);
    expect(find.text('Eggs'), findsOneWidget);
  });

  testWidgets(
    'adds and edits foods on the selected date without losing unknowns',
    (tester) async {
      await pumpDiary(tester);
      await tester.tap(find.byKey(const Key('diary-add-food')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Toast');
      await tester.enterText(find.byKey(const Key('calories-field')), '110');
      await tester.enterText(find.byKey(const Key('fiber-field')), '0');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();

      final added = store.listFoodEntries().single;
      expect(added.date, DateTime(2026, 3, 14));
      expect(added.nutrition.fiberG, 0);
      expect(added.nutrition.proteinG, isNull);

      await tester.tap(find.byKey(Key('edit-food-${added.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Toast and jam',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final updated = store.listFoodEntries().single;
      expect(updated.id, added.id);
      expect(updated.date, DateTime(2026, 3, 14));
      expect(updated.name, 'Toast and jam');
      expect(updated.nutrition.fiberG, 0);
      expect(updated.nutrition.proteinG, isNull);
    },
  );

  testWidgets('deletes a food only after confirmation', (tester) async {
    store.addFoodEntry(
      FoodLogEntry(
        id: 'delete-me',
        date: DateTime(2026, 3, 14),
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    await pumpDiary(tester);

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    expect(find.text('Delete Apple from this day?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), hasLength(1));

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'adds and edits foods on the selected date without losing unknowns',
    (tester) async {
      await pumpDiary(tester);
      await tester.tap(find.byKey(const Key('diary-add-food')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Toast');
      await tester.enterText(find.byKey(const Key('calories-field')), '110');
      await tester.enterText(find.byKey(const Key('fiber-field')), '0');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();

      final added = store.listFoodEntries().single;
      expect(added.date, DateTime(2026, 3, 14));
      expect(added.nutrition.fiberG, 0);
      expect(added.nutrition.proteinG, isNull);

      await tester.tap(find.byKey(Key('edit-food-${added.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Toast and jam',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final updated = store.listFoodEntries().single;
      expect(updated.id, added.id);
      expect(updated.date, DateTime(2026, 3, 14));
      expect(updated.name, 'Toast and jam');
      expect(updated.nutrition.fiberG, 0);
      expect(updated.nutrition.proteinG, isNull);
    },
  );

  testWidgets('deletes a food only after confirmation', (tester) async {
    store.addFoodEntry(
      FoodLogEntry(
        id: 'delete-me',
        date: DateTime(2026, 3, 14),
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    await pumpDiary(tester);

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    expect(find.text('Delete Apple from this day?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), hasLength(1));

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'updates the displayed day when the caller changes selectedDate',
    (tester) async {
      store.addFoodEntry(
        FoodLogEntry(
          id: 'tomorrow',
          date: DateTime(2026, 3, 15),
          name: 'Tomorrow meal',
          nutrition: const NutritionValues(calories: 200),
        ),
      );
      await pumpDiary(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: FoodDiaryScreen(
            store: store,
            selectedDate: DateTime(2026, 3, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tomorrow meal'), findsOneWidget);
      expect(find.text('No foods logged for this day.'), findsNothing);
    },
  );

  testWidgets(
    'shows only selected-day foods and distinguishes zero from unknown',
    (tester) async {
      store.addFoodEntry(
        FoodLogEntry(
          id: 'today',
          date: DateTime(2026, 3, 14),
          name: 'Lunch',
          nutrition: const NutritionValues(
            calories: 420,
            proteinG: 0,
            fiberG: null,
          ),
        ),
      );
      store.addFoodEntry(
        FoodLogEntry(
          id: 'other-day',
          date: DateTime(2026, 3, 13),
          name: 'Yesterday snack',
          nutrition: const NutritionValues(calories: 80),
        ),
      );

      await pumpDiary(tester);

      expect(find.text('Food diary'), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Yesterday snack'), findsNothing);
      expect(find.textContaining('Protein 0 g'), findsOneWidget);
      expect(find.textContaining('Fiber'), findsNothing);
    },
  );
}

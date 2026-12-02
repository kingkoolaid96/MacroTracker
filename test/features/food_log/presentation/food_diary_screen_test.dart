import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';

void main() {
  late Directory directory;
  late Box<String> box;
  late LocalMacroStore store;
  var boxIndex = 0;
  final selectedDate = DateTime(2026, 3, 14, 18);

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('food-diary-screen-');
    Hive.init(directory.path);
  });

  setUp(() async {
    box = await Hive.openBox<String>('food-diary-screen-${boxIndex++}');
    store = LocalMacroStore(box);
  });

  tearDownAll(() async {
    await directory.delete(recursive: true);
  });

  Future<void> pumpDiary(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDiaryScreen(store: store, selectedDate: selectedDate),
      ),
    );
  }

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

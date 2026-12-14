import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

void main() {
  late Directory dir;
  late Box<String> box;
  late Box<String> weights;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('home-food-persistence-');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('nutrition');
    weights = await Hive.openBox<String>('weights');
  });
  tearDown(() async {
    if (box.isOpen) await box.close();
    if (weights.isOpen) await weights.close();
    await dir.delete(recursive: true);
  });
  testWidgets(
    'Home preserves selected-day category reassignment after Hive reopen',
    (tester) async {
      var store = LocalMacroStore(box);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final day = DateTime(now.year, now.month, now.day - 1);
      await tester.runAsync(() async {
        await store.addFoodCategory(
          FoodCategory(id: 'a', date: day, name: 'Breakfast'),
        );
        await store.addFoodCategory(
          FoodCategory(id: 'b', date: day, name: 'Dinner'),
        );
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'today',
            date: today,
            name: 'Today meal',
            nutrition: const NutritionValues(calories: 300),
          ),
        );
      });
      Widget app() => MacroTrackerApp(
        macroStore: store,
        weightStore: WeightEntryStore(weights),
        searchSources: const [],
      );
      Future<void> finishIO() async {
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pumpAndSettle();
        }
      }

      await tester.runAsync(() async {
        await tester.pumpWidget(app());
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      expect(find.byTooltip('Food diary'), findsNothing);
      expect(find.text('300 kcal'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Previous day'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Breakfast').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Oatmeal',
      );
      await tester.enterText(find.byKey(const Key('calories-field')), '125');
      await tester.enterText(find.byKey(const Key('protein-field')), '5');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add food'));
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await finishIO();
      expect(find.text('Home'), findsOneWidget);
      final food = store.listFoodEntries().singleWhere(
        (f) => f.name == 'Oatmeal',
      );
      expect(food.date, day);
      expect(food.categoryId, 'a');
      expect(find.text('125 kcal'), findsOneWidget);
      await tester.ensureVisible(find.byKey(Key('edit-food-${food.id}')));
      await tester.tap(find.byKey(Key('edit-food-${food.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dinner').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Save changes'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await finishIO();
      expect(
        store.listFoodEntries().singleWhere((f) => f.id == food.id).categoryId,
        'b',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('food-category-group-b')),
          matching: find.text('Oatmeal'),
        ),
        findsOneWidget,
      );
      expect(find.text('125 kcal'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Delete category Dinner'));
      await tester.tap(find.byTooltip('Delete category Dinner'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await finishIO();
      expect(
        store.listFoodEntries().singleWhere((f) => f.id == food.id).categoryId,
        isNull,
      );
      expect(find.text('Uncategorized'), findsOneWidget);
      expect(find.text('125 kcal'), findsOneWidget);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(find.text('300 kcal'), findsOneWidget);
      expect(find.text('Oatmeal'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await box.close();
        box = await Hive.openBox<String>('nutrition');
        store = LocalMacroStore(box);
      });
      final reopened = store.listFoodEntries().singleWhere(
        (f) => f.id == food.id,
      );
      expect(reopened.date, day);
      expect(reopened.categoryId, isNull);
      expect(reopened.nutrition.calories, 125);
      expect(reopened.nutrition.proteinG, 5);
      expect(reopened.nutrition.fiberG, isNull);
      expect(
        store
            .listFoodEntries()
            .singleWhere((f) => f.id == 'today')
            .nutrition
            .calories,
        300,
      );
      expect(store.listFoodCategories(day).map((c) => c.name), [
        'Breakfast',
        'Lunch',
      ]);
      expect(store.listFoodCategories(day).first.id, 'a');
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Previous day'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      expect(find.text('125 kcal'), findsOneWidget);
      await tester.ensureVisible(find.text('Oatmeal'));
      expect(find.text('Oatmeal'), findsOneWidget);
      expect(find.text('Uncategorized'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('deleted defaults stay deleted after real Hive reopen', (
    tester,
  ) async {
    var store = LocalMacroStore(box);
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    await tester.runAsync(() async {
      await store.ensureFoodCategoriesForDay(day);
      final breakfast = store.listFoodCategories(day).first;
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'persisted',
          date: day,
          name: 'Oats',
          categoryId: breakfast.id,
          nutrition: const NutritionValues(calories: 125),
        ),
      );
    });
    Widget app() => MacroTrackerApp(
      macroStore: store,
      weightStore: WeightEntryStore(weights),
      searchSources: const [],
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(app());
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    for (final name in ['Breakfast', 'Lunch', 'Dinner']) {
      await tester.ensureVisible(find.byTooltip('Delete category $name'));
      await tester.tap(find.byTooltip('Delete category $name'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      for (
        var i = 0;
        i < 5 && find.byType(AlertDialog).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      }
      expect(find.byType(AlertDialog), findsNothing);
      expect(store.listFoodCategories(day).any((c) => c.name == name), isFalse);
    }
    expect(store.listFoodCategories(day), isEmpty);
    expect(store.listFoodEntries().single.categoryId, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await box.close();
      box = await Hive.openBox<String>('nutrition');
      store = LocalMacroStore(box);
    });
    expect(store.listFoodCategories(day), isEmpty);
    expect(store.listFoodEntries().single.nutrition.calories, 125);
    await tester.runAsync(() async {
      await tester.pumpWidget(app());
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day), isEmpty);
    expect(find.text('Oats'), findsOneWidget);
    expect(find.text('Uncategorized'), findsOneWidget);
  });
}

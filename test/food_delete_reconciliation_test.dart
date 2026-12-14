import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';

class DeleteBox implements Box<String> {
  final valuesByKey = <dynamic, String>{};
  bool failDelete = false;
  int deleteAttempts = 0;
  bool commitFirst = false;
  bool readFailure = false;
  bool failReadAfterWrite = false;
  Completer<void>? gate;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (readFailure && key == 'foodEntries') throw StateError('read failed');
    return valuesByKey[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries' && failDelete) {
      deleteAttempts++;
      if (gate != null) await gate!.future;
      if (commitFirst) valuesByKey[key] = value;
      if (failReadAfterWrite) readFailure = true;
      throw StateError('write failed');
    }
    valuesByKey[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class RaceBox extends DeleteBox {
  bool block = false;
  final barrier = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (block && key == 'foodEntries') {
      block = false;
      await barrier.future;
    }
    await super.put(key, value);
  }
}

void main() {
  testWidgets('queued update must not be deleted by stale confirmation', (
    tester,
  ) async {
    final box = RaceBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 90),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    box.block = true;
    final update = store.updateFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Updated',
        nutrition: const NutritionValues(calories: 120),
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    box.barrier.complete();
    await update;
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().map((e) => e.name), ['Updated']);
    expect(
      find.text(
        'Food differs from the confirmed entry. Review it before deleting.',
      ),
      findsOneWidget,
    );
    expect(find.text('120 kcal'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('delete-food-a')))
          .onPressed,
      isNotNull,
    );
  });
  testWidgets(
    'covered readback uncertainty stays guarded until return and retry',
    (tester) async {
      final box = DeleteBox();
      final store = LocalMacroStore(box);
      final day = DateTime(2026, 12, 2);
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'a',
          date: day,
          name: 'Apple',
          nutrition: const NutritionValues(calories: 90),
        ),
      );
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pumpAndSettle();
      box.failDelete = true;
      box.commitFirst = true;
      box.failReadAfterWrite = true;
      box.gate = Completer<void>();
      await tester.ensureVisible(find.byTooltip('Delete Apple'));
      await tester.tap(find.byTooltip('Delete Apple'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pump();
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Cover')),
        ),
      );
      await tester.pumpAndSettle();
      box.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Cover'), findsOneWidget);
      expect(
        find.textContaining('Could not verify food deletion'),
        findsNothing,
      );
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not verify food deletion'),
        findsOneWidget,
      );
      expect(find.text('90 kcal'), findsOneWidget);
      box.readFailure = false;
      await tester.ensureVisible(find.text('Retry verification'));
      await tester.tap(find.text('Retry verification'));
      await tester.pumpAndSettle();
      expect(
        find.text('Food was deleted, but an error occurred.'),
        findsOneWidget,
      );
      expect(store.listFoodEntries(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('changed food is not deleted using a stale confirmation', (
    tester,
  ) async {
    final box = DeleteBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 90),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await store.updateFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Updated',
        nutrition: const NutritionValues(calories: 120),
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.name, 'Updated');
    expect(store.listFoodEntries().single.nutrition.calories, 120);
    expect(
      find.text(
        'Food differs from the confirmed entry. Review it before deleting.',
      ),
      findsOneWidget,
    );
    expect(find.text('120 kcal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('uncommitted delete shows retry and preserves all food', (
    tester,
  ) async {
    final box = DeleteBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 90),
      ),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'b',
        date: day,
        name: 'Banana',
        nutrition: const NutritionValues(calories: 50),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    box.failDelete = true;
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().map((e) => e.id), ['a', 'b']);
    expect(
      find.text('Could not delete food. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('140 kcal'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
  });
  for (final commit in [false, true]) {
    testWidgets(
      'failed readback blocks deletes until verification, committed=$commit',
      (tester) async {
        final box = DeleteBox();
        final store = LocalMacroStore(box);
        final day = DateTime(2026, 12, 2);
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'a',
            date: day,
            name: 'Apple',
            nutrition: const NutritionValues(calories: 90),
          ),
        );
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'b',
            date: day,
            name: 'Banana',
            nutrition: const NutritionValues(calories: 50),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: HomeScreen(store: store, initialDate: day),
          ),
        );
        await tester.pumpAndSettle();
        box.failDelete = true;
        box.commitFirst = commit;
        box.failReadAfterWrite = true;
        await tester.ensureVisible(find.byTooltip('Delete Apple'));
        await tester.tap(find.byTooltip('Delete Apple'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Could not verify food deletion'),
          findsOneWidget,
        );
        expect(find.text('140 kcal'), findsOneWidget);
        expect(find.text('Apple'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('delete-food-b')))
              .onPressed,
          isNull,
        );
        await tester.ensureVisible(find.text('Retry verification'));
        await tester.tap(find.text('Retry verification'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Could not verify food deletion'),
          findsOneWidget,
        );
        box.readFailure = false;
        await tester.tap(find.text('Retry verification'));
        await tester.pumpAndSettle();
        expect(
          store.listFoodEntries().map((e) => e.id),
          commit ? ['b'] : ['a', 'b'],
        );
        expect(find.text(commit ? '50 kcal' : '140 kcal'), findsOneWidget);
        expect(
          find.text(
            commit
                ? 'Food was deleted, but an error occurred.'
                : 'Could not delete food. Please try again.',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('delete-food-b')))
              .onPressed,
          isNotNull,
        );
        expect(box.deleteAttempts, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('owner refresh failure keeps guard until verification succeeds', (
    tester,
  ) async {
    final box = DeleteBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 90),
      ),
    );
    var failRefresh = true;
    final pending = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodDiaryScreen(
              store: store,
              selectedDate: day,
              onChanged: () {
                if (failRefresh) throw StateError('owner read failed');
              },
              onFoodDeletePendingChanged: pending.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not verify food deletion'),
      findsOneWidget,
    );
    expect(pending, [true]);
    failRefresh = false;
    await tester.tap(find.text('Retry verification'));
    await tester.pumpAndSettle();
    expect(pending, [true, false]);
    expect(store.listFoodEntries(), isEmpty);
    expect(
      find.text('Food was deleted, but an error occurred.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('covered Home defers committed error until return', (
    tester,
  ) async {
    final box = DeleteBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 90),
      ),
    );
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    box.failDelete = true;
    box.commitFirst = true;
    box.gate = Completer<void>();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Cover')),
      ),
    );
    await tester.pumpAndSettle();
    box.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Cover'), findsOneWidget);
    expect(find.text('Food was deleted, but an error occurred.'), findsNothing);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(
      find.text('Food was deleted, but an error occurred.'),
      findsOneWidget,
    );
    expect(store.listFoodEntries(), isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets('food delete committed before error shows truthful result', (
    tester,
  ) async {
    final box = DeleteBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 12, 2);
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 90),
      ),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'b',
        date: day,
        name: 'Banana',
        nutrition: const NutritionValues(calories: 50),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    box.failDelete = true;
    box.commitFirst = true;
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().map((e) => e.id), ['b']);
    expect(
      find.text('Food was deleted, but an error occurred.'),
      findsOneWidget,
    );
    expect(find.text('Could not delete food. Please try again.'), findsNothing);
    expect(find.text('50 kcal'), findsOneWidget);
    expect(find.text('Banana'), findsOneWidget);
  });
}

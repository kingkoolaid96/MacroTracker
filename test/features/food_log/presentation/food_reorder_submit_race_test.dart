import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';

class GateBox implements Box<String> {
  final items = <dynamic, String>{};
  bool delay = false;
  bool failAfterWrite = false;
  bool unreadable = false;
  final gate = Completer<void>();
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (unreadable && key == 'foodCategoriesState') {
      throw StateError('unreadable');
    }
    return items[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (delay && key == 'foodCategoriesState') await gate.future;
    items[key] = value;
    if (failAfterWrite && key == 'foodCategoriesState') {
      unreadable = true;
      throw StateError('uncertain write');
    }
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class TrackingStore extends LocalMacroStore {
  TrackingStore(super.box);
  int attempts = 0;
  @override
  Future<void> addFoodEntry(FoodLogEntry entry) {
    attempts++;
    return super.addFoodEntry(entry);
  }
}

void main() {
  for (final quick in [false, true]) {
    for (final uncertain in [false, true]) {
      testWidgets(
        'synchronous ${quick ? 'quick' : 'manual'} submit is blocked during ${uncertain ? 'uncertain' : 'pending'} reorder',
        (tester) async {
          final box = GateBox();
          final store = TrackingStore(box);
          final other = LocalMacroStore(box);
          final day = DateTime(2026, 3, 14);
          await store.ensureFoodCategoriesForDay(day);
          final categories = store.listFoodCategories(day);
          final ids = categories.map((c) => c.id).toList();
          await tester.pumpWidget(
            MaterialApp(
              home: FoodLogScreen(store: store, selectedDate: day),
            ),
          );
          await tester.tap(find.text('Manual entry'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('food-category-picker')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(categories.first.name).last);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('food-name-field')),
            'Draft oats',
          );
          await tester.enterText(
            find.byKey(const Key('calories-field')),
            '173',
          );
          if (quick) {
            await tester.ensureVisible(
              find.byKey(const Key('quick-add-calories')),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('quick-add-calories')));
            await tester.pumpAndSettle();
            await tester.enterText(
              find.byKey(const Key('quick-calories-field')),
              '44',
            );
          }
          final button = find.widgetWithText(
            FilledButton,
            quick ? 'Add' : 'Add food',
          );
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          final callback = tester.widget<FilledButton>(button).onPressed!;
          box.delay = true;
          final reorder = other.reorderFoodCategories(
            day,
            ids,
            ids.reversed.toList(),
          );
          expect(
            store.categoryReorderStatus.value,
            CategoryReorderStatus.pending,
          );
          if (uncertain) {
            box.failAfterWrite = true;
            box.gate.complete();
            await expectLater(reorder, throwsStateError);
            expect(
              store.categoryReorderStatus.value,
              CategoryReorderStatus.uncertain,
            );
          }
          callback();
          expect(
            store.attempts,
            0,
            reason: 'submission must be rejected before touching the store',
          );
          expect(store.listFoodEntries(), isEmpty);
          await tester.pump();
          expect(find.textContaining('category reorder'), findsWidgets);
          expect(
            tester
                .widget<TextFormField>(
                  find.byKey(const Key('food-name-field'), skipOffstage: false),
                )
                .controller!
                .text,
            'Draft oats',
          );
          if (quick) {
            expect(
              tester
                  .widget<TextField>(
                    find.byKey(const Key('quick-calories-field')),
                  )
                  .controller!
                  .text,
              '44',
            );
          }
          if (uncertain) {
            box.unreadable = false;
            box.failAfterWrite = false;
            await tester.ensureVisible(find.text('Retry verification'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Retry verification'));
          } else {
            box.gate.complete();
            await reorder;
          }
          await tester.pumpAndSettle();
          expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(store.attempts, 1);
          final saved = store.listFoodEntries().single;
          expect(saved.date, day);
          expect(saved.categoryId, categories.first.id);
          expect(saved.name, quick ? 'Added calories' : 'Draft oats');
          expect(saved.nutrition.calories, quick ? 44 : 173);
          if (quick) {
            expect(
              tester
                  .widget<TextFormField>(
                    find.byKey(
                      const Key('food-name-field'),
                      skipOffstage: false,
                    ),
                  )
                  .controller!
                  .text,
              'Draft oats',
            );
          }
        },
      );
    }
  }
  testWidgets('Back is available while an external reorder is pending', (
    tester,
  ) async {
    final box = GateBox();
    final store = TrackingStore(box);
    final other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Root')),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => FoodLogScreen(store: store, selectedDate: day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Draft');
    await tester.enterText(find.byKey(const Key('calories-field')), '100');
    final callback = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add food'))
        .onPressed!;
    box.delay = true;
    final reorder = other.reorderFoodCategories(
      day,
      ids,
      ids.reversed.toList(),
    );
    callback();
    expect(store.attempts, 0);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Root'), findsOneWidget);
    expect(store.categoryReorderStatus.value, CategoryReorderStatus.pending);
    box.gate.complete();
    await reorder;
    expect(store.listFoodEntries(), isEmpty);
    expect(tester.takeException(), isNull);
  });
}

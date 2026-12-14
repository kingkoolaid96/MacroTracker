import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_category_selector.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

class TestBox implements Box<String> {
  final items = <dynamic, String>{};
  Completer<void>? hold;
  bool failWrite = false, unreadable = false;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (unreadable && key == 'foodCategoriesState') {
      throw StateError('unreadable');
    }
    return items[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodCategoriesState' && hold != null) await hold!.future;
    items[key] = value;
    if (key == 'foodCategoriesState' && failWrite) {
      failWrite = false;
      unreadable = true;
      throw StateError('commit then throw');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('open selector and Home block pending reorder across wrappers', (
    tester,
  ) async {
    final box = TestBox();
    final store = LocalMacroStore(box), other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    bool available = false;
    var opens = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FoodCategorySelector(
                store: other,
                date: day,
                selectedId: null,
                onChanged: (_) {},
                onAvailabilityChanged: (v) => available = v,
              ),
              Expanded(
                child: HomeScreen(
                  store: store,
                  initialDate: day,
                  onAddFood: (_) async {
                    opens++;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(available, isTrue);
    box.hold = Completer<void>();
    final reorder = store.reorderFoodCategories(
      day,
      ids,
      ids.reversed.toList(),
    );
    await tester.pump();
    await tester.pump();
    expect(available, isFalse);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('food-category-add')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('home-food-log-add')))
          .onPressed,
      isNull,
    );
    expect(opens, 0);
    box.hold!.complete();
    await reorder;
    await tester.pumpAndSettle();
    expect(available, isTrue);
  });
  testWidgets(
    'uncertain selector verifies without another write and preserves food',
    (tester) async {
      final box = TestBox();
      final a = LocalMacroStore(box), b = LocalMacroStore(box);
      final day = DateTime(2026, 3, 14);
      await a.ensureFoodCategoriesForDay(day);
      final ids = a.listFoodCategories(day).map((c) => c.id).toList();
      await a.addFoodEntry(
        FoodLogEntry(
          id: 'food',
          date: day,
          name: 'Apple',
          categoryId: ids.first,
          nutrition: const NutritionValues(calories: 12.8),
        ),
      );
      var available = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FoodCategorySelector(
              store: b,
              date: day,
              selectedId: ids.first,
              onChanged: (_) {},
              onAvailabilityChanged: (v) => available = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      box.failWrite = true;
      await expectLater(
        a.reorderFoodCategories(day, ids, ids.reversed.toList()),
        throwsStateError,
      );
      await tester.pump();
      await tester.pump();
      expect(available, isFalse);
      expect(find.text('Could not verify category order.'), findsOneWidget);
      await tester.tap(find.text('Retry verification'));
      await tester.pumpAndSettle();
      expect(b.categoryReorderStatus.value, CategoryReorderStatus.uncertain);
      box.unreadable = false;
      await tester.tap(find.text('Retry verification'));
      await tester.pumpAndSettle();
      expect(available, isTrue);
      expect(b.listFoodCategories(day).map((c) => c.id), ids.reversed);
      expect(b.listFoodEntries().single.categoryId, ids.first);
      expect(b.listFoodEntries().single.nutrition.calories, 12.8);
    },
  );

  testWidgets('dialog opened before reorder reports category was not created', (
    tester,
  ) async {
    final box = TestBox();
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    String? error;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodCategorySelector(
            store: store,
            date: day,
            selectedId: null,
            onChanged: (_) {},
            onErrorChanged: (v) => error = v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Snack',
    );
    box.hold = Completer<void>();
    final reorder = store.reorderFoodCategories(
      day,
      ids,
      ids.reversed.toList(),
    );
    await tester.pump();
    await tester.tap(find.text('Create category'));
    await tester.pumpAndSettle();
    expect(error, contains('not created'));
    expect(
      store.listFoodCategories(day).map((c) => c.name),
      isNot(contains('Snack')),
    );
    box.hold!.complete();
    await reorder;
    await tester.pumpAndSettle();
  });

  testWidgets('replacement and date changes stop listening to old box', (
    tester,
  ) async {
    final first = TestBox(), second = TestBox();
    final a = LocalMacroStore(first), b = LocalMacroStore(second);
    final day = DateTime(2026, 3, 14), tomorrow = DateTime(2026, 3, 15);
    await a.ensureFoodCategoriesForDay(day);
    await b.ensureFoodCategoriesForDay(tomorrow);
    final ids = a.listFoodCategories(day).map((c) => c.id).toList();
    Widget view(LocalMacroStore store, DateTime date) => MaterialApp(
      home: Scaffold(
        body: FoodCategorySelector(
          store: store,
          date: date,
          selectedId: null,
          onChanged: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(view(a, day));
    await tester.pumpAndSettle();
    await tester.pumpWidget(view(b, tomorrow));
    await tester.pumpAndSettle();
    first.hold = Completer<void>();
    final reorder = a.reorderFoodCategories(day, ids, ids.reversed.toList());
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('food-category-add')))
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    first.hold!.complete();
    await reorder;
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'in-flight category creation reports when reorder invalidates its result',
    (tester) async {
      final box = TestBox();
      final store = LocalMacroStore(box);
      final day = DateTime(2026, 3, 14);
      await store.ensureFoodCategoriesForDay(day);
      final ids = store.listFoodCategories(day).map((c) => c.id).toList();
      String? error;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FoodCategorySelector(
              store: store,
              date: day,
              selectedId: null,
              onChanged: (_) {},
              onErrorChanged: (v) => error = v,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-category-name')),
        'Snack',
      );
      box.hold = Completer<void>();
      await tester.tap(find.text('Create category'));
      await tester.pump();
      final reorder = store.reorderFoodCategories(
        day,
        ids,
        ids.reversed.toList(),
      );
      final checked = expectLater(reorder, throwsStateError);
      await tester.pump();
      box.hold!.complete();
      await checked;
      await tester.pumpAndSettle();
      expect(error, contains('Check categories'));
      expect(
        store.listFoodCategories(day).map((c) => c.name),
        contains('Snack'),
      );
    },
  );
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

class GuardBox implements Box<String> {
  final items = <dynamic, String>{};
  final foodGate = Completer<void>();
  final categoryGate = Completer<void>();
  bool delayFood = false,
      delayCategory = false,
      failReads = false,
      failFood = false,
      failCategory = false,
      failCategoryReads = false;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (key == 'foodEntries' && failReads) throw StateError('unreadable');
    if (key == 'foodCategoriesState' && failCategoryReads) {
      throw StateError('unreadable categories');
    }
    return items[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries' && delayFood) {
      await foodGate.future;
      items[key] = value;
      if (failFood) {
        failReads = true;
        throw StateError('after commit');
      }
      return;
    }
    if (key == 'foodCategoriesState' &&
        delayCategory &&
        items.containsKey(key)) {
      await categoryGate.future;
      items[key] = value;
      if (failCategory) {
        failCategoryReads = true;
        throw StateError('category after commit');
      }
      return;
    }
    items[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class OneFood implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(
      source: 'test',
      id: '1',
      name: 'Selected food',
      caloriesKcalPer100g: 50,
    ),
  ];
}

Future<void> openDetail(WidgetTester tester, GuardBox box) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => FoodLogScreen(
                  store: LocalMacroStore(box),
                  selectedDate: DateTime(2026, 3, 14),
                  searchSources: [OneFood()],
                ),
              ),
            ),
            child: const Text('Home'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Home'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('food-search-query')), 'food');
  await tester.tap(find.text('Search'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Selected food'));
  await tester.pumpAndSettle();
}

Future<void> assertDetailBlocked(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
  expect(find.byKey(const Key('food-amount')), findsOneWidget);
  await tester.tap(find.byTooltip('Back'));
  await tester.pump();
  expect(find.byKey(const Key('food-amount')), findsOneWidget);
  final button = tester.widget<TextButton>(
    find.widgetWithText(TextButton, 'Back to results'),
  );
  expect(button.onPressed, isNull);
}

void main() {
  testWidgets('selected category and day survive detail to results to save', (
    tester,
  ) async {
    final box = GuardBox();
    await openDetail(tester, box);
    await tester.ensureVisible(find.byKey(const Key('food-category-picker')));
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Breakfast').last);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Selected food'), findsOneWidget);
    await tester.tap(find.text('Selected food'));
    await tester.pumpAndSettle();
    expect(find.text('Breakfast'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    final store = LocalMacroStore(box);
    final entry = store.listFoodEntries().single;
    expect(entry.date, DateTime(2026, 3, 14));
    expect(
      entry.categoryId,
      store
          .listFoodCategories(DateTime(2026, 3, 14))
          .singleWhere((c) => c.name == 'Breakfast')
          .id,
    );
  });
  testWidgets(
    'uncertain category blocks submission but not Back after write completes',
    (tester) async {
      final box = GuardBox();
      await openDetail(tester, box);
      box.delayCategory = true;
      box.failCategory = true;
      await tester.ensureVisible(find.byKey(const Key('food-category-add')));
      await tester.tap(find.byKey(const Key('food-category-add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-category-name')),
        'Snack',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
      await tester.pumpAndSettle();
      await assertDetailBlocked(tester);
      box.categoryGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Could not verify categories.'), findsOneWidget);
      final log = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Log food'),
      );
      expect(log.onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Selected food'), findsOneWidget);
      expect(find.text('Back to results'), findsNothing);
      box.failCategoryReads = false;
      expect(
        LocalMacroStore(box)
            .listFoodCategories(DateTime(2026, 3, 14))
            .any((c) => c.name == 'Snack'),
        isTrue,
      );
    },
  );
  testWidgets(
    'selected provider remains visible during pending and uncertain food save',
    (tester) async {
      final box = GuardBox()
        ..delayFood = true
        ..failFood = true;
      await openDetail(tester, box);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pump();
      await assertDetailBlocked(tester);
      box.foodGate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be verified'), findsOneWidget);
      await assertDetailBlocked(tester);
      box.failReads = false;
      await tester.tap(find.text('Check save status'));
      await tester.pumpAndSettle();
      expect(LocalMacroStore(box).listFoodEntries(), hasLength(1));
    },
  );
  testWidgets(
    'selected provider remains visible during pending category write',
    (tester) async {
      final box = GuardBox();
      await openDetail(tester, box);
      box.delayCategory = true;
      await tester.ensureVisible(find.byKey(const Key('food-category-add')));
      await tester.tap(find.byKey(const Key('food-category-add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-category-name')),
        'Snack',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
      await tester.pumpAndSettle();
      await assertDetailBlocked(tester);
      box.categoryGate.complete();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Selected food'), findsOneWidget);
      expect(find.text('Back to results'), findsNothing);
    },
  );
}

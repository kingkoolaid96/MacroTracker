import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

class _MemoryBox implements Box<String> {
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

class _DelayedFoodBox extends _MemoryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries') await gate.future;
    items[key] = value;
  }
}

class _DelayedCategoryBox extends _MemoryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodCategoriesState' && items.containsKey(key)) {
      await gate.future;
    }
    items[key] = value;
  }
}

class _FailingBox extends _MemoryBox {
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodCategoriesState' && !items.containsKey(key)) {
      items[key] = value;
      return;
    }
    throw StateError('storage failed');
  }
}

class _FakeSource implements FoodSearchSource {
  _FakeSource(this.results);
  final List<FoodSearchResult> results;
  String? lastQuery;
  Completer<List<FoodSearchResult>>? pending;
  Object? error;

  @override
  Future<List<FoodSearchResult>> search(String query) async {
    lastQuery = query;
    if (error != null) throw error!;
    if (pending != null) return pending!.future;
    return results;
  }
}

void main() {
  late Box<String> box;
  late LocalMacroStore store;
  final selectedDate = DateTime(2026, 3, 14, 18);

  setUp(() {
    box = _MemoryBox();
    store = LocalMacroStore(box);
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required List<FoodSearchSource> sources,
    VoidCallback? onSaved,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: selectedDate,
          searchSources: sources,
          onSaved: onSaved,
        ),
      ),
    );
  }

  testWidgets('searched food amount cannot change while saving', (
    tester,
  ) async {
    final delayed = _DelayedFoodBox();
    final source = _FakeSource(const [
      FoodSearchResult(
        source: 'test',
        id: '1',
        name: 'Apple',
        caloriesKcalPer100g: 52,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(delayed),
          selectedDate: selectedDate,
          searchSources: [source],
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byKey(const Key('food-amount'))).enabled,
      isFalse,
    );
    delayed.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('save closes its own route without dismissing another dialog', (
    tester,
  ) async {
    final delayed = _DelayedFoodBox();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: LocalMacroStore(delayed),
                    selectedDate: selectedDate,
                  ),
                ),
              ),
              child: const Text('Open log'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
    await tester.enterText(find.byKey(const Key('calories-field')), '95');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pump();
    showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const AlertDialog(title: Text('Other dialog')),
    );
    await tester.pumpAndSettle();
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Other dialog'), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Open log'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsNothing);
  });

  testWidgets('search is disabled while category persistence is pending', (
    tester,
  ) async {
    final delayed = _DelayedCategoryBox();
    final source = _FakeSource(const [
      FoodSearchResult(
        source: 'test',
        id: '1',
        name: 'Apple',
        caloriesKcalPer100g: 52,
      ),
      FoodSearchResult(
        source: 'test',
        id: '2',
        name: 'Banana',
        caloriesKcalPer100g: 89,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(delayed),
          selectedDate: selectedDate,
          searchSources: [source],
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'fruit');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('food-category-add')));
    await tester.tap(find.byKey(const Key('food-category-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Snack',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('food-search-query')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Search'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Back to results'),
          )
          .onPressed,
      isNull,
    );
    delayed.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'search and category actions are disabled while writes are pending',
    (tester) async {
      final delayed = _DelayedFoodBox();
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(delayed),
            selectedDate: selectedDate,
          ),
        ),
      );
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
      await tester.enterText(find.byKey(const Key('calories-field')), '95');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pump();
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('food-category-add')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const Key('food-category-picker')),
            )
            .onChanged,
        isNull,
      );
      delayed.gate.complete();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('failed pending save remains visible after attempted back', (
    tester,
  ) async {
    final delayed = _DelayedFoodBox();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: LocalMacroStore(delayed),
                    selectedDate: selectedDate,
                  ),
                ),
              ),
              child: const Text('Open log'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
    await tester.enterText(find.byKey(const Key('calories-field')), '95');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    delayed.gate.completeError(StateError('disk error'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save food. Please try again.'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
  });

  testWidgets('back navigation cannot discard a pending food save', (
    tester,
  ) async {
    final delayed = _DelayedFoodBox();
    var saved = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: LocalMacroStore(delayed),
                    selectedDate: selectedDate,
                    onSaved: () => saved = true,
                  ),
                ),
              ),
              child: const Text('Open log'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
    await tester.enterText(find.byKey(const Key('calories-field')), '95');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    expect(saved, isFalse);
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    expect(find.text('Open log'), findsOneWidget);
  });

  testWidgets('back navigation waits for pending category storage', (
    tester,
  ) async {
    final delayed = _DelayedCategoryBox();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: LocalMacroStore(delayed),
                    selectedDate: selectedDate,
                  ),
                ),
              ),
              child: const Text('Open log'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Afternoon',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    delayed.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('source switching is blocked while a new category is saving', (
    tester,
  ) async {
    final delayed = _DelayedCategoryBox();
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(delayed),
          selectedDate: selectedDate,
        ),
      ),
    );
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Afternoon',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    delayed.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('food saving waits for category persistence', (tester) async {
    final delayed = _DelayedCategoryBox();
    final pendingStore = LocalMacroStore(delayed);
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(store: pendingStore, selectedDate: selectedDate),
      ),
    );
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
    await tester.enterText(find.byKey(const Key('calories-field')), '95');
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Afternoon',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Add food');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(pendingStore.listFoodEntries(), isEmpty);
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      pendingStore.listFoodEntries().single.categoryId,
      pendingStore
          .listFoodCategories(selectedDate)
          .singleWhere((c) => c.name == 'Afternoon')
          .id,
    );
  });

  testWidgets('food storage failure keeps the form open and reports an error', (
    tester,
  ) async {
    var saved = false;
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(_FailingBox()),
          selectedDate: selectedDate,
          onSaved: () => saved = true,
        ),
      ),
    );
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
    await tester.enterText(find.byKey(const Key('calories-field')), '95');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    expect(saved, isFalse);
    expect(find.textContaining('Could not save food'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
  });

  testWidgets(
    'category storage failure is reported and does not select a category',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(_FailingBox()),
            selectedDate: selectedDate,
          ),
        ),
      );
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('New category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-category-name')),
        'Snack',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not create category. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Uncategorized'), findsOneWidget);
    },
  );

  testWidgets('searched food can be saved to an existing category', (
    tester,
  ) async {
    await store.addFoodCategory(
      FoodCategory(id: 'snack', date: selectedDate, name: 'Pregame Snack'),
    );
    final source = _FakeSource(const [
      FoodSearchResult(
        source: 'USDA',
        id: 'banana',
        name: 'Banana',
        caloriesKcalPer100g: 89,
      ),
    ]);
    await pumpScreen(tester, sources: [source]);
    await tester.enterText(
      find.byKey(const Key('food-search-query')),
      'banana',
    );
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Banana'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pregame Snack').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.categoryId, 'snack');
  });

  testWidgets('creates a day-specific category while logging a manual food', (
    tester,
  ) async {
    await pumpScreen(tester, sources: const []);
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Blood Sugar bump',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Juice');
    await tester.enterText(find.byKey(const Key('calories-field')), '90');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add food'));
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    final category = store
        .listFoodCategories(selectedDate)
        .singleWhere((c) => c.name == 'Blood Sugar bump');
    expect(category.name, 'Blood Sugar bump');
    expect(store.listFoodEntries().single.categoryId, category.id);
    expect(store.listFoodCategories(DateTime(2026, 3, 15)), isEmpty);
  });

  testWidgets('search result saves scaled per-100g nutrients and unknowns', (
    tester,
  ) async {
    final source = _FakeSource(const [
      FoodSearchResult(
        source: 'open_food_facts',
        id: '123',
        name: 'Rolled oats',
        brand: 'Mill',
        servingBasis: '40 g',
        caloriesKcalPer100g: 380,
        proteinGramsPer100g: 13,
        fiberGramsPer100g: 10,
      ),
    ]);
    var savedCalls = 0;
    await pumpScreen(tester, sources: [source], onSaved: () => savedCalls++);
    await tester.enterText(
      find.byKey(const Key('food-search-query')),
      ' oats ',
    );
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(source.lastQuery, 'oats');
    expect(find.text('Rolled oats'), findsOneWidget);
    expect(find.textContaining('per 100 g'), findsWidgets);
    await tester.tap(find.text('Rolled oats'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-amount')), '50');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();

    final entry = store.listFoodEntries().single;
    expect(entry.date, DateTime(2026, 3, 14));
    expect(entry.name, 'Rolled oats');
    expect(entry.nutrition.calories, 190);
    expect(entry.nutrition.proteinG, 6.5);
    expect(entry.nutrition.fiberG, 5);
    expect(entry.nutrition.fatG, isNull);
    expect(entry.nutrition.carbsG, isNull);
    expect(savedCalls, 1);
  });

  testWidgets('manual entry persists to selected date and calls callback', (
    tester,
  ) async {
    var savedCalls = 0;
    await pumpScreen(tester, sources: const [], onSaved: () => savedCalls++);
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-name-field')),
      ' Lentils ',
    );
    await tester.enterText(find.byKey(const Key('calories-field')), '230');
    await tester.enterText(find.byKey(const Key('protein-field')), '18');
    await tester.tap(find.text('Add food'));
    await tester.pumpAndSettle();

    final entry = store.listFoodEntries().single;
    expect(entry.date, DateTime(2026, 3, 14));
    expect(entry.name, 'Lentils');
    expect(entry.nutrition.calories, 230);
    expect(entry.nutrition.proteinG, 18);
    expect(entry.nutrition.fiberG, isNull);
    expect(savedCalls, 1);
  });

  testWidgets('search presents loading, empty, and error states', (
    tester,
  ) async {
    final pending = _FakeSource(const [])..pending = Completer();
    await pumpScreen(tester, sources: [pending]);
    await tester.enterText(find.byKey(const Key('food-search-query')), 'rice');
    await tester.tap(find.text('Search'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.pending!.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('No foods found.'), findsOneWidget);

    final failing = _FakeSource(const [])..error = StateError('offline');
    await pumpScreen(tester, sources: [failing]);
    await tester.enterText(find.byKey(const Key('food-search-query')), 'rice');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Search failed'), findsOneWidget);
  });
}

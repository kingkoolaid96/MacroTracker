import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

class MemoryBox implements Box<String> {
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

class Source implements FoodSearchSource {
  int calls = 0;
  @override
  Future<List<FoodSearchResult>> search(String query) async {
    calls++;
    return const [
      FoodSearchResult(source: 'test', id: '1', name: 'No nutrition'),
      FoodSearchResult(
        source: 'test',
        id: '2',
        name: 'Zero food',
        caloriesKcalPer100g: 0,
      ),
      FoodSearchResult(
        source: 'test',
        id: '3',
        name: 'Partial food',
        fiberGramsPer100g: 2,
      ),
    ];
  }
}

class InvalidSource implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(source: 'test', id: 'empty', name: 'Empty'),
    FoodSearchResult(
      source: 'test',
      id: 'bad',
      name: 'Invalid',
      caloriesKcalPer100g: -1,
      proteinGramsPer100g: double.nan,
      fatGramsPer100g: double.infinity,
    ),
  ];
}

void main() {
  testWidgets('invalid-only provider results show ordinary empty state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(MemoryBox()),
          selectedDate: DateTime(2026),
          searchSources: [InvalidSource()],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'test');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('No foods found.'), findsOneWidget);
    expect(find.byKey(const Key('food-search-error')), findsNothing);
    expect(find.text('Invalid'), findsNothing);
  });
  testWidgets('selected detail backs to results before restoring quick draft', (
    tester,
  ) async {
    final source = Source();
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: store,
                    selectedDate: DateTime(2026),
                    searchSources: [source],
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
    await tester.tap(find.byKey(const Key('source-manual')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-calories')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quick-calories-field')),
      '123',
    );
    await tester.tap(find.text('Search foods').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'food');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zero food'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Partial food'), findsOneWidget);
    expect(source.calls, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('quick-calories-field')))
          .controller!
          .text,
      '123',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-calories-field')), findsNothing);
    expect(find.byKey(const Key('quick-add-calories')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open log'), findsOneWidget);
  });
  testWidgets(
    'local detail app bar and explicit Back retain search and storage',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'mixed',
          date: DateTime(2026),
          name: 'Mixed item',
          nutrition: const NutritionValues(calories: -4, fiberG: 2),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FoodLogScreen(
                      store: store,
                      selectedDate: DateTime(2026),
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
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'Mixed',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mixed item'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Mixed item'), findsOneWidget);
      expect(find.text('Back to results'), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-search-query')))
            .controller!
            .text,
        'Mixed',
      );
      expect(store.listFoodEntries().single.nutrition.calories, -4);
      await tester.tap(find.text('Mixed item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to results'));
      await tester.pumpAndSettle();
      expect(find.text('Mixed item'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open log'), findsOneWidget);
    },
  );
  testWidgets(
    'local search filters unusable records without changing storage',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      final day = DateTime(2026);
      for (final record in [
        FoodLogEntry(
          id: '1',
          date: day,
          name: 'Empty item',
          nutrition: const NutritionValues(),
        ),
        FoodLogEntry(
          id: '2',
          date: day,
          name: 'Invalid item',
          nutrition: const NutritionValues(calories: -2),
        ),
        FoodLogEntry(
          id: '3',
          date: day,
          name: 'Zero item',
          nutrition: const NutritionValues(calories: 0),
        ),
        FoodLogEntry(
          id: '4',
          date: day,
          name: 'Fiber item',
          nutrition: const NutritionValues(fiberG: 1),
        ),
      ]) {
        await store.addFoodEntry(record);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      expect(find.text('Empty item'), findsNothing);
      expect(find.text('Invalid item'), findsNothing);
      expect(find.text('Zero item'), findsOneWidget);
      expect(find.text('Fiber item'), findsOneWidget);
      expect(store.listFoodEntries(), hasLength(4));
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'Empty item',
      );
      await tester.pumpAndSettle();
      expect(find.text('No saved portions found.'), findsOneWidget);
    },
  );
  testWidgets('system Back leaves selected detail before closing route', (
    tester,
  ) async {
    final source = Source();
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: store,
                    selectedDate: DateTime(2026),
                    searchSources: [source],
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
    await tester.enterText(find.byKey(const Key('food-search-query')), 'food');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zero food'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Partial food'), findsOneWidget);
    expect(source.calls, 1);
    expect(find.text('Open log'), findsNothing);
  });
  testWidgets('filters missing nutrition and Back returns to same results', (
    tester,
  ) async {
    final source = Source();
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FoodLogScreen(
                    store: store,
                    selectedDate: DateTime(2026),
                    searchSources: [source],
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
    await tester.enterText(find.byKey(const Key('food-search-query')), 'food');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('No nutrition'), findsNothing);
    expect(find.text('Zero food'), findsOneWidget);
    expect(find.text('Partial food'), findsOneWidget);
    await tester.tap(find.text('Zero food'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Back to results'), findsNothing);
    expect(find.text('Partial food'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('food-search-query')))
          .controller!
          .text,
      'food',
    );
    expect(source.calls, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open log'), findsOneWidget);
  });
}

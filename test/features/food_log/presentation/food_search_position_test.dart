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

class ManyFoods implements FoodSearchSource {
  int calls = 0;
  @override
  Future<List<FoodSearchResult>> search(String query) async {
    calls++;
    return List.generate(
      40,
      (i) => FoodSearchResult(
        source: 'test',
        id: '$i',
        name: 'Food $i',
        caloriesKcalPer100g: 10,
      ),
    );
  }
}

void main() {
  testWidgets('local app bar Back restores original list position', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    for (var i = 0; i < 40; i++) {
      await store.addFoodEntry(
        FoodLogEntry(
          id: '$i',
          date: DateTime(2026),
          name: 'Saved $i',
          nutrition: const NutritionValues(calories: 1),
        ),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      FoodLogScreen(store: store, selectedDate: DateTime(2026)),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-local')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Saved 10'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final position = Scrollable.of(
      tester.element(find.text('Saved 10')),
    ).position;
    final before = position.pixels;
    expect(before, greaterThan(500));
    await tester.tap(find.text('Saved 10'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(before, 1));
    expect(store.listFoodEntries(), hasLength(40));
  });
  testWidgets('local explicit Back clamps position after records change', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    for (var i = 0; i < 40; i++) {
      await store.addFoodEntry(
        FoodLogEntry(
          id: '$i',
          date: DateTime(2026),
          name: 'Saved $i',
          nutrition: const NutritionValues(calories: 1),
        ),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-local')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Saved 10'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final position = Scrollable.of(
      tester.element(find.text('Saved 10')),
    ).position;
    expect(position.pixels, greaterThan(500));
    await tester.tap(find.text('Saved 10'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 38; i++) {
      await store.deleteFoodEntry('$i');
    }
    await tester.tap(find.text('Back to results'));
    await tester.pumpAndSettle();
    expect(
      position.pixels,
      inInclusiveRange(position.minScrollExtent, position.maxScrollExtent),
    );
    expect(store.listFoodEntries(), hasLength(2));
    expect(find.text('Saved 39'), findsOneWidget);
  });
  testWidgets('new query and source discard previous list offset', (
    tester,
  ) async {
    final source = ManyFoods();
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(MemoryBox()),
          selectedDate: DateTime(2026),
          searchSources: [source],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'food');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Food 25'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final position = Scrollable.of(
      tester.element(find.text('Food 25')),
    ).position;
    await tester.tap(find.text('Food 25'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-local')));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    await tester.tap(find.text('Search foods').first);
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    await tester.enterText(
      find.byKey(const Key('food-search-query')),
      'different',
    );
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(source.calls, 2);
  });
  testWidgets(
    'system Back restores provider list position without another search',
    (tester) async {
      final source = ManyFoods();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FoodLogScreen(
                      store: LocalMacroStore(MemoryBox()),
                      selectedDate: DateTime(2026),
                      searchSources: [source],
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'food',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Food 25'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final scroll = Scrollable.of(
        tester.element(find.text('Food 25')),
      ).position;
      final before = scroll.pixels;
      expect(before, greaterThan(500));
      await tester.tap(find.text('Food 25'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final after = scroll.pixels;
      expect(after, closeTo(before, 1));
      expect(source.calls, 1);
    },
  );
}

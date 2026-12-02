import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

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
  late Directory directory;
  late Box<String> box;
  late LocalMacroStore store;
  var boxIndex = 0;
  final selectedDate = DateTime(2026, 3, 14, 18);

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('food-log-screen-');
    Hive.init(directory.path);
  });

  setUp(() async {
    box = await Hive.openBox<String>('food-log-screen-${boxIndex++}');
    store = LocalMacroStore(box);
  });

  tearDownAll(() async {
    await directory.delete(recursive: true);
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

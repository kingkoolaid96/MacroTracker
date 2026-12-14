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
      FoodSearchResult(
        source: 'Test',
        id: '1',
        name: 'Oats',
        caloriesKcalPer100g: 10,
      ),
    ];
  }
}

void main() {
  for (final scale in [1.3, 2.0]) {
    testWidgets('320px scale $scale provider and local detail Back flows', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final source = Source();
      final store = LocalMacroStore(MemoryBox());
      final day = DateTime(2026, 3, 14);
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'local',
          date: day,
          name: 'Local oats',
          nutrition: const NutritionValues(calories: 20),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FoodLogScreen(
                      store: store,
                      selectedDate: day,
                      searchSources: [source],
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
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'oats',
      );
      await tester.ensureVisible(find.text('Search'));
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Oats'));
      await tester.tap(find.text('Oats'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('food-amount')), findsOneWidget);
      await tester.ensureVisible(find.text('Back to results'));
      await tester.tap(find.text('Back to results'));
      await tester.pumpAndSettle();
      expect(find.text('Oats'), findsOneWidget);
      expect(source.calls, 1);
      await tester.ensureVisible(find.text('Oats'));
      await tester.tap(find.text('Oats'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Oats'), findsOneWidget);
      expect(source.calls, 1);
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Local oats'));
      await tester.tap(find.text('Local oats'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Local oats'), findsOneWidget);
      expect(find.text('Back to results'), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-search-query')))
            .controller!
            .text,
        'oats',
      );
      expect(store.listFoodEntries().single.date, day);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('simulated keyboard dismissal retains detail before routed Back', (
    tester,
  ) async {
    final source = Source();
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
              child: const Text('Home'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'oats');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oats'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('food-amount')));
    await tester.tap(find.byKey(const Key('food-amount')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    // TestTextInput only models the platform hiding the IME; it cannot route Android Back.
    tester.testTextInput.hide();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byKey(const Key('food-amount')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Oats'), findsOneWidget);
    expect(find.text('Back to results'), findsNothing);
    expect(source.calls, 1);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

class Source implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(
      source: 'test',
      id: '1',
      name: 'Apple',
      caloriesKcalPer100g: 52,
    ),
  ];
}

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

void main() {
  testWidgets('manual food and category dialog work at narrow large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 700),
            textScaler: TextScaler.linear(1.3),
          ),
          child: Builder(
            builder: (context) => HomeScreen(
              store: store,
              initialDate: DateTime(2026, 3, 14),
              onAddFood: (date) => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      FoodLogScreen(store: store, selectedDate: date),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Evening snack',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Toast');
    await tester.enterText(find.byKey(const Key('calories-field')), '100');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      store.listFoodEntries().single.categoryId,
      store
          .listFoodCategories(DateTime(2026, 3, 14))
          .singleWhere((c) => c.name == 'Evening snack')
          .id,
    );
  });
  testWidgets('search result has rounded surface and remains selectable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 700),
            textScaler: TextScaler.linear(1.3),
          ),
          child: FoodLogScreen(
            store: LocalMacroStore(MemoryBox()),
            selectedDate: DateTime(2026, 3, 14),
            searchSources: [Source()],
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final card = tester.widget<Card>(
      find.ancestor(of: find.text('Apple'), matching: find.byType(Card)).first,
    );
    expect(card.shape, isA<RoundedRectangleBorder>());
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-amount')), findsOneWidget);
  });
  testWidgets(
    'diary food cards are rounded and retain actions at narrow large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = LocalMacroStore(MemoryBox());
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: DateTime(2026, 3, 14),
          name: 'Apple',
          nutrition: const NutritionValues(calories: 95, proteinG: 1),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Scaffold(
              body: FoodDiaryScreen(
                store: store,
                selectedDate: DateTime(2026, 3, 14),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final card = tester.widget<Card>(
        find
            .ancestor(of: find.text('Apple'), matching: find.byType(Card))
            .first,
      );
      expect(card.shape, isA<RoundedRectangleBorder>());
      expect(find.byTooltip('Edit Apple'), findsOneWidget);
      expect(find.byTooltip('Delete Apple'), findsOneWidget);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/manual_food_log_form.dart';
import 'package:macro_tracker/features/food_log/presentation/food_nutrition_card.dart';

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
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Source implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(
      source: 'test',
      id: '1',
      name: 'Apple',
      servingBasis: '1 bar (28.35 g), 1.239 oz, SKU X12.345',
      caloriesKcalPer100g: 100,
    ),
  ];
}

class DotSource implements FoodSearchSource {
  static const raw =
      '.567 g, (.567 oz), 28.35 g, 1.239 oz; SKU X.567 g; IP 192.168.0.567 oz; -.567 g; - .567 oz; +.567 g';
  static const result = FoodSearchResult(
    source: 'OFF',
    id: 'dots',
    name: 'Dot food',
    servingBasis: raw,
    caloriesKcalPer100g: 100,
  );
  @override
  Future<List<FoodSearchResult>> search(String query) async => [result];
}

void main() {
  testWidgets('manual food rejects fractional calories and grams', (
    tester,
  ) async {
    FoodLogEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManualFoodLogForm(onSubmit: (entry) => saved = entry),
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Food');
    await tester.enterText(find.byKey(const Key('calories-field')), '187.9');
    await tester.enterText(find.byKey(const Key('fiber-field')), '1.23');
    await tester.tap(find.text('Add food'));
    await tester.pump();
    expect(saved, isNull);
    expect(find.textContaining('whole'), findsWidgets);
  });

  testWidgets('nutrition preview truncates and distinguishes small and zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FoodNutritionCard(
            grams: 100,
            nutrition: NutritionValues(
              calories: 187.999,
              fiberG: 0.2,
              proteinG: 0,
            ),
          ),
        ),
      ),
    );
    expect(find.text('187 kcal'), findsOneWidget);
    expect(find.text('<1 g'), findsOneWidget);
    expect(find.text('0 g'), findsOneWidget);
  });

  testWidgets('renaming retains original precise nutrients', (tester) async {
    final snapshot = FoodServingSnapshot(
      amount: 2.345,
      unit: 'oz',
      gramsPerUnit: 28.349523125,
      sourceLabel: 'verbatim',
    );
    final original = FoodLogEntry(
      id: 'id',
      date: DateTime(2024),
      name: 'Old',
      categoryId: 'cat',
      serving: snapshot,
      nutrition: const NutritionValues(calories: 187.9, fiberG: 0.2),
    );
    FoodLogEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManualFoodLogForm(
            initialEntry: original,
            onSubmit: (entry) => saved = entry,
          ),
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-name-field')), 'New');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    expect(saved!.nutrition.calories, 187.9);
    expect(saved!.nutrition.fiberG, 0.2);
    expect(saved!.nutrition.proteinG, isNull);
    expect(saved!.serving, same(snapshot));
    expect(saved!.categoryId, 'cat');
  });
  testWidgets(
    'unit precision revalidates without altering the entered amount',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2024),
            searchSources: [Source()],
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apple'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('oz').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-amount')), '2.345');
      await tester.pumpAndSettle();
      var button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Log food'),
      );
      expect(button.onPressed, isNull);
      await tester.enterText(find.byKey(const Key('food-amount')), '2.34');
      await tester.pumpAndSettle();
      button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Log food'),
      );
      expect(button.onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('g').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-amount')))
            .controller!
            .text,
        '2.34',
      );
      button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Log food'),
      );
      expect(button.onPressed, isNull);
      expect(store.listFoodEntries(), isEmpty);
    },
  );
  testWidgets('density 0.85 scales nutrition without rounding storage', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2024),
          searchSources: [Source()],
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mL').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-equivalence')), '0.85');
    await tester.pumpAndSettle();
    expect(find.text('85 kcal'), findsOneWidget);
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.nutrition.calories, 85);
    expect(store.listFoodEntries().single.serving!.gramsPerUnit, 0.85);
  });
  testWidgets('food preview fits at 320 pixels and 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(320, 900),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: FoodNutritionCard(
                amount: 1,
                unit: 'oz',
                nutrition: NutritionValues(calories: 187.999, fiberG: 0.2),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('187 kcal'), findsOneWidget);
    expect(find.text('<1 g'), findsOneWidget);
  });
  testWidgets(
    'unit changes clear equivalence and allow an explicit replacement',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2024),
            searchSources: [Source()],
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apple'));
      await tester.pumpAndSettle();
      Future<void> unit(String text) async {
        await tester.ensureVisible(find.byKey(const Key('food-unit')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('food-unit')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      Future<void> enter(String value) async {
        await tester.enterText(
          find.byKey(const Key('food-equivalence')),
          value,
        );
        await tester.pumpAndSettle();
      }

      await unit('mL');
      await enter('0.85');
      await unit('US fl oz');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-equivalence')))
            .controller!
            .text,
        isEmpty,
      );
      expect(find.textContaining('re-enter'), findsWidgets);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
            .onPressed,
        isNull,
      );
      await enter('0.85');
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
            .onPressed,
        isNotNull,
      );
      await unit('each');
      await enter('15');
      await unit('bottle');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-equivalence')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
            .onPressed,
        isNull,
      );
      await enter('25');
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
            .onPressed,
        isNotNull,
      );
      expect(store.listFoodEntries(), isEmpty);
    },
  );
  testWidgets(
    'provider serving quantities format without changing opaque identifiers',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(MemoryBox()),
            selectedDate: DateTime(2024),
            searchSources: [Source()],
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('1 bar (28 g), 1.23 oz, SKU X12.345'),
        findsOneWidget,
      );
      await tester.tap(find.text('Apple'));
      await tester.pumpAndSettle();
      expect(
        find.text('Provider serving: 1 bar (28 g), 1.23 oz, SKU X12.345'),
        findsOneWidget,
      );
      final results = await Source().search('apple');
      expect(
        results.single.servingBasis,
        '1 bar (28.35 g), 1.239 oz, SKU X12.345',
      );
    },
  );
  testWidgets(
    'historical truncated labels disclose precision while preserving exact saved data',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      for (final item in [
        (1.99, 'g', 'Gram food'),
        (1.239, 'oz', 'Ounce food'),
      ]) {
        await store.addFoodEntry(
          FoodLogEntry(
            id: item.$3,
            date: DateTime(2024),
            name: item.$3,
            nutrition: const NutritionValues(calories: 187.999),
            serving: FoodServingSnapshot(
              amount: item.$1,
              unit: item.$2,
              gramsPerUnit: 3.14159,
              sourceLabel: 'opaque',
            ),
          ),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      expect(
        find.text('Previous portion · 1 g, saved amount truncated'),
        findsOneWidget,
      );
      expect(
        find.text('Previous portion · 1.23 oz, saved amount truncated'),
        findsOneWidget,
      );
      await tester.tap(find.text('Gram food'));
      await tester.pumpAndSettle();
      expect(find.text('187 kcal'), findsOneWidget);
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      final entries = store.listFoodEntries();
      expect(entries[0].serving!.amount, 1.99);
      expect(entries[1].serving!.amount, 1.239);
      expect(entries.last.serving!.amount, 1.99);
      expect(entries.last.serving!.gramsPerUnit, 3.14159);
      expect(entries.last.serving!.sourceLabel, 'opaque');
      expect(entries.last.nutrition.calories, 187.999);
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            key: const ValueKey('second'),
            store: store,
            selectedDate: DateTime(2026),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ounce food'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      final ounce = store.listFoodEntries().last;
      expect(ounce.serving!.amount, 1.239);
      expect(ounce.serving!.gramsPerUnit, 3.14159);
      expect(ounce.serving!.sourceLabel, 'opaque');
      expect(ounce.nutrition.calories, 187.999);
    },
  );
  testWidgets(
    'provider leading-dot quantities format without altering unsafe tokens',
    (tester) async {
      const formatted =
          '<1 g, (0.56 oz), 28 g, 1.23 oz; SKU X.567 g; IP 192.168.0.567 oz; -.567 g; - .567 oz; +.567 g';
      final source = DotSource();
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(MemoryBox()),
            selectedDate: DateTime(2024),
            searchSources: [source],
          ),
        ),
      );
      await tester.enterText(find.byKey(const Key('food-search-query')), 'dot');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Provider serving: $formatted'),
        findsOneWidget,
      );
      await tester.tap(find.text('Dot food'));
      await tester.pumpAndSettle();
      expect(find.text('Provider serving: $formatted'), findsOneWidget);
      expect(DotSource.result.servingBasis, DotSource.raw);
      expect((await source.search('dot')).single.servingBasis, DotSource.raw);
    },
  );
}

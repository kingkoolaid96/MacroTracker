import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_nutrition_card.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

class Source implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(
      source: 'Test',
      id: 'x',
      name: 'Apple',
      caloriesKcalPer100g: 100,
      proteinGramsPer100g: 0,
    ),
  ];
}

class MemoryBox implements Box<String> {
  final data = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) => data[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    data[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class InitFailBox extends MemoryBox {
  bool fail = true;
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodCategoriesState' && fail) throw StateError('unavailable');
    await super.put(key, value);
  }
}

class InitGateBox extends MemoryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodCategoriesState') await gate.future;
    await super.put(key, value);
  }
}

class DelayedSource implements FoodSearchSource {
  final pending = Completer<List<FoodSearchResult>>();
  @override
  Future<List<FoodSearchResult>> search(String query) => pending.future;
}

class TwoFoods implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(
      source: 'Test',
      id: 'a',
      name: 'First',
      caloriesKcalPer100g: 100,
    ),
    FoodSearchResult(
      source: 'Test',
      id: 'b',
      name: 'Second',
      caloriesKcalPer100g: 100,
    ),
  ];
}

class LiquidSource implements FoodSearchSource {
  LiquidSource(this.basis);
  final FoodNutritionBasis basis;
  @override
  Future<List<FoodSearchResult>> search(String query) async => [
    FoodSearchResult(
      source: 'OFF',
      id: 'l',
      name: 'Liquid',
      caloriesKcalPer100g: 50,
      nutritionBasis: basis,
    ),
  ];
}

class DurableThrowBox implements Box<String> {
  DurableThrowBox(this.box);
  final Box<String> box;
  bool failed = false;
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      box.get(key, defaultValue: defaultValue);
  @override
  Future<void> put(dynamic key, String value) async {
    await box.put(key, value);
    if (key == 'foodEntries' && !failed) {
      failed = true;
      throw StateError('post-commit');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FaultBox extends MemoryBox {
  FaultBox({required this.commit, this.unreadable = false});
  final bool commit;
  bool unreadable;
  bool failed = false;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (key == 'foodEntries' && unreadable && failed) {
      throw StateError('read failed');
    }
    return super.get(key, defaultValue: defaultValue);
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries' && !failed) {
      if (commit) data[key] = value;
      failed = true;
      throw StateError('write failed');
    }
    return super.put(key, value);
  }
}

void main() {
  testWidgets('reconciled save closes its route after acknowledgement', (
    tester,
  ) async {
    final store = LocalMacroStore(FaultBox(commit: true));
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
                    searchSources: [Source()],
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
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(find.text('Dismiss confirmation'), findsOneWidget);
    await tester.tap(find.text('Dismiss confirmation'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(store.listFoodEntries(), hasLength(1));
  });

  testWidgets('reconciled searched food preserves an unrelated manual draft', (
    tester,
  ) async {
    final store = LocalMacroStore(FaultBox(commit: true));
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [Source()],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-manual')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Draft');
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss confirmation'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('food-name-field')))
          .controller!
          .text,
      'Draft',
    );
    expect(store.listFoodEntries(), hasLength(1));
  });
  testWidgets(
    'reconciled local portion cannot be resubmitted after dismissal',
    (tester) async {
      final box = FaultBox(commit: true)..failed = true;
      final store = LocalMacroStore(box);
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'old',
          date: DateTime(2024),
          name: 'Soup',
          nutrition: const NutritionValues(calories: 12),
        ),
      );
      box.failed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Soup'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dismiss confirmation'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Log food'), findsNothing);
      expect(store.listFoodEntries(), hasLength(2));
    },
  );
  testWidgets(
    'reconciled searched food cannot be submitted again on dismissal',
    (tester) async {
      final box = FaultBox(commit: true);
      final store = LocalMacroStore(box);
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2026),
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
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dismiss confirmation'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Log food'), findsNothing);
      expect(store.listFoodEntries(), hasLength(1));
    },
  );

  testWidgets('reconciled manual food clears submitted fields on dismissal', (
    tester,
  ) async {
    final box = FaultBox(commit: true);
    final store = LocalMacroStore(box);
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('source-manual')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Rice');
    await tester.enterText(find.byKey(const Key('calories-field')), '50');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss confirmation'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('food-name-field')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), hasLength(1));
  });

  testWidgets(
    'reconciled quick calories close their form and preserve manual draft',
    (tester) async {
      final box = FaultBox(commit: true);
      final store = LocalMacroStore(box);
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('source-manual')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Draft');
      await tester.tap(find.byKey(const Key('quick-add-calories')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '50',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dismiss confirmation'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-calories-field')), findsNothing);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('food-name-field')))
            .controller!
            .text,
        'Draft',
      );
      expect(store.listFoodEntries(), hasLength(1));
    },
  );
  testWidgets(
    'category loading failure blocks saving until both checks recover',
    (tester) async {
      final box = InitFailBox();
      final store = LocalMacroStore(box);
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('source-manual')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add food'))
            .onPressed,
        isNull,
      );
      expect(
        find.textContaining('Categories could not be loaded'),
        findsOneWidget,
      );
      box.fail = false;
      await tester.tap(find.text('Retry category loading'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add food'))
            .onPressed,
        isNull,
      );
      await tester.ensureVisible(find.text('Retry categories'));
      await tester.tap(find.text('Retry categories'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add food'))
            .onPressed,
        isNotNull,
      );
    },
  );
  testWidgets('small nonzero nutrition is distinguishable from zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FoodNutritionCard(
            amount: 1,
            nutrition: NutritionValues(calories: 0.001, proteinG: 0),
          ),
        ),
      ),
    );
    expect(find.text('0.0010 kcal'), findsOneWidget);
    expect(find.text('0.0 g'), findsOneWidget);
    expect(find.text('Unknown'), findsWidgets);
  });
  test(
    'post-commit storage error survives real Hive close and reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('food-save-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('foods');
      final store = LocalMacroStore(DurableThrowBox(box));
      final entry = FoodLogEntry(
        id: 'durable',
        date: DateTime(2026),
        name: 'Apple',
        nutrition: const NutritionValues(calories: 100),
      );
      await expectLater(store.addFoodEntry(entry), throwsStateError);
      expect(store.listFoodEntries().single.id, entry.id);
      await box.close();
      final reopened = await Hive.openBox<String>('foods');
      expect(
        LocalMacroStore(reopened).listFoodEntries().single.nutrition.calories,
        100,
      );
      await reopened.close();
      await dir.delete(recursive: true);
    },
  );
  testWidgets('cannot save while day categories are initializing', (
    tester,
  ) async {
    final box = InitGateBox();
    final store = LocalMacroStore(box);
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
      ),
    );
    await tester.tap(find.byKey(const Key('source-manual')));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add food'))
          .onPressed,
      isNull,
    );
    box.gate.complete();
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Apple');
    await tester.enterText(find.byKey(const Key('calories-field')), '20');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add food'))
          .onPressed,
      isNotNull,
    );
  });
  testWidgets('replacement search source discards its predecessor result', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    final old = DelayedSource();
    Widget screen(FoodSearchSource source) => MaterialApp(
      home: FoodLogScreen(
        store: store,
        selectedDate: DateTime(2026),
        searchSources: [source],
      ),
    );
    await tester.pumpWidget(screen(old));
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pump();
    await tester.pumpWidget(screen(Source()));
    old.pending.complete(const [
      FoodSearchResult(
        source: 'Old',
        id: 'x',
        name: 'Obsolete',
        caloriesKcalPer100g: 10,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Obsolete'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('food-search-query')))
          .controller!
          .text,
      'apple',
    );
  });

  testWidgets('volume basis item uses explicit mL per item', (tester) async {
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [LiquidSource(FoodNutritionBasis.per100ml)],
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('food-search-query')),
      'liquid',
    );
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liquid'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-amount')), '2');
    await tester.tap(find.byKey(const Key('food-unit')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('each').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('each').last);
    await tester.pumpAndSettle();
    expect(find.text('mL per 1 each'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byKey(const Key('food-equivalence')), '50');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    final entry = store.listFoodEntries().single;
    expect(entry.nutrition.calories, 50);
    expect(entry.serving!.gramsPerUnit, isNull);
    expect(entry.serving!.sourceLabel, 'OFF · user-entered 50.0 mL per each');
  });

  testWidgets(
    'unknown basis becomes usable only after explicit volume selection',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2026),
            searchSources: [LiquidSource(FoodNutritionBasis.unknown)],
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'liquid',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liquid'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-basis')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nutrition values per 100 mL').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('mL').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      expect(store.listFoodEntries().single.nutrition.calories, 50);
    },
  );
  testWidgets('late provider result cannot replace local foods', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: DateTime(2024),
        name: 'Local apple',
        nutrition: const NutritionValues(calories: 52),
      ),
    );
    final source = DelayedSource();
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [source],
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('source-local')));
    await tester.pumpAndSettle();
    source.pending.complete(const [
      FoodSearchResult(
        source: 'Test',
        id: 'r',
        name: 'Remote apple',
        caloriesKcalPer100g: 52,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Local apple'), findsOneWidget);
    expect(find.text('Remote apple'), findsNothing);
  });

  testWidgets('custom named serving uses explicit grams and saves metadata', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [Source()],
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-amount')), '1.5');
    await tester.tap(find.byKey(const Key('food-unit')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('custom'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('custom').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-custom-unit')), 'scoop');
    await tester.enterText(find.byKey(const Key('food-equivalence')), '20');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    final entry = store.listFoodEntries().single;
    expect(entry.nutrition.calories, 30);
    expect(entry.serving!.unit, 'scoop');
    expect(entry.serving!.amount, 1.5);
  });

  for (final unit in ['each', 'US fl oz']) {
    testWidgets('switching foods clears $unit equivalence', (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2026),
            searchSources: [TwoFoods()],
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'food',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(unit).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(unit).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-equivalence')), '2');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Back to results'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to results'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(unit).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(unit).last);
      await tester.pumpAndSettle();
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
    });
  }

  testWidgets('before-commit error allows safe retry and preserves draft', (
    tester,
  ) async {
    final box = FaultBox(commit: false);
    final store = LocalMacroStore(box);
    var callbacks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [Source()],
          onSaved: () => callbacks++,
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
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
    expect(callbacks, 0);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('food-amount')))
          .controller!
          .text,
      '100',
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(LocalMacroStore(box).listFoodEntries(), hasLength(1));
    expect(callbacks, 1);
  });

  testWidgets('local view fits 320 pixels with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalMacroStore(MemoryBox());
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: DateTime(2024),
        name: 'Apple',
        nutrition: const NutritionValues(calories: 5),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.4)),
          child: child!,
        ),
        home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
      ),
    );
    await tester.tap(find.byKey(const Key('source-local')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apple'));
    await tester.tap(find.text('Apple'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('unknown nutrition basis requires explicit choice', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [LiquidSource(FoodNutritionBasis.unknown)],
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('food-search-query')),
      'liquid',
    );
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liquid'));
    await tester.pumpAndSettle();
    expect(find.text('Choose nutrition basis'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
          .onPressed,
      isNull,
    );
  });

  for (final item in [('mL', '100', null), ('g', '120', '1.2')]) {
    testWidgets('per 100 mL uses exact conversion for ${item.$1}', (
      tester,
    ) async {
      final store = LocalMacroStore(MemoryBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2026),
            searchSources: [LiquidSource(FoodNutritionBasis.per100ml)],
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'liquid',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liquid'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-amount')), item.$2);
      if (item.$1 == 'mL') {
        await tester.tap(find.byKey(const Key('food-unit')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('mL').last);
        await tester.pumpAndSettle();
      } else {
        await tester.enterText(
          find.byKey(const Key('food-equivalence')),
          item.$3!,
        );
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      expect(
        store.listFoodEntries().single.nutrition.calories,
        closeTo(50, 1e-10),
      );
    });
  }
  testWidgets(
    'commit then throw reconciles and reports saved without duplicating',
    (tester) async {
      final box = FaultBox(commit: true);
      final store = LocalMacroStore(box);
      var callbacks = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2026),
            searchSources: [Source()],
            onSaved: () => callbacks++,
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
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      expect(find.textContaining('was saved, but'), findsOneWidget);
      expect(callbacks, 1);
      expect(LocalMacroStore(box).listFoodEntries(), hasLength(1));
    },
  );

  testWidgets('unreadable outcome blocks new saves until checked', (
    tester,
  ) async {
    final box = FaultBox(commit: true, unreadable: true);
    final store = LocalMacroStore(box);
    var callbacks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: store,
          selectedDate: DateTime(2026),
          searchSources: [Source()],
          onSaved: () => callbacks++,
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
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be verified'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
          .onPressed,
      isNull,
    );
    expect(callbacks, 0);
    box.unreadable = false;
    await tester.tap(find.text('Check save status'));
    await tester.pumpAndSettle();
    expect(find.textContaining('was saved, but'), findsOneWidget);
    expect(callbacks, 1);
    expect(LocalMacroStore(box).listFoodEntries(), hasLength(1));
  });
  testWidgets(
    'local foods browse saved portions and retain query across manual',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await store.addFoodEntry(
        FoodLogEntry(
          id: '1',
          date: DateTime(2025),
          name: 'Apple',
          nutrition: const NutritionValues(calories: 12, proteinG: 0),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.enterText(find.byKey(const Key('food-search-query')), 'APP');
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      expect(find.text('Apple'), findsOneWidget);
      await tester.tap(find.byKey(const Key('source-manual')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-search-query')))
            .controller!
            .text,
        'APP',
      );
      expect(find.text('Apple'), findsOneWidget);
    },
  );

  for (final item in [
    ('oz', null, 28.349523125),
    ('US fl oz', '2', 59.147059125),
    ('each', '45', 45.0),
  ]) {
    testWidgets('provider ${item.$1} saves exact nutrition and snapshot', (
      tester,
    ) async {
      final store = LocalMacroStore(MemoryBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: store,
            selectedDate: DateTime(2026, 3, 4),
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
      await tester.enterText(find.byKey(const Key('food-amount')), '1');
      await tester.ensureVisible(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-unit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(item.$1).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.$1).last);
      await tester.pumpAndSettle();
      if (item.$2 != null) {
        await tester.ensureVisible(find.byKey(const Key('food-equivalence')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Log food'),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(
          find.byKey(const Key('food-equivalence')),
          item.$2!,
        );
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      final entry = store.listFoodEntries().single;
      expect(entry.nutrition.calories, closeTo(item.$3, 1e-10));
      expect(entry.nutrition.proteinG, 0);
      expect(entry.nutrition.fatG, isNull);
      expect(entry.serving!.unit, item.$1);
      expect(entry.serving!.amount, 1);
      expect(entry.serving!.gramsPerUnit, item.$3);
      if (item.$2 == null) {
        expect(entry.serving!.sourceLabel, 'Test');
      } else {
        expect(entry.serving!.sourceLabel, contains('Test · user-entered'));
        expect(entry.serving!.sourceLabel, contains(item.$2!));
      }
      expect(entry.date, DateTime(2026, 3, 4));
    });
  }

  testWidgets('saved previous snapshot is multiplied and retained', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'old',
        date: DateTime(2024),
        name: 'Juice',
        nutrition: const NutritionValues(calories: 40),
        serving: FoodServingSnapshot(
          amount: 3,
          unit: 'bottle',
          gramsPerUnit: 200,
          sourceLabel: 'Test',
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
      ),
    );
    await tester.tap(find.byKey(const Key('source-local')));
    await tester.pumpAndSettle();
    expect(find.text('Previous portion · 3.0 bottle'), findsOneWidget);
    await tester.tap(find.text('Juice'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-amount')), '2');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    final entry = store.listFoodEntries().last;
    expect(entry.nutrition.calories, 80);
    expect(entry.serving!.amount, 6);
    expect(entry.serving!.unit, 'bottle');
    expect(entry.serving!.gramsPerUnit, 200);
    expect(entry.serving!.sourceLabel, 'Test');
  });

  testWidgets(
    'legacy previous portion multiplies unknown and zero without inventing metadata',
    (tester) async {
      final store = LocalMacroStore(MemoryBox());
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'old',
          date: DateTime(2024),
          name: 'Soup',
          nutrition: const NutritionValues(calories: 12, proteinG: 0),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
        ),
      );
      await tester.tap(find.byKey(const Key('source-local')));
      await tester.pumpAndSettle();
      expect(find.text('Previous portion · amount unknown'), findsOneWidget);
      await tester.tap(find.text('Soup'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-amount')), '2');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      final entry = store.listFoodEntries().last;
      expect(entry.nutrition.calories, 24);
      expect(entry.nutrition.proteinG, 0);
      expect(entry.nutrition.fatG, isNull);
      expect(entry.serving, isNull);
    },
  );
}

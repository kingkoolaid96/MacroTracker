import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

void main() {
  late _MemoryBox macroBox;
  late _MemoryBox weightBox;
  late LocalMacroStore macroStore;
  late WeightEntryStore weightStore;

  setUp(() {
    macroBox = _MemoryBox();
    weightBox = _MemoryBox();
    macroStore = LocalMacroStore(macroBox);
    weightStore = WeightEntryStore(weightBox);
  });

  for (final withUpdate in [false, true]) {
    testWidgets(
      'home action positions and routes at 320px with large text (update: $withUpdate)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final controller = withUpdate
            ? UpdateController(_AvailableUpdateGateway())
            : null;
        if (controller != null) addTearDown(controller.dispose);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: MacroTrackerApp(
              macroStore: macroStore,
              weightStore: weightStore,
              searchSources: const <FoodSearchSource>[],
              updateController: controller,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final weight = find.byTooltip('Weight history');
        final settings = find.byTooltip('Settings');
        expect(weight, findsOneWidget);
        expect(MediaQuery.textScalerOf(tester.element(weight)).scale(10), 15);
        expect(settings, findsOneWidget);
        expect(
          tester.getCenter(weight).dx,
          lessThan(tester.getCenter(settings).dx),
        );
        expect(
          tester.getRect(weight).overlaps(tester.getRect(settings)),
          isFalse,
        );
        expect(tester.getRect(settings).right, lessThanOrEqualTo(320));
        if (withUpdate) {
          expect(
            find.descendant(
              of: settings,
              matching: find.byKey(const Key('app-update-available')),
            ),
            findsOneWidget,
          );
        } else {
          expect(find.byKey(const Key('app-update-available')), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.tap(weight);
        await tester.pumpAndSettle();
        expect(
          find.text('No weight entries yet. Add your first weigh-in.'),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(settings);
        await tester.pumpAndSettle();
        expect(find.text('Nighttime Solarpunk'), findsOneWidget);
        if (!withUpdate) {
          expect(
            find.text('App updates unavailable on this device.'),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('settings gear opens settings without an update controller', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Nighttime Solarpunk'), findsOneWidget);
    expect(find.text('Forest Dusk'), findsOneWidget);
    expect(
      find.text('App updates unavailable on this device.'),
      findsOneWidget,
    );
  });

  testWidgets('quick calories are available from manual food entry, not home', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    expect(find.text('Add calories'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    expect(find.text('Add calories'), findsOneWidget);
  });

  testWidgets(
    'quick calories save for selected day and category and remain editable',
    (tester) async {
      final today = DateTime.now();
      final day = DateTime(today.year, today.month, today.day - 1);
      await macroStore.addFoodCategory(
        FoodCategory(id: 'snack', date: day, name: 'Snack'),
      );
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await _openQuick(tester);
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Snack').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '75',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      final entry = macroStore.listFoodEntries().single;
      expect(entry.date, day);
      expect(entry.categoryId, 'snack');
      expect(entry.nutrition.calories, 75);
      expect(entry.nutrition.proteinG, isNull);
      expect(entry.nutrition.fiberG, isNull);
      expect(entry.nutrition.fatG, isNull);
      expect(entry.nutrition.carbsG, isNull);
      expect(macroStore.listCalorieAdjustments(), isEmpty);
      expect(find.text('Calories added.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('75 kcal'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Edit Added calories'));
      await tester.tap(find.byTooltip('Edit Added calories'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('calories-field')), '90');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries().single.nutrition.calories, 90);
      expect(macroStore.listFoodEntries().single.nutrition.proteinG, isNull);
      await tester.ensureVisible(find.byTooltip('Delete Added calories'));
      await tester.tap(find.byTooltip('Delete Added calories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries(), isEmpty);
    },
  );

  testWidgets(
    'quick calories reject invalid values and cancel without saving',
    (tester) async {
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await _openQuick(tester);
      for (final invalid in ['', '0', '-1', 'NaN', 'Infinity', 'abc']) {
        await tester.enterText(
          find.byKey(const Key('quick-calories-field')),
          invalid,
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Add'));
        await tester.pump();
        expect(
          find.text('Enter a finite amount greater than 0.'),
          findsOneWidget,
        );
        expect(macroStore.listFoodEntries(), isEmpty);
      }
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '50',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries(), isEmpty);
      expect(find.byKey(const Key('food-name-field')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
    },
  );

  testWidgets(
    'manual draft survives quick entry cancellation and back navigation',
    (tester) async {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      await macroStore.addFoodCategory(
        FoodCategory(id: 'draft', date: day, name: 'Draft meal'),
      );
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft meal').last);
      await tester.pumpAndSettle();
      for (final pair in {
        'food-name-field': 'Lunch',
        'calories-field': '150',
        'fiber-field': '2',
        'protein-field': '8',
        'fat-field': '5',
        'carbohydrates-field': '20',
      }.entries) {
        final field = find.byKey(Key(pair.key));
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, pair.value);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(
            find
                .ancestor(
                  of: find.byKey(const Key('carbohydrates-field')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-add-calories')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '40',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      for (final pair in {
        'food-name-field': 'Lunch',
        'calories-field': '150',
        'fiber-field': '2',
        'protein-field': '8',
        'fat-field': '5',
        'carbohydrates-field': '20',
      }.entries) {
        expect(
          tester
              .widget<TextFormField>(find.byKey(Key(pair.key)))
              .controller!
              .text,
          pair.value,
          reason: pair.key,
        );
      }
      expect(find.text('Draft meal'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(
            find
                .ancestor(
                  of: find.byKey(const Key('food-name-field')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-add-calories')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('food-name-field')), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('food-name-field')))
            .controller!
            .text,
        'Lunch',
      );
      expect(macroStore.listFoodEntries(), isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      final entry = macroStore.listFoodEntries().single;
      expect(entry.name, 'Lunch');
      expect(entry.categoryId, 'draft');
      expect(entry.nutrition.proteinG, 8);
    },
  );

  testWidgets('switching food sources preserves both manual and quick drafts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Lunch');
    await tester.enterText(find.byKey(const Key('calories-field')), '120');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-calories')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-calories-field')), '75');
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('quick-calories-field')))
          .controller!
          .text,
      '75',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('food-name-field')))
          .controller!
          .text,
      'Lunch',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('calories-field')))
          .controller!
          .text,
      '120',
    );
  });

  testWidgets('canceling quick calories restores the manual draft category', (
    tester,
  ) async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    await macroStore.addFoodCategory(
      FoodCategory(id: 'a', date: day, name: 'First meal'),
    );
    await macroStore.addFoodCategory(
      FoodCategory(id: 'b', date: day, name: 'Second meal'),
    );
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First meal').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Lunch');
    await tester.enterText(find.byKey(const Key('calories-field')), '150');
    await tester.tap(find.byKey(const Key('quick-add-calories')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second meal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('First meal'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    expect(macroStore.listFoodEntries().single.categoryId, 'a');
  });

  testWidgets(
    'pending quick save blocks back and duplicate writes then rolls back fully and retries',
    (tester) async {
      final box = _OptimisticDelayedBox();
      final store = LocalMacroStore(box);
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      await store.addFoodCategory(
        FoodCategory(id: 'snack', date: day, name: 'Snack'),
      );
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'existing',
          date: day,
          name: 'Existing',
          nutrition: const NutritionValues(calories: 100, proteinG: 7),
        ),
      );
      box.delay = true;
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: store,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await _openQuick(tester);
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Snack').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '75',
      );
      final before = Map<dynamic, String>.of(box._values);
      final add = find.widgetWithText(FilledButton, 'Add');
      await tester.tap(add);
      await tester.tap(add);
      await tester.pump();
      expect(box.writes, 1);
      expect(store.listFoodEntries(), hasLength(2));
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('quick-calories-field')))
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('quick-calories-field')), findsOneWidget);
      box.gate.completeError(StateError('disk error'));
      await tester.pumpAndSettle();
      expect(box._values, before);
      expect(store.listFoodEntries().single.id, 'existing');
      expect(
        find.text('Could not save food. Please try again.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('quick-calories-field')))
            .controller!
            .text,
        '75',
      );
      expect(find.text('Snack'), findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(box.writes, 2);
      expect(find.text('Calories added.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('175 kcal'), findsOneWidget);
      expect(store.listFoodEntries(), hasLength(2));
      final added = store.listFoodEntries().singleWhere(
        (e) => e.name == 'Added calories',
      );
      expect(added.categoryId, 'snack');
      expect(added.nutrition.proteinG, isNull);
    },
  );

  testWidgets('delayed quick save survives back and is saved exactly once', (
    tester,
  ) async {
    final box = _OptimisticDelayedBox()..delay = true;
    final store = LocalMacroStore(box);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: store,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await _openQuick(tester);
    await tester.enterText(find.byKey(const Key('quick-calories-field')), '75');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('quick-calories-field')), findsOneWidget);
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const Key('food-category-picker')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('source-manual')))
          .onSelected,
      isNull,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Search foods'))
          .onSelected,
      isNull,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('source-local')))
          .onSelected,
      isNull,
    );
    box.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Calories added.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('75 kcal'), findsOneWidget);
    expect(box.writes, 1);
    expect(store.listFoodEntries(), hasLength(1));
    final saved = store.listFoodEntries().single;
    final now = DateTime.now();
    expect(saved.date, DateTime(now.year, now.month, now.day));
    expect(saved.name, 'Added calories');
    expect(saved.categoryId, isNull);
    expect(saved.nutrition.calories, 75);
    expect(saved.nutrition.proteinG, isNull);
  });

  testWidgets(
    'saving quick calories preserves and reports an unfinished manual draft',
    (tester) async {
      final box = _OptimisticDelayedBox();
      final store = LocalMacroStore(box);
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day - 1);
      await store.addFoodCategory(
        FoodCategory(id: 'draft', date: day, name: 'Lunch group'),
      );
      box.delay = true;
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: store,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lunch group').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Draft lunch',
      );
      await tester.enterText(find.byKey(const Key('calories-field')), '220');
      await tester.enterText(find.byKey(const Key('protein-field')), '12');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-add-calories')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '75',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('quick-calories-field')), findsOneWidget);
      expect(find.text('Calories added.'), findsNothing);
      box.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Calories added.'), findsOneWidget);
      expect(find.byKey(const Key('food-name-field')), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('food-name-field')))
            .controller!
            .text,
        'Draft lunch',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('calories-field')))
            .controller!
            .text,
        '220',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('protein-field')))
            .controller!
            .text,
        '12',
      );
      final quick = store.listFoodEntries().single;
      expect(quick.date, day);
      expect(quick.categoryId, 'draft');
      expect(quick.nutrition.calories, 75);
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      final draft = store.listFoodEntries().singleWhere(
        (e) => e.name == 'Draft lunch',
      );
      expect(draft.date, day);
      expect(draft.categoryId, 'draft');
      expect(draft.nutrition.calories, 220);
      expect(draft.nutrition.proteinG, 12);
      expect(find.text('295 kcal'), findsOneWidget);
    },
  );

  testWidgets(
    'searched category does not overwrite quick or manual draft categories',
    (tester) async {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day - 1);
      await macroStore.addFoodCategory(
        FoodCategory(id: 'a', date: day, name: 'First group'),
      );
      await macroStore.addFoodCategory(
        FoodCategory(id: 'b', date: day, name: 'Second group'),
      );
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: [_SearchFixture()],
        ),
      );
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First group').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Draft lunch',
      );
      await tester.enterText(find.byKey(const Key('calories-field')), '220');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-add-calories')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '75',
      );
      await tester.tap(find.text('Search foods'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixture apple'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second group').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      expect(find.text('First group'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('quick-calories-field')))
            .controller!
            .text,
        '75',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries().single.categoryId, 'a');
      expect(find.text('First group'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      final entries = macroStore.listFoodEntries();
      expect(entries, hasLength(2));
      expect(
        entries.every((entry) => entry.categoryId == 'a' && entry.date == day),
        isTrue,
      );
    },
  );

  testWidgets('late search loading cannot discard manual or quick drafts', (
    tester,
  ) async {
    final source = _DelayedSearchFixture();
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: [source],
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Lunch');
    await tester.enterText(find.byKey(const Key('calories-field')), '120');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-calories')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-calories-field')), '75');
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    source.gate.complete(const [
      FoodSearchResult(source: 'fixture', id: 'apple', name: 'Late apple'),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Late apple'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('quick-calories-field')))
          .controller!
          .text,
      '75',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('food-name-field')))
          .controller!
          .text,
      'Lunch',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('calories-field')))
          .controller!
          .text,
      '120',
    );
    expect(macroStore.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'saving searched food after failure retains quick and manual drafts',
    (tester) async {
      final box = _OptimisticDelayedBox();
      final store = LocalMacroStore(box);
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day - 1);
      await store.addFoodCategory(
        FoodCategory(id: 'a', date: day, name: 'Manual group'),
      );
      await store.addFoodCategory(
        FoodCategory(id: 'b', date: day, name: 'Search group'),
      );
      box.delay = true;
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: store,
          weightStore: weightStore,
          searchSources: [_SearchFixture()],
        ),
      );
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual group').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Draft lunch',
      );
      await tester.enterText(find.byKey(const Key('calories-field')), '220');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-add-calories')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('quick-calories-field')),
        '75',
      );
      await tester.tap(find.text('Search foods'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixture apple'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('food-category-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search group').last);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Log food');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      final before = Map<dynamic, String>.of(box._values);
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();
      expect(box.writes, 1);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Fixture apple'), findsOneWidget);
      expect(find.text('Food added.'), findsNothing);
      box.gate.completeError(StateError('disk error'));
      await tester.pumpAndSettle();
      expect(box._values, before);
      expect(
        find.text('Could not save food. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Fixture apple'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(box.writes, 2);
      final saved = store.listFoodEntries().single;
      expect(saved.name, 'Fixture apple');
      expect(saved.date, day);
      expect(saved.categoryId, 'b');
      expect(saved.nutrition.calories, 50);
      expect(find.text('Food added.'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('quick-calories-field')))
            .controller!
            .text,
        '75',
      );
      expect(find.text('Manual group'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('food-name-field')))
            .controller!
            .text,
        'Draft lunch',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('calories-field')))
            .controller!
            .text,
        '220',
      );
      expect(find.text('Manual group'), findsOneWidget);
      expect(store.listFoodEntries(), hasLength(1));
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(store.listFoodEntries(), hasLength(2));
      final manual = store.listFoodEntries().singleWhere(
        (e) => e.name == 'Draft lunch',
      );
      expect(manual.categoryId, 'a');
      expect(manual.date, day);
    },
  );

  testWidgets('saving searched food preserves a manual-only draft', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: [_SearchFixture()],
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-name-field')),
      'Draft lunch',
    );
    await tester.enterText(find.byKey(const Key('calories-field')), '220');
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixture apple'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(find.text('Food added.'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('food-name-field')))
          .controller!
          .text,
      'Draft lunch',
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('calories-field')))
          .controller!
          .text,
      '220',
    );
    expect(macroStore.listFoodEntries(), hasLength(1));
    final saved = macroStore.listFoodEntries().single;
    expect(saved.name, 'Fixture apple');
    expect(saved.nutrition.calories, 50);
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-search-query')),
      'banana',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    expect(find.text('Food added.'), findsNothing);
  });

  testWidgets('searched food with no draft returns home normally', (
    tester,
  ) async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day - 1);
    await macroStore.addFoodCategory(
      FoodCategory(id: 'b', date: day, name: 'Search group'),
    );
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: [_SearchFixture()],
      ),
    );
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.widgetWithText(FilledButton, 'Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixture apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search group').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('50 kcal'), findsOneWidget);
    final entry = macroStore.listFoodEntries().single;
    expect(entry.date, day);
    expect(entry.categoryId, 'b');
    expect(entry.name, 'Fixture apple');
    expect(entry.nutrition.calories, 50);
  });

  testWidgets('Android back from search restores the hidden quick draft', (
    tester,
  ) async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day - 1);
    await macroStore.addFoodCategory(
      FoodCategory(id: 'a', date: day, name: 'Manual group'),
    );
    await macroStore.addFoodCategory(
      FoodCategory(id: 'b', date: day, name: 'Quick group'),
    );
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: [_SearchFixture()],
      ),
    );
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual group').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Lunch');
    await tester.tap(find.byKey(const Key('quick-add-calories')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick group').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-calories-field')), '75');
    await tester.tap(find.text('Search foods'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-calories-field')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('quick-calories-field')))
          .controller!
          .text,
      '75',
    );
    expect(find.text('Quick group'), findsOneWidget);
    expect(macroStore.listFoodEntries(), isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    final added = macroStore.listFoodEntries().single;
    expect(added.date, day);
    expect(added.categoryId, 'b');
    expect(added.nutrition.calories, 75);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('food-name-field')))
          .controller!
          .text,
      'Lunch',
    );
    expect(find.text('Manual group'), findsOneWidget);
  });

  testWidgets('quick calorie failure retains input for retry', (tester) async {
    final box = _FailOnceBox();
    final store = LocalMacroStore(box);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: store,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await _openQuick(tester);
    await tester.enterText(find.byKey(const Key('quick-calories-field')), '75');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save food. Please try again.'), findsOneWidget);
    expect(store.listFoodEntries(), isEmpty);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('quick-calories-field')))
          .controller!
          .text,
      '75',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.nutrition.calories, 75);
    expect(find.text('Calories added.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('quick calories are usable at 320px with keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await _openQuick(tester);
    tester.view.viewInsets = FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Calories (kcal)'), findsWidgets);
    await tester.enterText(find.byKey(const Key('quick-calories-field')), '75');
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Add'),
      100,
      scrollable: find
          .ancestor(
            of: find.byKey(const Key('quick-calories-field')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(macroStore.listFoodEntries(), hasLength(1));
    final entry = macroStore.listFoodEntries().single;
    expect(entry.name, 'Added calories');
    expect(entry.nutrition.calories, 75);
    expect(entry.nutrition.proteinG, isNull);
    semantics.dispose();
  });

  testWidgets('app shell exposes updates from its injected controller', (
    tester,
  ) async {
    final gateway = _UpdateGateway();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
        updateController: controller,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(gateway.checks, 1);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(find.text('No newer release found.'), findsOneWidget);
  });

  testWidgets(
    'create a category while adding food and see it grouped on home',
    (tester) async {
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('New category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-category-name')),
        'Pregame Snack',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Banana',
      );
      await tester.enterText(find.byKey(const Key('calories-field')), '100');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();
      final category = macroStore
          .listFoodCategories(DateTime.now())
          .singleWhere((category) => category.name == 'Pregame Snack');
      expect(macroStore.listFoodEntries().single.categoryId, category.id);
      final group = find.byKey(Key('food-category-group-${category.id}'));
      await tester.ensureVisible(group);
      expect(
        find.descendant(of: group, matching: find.text('Pregame Snack')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: group, matching: find.text('Banana')),
        findsOneWidget,
      );
      expect(find.text('100 kcal'), findsOneWidget);

      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsNothing);
      expect(find.text('100 kcal'), findsNothing);
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byTooltip('Delete category Pregame Snack'),
      );
      await tester.tap(find.byTooltip('Delete category Pregame Snack'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries().single.categoryId, isNull);
      expect(macroStore.listFoodEntries().single.nutrition.calories, 100);
      expect(find.text('Uncategorized'), findsOneWidget);
      expect(find.text('Banana'), findsOneWidget);
      expect(find.text('100 kcal'), findsOneWidget);
    },
  );

  testWidgets('launches dashboard and logs a manual food into its totals', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );

    expect(find.text('Home'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    expect(find.text('Log food'), findsOneWidget);

    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Lunch');
    await tester.enterText(find.byKey(const Key('calories-field')), '120');
    await tester.enterText(find.byKey(const Key('protein-field')), '10');
    await tester.tap(find.text('Add food'));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('120 kcal'), findsOneWidget);
    expect(find.text('10 g · goal not set'), findsOneWidget);
    expect(macroStore.listFoodEntries(), hasLength(1));
  });

  testWidgets('navigates from home to persisted weight history', (
    tester,
  ) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: macroStore,
        weightStore: weightStore,
        searchSources: const <FoodSearchSource>[],
      ),
    );

    await tester.tap(find.byTooltip('Weight history'));
    await tester.pumpAndSettle();

    expect(find.text('Weight history'), findsOneWidget);
    expect(
      find.text('No weight entries yet. Add your first weigh-in.'),
      findsOneWidget,
    );
  });
  testWidgets(
    'home food log edits an entry and refreshes totals without a diary route',
    (tester) async {
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day);
      macroStore.addFoodEntry(
        FoodLogEntry(
          id: 'lunch',
          date: day,
          name: 'Lunch',
          nutrition: const NutritionValues(calories: 300, proteinG: 20),
        ),
      );

      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: weightStore,
          searchSources: const <FoodSearchSource>[],
        ),
      );
      expect(find.byTooltip('Food diary'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('edit-food-lunch')));
      expect(find.text('Lunch'), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit-food-lunch')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('calories-field')), '450');
      await tester.enterText(find.byKey(const Key('protein-field')), '25');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries().single.nutrition.calories, 450);

      await tester.ensureVisible(find.text('450 kcal'));
      expect(find.text('450 kcal'), findsOneWidget);
      expect(find.text('25 g · goal not set'), findsOneWidget);
    },
  );
}

Future<void> _openQuick(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
  await tester.tap(find.byKey(const Key('home-food-log-add')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Manual entry'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('quick-add-calories')));
  await tester.pumpAndSettle();
}

class _DelayedSearchFixture implements FoodSearchSource {
  final gate = Completer<List<FoodSearchResult>>();
  @override
  Future<List<FoodSearchResult>> search(String query) => gate.future;
}

class _SearchFixture implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => const [
    FoodSearchResult(
      source: 'fixture',
      id: 'apple',
      name: 'Fixture apple',
      caloriesKcalPer100g: 50,
    ),
  ];
}

class _OptimisticDelayedBox extends _MemoryBox {
  final gate = Completer<void>();
  bool delay = false;
  int writes = 0;
  @override
  Future<void> put(dynamic key, String value) async {
    if (key != 'foodEntries' || !delay) return super.put(key, value);
    writes++;
    final previous = _values[key];
    _values[key] = value;
    if (writes == 1) {
      try {
        await gate.future;
      } catch (_) {
        if (previous == null) {
          _values.remove(key);
        } else {
          _values[key] = previous;
        }
        rethrow;
      }
    }
  }
}

class _FailOnceBox extends _MemoryBox {
  bool fail = true;
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries' && fail) {
      fail = false;
      throw StateError('disk error');
    }
    await super.put(key, value);
  }
}

class _UpdateGateway implements UpdateGateway {
  int checks = 0;
  @override
  Future<UpdateCandidate?> check() async {
    checks++;
    return null;
  }

  @override
  Future<UpdateInstallResult> install(UpdateCandidate candidate) async =>
      UpdateInstallResult.installerStarted;
  @override
  Future<void> openInstallPermissionSettings() async {}
}

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> _values = {};

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _values[key] ?? defaultValue;

  @override
  Iterable<String> get values => _values.values;

  @override
  Iterable<dynamic> get keys => _values.keys;

  @override
  bool containsKey(dynamic key) => _values.containsKey(key);

  @override
  Future<void> put(dynamic key, String value) async => _values[key] = value;

  @override
  Future<void> delete(dynamic key) async => _values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AvailableUpdateGateway extends _UpdateGateway {
  @override
  Future<UpdateCandidate?> check() async => const UpdateCandidate(
    versionCode: 3,
    url: 'https://example.com/app.apk',
    sha256: 'test',
    sizeBytes: 123,
  );
}

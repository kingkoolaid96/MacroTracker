import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

class _DiaryHarness extends StatelessWidget {
  const _DiaryHarness({
    required this.store,
    required this.selectedDate,
    this.onChanged,
  });
  final LocalMacroStore store;
  final DateTime selectedDate;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    if (onChanged != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Food log')),
        body: SingleChildScrollView(
          child: FoodDiaryScreen(
            store: store,
            selectedDate: selectedDate,
            onChanged: onChanged,
          ),
        ),
      );
    }
    return HomeScreen(
      store: store,
      initialDate: selectedDate,
      onAddFood: (date) => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => FoodLogScreen(store: store, selectedDate: date),
        ),
      ),
    );
  }
}

class _MemoryDiaryBox implements Box<String> {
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

class _CategoryDeleteBox extends _MemoryDiaryBox {
  bool delay = false;
  bool failCategory = false;
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (delay && key == 'foodEntries') await gate.future;
    if (failCategory && key == 'foodCategoriesState') {
      throw StateError('disk error');
    }
    items[key] = value;
  }
}

class _StatefulDiaryOwner extends StatefulWidget {
  const _StatefulDiaryOwner({
    super.key,
    required this.store,
    required this.date,
    required this.onRefresh,
  });
  final LocalMacroStore store;
  final DateTime date;
  final VoidCallback onRefresh;
  @override
  State<_StatefulDiaryOwner> createState() => _StatefulDiaryOwnerState();
}

class _StatefulDiaryOwnerState extends State<_StatefulDiaryOwner> {
  bool showDiary = true;
  void hideDiary() => setState(() => showDiary = false);
  @override
  Widget build(BuildContext context) => !showDiary
      ? const Text('Owner still mounted')
      : FoodDiaryScreen(
          store: widget.store,
          selectedDate: widget.date,

          onChanged: () {
            if (!mounted) return;
            setState(() => widget.onRefresh());
          },
        );
}

class _IntermediateWrapper extends StatefulWidget {
  const _IntermediateWrapper({required this.child});
  final Widget child;
  @override
  State<_IntermediateWrapper> createState() => _IntermediateWrapperState();
}

class _IntermediateWrapperState extends State<_IntermediateWrapper> {
  @override
  Widget build(BuildContext context) => widget.child;
}

class _RefreshOwner extends StatefulWidget {
  const _RefreshOwner({super.key, required this.store, required this.day});
  final LocalMacroStore store;
  final DateTime day;
  @override
  State<_RefreshOwner> createState() => _RefreshOwnerState();
}

class _RefreshOwnerState extends State<_RefreshOwner> {
  bool show = true;
  late String status = readStatus();
  int refreshes = 0;
  String readStatus() =>
      '${widget.store.listFoodCategories(widget.day).length}:${widget.store.listFoodEntries().single.categoryId ?? "none"}';
  void removeWrapper() => setState(() => show = false);
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('Status $status refreshes $refreshes'),
      if (show)
        _IntermediateWrapper(
          child: FoodDiaryScreen(
            store: widget.store,
            selectedDate: widget.day,

            onChanged: () {
              if (!mounted) return;
              setState(() {
                status = readStatus();
                refreshes++;
              });
            },
          ),
        ),
    ],
  );
}

class _FailingDeleteBox extends _MemoryDiaryBox {
  bool failWrites = false;
  @override
  Future<void> put(dynamic key, String value) async {
    if (failWrites && key == 'foodEntries') throw StateError('disk error');
    items[key] = value;
  }
}

class _PendingDeleteBox extends _MemoryDiaryBox {
  final gate = Completer<void>();
  bool delay = false;
  @override
  Future<void> put(dynamic key, String value) async {
    if (delay && key == 'foodEntries') await gate.future;
    items[key] = value;
  }
}

class _DelayedDiaryBox extends _MemoryDiaryBox {
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries') await gate.future;
    items[key] = value;
  }
}

class _FailingDiaryBox extends _MemoryDiaryBox {
  bool failWrites = false;
  @override
  Future<void> put(dynamic key, String value) async {
    if (failWrites) throw StateError('disk error');
    await super.put(key, value);
  }
}

void main() {
  testWidgets('food diary widget renders embedded content only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodDiaryScreen(
            store: LocalMacroStore(_MemoryDiaryBox()),
            selectedDate: DateTime(2026, 3, 14),
          ),
        ),
      ),
    );
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byKey(const Key('diary-add-food')), findsNothing);
    expect(find.text('No foods logged for this day.'), findsOneWidget);
  });

  late Box<String> box;
  late LocalMacroStore store;
  final selectedDate = DateTime(2026, 3, 14, 18);

  setUp(() {
    box = _MemoryDiaryBox();
    store = LocalMacroStore(box);
  });

  Future<void> pumpDiary(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _DiaryHarness(store: store, selectedDate: selectedDate),
      ),
    );
  }

  testWidgets('category deletion confirms and preserves foods', (tester) async {
    final day = DateTime(2026, 3, 14);
    await store.addFoodCategory(
      FoodCategory(id: 'meal', date: day, name: 'Lunch'),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
        categoryId: 'meal',
      ),
    );
    await pumpDiary(tester);
    await tester.pump();
    await tester.tap(find.byTooltip('Delete category Lunch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lunch'), findsWidgets);
    expect(find.textContaining('March 14, 2026'), findsWidgets);
    expect(find.textContaining('Uncategorized'), findsOneWidget);
    expect(find.textContaining('No food or nutrition'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).map((c) => c.name), [
      'Lunch',
      'Breakfast',
      'Dinner',
    ]);
    await tester.pump();
    await tester.tap(find.byTooltip('Delete category Lunch'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).map((c) => c.name), [
      'Breakfast',
      'Dinner',
    ]);
    expect(store.listFoodEntries().single.categoryId, isNull);
    expect(store.listFoodEntries().single.nutrition.calories, 95);
    expect(find.text('Apple'), findsOneWidget);
  });

  testWidgets('empty embedded category deletes only the selected day', (
    tester,
  ) async {
    final today = DateTime(2026, 3, 14);
    final tomorrow = DateTime(2026, 3, 15);
    await store.addFoodCategory(
      FoodCategory(id: 'today', date: today, name: 'Snack'),
    );
    await store.addFoodCategory(
      FoodCategory(id: 'tomorrow', date: tomorrow, name: 'Snack'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodDiaryScreen(store: store, selectedDate: today),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Delete category Snack'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(today).map((c) => c.name), [
      'Breakfast',
      'Lunch',
      'Dinner',
    ]);
    expect(store.listFoodCategories(tomorrow).single.id, 'tomorrow');
    expect(find.byTooltip('Delete category Uncategorized'), findsNothing);
  });

  testWidgets(
    'pending category delete blocks navigation and failure refreshes for retry',
    (tester) async {
      final delayed = _CategoryDeleteBox();
      final local = LocalMacroStore(delayed);
      final day = DateTime(2026, 3, 14);
      await local.addFoodCategory(
        FoodCategory(id: 'meal', date: day, name: 'Lunch'),
      );
      await local.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: day,
          name: 'Apple',
          nutrition: const NutritionValues(calories: 95),
          categoryId: 'meal',
        ),
      );
      var changes = 0;
      await local.ensureFoodCategoriesForDay(day);
      delayed.delay = true;
      delayed.failCategory = true;
      await tester.pumpWidget(
        MaterialApp(
          home: _DiaryHarness(
            store: local,
            selectedDate: day,
            onChanged: () => changes++,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Delete category Lunch'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Deleting…'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      delayed.gate.complete();
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Foods were moved to Uncategorized, but the category remains. You can retry.',
        ),
        findsOneWidget,
      );
      expect(changes, 1);
      expect(local.listFoodEntries().single.categoryId, isNull);
      expect(local.listFoodCategories(day).map((c) => c.name), [
        'Lunch',
        'Breakfast',
        'Dinner',
      ]);
      delayed.failCategory = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
      await tester.pumpAndSettle();
      expect(local.listFoodCategories(day).map((c) => c.name), [
        'Breakfast',
        'Dinner',
      ]);
      expect(local.listFoodEntries().single.nutrition.calories, 95);
      expect(changes, 2);
    },
  );

  for (final fail in [false, true]) {
    testWidgets(
      'removed embedded diary handles ${fail ? 'failure' : 'success'} during delete',
      (tester) async {
        final delayed = _CategoryDeleteBox();
        final local = LocalMacroStore(delayed);
        final day = DateTime(2026, 3, 14);
        await local.addFoodCategory(
          FoodCategory(id: 'meal', date: day, name: 'Lunch'),
        );
        await local.addFoodEntry(
          FoodLogEntry(
            id: 'apple',
            date: day,
            name: 'Apple',
            nutrition: const NutritionValues(calories: 95),
            categoryId: 'meal',
          ),
        );
        var changes = 0;
        var showDiary = true;
        late StateSetter updateParent;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                updateParent = setState;
                return Scaffold(
                  body: showDiary
                      ? FoodDiaryScreen(
                          store: local,
                          selectedDate: day,

                          onChanged: () => changes++,
                        )
                      : const Text('Diary removed'),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Delete category Lunch'));
        await tester.pumpAndSettle();
        delayed.delay = true;
        delayed.failCategory = fail;
        await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
        await tester.pump();
        updateParent(() => showDiary = false);
        await tester.pump();
        delayed.gate.complete();
        await tester.pumpAndSettle();
        expect(changes, 1);
        if (fail) {
          expect(
            find.text(
              'Foods were moved to Uncategorized, but the category remains. You can retry.',
            ),
            findsOneWidget,
          );
          delayed.failCategory = false;
          await tester.tap(
            find.widgetWithText(FilledButton, 'Delete category'),
          );
          await tester.pumpAndSettle();
          expect(changes, 2);
        }
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Diary removed'), findsOneWidget);
        expect(local.listFoodCategories(day).map((c) => c.name), [
          'Breakfast',
          'Dinner',
        ]);
        expect(local.listFoodEntries().single.nutrition.calories, 95);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'covered category deletion handles ${fail ? 'failure' : 'success'} without popping cover',
      (tester) async {
        final delayed = _CategoryDeleteBox();
        final local = LocalMacroStore(delayed);
        final day = DateTime(2026, 3, 14);
        await local.addFoodCategory(
          FoodCategory(id: 'meal', date: day, name: 'Lunch'),
        );
        await local.addFoodEntry(
          FoodLogEntry(
            id: 'apple',
            date: day,
            name: 'Apple',
            nutrition: const NutritionValues(calories: 95),
            categoryId: 'meal',
          ),
        );
        final nav = GlobalKey<NavigatorState>();
        var changes = 0;
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: nav,
            home: _DiaryHarness(
              store: local,
              selectedDate: day,
              onChanged: () => changes++,
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Delete category Lunch'));
        await tester.pumpAndSettle();
        delayed.delay = true;
        delayed.failCategory = fail;
        await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
        await tester.pump();
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Cover route')),
          ),
        );
        await tester.pumpAndSettle();
        delayed.gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Cover route'), findsOneWidget);
        expect(changes, 1);
        nav.currentState!.pop();
        await tester.pumpAndSettle();
        if (fail) {
          expect(
            find.text(
              'Foods were moved to Uncategorized, but the category remains. You can retry.',
            ),
            findsOneWidget,
          );
          delayed.failCategory = false;
          await tester.tap(
            find.widgetWithText(FilledButton, 'Delete category'),
          );
          await tester.pumpAndSettle();
          expect(changes, 2);
        }
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Food log'), findsOneWidget);
        expect(local.listFoodCategories(day).map((c) => c.name), [
          'Breakfast',
          'Dinner',
        ]);
        expect(local.listFoodEntries().single.nutrition.calories, 95);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final fail in [false, true]) {
    testWidgets(
      'disposed callback owner while category deletion ${fail ? 'fails' : 'succeeds'}',
      (tester) async {
        final delayed = _CategoryDeleteBox();
        final local = LocalMacroStore(delayed);
        final day = DateTime(2026, 3, 14);
        await local.addFoodCategory(
          FoodCategory(id: 'meal', date: day, name: 'Lunch'),
        );
        await local.addFoodEntry(
          FoodLogEntry(
            id: 'apple',
            date: day,
            name: 'Apple',
            nutrition: const NutritionValues(calories: 95),
            categoryId: 'meal',
          ),
        );
        late StateSetter replaceOwner;
        var visible = true;
        var refreshes = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                replaceOwner = setState;
                return Scaffold(
                  body: visible
                      ? _StatefulDiaryOwner(
                          store: local,
                          date: day,
                          onRefresh: () => refreshes++,
                        )
                      : const Text('Replacement'),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Delete category Lunch'));
        await tester.pumpAndSettle();
        delayed.delay = true;
        delayed.failCategory = fail;
        await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
        await tester.pump();
        replaceOwner(() => visible = false);
        await tester.pump();
        expect(find.byType(_StatefulDiaryOwner), findsNothing);
        delayed.gate.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(refreshes, 0);
        if (fail) {
          expect(
            find.text(
              'Foods were moved to Uncategorized, but the category remains. You can retry.',
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Replacement'), findsOneWidget);
        expect(local.listFoodEntries().single.nutrition.calories, 95);
      },
    );
  }

  testWidgets('mounted stateful owner refreshes after its diary is removed', (
    tester,
  ) async {
    final delayed = _CategoryDeleteBox();
    final local = LocalMacroStore(delayed);
    final day = DateTime(2026, 3, 14);
    await local.addFoodCategory(
      FoodCategory(id: 'meal', date: day, name: 'Lunch'),
    );
    await local.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
        categoryId: 'meal',
      ),
    );
    final owner = GlobalKey<_StatefulDiaryOwnerState>();
    var refreshes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _StatefulDiaryOwner(
            key: owner,
            store: local,
            date: day,
            onRefresh: () => refreshes++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Delete category Lunch'));
    await tester.pumpAndSettle();
    delayed.delay = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
    await tester.pump();
    owner.currentState!.hideDiary();
    await tester.pump();
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    expect(find.text('Owner still mounted'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final fail in [false, true]) {
    for (final replaceOwner in [false, true]) {
      testWidgets(
        '${replaceOwner ? 'replacement owner' : 'surviving owner'} refreshes ${fail ? 'partial failure' : 'success'} under covered dialog',
        (tester) async {
          final box = _CategoryDeleteBox();
          final local = LocalMacroStore(box);
          final day = DateTime(2026, 3, 14);
          await local.addFoodCategory(
            FoodCategory(id: 'meal', date: day, name: 'Lunch'),
          );
          await local.addFoodEntry(
            FoodLogEntry(
              id: 'apple',
              date: day,
              name: 'Apple',
              nutrition: const NutritionValues(calories: 95),
              categoryId: 'meal',
            ),
          );
          final nav = GlobalKey<NavigatorState>();
          var generation = 0;
          late StateSetter updateHost;
          final ownerKey = GlobalKey<_RefreshOwnerState>();
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: nav,
              home: StatefulBuilder(
                builder: (context, setState) {
                  updateHost = setState;
                  return Scaffold(
                    body: _RefreshOwner(
                      key: generation == 0
                          ? ownerKey
                          : const ValueKey('replacement'),
                      store: local,
                      day: day,
                    ),
                  );
                },
              ),
            ),
          );
          expect(find.text('Status 1:meal refreshes 0'), findsOneWidget);
          await tester.pump();
          await tester.tap(find.byTooltip('Delete category Lunch'));
          await tester.pumpAndSettle();
          box.delay = true;
          box.failCategory = fail;
          await tester.tap(
            find.widgetWithText(FilledButton, 'Delete category'),
          );
          await tester.pump();
          if (replaceOwner) {
            updateHost(() => generation = 1);
          } else {
            ownerKey.currentState!.removeWrapper();
          }
          await tester.pump();
          nav.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Cover route')),
            ),
          );
          await tester.pumpAndSettle();
          box.gate.complete();
          await tester.pumpAndSettle();
          expect(find.text('Cover route'), findsOneWidget);
          nav.currentState!.pop();
          await tester.pumpAndSettle();
          if (fail) {
            expect(
              find.text(
                'Foods were moved to Uncategorized, but the category remains. You can retry.',
              ),
              findsOneWidget,
            );
            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
          }
          expect(find.byType(AlertDialog), findsNothing);
          expect(
            find.text('Status ${fail ? '3' : '2'}:none refreshes 1'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final fail in [false, true]) {
    testWidgets(
      'notification exception is reported without blocking ${fail ? 'failure recovery' : 'success closure'}',
      (tester) async {
        final reported = <FlutterErrorDetails>[];
        final previous = FlutterError.onError;
        FlutterError.onError = reported.add;
        addTearDown(() => FlutterError.onError = previous);
        final box = _CategoryDeleteBox();
        final local = LocalMacroStore(box);
        final day = DateTime(2026, 3, 14);
        await local.addFoodCategory(
          FoodCategory(id: 'meal', date: day, name: 'Lunch'),
        );
        await local.addFoodEntry(
          FoodLogEntry(
            id: 'apple',
            date: day,
            name: 'Apple',
            nutrition: const NutritionValues(calories: 95),
            categoryId: 'meal',
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: _DiaryHarness(
              store: local,
              selectedDate: day,
              onChanged: () => throw StateError('notification error'),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Delete category Lunch'));
        await tester.pumpAndSettle();
        box.failCategory = fail;
        await tester.tap(find.widgetWithText(FilledButton, 'Delete category'));
        await tester.pumpAndSettle();
        expect(reported, hasLength(1));
        expect(
          reported.single.exception.toString(),
          contains('notification error'),
        );
        if (fail) {
          expect(
            find.text(
              'Foods were moved to Uncategorized, but the category remains. You can retry.',
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Delete category'),
                )
                .onPressed,
            isNotNull,
          );
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Food log'), findsOneWidget);
      },
    );
  }

  testWidgets('category deletion fits a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await store.addFoodCategory(
      FoodCategory(
        id: 'long',
        date: selectedDate,
        name: 'A very long meal category name for dinner',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: _DiaryHarness(store: store, selectedDate: selectedDate),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byTooltip(
        'Delete category A very long meal category name for dinner',
      ),
    );
    await tester.tap(
      find.byTooltip(
        'Delete category A very long meal category name for dinner',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No food or nutrition'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('category save failure is visible inside the diary dialog', (
    tester,
  ) async {
    final failingBox = _FailingDiaryBox();
    final failingStore = LocalMacroStore(failingBox);
    await failingStore.ensureFoodCategoriesForDay(selectedDate);
    failingBox.failWrites = true;
    await tester.pumpWidget(
      MaterialApp(
        home: _DiaryHarness(store: failingStore, selectedDate: selectedDate),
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
      'Late snack',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not create category. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('back cannot hide a pending deletion failure', (tester) async {
    final box = _PendingDeleteBox();
    final local = LocalMacroStore(box);
    await local.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: selectedDate,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    box.delay = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      _DiaryHarness(store: local, selectedDate: selectedDate),
                ),
              ),
              child: const Text('Open diary'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open diary'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Food log'), findsOneWidget);
    box.gate.completeError(StateError('disk error'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not delete food'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
  });

  testWidgets('failed food deletion is reported and the entry remains', (
    tester,
  ) async {
    final box = _FailingDeleteBox();
    final local = LocalMacroStore(box);
    await local.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: selectedDate,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    box.failWrites = true;
    await tester.pumpWidget(
      MaterialApp(
        home: _DiaryHarness(store: local, selectedDate: selectedDate),
      ),
    );
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not delete food'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(local.listFoodEntries(), hasLength(1));
  });

  testWidgets('diary dialog cannot close while food is saving', (tester) async {
    final delayed = _DelayedDiaryBox();
    await tester.pumpWidget(
      MaterialApp(
        home: _DiaryHarness(
          store: LocalMacroStore(delayed),
          selectedDate: selectedDate,
        ),
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Egg');
    await tester.enterText(find.byKey(const Key('calories-field')), '90');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    delayed.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Egg'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsNothing);
  });

  testWidgets('diary food save reports asynchronous storage failure', (
    tester,
  ) async {
    final failingBox = _FailingDiaryBox();
    final failingStore = LocalMacroStore(failingBox);
    await failingStore.ensureFoodCategoriesForDay(selectedDate);
    failingBox.failWrites = true;
    await tester.pumpWidget(
      MaterialApp(
        home: _DiaryHarness(store: failingStore, selectedDate: selectedDate),
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Egg');
    await tester.enterText(find.byKey(const Key('calories-field')), '90');
    await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save food'), findsOneWidget);
    expect(find.byKey(const Key('food-name-field')), findsOneWidget);
  });

  testWidgets('a created category is visible after cancelling the food form', (
    tester,
  ) async {
    await pumpDiary(tester);
    await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
    await tester.tap(find.byKey(const Key('home-food-log-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual entry'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Morning Snack',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Morning Snack'), findsOneWidget);
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'previous day reaches the prior calendar day across daylight saving',
    (tester) async {
      await store.addFoodCategory(
        FoodCategory(
          id: 'dst-category',
          date: DateTime(2026, 3, 8),
          name: 'DST day',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: _DiaryHarness(store: store, selectedDate: DateTime(2026, 3, 9)),
        ),
      );
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('DST day'), findsOneWidget);
    },
  );

  testWidgets('moves an existing food between that day categories', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 14);
    await store.addFoodCategory(
      FoodCategory(id: 'morning', date: day, name: 'Morning Snack'),
    );
    await store.addFoodCategory(
      FoodCategory(id: 'lunch', date: day, name: 'Lunch'),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
        categoryId: 'morning',
      ),
    );
    await pumpDiary(tester);
    await tester.ensureVisible(find.byKey(const Key('edit-food-apple')));
    await tester.tap(find.byKey(const Key('edit-food-apple')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lunch').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save changes'),
      180,
      scrollable: find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries().single.categoryId, 'lunch');
    expect(
      find.descendant(
        of: find.byKey(const Key('food-category-group-lunch')),
        matching: find.text('Apple'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('groups foods under only the selected day categories', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 14);
    await store.addFoodCategory(
      FoodCategory(id: 'breakfast', date: day, name: 'Breakfast'),
    );
    await store.addFoodCategory(
      FoodCategory(id: 'pregame', date: day, name: 'Pregame Snack'),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'eggs',
        date: day,
        name: 'Eggs',
        nutrition: const NutritionValues(calories: 90),
        categoryId: 'breakfast',
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'banana',
        date: day,
        name: 'Banana',
        nutrition: const NutritionValues(calories: 80),
        categoryId: 'pregame',
      ),
    );
    store.addFoodEntry(
      FoodLogEntry(
        id: 'juice',
        date: day,
        name: 'Juice',
        nutrition: const NutritionValues(calories: 60),
      ),
    );
    await pumpDiary(tester);
    await tester.pump();
    final breakfast = find.byKey(const Key('food-category-group-breakfast'));
    expect(
      find.descendant(of: breakfast, matching: find.text('Breakfast')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfast, matching: find.text('Eggs')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfast, matching: find.text('Banana')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('food-category-group-pregame')),
        matching: find.text('Banana'),
      ),
      findsOneWidget,
    );
    expect(find.text('Uncategorized'), findsOneWidget);
    await tester.tap(find.byTooltip('Next day'));
    await tester.pumpAndSettle();
    expect(find.text('Breakfast'), findsOneWidget);
    expect(
      find.byKey(const Key('food-category-group-breakfast')),
      findsNothing,
    );
    expect(find.text('Eggs'), findsNothing);
    expect(find.text('Pregame Snack'), findsNothing);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(find.text('Breakfast'), findsOneWidget);
    expect(find.text('Eggs'), findsOneWidget);
  });

  testWidgets(
    'adds and edits foods on the selected date without losing unknowns',
    (tester) async {
      await pumpDiary(tester);
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Toast');
      await tester.enterText(find.byKey(const Key('calories-field')), '110');
      await tester.enterText(find.byKey(const Key('fiber-field')), '0');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();

      final added = store.listFoodEntries().single;
      expect(added.date, DateTime(2026, 3, 14));
      expect(added.nutrition.fiberG, 0);
      expect(added.nutrition.proteinG, isNull);

      await tester.ensureVisible(find.byKey(Key('edit-food-${added.id}')));

      await tester.tap(find.byKey(Key('edit-food-${added.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Toast and jam',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final updated = store.listFoodEntries().single;
      expect(updated.id, added.id);
      expect(updated.date, DateTime(2026, 3, 14));
      expect(updated.name, 'Toast and jam');
      expect(updated.nutrition.fiberG, 0);
      expect(updated.nutrition.proteinG, isNull);
    },
  );

  testWidgets('deletes a food only after confirmation', (tester) async {
    store.addFoodEntry(
      FoodLogEntry(
        id: 'delete-me',
        date: DateTime(2026, 3, 14),
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    await pumpDiary(tester);

    await tester.ensureVisible(find.byKey(const Key('delete-food-delete-me')));

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    expect(find.text('Delete Apple from this day?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), hasLength(1));

    await tester.ensureVisible(find.byKey(const Key('delete-food-delete-me')));

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'adds and edits foods on the selected date without losing unknowns',
    (tester) async {
      await pumpDiary(tester);
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Toast');
      await tester.enterText(find.byKey(const Key('calories-field')), '110');
      await tester.enterText(find.byKey(const Key('fiber-field')), '0');
      await tester.tap(find.widgetWithText(FilledButton, 'Add food'));
      await tester.pumpAndSettle();

      final added = store.listFoodEntries().single;
      expect(added.date, DateTime(2026, 3, 14));
      expect(added.nutrition.fiberG, 0);
      expect(added.nutrition.proteinG, isNull);

      await tester.ensureVisible(find.byKey(Key('edit-food-${added.id}')));

      await tester.tap(find.byKey(Key('edit-food-${added.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Toast and jam',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final updated = store.listFoodEntries().single;
      expect(updated.id, added.id);
      expect(updated.date, DateTime(2026, 3, 14));
      expect(updated.name, 'Toast and jam');
      expect(updated.nutrition.fiberG, 0);
      expect(updated.nutrition.proteinG, isNull);
    },
  );

  testWidgets('deletes a food only after confirmation', (tester) async {
    store.addFoodEntry(
      FoodLogEntry(
        id: 'delete-me',
        date: DateTime(2026, 3, 14),
        name: 'Apple',
        nutrition: const NutritionValues(calories: 95),
      ),
    );
    await pumpDiary(tester);

    await tester.ensureVisible(find.byKey(const Key('delete-food-delete-me')));

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    expect(find.text('Delete Apple from this day?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), hasLength(1));

    await tester.ensureVisible(find.byKey(const Key('delete-food-delete-me')));

    await tester.tap(find.byKey(const Key('delete-food-delete-me')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
  });

  testWidgets(
    'updates the displayed day when the caller changes selectedDate',
    (tester) async {
      store.addFoodEntry(
        FoodLogEntry(
          id: 'tomorrow',
          date: DateTime(2026, 3, 15),
          name: 'Tomorrow meal',
          nutrition: const NutritionValues(calories: 200),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FoodDiaryScreen(store: store, selectedDate: selectedDate),
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FoodDiaryScreen(
              store: store,
              selectedDate: DateTime(2026, 3, 15),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tomorrow meal'), findsOneWidget);
      expect(find.text('No foods logged for this day.'), findsNothing);
    },
  );

  testWidgets(
    'shows only selected-day foods and distinguishes zero from unknown',
    (tester) async {
      store.addFoodEntry(
        FoodLogEntry(
          id: 'today',
          date: DateTime(2026, 3, 14),
          name: 'Lunch',
          nutrition: const NutritionValues(
            calories: 420,
            proteinG: 0,
            fiberG: null,
          ),
        ),
      );
      store.addFoodEntry(
        FoodLogEntry(
          id: 'other-day',
          date: DateTime(2026, 3, 13),
          name: 'Yesterday snack',
          nutrition: const NutritionValues(calories: 80),
        ),
      );

      await pumpDiary(tester);

      expect(find.text('Food log'), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Yesterday snack'), findsNothing);
      expect(find.textContaining('Protein 0 g'), findsOneWidget);
      expect(find.textContaining('Fiber'), findsNothing);
    },
  );
}

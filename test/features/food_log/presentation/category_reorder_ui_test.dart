import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';

class _Box implements Box<String> {
  final items = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      items[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async => items[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GuardBox extends _Box {
  bool delay = false;
  bool failAfter = false;
  bool unreadable = false;
  int foodWrites = 0;
  final gate = Completer<void>();
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (unreadable && key == 'foodCategoriesState') {
      throw StateError('unreadable');
    }
    return super.get(key, defaultValue: defaultValue);
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (key == 'foodEntries') foodWrites++;
    if (delay && key == 'foodCategoriesState') {
      items[key] = value;
      await gate.future;
      if (failAfter) {
        unreadable = true;
        throw StateError('committed then failed');
      }
      return;
    }
    await super.put(key, value);
  }
}

class _OptimisticBox extends _Box {
  bool delay = false;
  bool fail = false;
  int writes = 0;
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (delay && key == 'foodCategoriesState') {
      writes++;
      final before = items[key];
      items[key] = value;
      await gate.future;
      if (fail) {
        if (before == null) {
          items.remove(key);
        } else {
          items[key] = before;
        }
        throw StateError('rolled back');
      }
      return;
    }
    await super.put(key, value);
  }
}

class _PendingBox extends _Box {
  bool delay = false;
  final gate = Completer<void>();
  @override
  Future<void> put(dynamic key, String value) async {
    if (delay && key == 'foodCategoriesState') await gate.future;
    await super.put(key, value);
  }
}

class _UncertainBox extends _Box {
  bool failAfterWrite = false;
  bool unreadable = false;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (unreadable && key == 'foodCategoriesState') {
      throw StateError('unreadable');
    }
    return super.get(key, defaultValue: defaultValue);
  }

  @override
  Future<void> put(dynamic key, String value) async {
    await super.put(key, value);
    if (failAfterWrite && key == 'foodCategoriesState') {
      unreadable = true;
      throw StateError('committed then failed');
    }
  }
}

Future<void> moveCategory(
  WidgetTester tester,
  String name,
  String direction, {
  Finder? scope,
}) async {
  final semantics = find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == 'Reorder $name',
  );
  final target = scope == null
      ? semantics
      : find.descendant(of: scope, matching: semantics);
  await tester.ensureVisible(target);
  final node = tester.widget<Semantics>(target);
  final entry = node.properties.customSemanticsActions!.entries.singleWhere(
    (e) => e.key.label == 'Move $name $direction',
  );
  entry.value();
  await tester.pump();
}

void main() {
  setUpAll(() async {
    var dir = File(Platform.resolvedExecutable).parent;
    while (!File(
          '${dir.path}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
        ).existsSync() &&
        dir.parent.path != dir.path) {
      dir = dir.parent;
    }
    final font = File(
      '${dir.path}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    );
    final loader = FontLoader(
      'HeaderRoboto',
    )..addFont(font.readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
  });
  testWidgets('320px category header keeps label and actions on one line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalMacroStore(_Box());
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          textTheme: ThemeData().textTheme.apply(fontFamily: 'HeaderRoboto'),
        ),
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    for (final name in ['Breakfast', 'Dinner']) {
      final label = find.text(name);
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      final rects = [
        label,
        find.byTooltip('Drag to reorder $name'),
        find.byTooltip('Rename category $name'),
        find.byTooltip('Delete category $name'),
      ].map(tester.getRect).toList();
      for (final r in rects.skip(1)) {
        expect(
          (r.center.dy - rects.first.center.dy).abs(),
          lessThan(2),
          reason: '$name controls must share one line',
        );
      }
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(
            rects[i].overlaps(rects[j]),
            isFalse,
            reason: '$name controls overlap',
          );
        }
      }
      expect(rects.first.height, lessThan(30));
    }
    expect(tester.takeException(), isNull);
  });
  for (final scale in [1.3, 2.0]) {
    testWidgets(
      '320px long category label wraps without clipped actions at $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = LocalMacroStore(_Box());
        final day = DateTime(2026, 3, 14);
        const name = 'A long custom category for evening snacks';
        await store.ensureFoodCategoriesForDay(day);
        await store.addFoodCategory(
          FoodCategory(id: 'long-header', date: day, name: name),
        );
        final theme = ThemeData();
        await tester.pumpWidget(
          MaterialApp(
            theme: theme.copyWith(
              textTheme: theme.textTheme.apply(fontFamily: 'HeaderRoboto'),
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: HomeScreen(store: store, initialDate: day),
          ),
        );
        await tester.pumpAndSettle();
        final label = find.text(name);
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        final paragraph = tester.renderObject<RenderParagraph>(label);
        final lines = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: name.length),
        );
        expect(lines.length, greaterThan(1));
        expect(paragraph.didExceedMaxLines, isFalse);
        for (final box in lines) {
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(paragraph.size.width + 0.1));
          expect(box.bottom, lessThanOrEqualTo(paragraph.size.height + 0.1));
        }
        final actions = [
          find.byTooltip('Drag to reorder $name'),
          find.byTooltip('Rename category $name'),
          find.byTooltip('Delete category $name'),
        ].map(tester.getRect).toList();
        for (final r in actions) {
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(320));
          expect(r.top, greaterThanOrEqualTo(tester.getRect(label).bottom));
          expect((r.center.dy - actions.first.center.dy).abs(), lessThan(2));
          expect(r.width, greaterThanOrEqualTo(48));
        }
        for (var i = 1; i < actions.length; i++) {
          expect(actions[i - 1].overlaps(actions[i]), isFalse);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets("compact category controls have no reorder menu", (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalMacroStore(_Box());
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip("Move category Lunch"), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byTooltip("Drag to reorder Lunch"), findsOneWidget);
    expect(find.byTooltip("Rename category Lunch"), findsOneWidget);
    expect(find.byTooltip("Delete category Lunch"), findsOneWidget);
  });

  testWidgets('compact accessible actions move a category up and down', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = LocalMacroStore(_Box());
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final original = store.listFoodCategories(day).map((c) => c.id).toList();
    final semanticsHandle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    final semantics = find.bySemanticsLabel('Reorder Lunch');
    expect(semantics, findsOneWidget);
    expect(
      tester
          .getSemantics(semantics)
          .getSemanticsData()
          .customSemanticsActionIds,
      isNotEmpty,
    );
    final node = tester.getSemantics(semantics);
    final action = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Move Lunch up'),
    );
    node.owner!.performAction(node.id, SemanticsAction.customAction, action);
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).map((c) => c.id), [
      original[1],
      original[0],
      original[2],
    ]);
    await moveCategory(tester, 'Lunch', 'down');
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).map((c) => c.id), original);
    semanticsHandle.dispose();
  });

  testWidgets('covered Home defers blocked food confirmation feedback', (
    tester,
  ) async {
    final box = _GuardBox();
    final store = LocalMacroStore(box);
    final other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 12.8),
      ),
    );
    box.foodWrites = 0;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    box.delay = true;
    final reorder = other.reorderFoodCategories(day, ids, [
      ids[1],
      ids[0],
      ids[2],
    ]);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Cover')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cover'), findsOneWidget);
    expect(find.textContaining('Food was not deleted'), findsNothing);
    expect(box.foodWrites, 0);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('Food was not deleted'), findsOneWidget);
    expect(store.listFoodEntries().single.id, 'apple');
    box.gate.complete();
    await reorder;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'stale food confirmation requires verification after uncertain reorder',
    (tester) async {
      final box = _GuardBox()..failAfter = true;
      final store = LocalMacroStore(box);
      final other = LocalMacroStore(box);
      final day = DateTime(2026, 3, 14);
      await store.ensureFoodCategoriesForDay(day);
      final ids = store.listFoodCategories(day).map((c) => c.id).toList();
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: day,
          name: 'Apple',
          categoryId: ids.first,
          nutrition: const NutritionValues(calories: 12.8),
        ),
      );
      box.foodWrites = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Delete Apple'));
      await tester.tap(find.byTooltip('Delete Apple'));
      await tester.pumpAndSettle();
      box.delay = true;
      final reorder = other
          .reorderFoodCategories(day, ids, [ids[1], ids[0], ids[2]])
          .then<void>((_) {}, onError: (Object _) {});
      box.gate.complete();
      await reorder;
      await tester.pump();
      expect(
        store.categoryReorderStatus.value,
        CategoryReorderStatus.uncertain,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(box.foodWrites, 0);
      expect(store.listFoodEntries().single.id, 'apple');
      expect(find.textContaining('Food was not deleted'), findsOneWidget);
      box.unreadable = false;
      await tester.ensureVisible(find.text('Retry verification'));
      await tester.tap(find.text('Retry verification'));
      await tester.pumpAndSettle();
      expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
      await tester.ensureVisible(find.byTooltip('Delete Apple'));
      await tester.tap(find.byTooltip('Delete Apple'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(store.listFoodEntries(), isEmpty);
      expect(box.foodWrites, 1);
    },
  );

  testWidgets('selected day change invalidates open food confirmation', (
    tester,
  ) async {
    final box = _GuardBox();
    final store = LocalMacroStore(box);
    final other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    await store.ensureFoodCategoriesForDay(DateTime(2026, 3, 15));
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 12.8),
      ),
    );
    box.foodWrites = 0;
    var selected = day;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Scaffold(
              body: SingleChildScrollView(
                child: FoodDiaryScreen(store: store, selectedDate: selected),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    box.delay = true;
    final reorder = other.reorderFoodCategories(day, ids, [
      ids[1],
      ids[0],
      ids[2],
    ]);
    await tester.pump();
    update(() => selected = DateTime(2026, 3, 15));
    await tester.pump();
    box.gate.complete();
    await reorder;
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(box.foodWrites, 0);
    expect(store.listFoodEntries().single.id, 'apple');
    expect(find.textContaining('selected day changed'), findsOneWidget);
    expect(find.text('Apple'), findsNothing);
  });

  testWidgets('disposed diary ignores stale food confirmation', (tester) async {
    final box = _GuardBox();
    final store = LocalMacroStore(box);
    final other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        nutrition: const NutritionValues(calories: 12.8),
      ),
    );
    box.foodWrites = 0;
    var visible = true;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Scaffold(
              body: visible
                  ? SingleChildScrollView(
                      child: FoodDiaryScreen(store: store, selectedDate: day),
                    )
                  : const Text('Replaced'),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    box.delay = true;
    final reorder = other.reorderFoodCategories(day, ids, [
      ids[1],
      ids[0],
      ids[2],
    ]);
    await tester.pump();
    update(() => visible = false);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(box.foodWrites, 0);
    expect(store.listFoodEntries().single.id, 'apple');
    expect(find.text('Replaced'), findsOneWidget);
    box.gate.complete();
    await reorder;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale food confirmation waits for pending category reorder', (
    tester,
  ) async {
    final box = _GuardBox();
    final store = LocalMacroStore(box);
    final other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'apple',
        date: day,
        name: 'Apple',
        categoryId: ids.first,
        nutrition: const NutritionValues(calories: 12.8),
      ),
    );
    box.foodWrites = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    box.delay = true;
    final reorder = other.reorderFoodCategories(day, ids, [
      ids[1],
      ids[0],
      ids[2],
    ]);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(box.foodWrites, 0);
    expect(store.listFoodEntries().single.id, 'apple');
    expect(find.textContaining('Food was not deleted'), findsOneWidget);
    box.gate.complete();
    await reorder;
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Delete Apple'));
    await tester.tap(find.byTooltip('Delete Apple'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
    expect(box.foodWrites, 1);
  });

  testWidgets('covered Home defers reorder failure until return', (
    tester,
  ) async {
    final box = _OptimisticBox()..fail = true;
    final store = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final before = store.listFoodCategories(day).map((c) => c.id).toList();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    box.delay = true;
    await moveCategory(tester, 'Lunch', 'up');
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Cover')),
      ),
    );
    await tester.pumpAndSettle();
    box.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Cover'), findsOneWidget);
    expect(
      find.textContaining('Category reorder encountered an error'),
      findsNothing,
    );
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Category reorder encountered an error'),
      findsOneWidget,
    );
    expect(store.listFoodCategories(day).map((c) => c.id), before);
    expect(box.writes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'day navigation during optimistic reorder never leaks categories or repeats writes',
    (tester) async {
      final box = _OptimisticBox();
      final store = LocalMacroStore(box);
      final day = DateTime(2026, 3, 14);
      final next = DateTime(2026, 3, 15);
      await store.ensureFoodCategoriesForDay(day);
      await store.ensureFoodCategoriesForDay(next);
      await store.addFoodCategory(
        FoodCategory(id: 'today-only', date: day, name: 'Today only'),
      );
      await store.addFoodCategory(
        FoodCategory(id: 'next-only', date: next, name: 'Tomorrow only'),
      );
      final beforeNext = store
          .listFoodCategories(next)
          .map((c) => c.id)
          .toList();
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pumpAndSettle();
      box.delay = true;
      await moveCategory(tester, 'Lunch', 'up');
      expect(store.categoryReorderStatus.value, CategoryReorderStatus.pending);
      expect(box.writes, 1);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pump();
      expect(find.text('Today only'), findsNothing);
      box.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Tomorrow only'), findsOneWidget);
      expect(find.text('Today only'), findsNothing);
      expect(store.listFoodCategories(next).map((c) => c.id), beforeNext);
      expect(box.writes, 1);
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pumpAndSettle();
      expect(find.text('Today only'), findsOneWidget);
      expect(find.text('Tomorrow only'), findsNothing);
      expect(store.listFoodCategories(day).first.name, 'Lunch');
    },
  );

  for (final fail in [false, true]) {
    testWidgets(
      'Back disposes Home safely during ${fail ? 'rollback' : 'commit'} of reorder',
      (tester) async {
        final box = _OptimisticBox()..fail = fail;
        final store = LocalMacroStore(box);
        final day = DateTime(2026, 3, 14);
        await store.ensureFoodCategoriesForDay(day);
        final before = store.listFoodCategories(day).map((c) => c.id).toList();
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            home: const Scaffold(body: Text('Root')),
          ),
        );
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => HomeScreen(store: store, initialDate: day),
          ),
        );
        await tester.pumpAndSettle();
        box.delay = true;
        await moveCategory(tester, 'Lunch', 'up');
        expect(
          store.categoryReorderStatus.value,
          CategoryReorderStatus.pending,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Root'), findsOneWidget);
        box.gate.complete();
        await tester.pumpAndSettle();
        expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
        expect(
          store.listFoodCategories(day).map((c) => c.id),
          fail ? before : [before[1], before[0], before[2]],
        );
        expect(box.writes, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('changing Home day cancels an active category drag', (
    tester,
  ) async {
    final store = LocalMacroStore(_Box());
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final original = store.listFoodCategories(day).map((c) => c.id).toList();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    final handle = find.byTooltip('Drag to reorder Breakfast');
    await tester.ensureVisible(handle);
    final drag = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 600));
    await drag.moveTo(const Offset(200, 400));
    await tester.pump();
    await tester.tap(find.byTooltip('Next day'));
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).map((c) => c.id), original);
    expect(tester.takeException(), isNull);
  });
  testWidgets('diary observes another wrapper reorder pending and completion', (
    tester,
  ) async {
    final box = _PendingBox();
    final store = LocalMacroStore(box);
    final other = LocalMacroStore(box);
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    box.delay = true;
    final future = other.reorderFoodCategories(day, ids, [
      ids[1],
      ids[0],
      ids[2],
    ]);
    await tester.pump();
    expect(store.categoryReorderStatus.value, CategoryReorderStatus.pending);
    final drag = find.byWidgetPredicate(
      (w) => w is LongPressDraggable<String> && w.data == ids[1],
    );
    expect(
      tester.widget<LongPressDraggable<String>>(drag).maxSimultaneousDrags,
      0,
    );
    box.gate.complete();
    await future;
    await tester.pumpAndSettle();
    expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
    expect(store.listFoodCategories(day).first.name, 'Lunch');
    expect(
      tester.widget<LongPressDraggable<String>>(drag).maxSimultaneousDrags,
      1,
    );
  });
  for (final scale in [1.3, 2.0]) {
    testWidgets(
      'drag auto-scrolls Home across offscreen food groups at $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final box = _Box();
        final store = LocalMacroStore(box);
        final day = DateTime(2026, 3, 14);
        await store.ensureFoodCategoriesForDay(day);
        for (var i = 0; i < 5; i++) {
          await store.addFoodCategory(
            FoodCategory(id: 'meal-$i', date: day, name: 'Extra meal $i'),
          );
        }
        final original = store.listFoodCategories(day);
        for (var i = 0; i < original.length; i++) {
          await store.addFoodEntry(
            FoodLogEntry(
              id: 'food-$i',
              date: day,
              name: 'Food $i',
              categoryId: original[i].id,
              nutrition: NutritionValues(calories: 12.8 + i),
            ),
          );
        }
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: HomeScreen(store: store, initialDate: day),
          ),
        );
        await tester.pumpAndSettle();
        final handle = find.byTooltip('Drag to reorder Breakfast');
        await tester.ensureVisible(handle);
        await tester.pumpAndSettle();
        final outer = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        final before = outer.position.pixels;
        final gesture = await tester.startGesture(tester.getCenter(handle));
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(const Offset(160, 620));
        for (var i = 0; i < 500; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(outer.position.pixels, greaterThan(before + 150));
        await gesture.up();
        await tester.pumpAndSettle();
        final reordered = store.listFoodCategories(day);
        expect(
          reordered.indexWhere((c) => c.id == original.first.id),
          original.length - 1,
        );
        final stoppedAt = outer.position.pixels;
        await tester.pump(const Duration(milliseconds: 300));
        expect(outer.position.pixels, stoppedAt);
        await tester.ensureVisible(handle);
        await tester.pumpAndSettle();
        final beforeUp = outer.position.pixels;
        final up = await tester.startGesture(tester.getCenter(handle));
        await tester.pump(const Duration(milliseconds: 600));
        final viewport =
            RenderAbstractViewport.maybeOf(tester.renderObject(handle))
                as RenderBox;
        final top = viewport.localToGlobal(Offset.zero).dy;
        await up.moveTo(Offset(160, top + 8));
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(outer.position.pixels, lessThan(beforeUp - 100));
        await up.up();
        await tester.pumpAndSettle();
        final afterUp = store.listFoodCategories(day);
        expect(
          afterUp.indexWhere((c) => c.id == original.first.id),
          lessThan(reordered.indexWhere((c) => c.id == original.first.id)),
        );
        await tester.ensureVisible(handle);
        await tester.pumpAndSettle();
        final canceled = await tester.startGesture(tester.getCenter(handle));
        await tester.pump(const Duration(milliseconds: 600));
        await canceled.moveTo(const Offset(160, 620));
        await tester.pump(const Duration(milliseconds: 200));
        await canceled.cancel();
        await tester.pumpAndSettle();
        expect(
          store.listFoodCategories(day).map((c) => c.id),
          afterUp.map((c) => c.id),
        );
        final afterCancel = outer.position.pixels;
        await tester.pump(const Duration(milliseconds: 300));
        expect(outer.position.pixels, afterCancel);
        expect(store.listFoodEntries(), hasLength(original.length));
        for (var i = 0; i < original.length; i++) {
          final food = store.listFoodEntries().singleWhere(
            (e) => e.id == 'food-$i',
          );
          expect(food.categoryId, original[i].id);
          expect(food.nutrition.calories, 12.8 + i);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Home reorder persists with food precision after Hive reopen', (
    tester,
  ) async {
    late Directory dir;
    late Box<String> box;
    late LocalMacroStore store;
    final day = DateTime(2026, 3, 14);
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('diary-reorder-');
      Hive.init(dir.path);
      box = await Hive.openBox<String>('diary');
      store = LocalMacroStore(box);
      await store.ensureFoodCategoriesForDay(day);
      final lunch = store.listFoodCategories(day)[1];
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: day,
          name: 'Apple',
          categoryId: lunch.id,
          nutrition: const NutritionValues(calories: 12.8, proteinG: 0.2),
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    final handle = find.byTooltip('Drag to reorder Lunch');
    final target = find.byTooltip('Drag to reorder Breakfast');
    await tester.ensureVisible(target);
    await tester.ensureVisible(handle);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(target) - const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(() async {
      await gesture.up();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await box.close();
      box = await Hive.openBox<String>('diary');
      final reopened = LocalMacroStore(box);
      expect(reopened.listFoodCategories(day).first.name, 'Lunch');
      expect(reopened.listFoodEntries().single.nutrition.calories, 12.8);
      expect(
        reopened.listFoodEntries().single.categoryId,
        reopened.listFoodCategories(day).first.id,
      );
      await box.close();
      await dir.delete(recursive: true);
    });
  });

  testWidgets(
    'other diary wrapper refreshes while next day remains independent',
    (tester) async {
      final box = _Box();
      final first = LocalMacroStore(box);
      final second = LocalMacroStore(box);
      final day = DateTime(2026, 3, 14);
      final tomorrow = DateTime(2026, 3, 15);
      await first.ensureFoodCategoriesForDay(day);
      await first.ensureFoodCategoriesForDay(tomorrow);
      final tomorrowIds = first
          .listFoodCategories(tomorrow)
          .map((c) => c.id)
          .toList();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('first-diary'),
                    child: FoodDiaryScreen(store: first, selectedDate: day),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('second-diary'),
                    child: FoodDiaryScreen(store: second, selectedDate: day),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await moveCategory(
        tester,
        'Lunch',
        'up',
        scope: find.byKey(const Key('first-diary')),
      );
      await tester.pumpAndSettle();
      final secondView = find.byKey(const Key('second-diary'));
      final lunch = find.descendant(
        of: secondView,
        matching: find.text('Lunch'),
      );
      final breakfast = find.descendant(
        of: secondView,
        matching: find.text('Breakfast'),
      );
      expect(
        tester.getTopLeft(lunch).dy,
        lessThan(tester.getTopLeft(breakfast).dy),
      );
      expect(first.listFoodCategories(tomorrow).map((c) => c.id), tomorrowIds);
    },
  );

  for (final scale in [1.3, 2.0]) {
    testWidgets('Home category controls remain usable at 320 and $scale text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = LocalMacroStore(_Box());
      final day = DateTime(2026, 3, 14);
      await store.ensureFoodCategoriesForDay(day);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pumpAndSettle();
      await moveCategory(tester, 'Lunch', 'up');
      await tester.pumpAndSettle();
      expect(store.listFoodCategories(day).first.name, 'Lunch');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'unreadable committed reorder blocks changes until verification',
    (tester) async {
      final box = _UncertainBox();
      final store = LocalMacroStore(box);
      final day = DateTime(2026, 3, 14);
      await store.ensureFoodCategoriesForDay(day);
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pumpAndSettle();
      box.failAfterWrite = true;
      await moveCategory(tester, 'Lunch', 'up');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not verify category order'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<LongPressDraggable<String>>(
              find
                  .ancestor(
                    of: find.byTooltip('Drag to reorder Lunch'),
                    matching: find.byType(LongPressDraggable<String>),
                  )
                  .first,
            )
            .maxSimultaneousDrags,
        0,
      );
      box.unreadable = false;
      box.failAfterWrite = false;
      await tester.ensureVisible(find.text('Retry verification'));
      await tester.tap(find.text('Retry verification'));
      await tester.pumpAndSettle();
      expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
      expect(find.textContaining('Category order verified'), findsOneWidget);
      expect(store.listFoodCategories(day).first.name, 'Lunch');
    },
  );
  testWidgets('drag handle reorders whole sections on Home', (tester) async {
    final store = LocalMacroStore(_Box());
    final day = DateTime(2026, 3, 14);
    await store.ensureFoodCategoriesForDay(day);
    final ids = store.listFoodCategories(day).map((c) => c.id).toList();
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, initialDate: day),
      ),
    );
    await tester.pumpAndSettle();
    final handle = find.byTooltip('Drag to reorder Breakfast');
    final target = find.byTooltip('Drag to reorder Lunch');
    await tester.ensureVisible(target);
    await tester.ensureVisible(handle);
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(target) + const Offset(0, 50));
    await tester.pump(const Duration(seconds: 1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.listFoodCategories(day).map((c) => c.id), [
      ids[1],
      ids[0],
      ids[2],
    ]);
  });

  testWidgets(
    'Home moves a category with its foods without changing nutrition',
    (tester) async {
      final store = LocalMacroStore(_Box());
      final day = DateTime(2026, 3, 14);
      await store.ensureFoodCategoriesForDay(day);
      final original = store.listFoodCategories(day);
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: day,
          name: 'Apple',
          categoryId: original[1].id,
          nutrition: const NutritionValues(calories: 12.8, proteinG: 0.2),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(store: store, initialDate: day),
        ),
      );
      await tester.pumpAndSettle();
      await moveCategory(tester, 'Lunch', 'up');
      await tester.pumpAndSettle();
      expect(store.listFoodCategories(day).map((c) => c.id), [
        original[1].id,
        original[0].id,
        original[2].id,
      ]);
      expect(
        find.descendant(
          of: find.byKey(Key('food-category-group-${original[1].id}')),
          matching: find.text('Apple'),
        ),
        findsOneWidget,
      );
      expect(store.listFoodEntries().single.nutrition.calories, 12.8);
      expect(find.text('Calories 12 kcal'), findsOneWidget);
      expect(find.text('Protein <1 g'), findsOneWidget);
    },
  );
}

import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';

void main() {
  test(
    'first visit creates defaults once and deletion survives reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('category-data-');
      Hive.init(dir.path);
      var box = await Hive.openBox<String>('category-data');
      final dynamic store = LocalMacroStore(box);
      final day = DateTime(2024, 2, 29);
      try {
        await store.ensureFoodCategoriesForDay(day);
        expect(store.listFoodCategories(day).map((dynamic c) => c.name), [
          'Breakfast',
          'Lunch',
          'Dinner',
        ]);
        final categories = store.listFoodCategories(day) as List;
        for (final c in categories) {
          await store.deleteFoodCategory(day, c.id);
        }
        await box.close();
        box = await Hive.openBox<String>('category-data');
        final dynamic reopened = LocalMacroStore(box);
        await reopened.ensureFoodCategoriesForDay(day);
        expect(reopened.listFoodCategories(day), isEmpty);
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('category-data');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'migrates raw legacy, keeps food reference and adds only missing names',
    () async {
      final dir = await Directory.systemTemp.createTemp('category-migrate-');
      Hive.init(dir.path);
      var box = await Hive.openBox<String>('category-migrate');
      final legacy = jsonEncode([
        {
          'id': 'old',
          'date': '2024-02-29',
          'name': ' bReAkFaSt ',
          'extra': {'a': 7},
        },
        {'id': 'custom', 'date': '2024-02-29', 'name': 'Snack'},
        {'id': 'other', 'date': '2024-03-01', 'name': 'Other'},
      ]);
      try {
        await box.put('foodCategories', legacy);
        final store = LocalMacroStore(box);
        expect(store.listFoodCategories(DateTime(2024, 2, 29)), hasLength(2));
        expect(box.get('foodCategoriesState'), isNull);
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'food',
            date: DateTime(2024, 2, 29),
            name: 'Egg',
            categoryId: 'old',
            nutrition: const NutritionValues(calories: 2),
          ),
        );
        await store.ensureFoodCategoriesForDay(DateTime(2024, 2, 29));
        await store.renameFoodCategory(
          DateTime(2024, 2, 29),
          'old',
          ' Morning ',
        );
        await box.close();
        box = await Hive.openBox<String>('category-migrate');
        final reopened = LocalMacroStore(box);
        expect(
          reopened.listFoodCategories(DateTime(2024, 2, 29)).map((c) => c.name),
          ['Morning', 'Snack', 'Lunch', 'Dinner'],
        );
        expect(reopened.listFoodEntries().single.categoryId, 'old');
        expect(box.get('foodCategories'), legacy);
        final raw = jsonDecode(box.get('foodCategoriesState')!) as Map;
        expect(raw['records'][0]['extra'], {'a': 7});
        await reopened.ensureFoodCategoriesForDay(DateTime(2024, 3, 1));
        expect(reopened.listFoodCategories(DateTime(2024, 3, 1)).length, 4);
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('category-migrate');
        await dir.delete(recursive: true);
      }
    },
  );

  test('date boundaries, uniqueness and rename validation', () async {
    final fake = _MemoryBox();
    final store = LocalMacroStore(fake);
    final days = [
      DateTime(2024, 2, 29),
      DateTime(2024, 3, 1),
      DateTime(2026, 3, 8),
      DateTime(2026, 3, 9),
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 2),
    ];
    for (final day in days) {
      await store.ensureFoodCategoriesForDay(day);
    }
    final ids = [
      for (final day in days) ...store.listFoodCategories(day).map((c) => c.id),
    ];
    expect(ids.toSet().length, ids.length);
    final first = store.listFoodCategories(days.first).first;
    expect(
      () => store.renameFoodCategory(days.first, first.id, '  '),
      throwsArgumentError,
    );
    expect(
      () => store.renameFoodCategory(days.first, first.id, ' LUNCH '),
      throwsStateError,
    );
    expect(
      () => store.renameFoodCategory(days[1], first.id, 'Else'),
      throwsStateError,
    );
    expect(
      () => store.addFoodCategory(
        FoodCategory(id: 'new', date: days.first, name: ' breakfast '),
      ),
      throwsStateError,
    );
    await store.renameFoodCategory(days.first, first.id, ' breakfast ');
    expect(store.listFoodCategories(days.first).first.name, 'breakfast');
  });

  test('invalid or newer state fails closed without touching backup', () async {
    final fake = _MemoryBox();
    fake.data['foodCategories'] =
        '[{"id":"old","date":"2024-02-29","name":"Old"}]';
    for (final invalid in [
      'not json',
      '{"version":2,"records":[],"days":[]}',
      '{"version":1,"records":[],"days":["bad"]}',
    ]) {
      fake.data['foodCategoriesState'] = invalid;
      final store = LocalMacroStore(fake);
      expect(
        () => store.listFoodCategories(DateTime(2024, 2, 29)),
        throwsFormatException,
      );
      expect(
        () => store.ensureFoodCategoriesForDay(DateTime(2024, 2, 29)),
        throwsFormatException,
      );
      expect(fake.data['foodCategoriesState'], invalid);
      expect(fake.data['foodCategories'], contains('old'));
    }
  });

  test(
    'real Hive commit then compaction failure survives retry and reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('category-compact-');
      Hive.init(dir.path);
      var box = await Hive.openBox<String>(
        'category-compact',
        compactionStrategy: (_, _) => throw StateError('compaction failed'),
      );
      final day = DateTime(2026, 1, 1);
      try {
        final store = LocalMacroStore(box);
        await expectLater(
          store.ensureFoodCategoriesForDay(day),
          throwsStateError,
        );
        final ids = store.listFoodCategories(day).map((c) => c.id).toList();
        expect(ids, hasLength(3));
        await store.ensureFoodCategoriesForDay(day);
        await box.close();
        box = await Hive.openBox<String>('category-compact');
        final reopened = LocalMacroStore(box);
        await reopened.ensureFoodCategoriesForDay(day);
        expect(reopened.listFoodCategories(day).map((c) => c.id), ids);
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('category-compact');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'deleting legacy custom before ensure still adds missing defaults',
    () async {
      final fake = _MemoryBox();
      final day = DateTime(2024, 2, 29);
      fake.data['foodCategories'] =
          '[{"id":"snack","date":"2024-02-29","name":"Snack"}]';
      final store = LocalMacroStore(fake);
      await store.deleteFoodCategory(day, 'snack');
      await store.ensureFoodCategoriesForDay(day);
      expect(store.listFoodCategories(day).map((c) => c.name), [
        'Breakfast',
        'Lunch',
        'Dinner',
      ]);
    },
  );

  test('deleted legacy default is tombstoned before first ensure', () async {
    final fake = _MemoryBox();
    final day = DateTime(2024, 2, 29);
    fake.data['foodCategories'] =
        '[{"id":"b","date":"2024-02-29","name":"Breakfast"}]';
    final store = LocalMacroStore(fake);
    await store.deleteFoodCategory(day, 'b');
    await store.ensureFoodCategoriesForDay(day);
    expect(store.listFoodCategories(day).map((c) => c.name), [
      'Lunch',
      'Dinner',
    ]);
    await store.ensureFoodCategoriesForDay(day);
    expect(store.listFoodCategories(day).map((c) => c.name), [
      'Lunch',
      'Dinner',
    ]);
  });

  test(
    'renaming legacy default before ensure does not resurrect its old name',
    () async {
      final fake = _MemoryBox();
      final day = DateTime(2024, 2, 29);
      fake.data['foodCategories'] =
          '[{"id":"b","date":"2024-02-29","name":"Breakfast"}]';
      final store = LocalMacroStore(fake);
      await store.renameFoodCategory(day, 'b', 'Morning');
      await store.ensureFoodCategoriesForDay(day);
      expect(store.listFoodCategories(day).map((c) => c.name), [
        'Morning',
        'Lunch',
        'Dinner',
      ]);
    },
  );

  for (final committed in [false, true]) {
    test(
      'failed first initialization ${committed ? 'after' : 'before'} commit and queued retry',
      () async {
        final fake = _MemoryBox();
        final first = LocalMacroStore(fake);
        final second = LocalMacroStore(fake);
        final day = DateTime(2024, 2, 29);
        fake.delay = true;
        final initial = first.ensureFoodCategoriesForDay(day);
        final failure = expectLater(initial, throwsStateError);
        final retry = second.ensureFoodCategoriesForDay(day);
        expect(fake.pending, isNotNull);
        fake.finish(commit: committed, fail: true);
        await failure;
        await Future<void>.delayed(Duration.zero);
        if (!committed) {
          expect(fake.pending, isNotNull);
          fake.finish(commit: true, fail: false);
        }
        await retry;
        expect(second.listFoodCategories(day).map((c) => c.name), [
          'Breakfast',
          'Lunch',
          'Dinner',
        ]);
      },
    );
  }
}

class _MemoryBox implements Box<String> {
  final data = <dynamic, String>{};
  bool delay = false;
  Completer<void>? pending;
  dynamic key;
  String? value;
  @override
  String? get(dynamic key, {String? defaultValue}) => data[key] ?? defaultValue;
  @override
  Future<void> put(dynamic k, String v) {
    if (!delay) {
      data[k] = v;
      return Future.value();
    }
    key = k;
    value = v;
    pending = Completer<void>();
    return pending!.future;
  }

  void finish({required bool commit, required bool fail}) {
    final done = pending!;
    pending = null;
    if (commit) data[key] = value!;
    if (fail) {
      done.completeError(StateError('write failed'));
    } else {
      done.complete();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  final day = DateTime(2026, 4, 5);
  final other = DateTime(2026, 4, 6);
  late Directory dir;
  late Box<String> box;
  late LocalMacroStore store;
  List<String> ids(DateTime d) =>
      store.listFoodCategories(d).map((c) => c.id).toList();
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('reorder-');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('reorder');
    store = LocalMacroStore(box);
  });
  tearDown(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('reorder');
    await dir.delete(recursive: true);
  });

  test(
    'moves first middle and last in both directions and persists on reopen',
    () async {
      await store.ensureFoodCategoriesForDay(day);
      final original = ids(day);
      for (final move in [
        [0, 1],
        [1, 0],
        [1, 2],
        [2, 1],
        [0, 2],
        [2, 0],
      ]) {
        final before = ids(day);
        final after = List<String>.of(before);
        after.insert(move[1], after.removeAt(move[0]));
        await store.reorderFoodCategories(day, before, after);
        expect(ids(day), after);
      }
      final before = ids(day);
      await store.reorderFoodCategories(day, before, before.reversed.toList());
      await box.close();
      box = await Hive.openBox<String>('reorder');
      store = LocalMacroStore(box);
      expect(ids(day), before.reversed);
      expect(ids(day).toSet(), original.toSet());
    },
  );

  test(
    'preserves interleaving, unknown fields, days, tombstones and foods',
    () async {
      final root = <String, dynamic>{
        'version': 1,
        'days': ['2026-04-05', '2026-04-06'],
        'deletedDefaults': {
          '2026-04-05': ['breakfast'],
        },
        'unknown': {
          'nested': [1, 2],
        },
        'records': [
          {
            'id': 'a',
            'date': '2026-04-05',
            'name': 'A',
            'extra': {'x': 1},
          },
          {'id': 'z', 'date': '2026-04-06', 'name': 'Z', 'extra': true},
          {
            'id': 'b',
            'date': '2026-04-05',
            'name': 'B',
            'future': [4],
          },
          {'id': 'y', 'date': '2026-04-06', 'name': 'Y'},
          {'id': 'c', 'date': '2026-04-05', 'name': 'C'},
        ],
      };
      await box.put('foodCategoriesState', jsonEncode(root));
      const foods =
          '[{"id":"f","date":"2026-04-05","name":"food","categoryId":"a","unknown":42}]';
      await box.put('foodEntries', foods);
      final priorRecords = List<dynamic>.of(root['records'] as List);
      await store.reorderFoodCategories(day, ['a', 'b', 'c'], ['c', 'a', 'b']);
      final after =
          jsonDecode(box.get('foodCategoriesState')!) as Map<String, dynamic>;
      expect(after, {
        ...root,
        'records': [
          priorRecords[4],
          priorRecords[1],
          priorRecords[0],
          priorRecords[3],
          priorRecords[2],
        ],
      });
      expect(ids(other), ['z', 'y']);
      expect(box.get('foodEntries'), foods);
    },
  );

  test(
    'rejects stale duplicate missing and cross-day ids without writes',
    () async {
      await store.ensureFoodCategoriesForDay(day);
      await store.ensureFoodCategoriesForDay(other);
      final a = ids(day), b = ids(other);
      final before = box.get('foodCategoriesState');
      final cases = <List<List<String>>>[
        [a.reversed.toList(), a],
        [
          [a[0], a[0], a[2]],
          a,
        ],
        [a.sublist(1), a],
        [
          a,
          [a[0], a[0], a[2]],
        ],
        [a, a.sublist(1)],
        [
          a,
          [a[0], a[1], b[0]],
        ],
        [
          a,
          [...a, 'missing'],
        ],
      ];
      for (final pair in cases) {
        await expectLater(
          () => store.reorderFoodCategories(day, pair[0], pair[1]),
          throwsStateError,
        );
        expect(box.get('foodCategoriesState'), before);
      }
      await store.reorderFoodCategories(day, a, a.reversed.toList());
      await expectLater(
        () => store.reorderFoodCategories(day, a, a),
        throwsStateError,
      );
    },
  );

  test(
    'empty, single and same-order calls do not initialize or write',
    () async {
      final gate = _GateBox(box);
      store = LocalMacroStore(gate);
      await store.reorderFoodCategories(day, [], []);
      expect(box.get('foodCategoriesState'), isNull);
      await store.addFoodCategory(FoodCategory(id: 'a', date: day, name: 'A'));
      final writes = gate.writes;
      await store.reorderFoodCategories(day, ['a'], ['a']);
      expect(gate.writes, writes);
    },
  );

  test(
    'legacy records and deleted default survive reorder and real reopen',
    () async {
      await box.put(
        'foodCategories',
        jsonEncode([
          {'id': 'a', 'date': '2026-04-05', 'name': 'Breakfast', 'future': 17},
          {'id': 'b', 'date': '2026-04-05', 'name': 'Custom'},
        ]),
      );
      await store.deleteFoodCategory(day, 'a');
      await store.addFoodCategory(
        FoodCategory(id: 'c', date: day, name: 'Another'),
      );
      await store.reorderFoodCategories(day, ['b', 'c'], ['c', 'b']);
      await box.close();
      box = await Hive.openBox<String>('reorder');
      store = LocalMacroStore(box);
      expect(ids(day), ['c', 'b']);
      await store.ensureFoodCategoriesForDay(day);
      expect(
        store.listFoodCategories(day).map((c) => c.name),
        isNot(contains('Breakfast')),
      );
      expect(
        store.listFoodCategories(day).map((c) => c.name),
        containsAll(['Custom', 'Another', 'Lunch', 'Dinner']),
      );
    },
  );

  test('legacy reorder preserves raw data without initializing', () async {
    final legacy = jsonEncode([
      {'id': 'a', 'date': '2026-04-05', 'name': 'A', 'future': 17},
      {'id': 'b', 'date': '2026-04-05', 'name': 'B'},
    ]);
    await box.put('foodCategories', legacy);
    await store.reorderFoodCategories(day, ['a', 'b'], ['b', 'a']);
    expect(box.get('foodCategories'), legacy);
    final root =
        jsonDecode(box.get('foodCategoriesState')!) as Map<String, dynamic>;
    expect(root['days'], isEmpty);
    expect((root['records'] as List)[1]['future'], 17);
  });

  for (final mode in ['success', 'rollback', 'commitThrow']) {
    test(
      'queued reorder $mode guards initialization and releases queue',
      () async {
        final gate = _GateBox(box);
        final a = LocalMacroStore(gate), b = LocalMacroStore(gate);
        await a.ensureFoodCategoriesForDay(day);
        final before = a.listFoodCategories(day).map((c) => c.id).toList();
        gate.hold = true;
        gate.mode = mode;
        final operation = a.reorderFoodCategories(
          day,
          before,
          before.reversed.toList(),
        );
        final check = mode == 'success'
            ? operation
            : expectLater(operation, throwsStateError);
        expect(() => b.ensureFoodCategoriesForDay(day), throwsStateError);
        gate.release.complete();
        await check;
        await b.ensureFoodCategoriesForDay(day);
        expect(
          a.listFoodCategories(day).map((c) => c.id),
          mode == 'rollback' ? before : before.reversed,
        );
        await b.addFoodCategory(
          FoodCategory(id: 'new', date: day, name: 'New'),
        );
        expect(a.listFoodCategories(day).last.id, 'new');
      },
    );
  }

  test(
    'queued reorder serializes with add delete and initialization across wrappers',
    () async {
      final gate = _GateBox(box);
      final a = LocalMacroStore(gate), b = LocalMacroStore(gate);
      await a.ensureFoodCategoriesForDay(day);
      final before = a.listFoodCategories(day).map((c) => c.id).toList();
      gate.hold = true;
      final reorder = a.reorderFoodCategories(
        day,
        before,
        before.reversed.toList(),
      );
      expect(
        () =>
            b.addFoodCategory(FoodCategory(id: 'new', date: day, name: 'New')),
        throwsStateError,
      );
      expect(() => a.deleteFoodCategory(day, before[0]), throwsStateError);
      expect(() => b.ensureFoodCategoriesForDay(other), throwsStateError);
      gate.release.complete();
      await reorder;
      await b.addFoodCategory(FoodCategory(id: 'new', date: day, name: 'New'));
      await a.deleteFoodCategory(day, before[0]);
      await b.ensureFoodCategoriesForDay(other);
      expect(a.listFoodCategories(day).map((c) => c.id), [
        before[2],
        before[1],
        'new',
      ]);
      expect(b.listFoodCategories(other).length, 3);
    },
  );
}

class _GateBox implements Box<String> {
  _GateBox(this.inner);
  final Box<String> inner;
  bool hold = false;
  String mode = 'success';
  int writes = 0;
  final release = Completer<void>();
  final Map<Object?, String> optimistic = {};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      optimistic[key] ?? inner.get(key, defaultValue: defaultValue);
  @override
  Future<void> put(dynamic key, String value) async {
    writes++;
    if (!hold || key != 'foodCategoriesState') return inner.put(key, value);
    hold = false;
    final currentMode = mode;
    optimistic[key] = value;
    await release.future;
    try {
      if (currentMode == 'rollback') throw StateError('rolled back');
      await inner.put(key, value);
      if (currentMode == 'commitThrow') {
        throw StateError('committed then threw');
      }
    } finally {
      optimistic.remove(key);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

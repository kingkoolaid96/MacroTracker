import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  test(
    'food mutations fail during pending and uncertain reorder, then recover',
    () async {
      final dir = await Directory.systemTemp.createTemp('food-reorder-guard-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('food-guard');
      final otherBox = await Hive.openBox<String>('food-other');
      final gate = FaultBox(box);
      final a = LocalMacroStore(gate), b = LocalMacroStore(gate);
      final other = LocalMacroStore(otherBox);
      final day = DateTime(2026, 4, 5);
      final existing = FoodLogEntry(
        id: 'existing',
        date: day,
        name: 'Existing',
        nutrition: const NutritionValues(calories: 100),
      );
      final changed = FoodLogEntry(
        id: 'existing',
        date: day,
        name: 'Changed',
        nutrition: const NutritionValues(calories: 100),
      );
      try {
        await a.ensureFoodCategoriesForDay(day);
        await a.addFoodEntry(existing);
        final ids = a.listFoodCategories(day).map((c) => c.id).toList();
        gate.holdFood = true;
        final prior = a.addFoodEntry(
          FoodLogEntry(
            id: 'prior',
            date: day,
            name: 'Prior',
            nutrition: const NutritionValues(),
          ),
        );
        final queuedPrior = b.addFoodEntry(
          FoodLogEntry(
            id: 'queued-prior',
            date: day,
            name: 'Queued',
            nutrition: const NutritionValues(),
          ),
        );
        gate.failWrite = true;
        final reorder = b.reorderFoodCategories(
          day,
          ids,
          ids.reversed.toList(),
        );
        final reorderFailure = expectLater(reorder, throwsStateError);
        final pendingError = isA<FoodCategoryReorderConflict>().having(
          (e) => e.categoryStatus,
          'categoryStatus',
          CategoryReorderStatus.pending,
        );
        expect(
          () => b.addFoodEntry(
            FoodLogEntry(
              id: 'new',
              date: day,
              name: 'New',
              nutrition: const NutritionValues(),
            ),
          ),
          throwsA(pendingError),
        );
        expect(
          () => b.updateFoodEntry(changed, expected: existing),
          throwsA(pendingError),
        );
        expect(
          () => b.deleteFoodEntry('existing', expected: existing),
          throwsA(pendingError),
        );
        await other.addFoodEntry(
          FoodLogEntry(
            id: 'other',
            date: day,
            name: 'Other',
            nutrition: const NutritionValues(),
          ),
        );
        gate.release.complete();
        await prior;
        await queuedPrior;
        await reorderFailure;
        expect(a.categoryReorderStatus.value, CategoryReorderStatus.uncertain);
        final uncertainError = isA<FoodCategoryReorderConflict>().having(
          (e) => e.categoryStatus,
          'categoryStatus',
          CategoryReorderStatus.uncertain,
        );
        expect(
          () => b.addFoodEntry(
            FoodLogEntry(
              id: 'new',
              date: day,
              name: 'New',
              nutrition: const NutritionValues(),
            ),
          ),
          throwsA(uncertainError),
        );
        expect(
          () => b.updateFoodEntry(changed, expected: existing),
          throwsA(uncertainError),
        );
        expect(
          () => b.deleteFoodEntry('existing', expected: existing),
          throwsA(uncertainError),
        );
        expect(a.listFoodEntries().map((e) => e.id), [
          'existing',
          'prior',
          'queued-prior',
        ]);
        gate.failRead = false;
        await b.verifyFoodCategoryReorder();
        await b.updateFoodEntry(changed, expected: existing);
        expect(await b.deleteFoodEntry('existing', expected: changed), isTrue);
        await b.addFoodEntry(
          FoodLogEntry(
            id: 'new',
            date: day,
            name: 'New',
            nutrition: const NutritionValues(),
          ),
        );
        expect(a.listFoodEntries().map((e) => e.id), [
          'prior',
          'queued-prior',
          'new',
        ]);
      } finally {
        if (!gate.release.isCompleted) gate.release.complete();
        await box.close();
        await otherBox.close();
        await Hive.deleteBoxFromDisk('food-guard');
        await Hive.deleteBoxFromDisk('food-other');
        await dir.delete(recursive: true);
      }
    },
  );
  test('failed pending notification preserves earlier queue barrier', () async {
    final dir = await Directory.systemTemp.createTemp('reorder-barrier-');
    Hive.init(dir.path);
    final box = await Hive.openBox<String>('barrier');
    final fault = FaultBox(box);
    final a = LocalMacroStore(fault), b = LocalMacroStore(fault);
    final day = DateTime(2026, 4, 5);
    final savedHandler = FlutterError.onError;
    final original = StateError('pending failed');
    void listener() {
      if (a.categoryReorderStatus.value == CategoryReorderStatus.pending) {
        throw original;
      }
    }

    try {
      await a.ensureFoodCategoriesForDay(day);
      final ids = a.listFoodCategories(day).map((c) => c.id).toList();
      fault.holdFood = true;
      final first = a.addFoodEntry(
        FoodLogEntry(
          id: 'first',
          date: day,
          name: 'First',
          nutrition: const NutritionValues(),
        ),
      );
      a.categoryReorderStatus.addListener(listener);
      FlutterError.onError = (details) => throw details.exception;
      expect(
        () => b.reorderFoodCategories(day, ids, ids.reversed.toList()),
        throwsA(same(original)),
      );
      a.categoryReorderStatus.removeListener(listener);
      FlutterError.onError = savedHandler;
      var finished = false;
      final second = b
          .addFoodEntry(
            FoodLogEntry(
              id: 'second',
              date: day,
              name: 'Second',
              nutrition: const NutritionValues(),
            ),
          )
          .then((_) => finished = true);
      await Future<void>.delayed(Duration.zero);
      expect(finished, isFalse);
      fault.release.complete();
      await first;
      await second;
      expect(a.listFoodEntries().map((e) => e.id), ['first', 'second']);
    } finally {
      FlutterError.onError = savedHandler;
      a.categoryReorderStatus.removeListener(listener);
      if (!fault.release.isCompleted) fault.release.complete();
      await box.close();
      await Hive.deleteBoxFromDisk('barrier');
      await dir.delete(recursive: true);
    }
  });

  test(
    'listener error when publishing uncertainty does not replace storage error',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'reorder-uncertain-listener-',
      );
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('uncertain-listener');
      final fault = FaultBox(box);
      final store = LocalMacroStore(fault);
      final day = DateTime(2026, 4, 5);
      final savedHandler = FlutterError.onError;
      final listenerError = StateError('listener failed');
      void listener() {
        if (store.categoryReorderStatus.value ==
            CategoryReorderStatus.uncertain) {
          throw listenerError;
        }
      }

      try {
        await store.ensureFoodCategoriesForDay(day);
        final ids = store.listFoodCategories(day).map((c) => c.id).toList();
        store.categoryReorderStatus.addListener(listener);
        FlutterError.onError = (details) => throw details.exception;
        fault.failWrite = true;
        await expectLater(
          store.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'committed then threw',
            ),
          ),
        );
        expect(
          store.categoryReorderStatus.value,
          CategoryReorderStatus.uncertain,
        );
        store.categoryReorderStatus.removeListener(listener);
        FlutterError.onError = savedHandler;
        fault.failRead = false;
        await store.verifyFoodCategoryReorder();
        expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
      } finally {
        FlutterError.onError = savedHandler;
        store.categoryReorderStatus.removeListener(listener);
        await box.close();
        await Hive.deleteBoxFromDisk('uncertain-listener');
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'throwing status listeners release queue without masking original error',
    () async {
      final dir = await Directory.systemTemp.createTemp('reorder-listener-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('listener');
      final store = LocalMacroStore(box);
      final day = DateTime(2026, 4, 5);
      final originalHandler = FlutterError.onError;
      final pendingError = StateError('pending listener');
      final idleError = StateError('idle listener');
      void listener() {
        throw store.categoryReorderStatus.value == CategoryReorderStatus.pending
            ? pendingError
            : idleError;
      }

      try {
        await store.ensureFoodCategoriesForDay(day);
        final ids = store.listFoodCategories(day).map((c) => c.id).toList();
        store.categoryReorderStatus.addListener(listener);
        FlutterError.onError = (details) => throw details.exception;
        expect(
          () => store.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsA(same(pendingError)),
        );
        expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
        store.categoryReorderStatus.removeListener(listener);
        FlutterError.onError = originalHandler;
        await store
            .addFoodCategory(
              FoodCategory(id: 'after', date: day, name: 'After'),
            )
            .timeout(const Duration(seconds: 2));
        await store
            .ensureFoodCategoriesForDay(day)
            .timeout(const Duration(seconds: 2));
        expect(store.listFoodCategories(day).last.id, 'after');
      } finally {
        FlutterError.onError = originalHandler;
        store.categoryReorderStatus.removeListener(listener);
        await box.close();
        await Hive.deleteBoxFromDisk('listener');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'reorder captures caller lists before an earlier queued write completes',
    () async {
      final dir = await Directory.systemTemp.createTemp('reorder-arguments-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('arguments');
      final fault = FaultBox(box);
      final a = LocalMacroStore(fault), b = LocalMacroStore(fault);
      final day = DateTime(2026, 4, 5);
      try {
        await a.ensureFoodCategoriesForDay(day);
        final expected = a.listFoodCategories(day).map((c) => c.id).toList();
        final desired = expected.reversed.toList();
        final resultIds = List<String>.of(desired);
        fault.holdFood = true;
        final food = a.addFoodEntry(
          FoodLogEntry(
            id: 'f',
            date: day,
            name: 'Food',
            nutrition: const NutritionValues(),
          ),
        );
        final reorder = b.reorderFoodCategories(day, expected, desired);
        expected.clear();
        desired.clear();
        fault.release.complete();
        await food;
        await reorder;
        expect(a.listFoodCategories(day).map((c) => c.id), resultIds);
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('arguments');
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'unreadable post-commit failure blocks other wrappers until verified',
    () async {
      final dir = await Directory.systemTemp.createTemp('reorder-safety-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('safety');
      final fault = FaultBox(box);
      final a = LocalMacroStore(fault), b = LocalMacroStore(fault);
      final day = DateTime(2026, 4, 5);
      try {
        await a.ensureFoodCategoriesForDay(day);
        final ids = a.listFoodCategories(day).map((c) => c.id).toList();
        fault.failWrite = true;
        await expectLater(
          () => a.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsStateError,
        );
        expect(b.categoryReorderStatus.value, CategoryReorderStatus.uncertain);
        await expectLater(
          () => b.addFoodCategory(
            FoodCategory(id: 'extra', date: day, name: 'Extra'),
          ),
          throwsStateError,
        );
        await expectLater(
          () => b.ensureFoodCategoriesForDay(day),
          throwsStateError,
        );
        await expectLater(
          () => b.deleteFoodCategory(day, ids.first),
          throwsStateError,
        );
        await expectLater(
          () => b.verifyFoodCategoryReorder(),
          throwsStateError,
        );
        fault.failRead = false;
        await b.verifyFoodCategoryReorder();
        expect(a.categoryReorderStatus.value, CategoryReorderStatus.idle);
        expect(a.listFoodCategories(day).map((c) => c.id), ids.reversed);
        await b.addFoodCategory(
          FoodCategory(id: 'extra', date: day, name: 'Extra'),
        );
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('safety');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'rollback with unreadable state remains blocked until verified',
    () async {
      final dir = await Directory.systemTemp.createTemp('safety-rollback-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('rollback');
      final fault = FaultBox(box);
      final a = LocalMacroStore(fault), b = LocalMacroStore(fault);
      final day = DateTime(2026, 4, 5);
      try {
        await a.ensureFoodCategoriesForDay(day);
        final ids = a.listFoodCategories(day).map((c) => c.id).toList();
        fault.rollbackWrite = true;
        await expectLater(
          a.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsStateError,
        );
        expect(b.categoryReorderStatus.value, CategoryReorderStatus.uncertain);
        expect(() => b.deleteFoodCategory(day, ids.first), throwsStateError);
        fault.failRead = false;
        await b.verifyFoodCategoryReorder();
        expect(b.listFoodCategories(day).map((c) => c.id), ids);
        await b.renameFoodCategory(day, ids.first, 'Changed');
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('rollback');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'verify waits behind pre-existing optimistic rollback and reorder',
    () async {
      final dir = await Directory.systemTemp.createTemp('safety-queue-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('queue');
      final fault = FaultBox(box);
      final a = LocalMacroStore(fault), b = LocalMacroStore(fault);
      final day = DateTime(2026, 4, 5);
      try {
        await a.ensureFoodCategoriesForDay(day);
        final ids = a.listFoodCategories(day).map((c) => c.id).toList();
        fault.holdFood = true;
        fault.failFood = true;
        final pending = a.addFoodEntry(
          FoodLogEntry(
            id: 'food',
            date: day,
            name: 'Food',
            nutrition: const NutritionValues(),
          ),
        );
        final pendingCheck = expectLater(pending, throwsStateError);
        fault.failWrite = true;
        final reorder = a.reorderFoodCategories(
          day,
          ids,
          ids.reversed.toList(),
        );
        final reorderCheck = expectLater(reorder, throwsStateError);
        var verified = false;
        final verify = b.verifyFoodCategoryReorder().then<void>(
          (_) => verified = true,
        );
        final verifyCheck = expectLater(verify, throwsStateError);
        await Future<void>.delayed(Duration.zero);
        expect(verified, isFalse);
        expect(b.categoryReorderStatus.value, CategoryReorderStatus.pending);
        fault.release.complete();
        await pendingCheck;
        await reorderCheck;
        await verifyCheck;
        expect(verified, isFalse);
        expect(b.categoryReorderStatus.value, CategoryReorderStatus.uncertain);
        fault.failRead = false;
        await b.verifyFoodCategoryReorder();
        expect(a.listFoodEntries(), isEmpty);
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('queue');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'pending reorder blocks mutations and second reorder; boxes are isolated',
    () async {
      final dir = await Directory.systemTemp.createTemp('safety-pending-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('pending');
      final otherBox = await Hive.openBox<String>('independent');
      final fault = FaultBox(box);
      final a = LocalMacroStore(fault),
          b = LocalMacroStore(fault),
          other = LocalMacroStore(otherBox);
      final day = DateTime(2026, 4, 5);
      try {
        await a.ensureFoodCategoriesForDay(day);
        final ids = a.listFoodCategories(day).map((c) => c.id).toList();
        fault.holdFood = true;
        final food = a.addFoodEntry(
          FoodLogEntry(
            id: 'f',
            date: day,
            name: 'F',
            nutrition: const NutritionValues(),
          ),
        );
        final transitions = <CategoryReorderStatus>[];
        void listener() => transitions.add(a.categoryReorderStatus.value);
        a.categoryReorderStatus.addListener(listener);
        final reorder = b.reorderFoodCategories(
          day,
          ids,
          ids.reversed.toList(),
        );
        expect(a.categoryReorderStatus.value, CategoryReorderStatus.pending);
        expect(
          () => a.renameFoodCategory(day, ids.first, 'Changed'),
          throwsStateError,
        );
        expect(
          () => a.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsStateError,
        );
        expect(() => a.ensureFoodCategoriesForDay(day), throwsStateError);
        await other.ensureFoodCategoriesForDay(day);
        final verify = a.verifyFoodCategoryReorder();
        fault.release.complete();
        await food;
        await reorder;
        await verify;
        expect(transitions, [
          CategoryReorderStatus.pending,
          CategoryReorderStatus.idle,
        ]);
        a.categoryReorderStatus.removeListener(listener);
        expect(a.categoryReorderStatus.value, CategoryReorderStatus.idle);
        await expectLater(
          a.reorderFoodCategories(day, ids, ids),
          throwsStateError,
        );
        expect(a.categoryReorderStatus.value, CategoryReorderStatus.idle);
        final current = a.listFoodCategories(day).map((c) => c.id).toList();
        await a.reorderFoodCategories(day, current, current);
        expect(a.categoryReorderStatus.value, CategoryReorderStatus.idle);
      } finally {
        await box.close();
        await otherBox.close();
        await Hive.deleteBoxFromDisk('pending');
        await Hive.deleteBoxFromDisk('independent');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'ambiguous or unreadable foods keep uncertainty until reliable read',
    () async {
      final dir = await Directory.systemTemp.createTemp('safety-ambiguous-');
      Hive.init(dir.path);
      final box = await Hive.openBox<String>('ambiguous');
      final fault = FaultBox(box);
      final store = LocalMacroStore(fault);
      final day = DateTime(2026, 4, 5);
      try {
        await store.ensureFoodCategoriesForDay(day);
        final ids = store.listFoodCategories(day).map((c) => c.id).toList();
        fault.failWrite = true;
        await expectLater(
          store.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsStateError,
        );
        fault.failRead = false;
        final committed = box.get('foodCategoriesState')!;
        final root = jsonDecode(committed) as Map<String, dynamic>;
        root['unknown'] = 'unexpected';
        await box.put('foodCategoriesState', jsonEncode(root));
        await expectLater(
          () => store.verifyFoodCategoryReorder(),
          throwsStateError,
        );
        expect(
          store.categoryReorderStatus.value,
          CategoryReorderStatus.uncertain,
        );
        await box.put('foodCategoriesState', committed);
        await box.put('foodEntries', 'invalid json');
        await expectLater(
          () => store.verifyFoodCategoryReorder(),
          throwsFormatException,
        );
        expect(
          store.categoryReorderStatus.value,
          CategoryReorderStatus.uncertain,
        );
        await box.delete('foodEntries');
        await store.verifyFoodCategoryReorder();
        expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('ambiguous');
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'real Hive compaction throw reconciles and persists across reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('safety-compaction-');
      Hive.init(dir.path);
      var throwCompaction = false;
      var box = await Hive.openBox<String>(
        'compaction',
        compactionStrategy: (_, _) {
          if (throwCompaction) throw StateError('compaction failure');
          return false;
        },
      );
      final day = DateTime(2026, 4, 5);
      try {
        final store = LocalMacroStore(box);
        await store.ensureFoodCategoriesForDay(day);
        final ids = store.listFoodCategories(day).map((c) => c.id).toList();
        throwCompaction = true;
        await expectLater(
          store.reorderFoodCategories(day, ids, ids.reversed.toList()),
          throwsStateError,
        );
        expect(store.categoryReorderStatus.value, CategoryReorderStatus.idle);
        expect(store.listFoodCategories(day).map((c) => c.id), ids.reversed);
        await box.close();
        box = await Hive.openBox<String>('compaction');
        expect(
          LocalMacroStore(box).listFoodCategories(day).map((c) => c.id),
          ids.reversed,
        );
      } finally {
        await box.close();
        await Hive.deleteBoxFromDisk('compaction');
        await dir.delete(recursive: true);
      }
    },
  );
}

class FaultBox implements Box<String> {
  FaultBox(this.inner);
  final Box<String> inner;
  bool failWrite = false, failRead = false, rollbackWrite = false;
  bool holdFood = false, failFood = false;
  final release = Completer<void>();
  String? optimisticFood;
  @override
  String? get(dynamic key, {String? defaultValue}) {
    if (failRead && key == 'foodCategoriesState') {
      throw StateError('unreadable');
    }
    if (key == 'foodEntries' && optimisticFood != null) return optimisticFood;
    return inner.get(key, defaultValue: defaultValue);
  }

  @override
  Future<void> put(dynamic key, String value) async {
    if (holdFood && key == 'foodEntries') {
      holdFood = false;
      optimisticFood = value;
      await release.future;
      optimisticFood = null;
      if (failFood) throw StateError('food write rolled back');
    }
    if (rollbackWrite && key == 'foodCategoriesState') {
      rollbackWrite = false;
      failRead = true;
      throw StateError('rolled back');
    }
    await inner.put(key, value);
    if (failWrite && key == 'foodCategoriesState') {
      failWrite = false;
      failRead = true;
      throw StateError('committed then threw');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

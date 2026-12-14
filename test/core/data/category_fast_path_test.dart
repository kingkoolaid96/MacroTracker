import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  late Directory dir;
  late Box<String> box;
  final day = DateTime(2026, 4, 5);
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('category-fast-');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('fast');
  });
  tearDown(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('fast');
    await dir.delete(recursive: true);
  });
  test(
    'initialized ensure finishes while unrelated food write is blocked',
    () async {
      final gated = _GateBox(box);
      final first = LocalMacroStore(gated);
      final second = LocalMacroStore(gated);
      await first.ensureFoodCategoriesForDay(day);
      gated.holdKey = 'foodEntries';
      final pending = first.addFoodEntry(
        FoodLogEntry(
          id: 'one',
          date: day,
          name: 'one',
          nutrition: const NutritionValues(),
        ),
      );
      var done = false;
      final ensure = second
          .ensureFoodCategoriesForDay(day)
          .then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      final finishedWhileBlocked = done;
      gated.release.complete();
      await pending;
      await ensure;
      expect(finishedWhileBlocked, isTrue);
      expect(first.listFoodCategories(day).length, 3);
    },
  );
  test(
    'queued category operations block a later ensure across store wrappers',
    () async {
      for (var i = 0; i < 4; i++) {
        final d = day.add(Duration(days: i));
        final gated = _GateBox(box);
        final a = LocalMacroStore(gated);
        final b = LocalMacroStore(gated);
        await a.ensureFoodCategoriesForDay(d);
        final category = a.listFoodCategories(d).first;
        gated.holdKey = 'foodEntries';
        final food = a.addFoodEntry(
          FoodLogEntry(
            id: 'f$i',
            date: d,
            name: 'food',
            nutrition: const NutritionValues(),
          ),
        );
        final Future<void> categoryWrite;
        switch (i) {
          case 0:
            categoryWrite = a.ensureFoodCategoriesForDay(
              d.add(const Duration(days: 20)),
            );
          case 1:
            categoryWrite = a.addFoodCategory(
              FoodCategory(id: 'new$i', date: d, name: 'New'),
            );
          case 2:
            categoryWrite = a.renameFoodCategory(d, category.id, 'Renamed');
          default:
            categoryWrite = a.deleteFoodCategory(d, category.id);
        }
        var done = false;
        final ensure = b.ensureFoodCategoriesForDay(d).then((_) => done = true);
        await Future<void>.delayed(Duration.zero);
        final early = done;
        gated.release.complete();
        await food;
        await categoryWrite;
        await ensure;
        expect(early, isFalse, reason: 'operation $i');
      }
    },
  );
  for (final mode in ['rollback', 'commitThrow']) {
    test('optimistic initialization $mode does not expose marker', () async {
      final gated = _GateBox(box)
        ..holdKey = 'foodCategoriesState'
        ..mode = mode;
      final a = LocalMacroStore(gated);
      final b = LocalMacroStore(gated);
      final init = a.ensureFoodCategoriesForDay(day);
      final initCheck = expectLater(init, throwsStateError);
      expect(a.listFoodCategories(day).length, 3);
      var done = false;
      final again = b.ensureFoodCategoriesForDay(day).then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      final early = done;
      gated.release.complete();
      await initCheck;
      await again;
      expect(early, isFalse);
      expect(a.listFoodCategories(day).length, 3);
      await box.close();
      box = await Hive.openBox<String>('fast');
      expect(LocalMacroStore(box).listFoodCategories(day).length, 3);
    });
  }
  test('malformed category state does not bypass a pending food write', () async {
    final gated = _GateBox(box);
    final store = LocalMacroStore(gated);
    await box.put(
      'foodCategoriesState',
      '{"version":1,"days":["2026-04-05"],"records":[{"id":"dup","date":"2026-04-05","name":"A"},{"id":"dup","date":"2026-04-05","name":"B"}]}',
    );
    gated.holdKey = 'foodEntries';
    final food = store.addFoodEntry(
      FoodLogEntry(
        id: 'one',
        date: day,
        name: 'one',
        nutrition: const NutritionValues(),
      ),
    );
    var settled = false;
    final result = store
        .ensureFoodCategoriesForDay(day)
        .then<void>(
          (_) {
            settled = true;
          },
          onError: (Object e, StackTrace st) {
            settled = true;
            Error.throwWithStackTrace(e, st);
          },
        );
    final check = expectLater(result, throwsFormatException);
    await Future<void>.delayed(Duration.zero);
    final early = settled;
    gated.release.complete();
    await food;
    await check;
    expect(early, isFalse);
  });
  test(
    'different boxes remain independent and failed category work releases count',
    () async {
      final otherBox = await Hive.openBox<String>('other');
      final gated = _GateBox(box);
      final a = LocalMacroStore(gated);
      final b = LocalMacroStore(otherBox);
      await a.ensureFoodCategoriesForDay(day);
      await b.ensureFoodCategoriesForDay(day);
      gated.holdKey = 'foodCategoriesState';
      gated.mode = 'rollback';
      final rename = a.renameFoodCategory(
        day,
        a.listFoodCategories(day).first.id,
        'Renamed',
      );
      final failure = expectLater(rename, throwsStateError);
      var sameDone = false;
      final sameEnsure = LocalMacroStore(
        gated,
      ).ensureFoodCategoriesForDay(day).then((_) => sameDone = true);
      var otherDone = false;
      final otherEnsure = b
          .ensureFoodCategoriesForDay(day)
          .then((_) => otherDone = true);
      await Future<void>.delayed(Duration.zero);
      expect(otherDone, isTrue);
      expect(sameDone, isFalse);
      gated.release.complete();
      await failure;
      await otherEnsure;
      await sameEnsure;
      expect(
        () => a.renameFoodCategory(day, 'missing', 'Name'),
        throwsStateError,
      );
      gated.release = Completer<void>();
      gated.holdKey = 'foodEntries';
      gated.mode = 'success';
      final food = a.addFoodEntry(
        FoodLogEntry(
          id: 'one',
          date: day,
          name: 'one',
          nutrition: const NutritionValues(),
        ),
      );
      var done = false;
      final ensure = a.ensureFoodCategoriesForDay(day).then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      final fast = done;
      gated.release.complete();
      await food;
      await ensure;
      expect(fast, isTrue);
      await otherBox.close();
      await Hive.deleteBoxFromDisk('other');
    },
  );
  test(
    'multiwrite category deletion blocks ensure through food uncategorization',
    () async {
      final gated = _GateBox(box);
      final a = LocalMacroStore(gated), b = LocalMacroStore(gated);
      await a.ensureFoodCategoriesForDay(day);
      final cat = a.listFoodCategories(day).first;
      await a.addFoodEntry(
        FoodLogEntry(
          id: 'item',
          date: day,
          name: 'item',
          categoryId: cat.id,
          nutrition: const NutritionValues(calories: 9),
        ),
      );
      gated.holdKey = 'foodEntries';
      final deletion = a.deleteFoodCategory(day, cat.id);
      var done = false;
      final ensure = b.ensureFoodCategoriesForDay(day).then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      final early = done;
      gated.release.complete();
      await deletion;
      await ensure;
      expect(early, isFalse);
      expect(a.listFoodCategories(day).length, 2);
      expect(a.listFoodEntries().single.categoryId, isNull);
      expect(a.listFoodEntries().single.nutrition.calories, 9);
    },
  );
  test(
    'independent food writes remain serialized while ensure skips',
    () async {
      final gated = _GateBox(box);
      final a = LocalMacroStore(gated), b = LocalMacroStore(gated);
      await a.ensureFoodCategoriesForDay(day);
      final categoryState = box.get('foodCategoriesState');
      gated.holdKey = 'foodEntries';
      final first = a.addFoodEntry(
        FoodLogEntry(
          id: 'one',
          date: day,
          name: 'one',
          nutrition: const NutritionValues(),
        ),
      );
      final second = b.addFoodEntry(
        FoodLogEntry(
          id: 'two',
          date: day,
          name: 'two',
          nutrition: const NutritionValues(),
        ),
      );
      await b.ensureFoodCategoriesForDay(day);
      expect(box.get('foodEntries'), isNull);
      expect(box.get('foodCategoriesState'), categoryState);
      gated.release.complete();
      await first;
      await second;
      expect(a.listFoodEntries().map((e) => e.id), ['one', 'two']);
    },
  );
}

class _GateBox implements Box<String> {
  _GateBox(this.inner);
  final Box<String> inner;
  String? holdKey;
  String mode = 'success';
  Completer<void> release = Completer<void>();
  final Map<Object?, String> optimistic = {};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      optimistic[key] ?? inner.get(key, defaultValue: defaultValue);
  @override
  Future<void> put(dynamic key, String value) async {
    if (key != holdKey) return inner.put(key, value);
    holdKey = null;
    final currentMode = mode;
    if (currentMode != 'success') optimistic[key] = value;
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

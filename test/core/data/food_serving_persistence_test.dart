import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  late Directory dir;
  late Box<String> box;
  late LocalMacroStore store;
  final day = DateTime(2026, 4, 5);
  FoodLogEntry food(
    String id, {
    String? category,
    FoodServingSnapshot? serving,
    NutritionValues nutrition = const NutritionValues(),
  }) => FoodLogEntry(
    id: id,
    date: day,
    name: id,
    categoryId: category,
    serving: serving,
    nutrition: nutrition,
  );
  Future<void> reopen() async {
    await box.close();
    box = await Hive.openBox<String>('serving');
    store = LocalMacroStore(box);
  }

  List<dynamic> raw() => jsonDecode(box.get('foodEntries')!) as List;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('food-serving-');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('serving');
    store = LocalMacroStore(box);
  });
  tearDown(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('serving');
    await dir.delete(recursive: true);
  });
  test(
    'adding an unrelated food preserves unknown nested fields on real reopen',
    () async {
      final record = {
        'id': 'old',
        'date': '2026-04-05',
        'name': 'old',
        'nutrition': {
          'calories': 0,
          'future': {
            'nested': [1, 'é'],
          },
        },
        'future': {'key': '🌿'},
      };
      await box.put('foodEntries', jsonEncode([record]));
      await store.addFoodEntry(food('new'));
      await reopen();
      expect(raw().first, record);
    },
  );
  test(
    'snapshot, legacy and exact nutrition survive reopen and old-style editing',
    () async {
      final snapshot = FoodServingSnapshot(
        amount: 1.23456789012345,
        unit: '½ 杯 🌾',
        gramsPerUnit: 23.456789012345,
        sourceLabel: '🍜 café — 份',
      );
      const nutrition = NutritionValues(
        calories: 0,
        fiberG: null,
        proteinG: 0.123456789012345,
        fatG: 0,
        carbsG: null,
      );
      await store.addFoodEntry(
        food('portion', serving: snapshot, nutrition: nutrition),
      );
      await store.addFoodEntry(food('legacy'));
      await reopen();
      var entries = store.listFoodEntries();
      final s = entries.first.serving!;
      expect(s.amount, snapshot.amount);
      expect(s.unit, snapshot.unit);
      expect(s.gramsPerUnit, snapshot.gramsPerUnit);
      expect(s.sourceLabel, snapshot.sourceLabel);
      expect(entries.first.nutrition.calories, 0);
      expect(entries.first.nutrition.fiberG, isNull);
      expect(entries.first.nutrition.proteinG, nutrition.proteinG);
      expect(entries.first.nutrition.fatG, 0);
      expect(entries.first.nutrition.carbsG, isNull);
      expect(entries.last.serving, isNull);
      expect(entries.last.nutrition.calories, isNull);
      await store.updateFoodEntry(food('portion', nutrition: nutrition));
      await reopen();
      expect(
        store.listFoodEntries().first.serving!.sourceLabel,
        snapshot.sourceLabel,
      );
      await store.updateFoodEntry(
        food('portion', nutrition: nutrition),
        clearServing: true,
      );
      await reopen();
      expect(store.listFoodEntries().first.serving, isNull);
    },
  );
  test(
    'mutations merge edited fields and retain unknown nested data',
    () async {
      final record = {
        'id': 'old',
        'date': '2026-04-05',
        'name': 'old',
        'nutrition': {
          'calories': 0,
          'fiberG': null,
          'future': {
            'nested': [1, 'é'],
          },
        },
        'serving': {
          'amount': 2.5,
          'unit': 'cup',
          'gramsPerUnit': null,
          'sourceLabel': 'source',
          'future': {
            'x': [3],
          },
        },
        'future': {'key': '🌿'},
      };
      await box.put('foodEntries', jsonEncode([record]));
      await store.addFoodEntry(food('remove'));
      await store.updateFoodEntry(
        food('old', nutrition: const NutritionValues(calories: 7)),
      );
      await store.deleteFoodEntry('remove');
      await reopen();
      final actual = raw().single as Map;
      expect(actual['future'], record['future']);
      expect(actual['serving'], record['serving']);
      expect(actual['nutrition'], {
        'calories': 7,
        'fiberG': null,
        'future': {
          'nested': [1, 'é'],
        },
      });
      await store.updateFoodEntry(
        food(
          'old',
          nutrition: const NutritionValues(calories: 7),
          serving: FoodServingSnapshot(
            amount: 3,
            unit: 'slice',
            sourceLabel: 'new',
          ),
        ),
      );
      await reopen();
      expect(raw().single['serving']['future'], {
        'x': [3],
      });
      expect(raw().single['serving']['sourceLabel'], 'new');
    },
  );
  test(
    'category assignment rename and deletion preserve food metadata',
    () async {
      await store.addFoodCategory(
        FoodCategory(id: 'cat', date: day, name: 'Meal'),
      );
      final record = {
        'id': 'old',
        'date': '2026-04-05',
        'name': 'old',
        'categoryId': null,
        'nutrition': {
          'calories': null,
          'extra': {'x': 1},
        },
        'serving': {
          'amount': 0.75,
          'unit': '🍚',
          'other': [1],
        },
        'extra': {'x': 2},
      };
      await box.put('foodEntries', jsonEncode([record]));
      await store.updateFoodEntry(food('old', category: 'cat'));
      await store.renameFoodCategory(day, 'cat', '夜食');
      await store.deleteFoodCategory(day, 'cat');
      await reopen();
      expect(raw().single, record);
    },
  );
  test(
    'invalid metadata is unknown without changing nutrition or raw data',
    () async {
      for (final invalid in [
        {'amount': 0, 'unit': 'g'},
        {'amount': 1, 'unit': ' '},
        {'amount': 1, 'unit': 'g', 'gramsPerUnit': -1},
        {'amount': 'one', 'unit': 'g'},
        'future schema',
      ]) {
        final record = {
          'id': 'old',
          'date': '2026-04-05',
          'name': 'old',
          'nutrition': {'calories': 12},
          'serving': invalid,
        };
        await box.put('foodEntries', jsonEncode([record]));
        final entry = store.listFoodEntries().single;
        expect(entry.serving, isNull);
        expect(entry.nutrition.calories, 12);
        await store.updateFoodEntry(
          food('old', nutrition: const NutritionValues(calories: 12)),
        );
        await reopen();
        expect(raw().single, record);
      }
      expect(
        () => FoodServingSnapshot(amount: double.nan, unit: 'g'),
        throwsArgumentError,
      );
      expect(
        () => FoodServingSnapshot(amount: double.infinity, unit: 'g'),
        throwsArgumentError,
      );
      expect(
        () => FoodServingSnapshot(amount: 1, unit: '', gramsPerUnit: 1),
        throwsArgumentError,
      );
      expect(
        () => FoodServingSnapshot(
          amount: 1,
          unit: 'g',
          gramsPerUnit: double.infinity,
        ),
        throwsArgumentError,
      );
    },
  );
  test(
    'stale queued edit is rejected instead of restoring an old name',
    () async {
      final second = LocalMacroStore(box);
      await store.addFoodEntry(food('item'));
      final original = store.listFoodEntries().single;
      final rename = FoodLogEntry(
        id: 'item',
        date: day,
        name: 'renamed',
        nutrition: original.nutrition,
      );
      final changeCalories = food(
        'item',
        nutrition: const NutritionValues(calories: 12),
      );
      final first = store.updateFoodEntry(rename, expected: original);
      final secondWrite = second.updateFoodEntry(
        changeCalories,
        expected: original,
      );
      final check = expectLater(
        secondWrite,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Food entry has changed since it was loaded',
          ),
        ),
      );
      await first;
      await check;
      await reopen();
      expect(store.listFoodEntries().single.name, 'renamed');
      expect(store.listFoodEntries().single.nutrition.calories, isNull);
    },
  );
  test(
    'category deletion uncategorizes before rejecting stale edit, and queue recovers',
    () async {
      final second = LocalMacroStore(box);
      await store.addFoodCategory(
        FoodCategory(id: 'cat', date: day, name: 'Meal'),
      );
      final portion = FoodServingSnapshot(
        amount: 2,
        unit: '杯',
        sourceLabel: 'source',
      );
      await store.addFoodEntry(
        food(
          'item',
          category: 'cat',
          serving: portion,
          nutrition: const NutritionValues(calories: 3),
        ),
      );
      final original = store.listFoodEntries().single;
      final deletion = store.deleteFoodCategory(day, 'cat');
      final stale = second.updateFoodEntry(
        food('item', nutrition: const NutritionValues(calories: 5)),
        expected: original,
      );
      final check = expectLater(
        stale,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Food entry has changed since it was loaded',
          ),
        ),
      );
      await deletion;
      await check;
      await second.addFoodEntry(food('next'));
      await reopen();
      final saved = store.listFoodEntries().first;
      expect(saved.categoryId, isNull);
      expect(saved.nutrition.calories, 3);
      expect(saved.serving!.sourceLabel, 'source');
      expect(store.listFoodEntries().length, 2);
    },
  );
  test(
    'expected compares every field by value and never writes on conflicts',
    () async {
      final s = FoodServingSnapshot(
        amount: 2,
        unit: '杯',
        gramsPerUnit: 1.5,
        sourceLabel: '源',
      );
      const n = NutritionValues(
        calories: 0,
        fiberG: null,
        proteinG: 2.75,
        fatG: 0,
        carbsG: null,
      );
      await store.addFoodEntry(food('item', serving: s, nutrition: n));
      FoodLogEntry expected({
        String id = 'item',
        DateTime? date,
        String name = 'item',
        String? category,
        NutritionValues nutrition = n,
        FoodServingSnapshot? serving,
      }) => FoodLogEntry(
        id: id,
        date: date ?? day,
        name: name,
        categoryId: category,
        nutrition: nutrition,
        serving: serving,
      );
      final same = expected(
        date: DateTime(2026, 4, 5, 18),
        serving: FoodServingSnapshot(
          amount: 2,
          unit: '杯',
          gramsPerUnit: 1.5,
          sourceLabel: '源',
        ),
      );
      await store.updateFoodEntry(
        food('item', serving: s, nutrition: n),
        expected: same,
      );
      final unchanged = box.get('foodEntries');
      final mismatches = [
        expected(id: 'other', serving: s),
        expected(date: day.add(const Duration(days: 1)), serving: s),
        expected(name: 'other', serving: s),
        expected(category: 'cat', serving: s),
        expected(
          serving: s,
          nutrition: const NutritionValues(
            calories: null,
            proteinG: 2.75,
            fatG: 0,
          ),
        ),
        expected(
          serving: s,
          nutrition: const NutritionValues(
            calories: 0,
            fiberG: 0,
            proteinG: 2.75,
            fatG: 0,
          ),
        ),
        expected(
          serving: s,
          nutrition: const NutritionValues(
            calories: 0,
            proteinG: 2.750000000000001,
            fatG: 0,
          ),
        ),
        expected(
          serving: s,
          nutrition: const NutritionValues(
            calories: 0,
            proteinG: 2.75,
            fatG: null,
          ),
        ),
        expected(
          serving: s,
          nutrition: const NutritionValues(
            calories: 0,
            proteinG: 2.75,
            fatG: 0,
            carbsG: 0,
          ),
        ),
        expected(),
        expected(
          serving: FoodServingSnapshot(
            amount: 2.1,
            unit: '杯',
            gramsPerUnit: 1.5,
            sourceLabel: '源',
          ),
        ),
        expected(
          serving: FoodServingSnapshot(
            amount: 2,
            unit: 'cup',
            gramsPerUnit: 1.5,
            sourceLabel: '源',
          ),
        ),
        expected(
          serving: FoodServingSnapshot(amount: 2, unit: '杯', sourceLabel: '源'),
        ),
        expected(
          serving: FoodServingSnapshot(amount: 2, unit: '杯', gramsPerUnit: 1.5),
        ),
      ];
      for (final stale in mismatches) {
        await expectLater(
          Future.sync(
            () => store.updateFoodEntry(
              food('item', nutrition: const NutritionValues(calories: 100)),
              expected: stale,
            ),
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Food entry has changed since it was loaded',
            ),
          ),
        );
        expect(box.get('foodEntries'), unchanged);
        await expectLater(
          store.deleteFoodEntry('item', expected: stale),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Food entry has changed since it was loaded',
            ),
          ),
        );
        expect(box.get('foodEntries'), unchanged);
      }
      await reopen();
      expect(box.get('foodEntries'), unchanged);
      final beforeDelete = store.listFoodEntries().single;
      await store.deleteFoodEntry('item');
      await expectLater(
        Future.sync(
          () => store.updateFoodEntry(food('item'), expected: beforeDelete),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Food entry has changed since it was loaded',
          ),
        ),
      );
    },
  );
  test(
    'stale delete waits for prior blocked update and preserves it',
    () async {
      await store.addFoodEntry(food('item'));
      final gated = _GateBox(box);
      final writer = LocalMacroStore(gated);
      final deleter = LocalMacroStore(gated);
      final original = deleter.listFoodEntries().single;
      final update = writer.updateFoodEntry(
        FoodLogEntry(
          id: 'item',
          date: day,
          name: 'changed',
          nutrition: const NutritionValues(calories: 2),
        ),
        expected: original,
      );
      expect(deleter.listFoodEntries().single.name, 'item');
      final deletion = deleter.deleteFoodEntry('item', expected: original);
      final check = expectLater(
        deletion,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Food entry has changed since it was loaded',
          ),
        ),
      );
      gated.release.complete();
      await update;
      await check;
      await reopen();
      expect(store.listFoodEntries().single.name, 'changed');
      expect(store.listFoodEntries().single.nutrition.calories, 2);
    },
  );
  test(
    'category change invalidates queued deletion with no food data loss',
    () async {
      await store.addFoodCategory(
        FoodCategory(id: 'cat', date: day, name: 'Meal'),
      );
      await box.put(
        'foodEntries',
        jsonEncode([
          {
            'id': 'item',
            'date': '2026-04-05',
            'name': 'item',
            'categoryId': 'cat',
            'nutrition': {
              'calories': 0,
              'future': {'x': 1},
            },
            'serving': {
              'amount': 0.5,
              'unit': '杯',
              'future': [1],
            },
            'extra': {'x': 2},
          },
        ]),
      );
      final second = LocalMacroStore(box);
      final original = second.listFoodEntries().single;
      final categoryDeletion = store.deleteFoodCategory(day, 'cat');
      final deletion = second.deleteFoodEntry('item', expected: original);
      final check = expectLater(
        deletion,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Food entry has changed since it was loaded',
          ),
        ),
      );
      await categoryDeletion;
      await check;
      await reopen();
      expect(raw().single, {
        'id': 'item',
        'date': '2026-04-05',
        'name': 'item',
        'categoryId': null,
        'nutrition': {
          'calories': 0,
          'future': {'x': 1},
        },
        'serving': {
          'amount': 0.5,
          'unit': '杯',
          'future': [1],
        },
        'extra': {'x': 2},
      });
    },
  );
  test(
    'matching and legacy deletes succeed; guarded missing delete conflicts',
    () async {
      await store.addFoodEntry(food('item'));
      final original = store.listFoodEntries().single;
      expect(await store.deleteFoodEntry('item', expected: original), isTrue);
      final after = box.get('foodEntries');
      await expectLater(
        store.deleteFoodEntry('item', expected: original),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Food entry has changed since it was loaded',
          ),
        ),
      );
      expect(box.get('foodEntries'), after);
      expect(await store.deleteFoodEntry('item'), isFalse);
      await store.addFoodEntry(food('legacy'));
      expect(await store.deleteFoodEntry('legacy'), isTrue);
      await reopen();
      expect(store.listFoodEntries(), isEmpty);
    },
  );
  test('shared box serializes overlapping mutations across stores', () async {
    final second = LocalMacroStore(box);
    await Future.wait([
      for (var i = 0; i < 40; i++)
        (i.isEven ? store : second).addFoodEntry(
          food(
            '$i',
            serving: FoodServingSnapshot(amount: i + 0.5, unit: 'portion'),
          ),
        ),
    ]);
    await Future.wait([
      for (var i = 0; i < 20; i++)
        (i.isEven ? second : store).deleteFoodEntry('$i'),
    ]);
    await reopen();
    expect(store.listFoodEntries().length, 20);
    expect(
      store.listFoodEntries().map((e) => e.serving!.amount).toSet().length,
      20,
    );
  });
}

class _GateBox implements Box<String> {
  _GateBox(this.inner);
  final Box<String> inner;
  final release = Completer<void>();
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      inner.get(key, defaultValue: defaultValue);
  @override
  Future<void> put(dynamic key, String value) async {
    await release.future;
    await inner.put(key, value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/app_settings.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';

void main() {
  late Directory directory;
  late Box<String> box;
  late LocalMacroStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('macro-store-test-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('macro-store');
    store = LocalMacroStore(box);
  });

  tearDown(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('macro-store');
    await directory.delete(recursive: true);
  });

  test(
    'empty, absent and wrong-day category deletes are scoped no-ops',
    () async {
      final day = DateTime(2026, 4, 5);
      await store.addFoodCategory(
        FoodCategory(id: 'empty', date: day, name: 'Empty'),
      );
      await store.addFoodCategory(
        FoodCategory(id: 'keep', date: day, name: 'Keep'),
      );
      final before = box.get('foodCategories');
      await store.deleteFoodCategory(day.add(const Duration(days: 1)), 'empty');
      await store.deleteFoodCategory(day, 'missing');
      expect(box.get('foodCategories'), before);
      await store.deleteFoodCategory(DateTime(2026, 4, 5, 23), 'empty');
      expect(store.listFoodCategories(day).map((c) => c.id), ['keep']);
      expect(box.get('foodEntries'), isNull);
    },
  );

  test(
    'category deletion preserves other records, raw data and totals after reopen',
    () async {
      final day = DateTime(2026, 4, 5);
      final next = DateTime(2026, 4, 6);
      await box.put(
        'foodCategories',
        jsonEncode([
          {'id': 'target', 'date': '2026-04-05', 'name': 'Target', 'extra': 42},
          {'id': 'other', 'date': '2026-04-05', 'name': 'Other', 'extra': 43},
          {'id': 'next-target', 'date': '2026-04-06', 'name': 'Next'},
        ]),
      );
      final records = [
        {
          'id': 'a',
          'date': '2026-04-05',
          'name': 'A',
          'categoryId': 'target',
          'nutrition': {
            'calories': 100,
            'fiberG': 2,
            'proteinG': 3,
            'fatG': 4,
            'carbsG': 5,
            'extra': 7,
          },
          'extra': 'saved',
        },
        {
          'id': 'b',
          'date': '2026-04-05',
          'name': 'B',
          'categoryId': 'other',
          'nutrition': {'calories': 50},
        },
        {
          'id': 'c',
          'date': '2026-04-06',
          'name': 'C',
          'categoryId': 'next-target',
          'nutrition': {'calories': 200},
        },
        {
          'id': 'd',
          'date': '2026-04-05',
          'name': 'D',
          'categoryId': null,
          'nutrition': {'calories': null},
        },
      ];
      await box.put('foodEntries', jsonEncode(records));
      store.addCalorieAdjustment(_adjustment('adjustment', -10));
      final before = DailyTotals.forDay(
        day,
        foods: store.listFoodEntries(),
        calorieAdjustments: store.listCalorieAdjustments(),
      );
      await store.deleteFoodCategory(day, 'target');
      await box.close();
      box = await Hive.openBox<String>('macro-store');
      final reopened = LocalMacroStore(box);
      final after = DailyTotals.forDay(
        day,
        foods: reopened.listFoodEntries(),
        calorieAdjustments: reopened.listCalorieAdjustments(),
      );
      expect(after.calories, before.calories);
      expect(after.missingFoodCaloriesCount, before.missingFoodCaloriesCount);
      for (final n in Nutrient.values) {
        expect(after.nutrient(n).knownGrams, before.nutrient(n).knownGrams);
        expect(
          after.nutrient(n).missingFoodCount,
          before.nutrient(n).missingFoodCount,
        );
      }
      final expected = List<Map<String, Object?>>.from(
        records.map((e) => Map<String, Object?>.from(e)),
      );
      expected[0]['categoryId'] = null;
      expect(jsonDecode(box.get('foodEntries')!), expected);
      expect(reopened.listFoodCategories(day).map((c) => c.id), ['other']);
      expect(reopened.listFoodCategories(next).map((c) => c.id), [
        'next-target',
      ]);
      expect(
        (jsonDecode(box.get('foodCategories')!) as List).first['extra'],
        42, // Legacy backup is never modified.
      );
      expect(
        (jsonDecode(box.get('foodCategoriesState')!)['records'] as List)
            .first['extra'],
        43,
      );
    },
  );

  for (final failFoodWrite in [true, false]) {
    test(
      'category delete handles failure at ${failFoodWrite ? 'food' : 'category'} write and releases queue',
      () async {
        final fake = _DelayedBox();
        final day = DateTime(2026, 4, 5);
        final first = LocalMacroStore(fake);
        final second = LocalMacroStore(fake);
        final seedCategory = first.addFoodCategory(
          FoodCategory(id: 'meal', date: day, name: 'Meal'),
        );
        fake.succeedNext();
        await seedCategory;
        final seedFood = first.addFoodEntry(
          FoodLogEntry(
            id: 'a',
            date: day,
            name: 'A',
            categoryId: 'meal',
            nutrition: const NutritionValues(calories: 50),
          ),
        );
        fake.succeedNext();
        await seedFood;
        final deletion = first.deleteFoodCategory(day, 'meal');
        final failure = expectLater(deletion, throwsStateError);
        final next = second.addFoodEntry(_food('later', day));
        expect(fake.pendingCount, 1);
        if (!failFoodWrite) {
          fake.succeedNext();
          await Future<void>.delayed(Duration.zero);
          expect(fake.pendingCount, 1);
        }
        fake.failNext();
        await failure;
        await Future<void>.delayed(Duration.zero);
        expect(fake.pendingCount, 1);
        fake.succeedNext();
        await next;
        expect(second.listFoodCategories(day).single.id, 'meal');
        final entries = second.listFoodEntries();
        expect(entries.map((e) => e.id), ['a', 'later']);
        expect(entries.first.categoryId, failFoodWrite ? 'meal' : null);
        expect(entries.first.nutrition.calories, 50);
      },
    );
  }

  test('category delete serializes both writes against other stores', () async {
    final fake = _DelayedBox();
    final day = DateTime(2026, 4, 5);
    final first = LocalMacroStore(fake);
    final second = LocalMacroStore(fake);
    final category = first.addFoodCategory(
      FoodCategory(id: 'meal', date: day, name: 'Meal'),
    );
    fake.succeedNext();
    await category;
    final seed = first.addFoodEntry(
      FoodLogEntry(
        id: 'a',
        date: day,
        name: 'A',
        categoryId: 'meal',
        nutrition: const NutritionValues(calories: 50),
      ),
    );
    fake.succeedNext();
    await seed;
    final deletion = first.deleteFoodCategory(day, 'meal');
    final invalid = second.addFoodEntry(
      FoodLogEntry(
        id: 'bad',
        date: day,
        name: 'Bad',
        categoryId: 'meal',
        nutrition: const NutritionValues(),
      ),
    );
    final invalidFailure = expectLater(invalid, throwsStateError);
    final valid = second.addFoodEntry(_food('good', day));
    expect(fake.pendingCount, 1);
    fake.succeedNext();
    await Future<void>.delayed(Duration.zero);
    expect(fake.pendingCount, 1);
    expect(
      second.listFoodCategories(day),
      isEmpty,
    ); // optimistic category write
    fake.succeedNext();
    await deletion;
    await invalidFailure;
    await Future<void>.delayed(Duration.zero);
    expect(fake.pendingCount, 1);
    fake.succeedNext();
    await valid;
    expect(second.listFoodEntries().map((e) => e.id), ['a', 'good']);
    expect(second.listFoodEntries().first.categoryId, isNull);
  });

  test('ambiguous duplicate categories cannot cause mass deletion', () async {
    final day = DateTime(2026, 4, 5);
    final original = jsonEncode([
      {'id': 'duplicate', 'date': '2026-04-05', 'name': 'One'},
      {'id': 'duplicate', 'date': '2026-04-05', 'name': 'Two'},
    ]);
    await box.put('foodCategories', original);
    await expectLater(
      store.deleteFoodCategory(day, 'duplicate'),
      throwsFormatException,
    );
    expect(box.get('foodCategories'), original);
    expect(box.get('foodEntries'), isNull);
  });

  test('deleting a populated category preserves its food', () async {
    final day = DateTime(2026, 4, 5);
    await store.addFoodCategory(
      FoodCategory(id: 'meal', date: day, name: 'Meal'),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'egg',
        date: day,
        name: 'Egg',
        nutrition: const NutritionValues(calories: 75),
        categoryId: 'meal',
      ),
    );
    await store.deleteFoodCategory(day, 'meal');
    expect(store.listFoodCategories(day), isEmpty);
    expect(store.listFoodEntries().single.categoryId, isNull);
    expect(store.listFoodEntries().single.nutrition.calories, 75);
  });

  test(
    'category and food writes report asynchronous storage failures',
    () async {
      final failing = LocalMacroStore(_FailingBox());
      await expectLater(
        failing.addFoodCategory(
          FoodCategory(id: 'b', date: DateTime(2026, 4, 5), name: 'Breakfast'),
        ),
        throwsStateError,
      );
      await expectLater(
        failing.addFoodEntry(_food('failed-food', DateTime(2026, 4, 5))),
        throwsStateError,
      );
    },
  );

  test(
    'food cannot persist against a category whose optimistic write fails',
    () async {
      final fake = _DelayedBox();
      final first = LocalMacroStore(fake);
      final second = LocalMacroStore(fake);
      final day = DateTime(2026, 4, 5);
      final category = first.addFoodCategory(
        FoodCategory(id: 'snack', date: day, name: 'Snack'),
      );
      final categoryFailure = expectLater(category, throwsStateError);
      final food = second.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: day,
          name: 'Apple',
          nutrition: const NutritionValues(calories: 80),
          categoryId: 'snack',
        ),
      );
      final foodFailure = expectLater(food, throwsStateError);
      expect(fake.pendingCount, 1);
      fake.failNext();
      await categoryFailure;
      await foodFailure;
      expect(fake.persisted['foodEntries'], isNull);
      expect(second.listFoodEntries(), isEmpty);
    },
  );

  test(
    'queued category and food writes persist in order when both succeed',
    () async {
      final fake = _DelayedBox();
      final first = LocalMacroStore(fake);
      final second = LocalMacroStore(fake);
      final day = DateTime(2026, 4, 5);
      final category = first.addFoodCategory(
        FoodCategory(id: 'snack', date: day, name: 'Snack'),
      );
      final food = second.addFoodEntry(
        FoodLogEntry(
          id: 'apple',
          date: day,
          name: 'Apple',
          nutrition: const NutritionValues(calories: 80),
          categoryId: 'snack',
        ),
      );
      expect(fake.pendingCount, 1);
      fake.succeedNext();
      await category;
      await Future<void>.delayed(Duration.zero);
      expect(fake.pendingCount, 1);
      fake.succeedNext();
      await food;
      expect(second.listFoodEntries().single.categoryId, 'snack');
      expect(second.listFoodCategories(day).single.id, 'snack');
    },
  );

  test(
    'failed optimistic food write does not leak into a later write',
    () async {
      final fake = _DelayedBox();
      final firstStore = LocalMacroStore(fake);
      final secondStore = LocalMacroStore(fake);
      final day = DateTime(2026, 4, 5);

      final seed = firstStore.addFoodEntry(_food('existing', day));
      fake.succeedNext();
      await seed;

      final failed = firstStore.addFoodEntry(_food('failed', day));
      final failure = expectLater(failed, throwsStateError);
      final successful = secondStore.addFoodEntry(_food('successful', day));
      expect(fake.pendingCount, 1);
      fake.failNext();
      await failure;
      await Future<void>.delayed(Duration.zero);
      fake.succeedNext();
      await successful;

      final persisted = jsonDecode(fake.persisted['foodEntries']!) as List;
      expect(persisted.map((entry) => entry['id']), ['existing', 'successful']);
      expect(firstStore.listFoodEntries().map((entry) => entry.id), [
        'existing',
        'successful',
      ]);
    },
  );

  test(
    'overlapping update, delete and add run in order across stores',
    () async {
      final fake = _DelayedBox();
      final firstStore = LocalMacroStore(fake);
      final secondStore = LocalMacroStore(fake);
      final day = DateTime(2026, 4, 5);
      final seed = firstStore.addFoodEntry(_food('food', day));
      fake.succeedNext();
      await seed;

      final updated = FoodLogEntry(
        id: 'food',
        date: day,
        name: 'Updated',
        nutrition: const NutritionValues(calories: 90),
      );
      final update = firstStore.updateFoodEntry(updated);
      final deletion = secondStore.deleteFoodEntry('food');
      final addition = firstStore.addFoodEntry(_food('food', day));
      expect(fake.pendingCount, 1);
      fake.succeedNext();
      await update;
      await Future<void>.delayed(Duration.zero);
      final afterUpdate = jsonDecode(fake.persisted['foodEntries']!) as List;
      expect(afterUpdate.single['name'], 'Updated');
      expect(fake.pendingCount, 1);
      fake.succeedNext();
      expect(await deletion, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(fake.pendingCount, 1);
      fake.succeedNext();
      await addition;
      final persisted = jsonDecode(fake.persisted['foodEntries']!) as List;
      expect(persisted, hasLength(1));
      expect(persisted.single['name'], 'Mystery soup');
    },
  );

  test('a queued validation failure does not block later writes', () async {
    final fake = _DelayedBox();
    final firstStore = LocalMacroStore(fake);
    final secondStore = LocalMacroStore(fake);
    final day = DateTime(2026, 4, 5);
    final initial = firstStore.addFoodEntry(_food('food', day));
    final duplicate = secondStore.addFoodEntry(_food('food', day));
    final failure = expectLater(duplicate, throwsStateError);
    final next = firstStore.addFoodEntry(_food('other', day));
    expect(fake.pendingCount, 1);
    fake.succeedNext();
    await initial;
    await failure;
    await Future<void>.delayed(Duration.zero);
    expect(fake.pendingCount, 1);
    fake.succeedNext();
    await next;
    final persisted = jsonDecode(fake.persisted['foodEntries']!) as List;
    expect(persisted.map((entry) => entry['id']), ['food', 'other']);
  });

  test(
    'synchronous storage throws are future errors and release the queue',
    () async {
      final fake = _SyncFailingBox();
      final store = LocalMacroStore(fake);
      final day = DateTime(2026, 4, 5);
      final failed = store.addFoodEntry(_food('failed', day));
      final failure = expectLater(failed, throwsStateError);
      final next = store.addFoodEntry(_food('next', day));
      await failure;
      await Future<void>.delayed(Duration.zero);
      fake.succeedNext();
      await next;
      final persisted = jsonDecode(fake.persisted['foodEntries']!) as List;
      expect(persisted.map((entry) => entry['id']), ['next']);
    },
  );

  test('food cannot be assigned to a category from a different day', () async {
    await store.addFoodCategory(
      FoodCategory(id: 'snack', date: DateTime(2026, 4, 5), name: 'Snack'),
    );
    expect(
      () => store.addFoodEntry(
        FoodLogEntry(
          id: 'wrong-day',
          date: DateTime(2026, 4, 6),
          name: 'Apple',
          nutrition: const NutritionValues(calories: 80),
          categoryId: 'snack',
        ),
      ),
      throwsStateError,
    );
    expect(store.listFoodEntries(), isEmpty);
  });

  test(
    'category and its food survive reopening but belong only to their day',
    () async {
      final day = DateTime(2026, 4, 5);
      await store.addFoodCategory(
        FoodCategory(id: 'breakfast', date: day, name: 'Breakfast'),
      );
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'egg',
          date: day,
          name: 'Egg',
          nutrition: const NutritionValues(calories: 75),
          categoryId: 'breakfast',
        ),
      );
      await box.close();
      box = await Hive.openBox<String>('macro-store');
      final reopened = LocalMacroStore(box);
      expect(reopened.listFoodCategories(day).single.name, 'Breakfast');
      expect(reopened.listFoodCategories(DateTime(2026, 4, 6)), isEmpty);
      expect(reopened.listFoodEntries().single.categoryId, 'breakfast');
    },
  );

  test(
    'explicit fiber, protein and fat survive Hive reopen without rewriting settings',
    () async {
      final settings = AppSettings(
        calorieGoal: 1900,
        enabledNutrients: {Nutrient.fiber, Nutrient.protein, Nutrient.fat},
        nutrientOrder: [
          Nutrient.fiber,
          Nutrient.fat,
          Nutrient.protein,
          Nutrient.carbohydrates,
        ],
        nutrientGoals: {
          Nutrient.fiber: 31,
          Nutrient.protein: 125,
          Nutrient.fat: 65,
          Nutrient.carbohydrates: 220,
        },
      );
      store.saveSettings(settings);
      await box.flush();
      final original = box.get('settings');
      await box.close();
      box = await Hive.openBox<String>('macro-store');
      final reopened = LocalMacroStore(box);
      expect(reopened.loadSettings(), settings);
      expect(box.get('settings'), original);
      await box.close();
      box = await Hive.openBox<String>('macro-store');
      expect(LocalMacroStore(box).loadSettings(), settings);
      expect(box.get('settings'), original);
    },
  );

  test(
    'settings and entries persist through JSON in the injected box',
    () async {
      final settings = AppSettings(
        calorieGoal: 2100,
        enabledNutrients: {Nutrient.protein, Nutrient.carbohydrates},
        nutrientGoals: {Nutrient.protein: 120},
      );
      store.saveSettings(settings);
      await store.addFoodEntry(_food('food-1', DateTime(2026, 4, 5, 23, 45)));
      store.addCalorieAdjustment(
        CalorieAdjustment(
          id: 'adjustment-1',
          date: DateTime(2026, 4, 5, 9, 30),
          calories: -25,
        ),
      );

      await box.close();
      box = await Hive.openBox<String>('macro-store');
      final reopened = LocalMacroStore(box);
      expect(reopened.loadSettings(), settings);
      final foods = reopened.listFoodEntries();
      expect(foods, hasLength(1));
      expect(foods.single.date, DateTime(2026, 4, 5));
      expect(foods.single.nutrition.calories, 180);
      expect(foods.single.nutrition.fiberG, isNull);
      expect(foods.single.nutrition.proteinG, 8);
      expect(foods.single.nutrition.fatG, isNull);
      expect(foods.single.nutrition.carbsG, isNull);
      final adjustments = reopened.listCalorieAdjustments();
      expect(adjustments, hasLength(1));
      expect(adjustments.single.date, DateTime(2026, 4, 5));
      expect(adjustments.single.calories, -25);
    },
  );

  test(
    'food additions reject duplicate ids and updates replace matching entries',
    () async {
      await store.addFoodEntry(_food('food-1', DateTime(2026, 4, 5)));
      expect(
        () => store.addFoodEntry(_food('food-1', DateTime(2026, 4, 6))),
        throwsStateError,
      );
      final updated = FoodLogEntry(
        id: 'food-1',
        date: DateTime(2026, 4, 7),
        name: 'Updated food',
        nutrition: const NutritionValues(calories: 90),
      );
      await store.updateFoodEntry(updated);
      final result = store.listFoodEntries().single;
      expect(result.id, updated.id);
      expect(result.date, updated.date);
      expect(result.name, updated.name);
      expect(result.nutrition.calories, updated.nutrition.calories);
    },
  );

  test('food updates and deletes require an existing id', () async {
    expect(
      () => store.updateFoodEntry(_food('missing', DateTime(2026, 4, 5))),
      throwsStateError,
    );
    expect(await store.deleteFoodEntry('missing'), isFalse);
    await store.addFoodEntry(_food('food-1', DateTime(2026, 4, 5)));
    expect(await store.deleteFoodEntry('food-1'), isTrue);
    expect(store.listFoodEntries(), isEmpty);
  });

  test(
    'calorie adjustments support duplicate, update, and delete behavior',
    () {
      final adjustment = _adjustment('cal-1', 5);
      store.addCalorieAdjustment(adjustment);
      expect(() => store.addCalorieAdjustment(adjustment), throwsStateError);
      final updated = _adjustment('cal-1', -10);
      store.updateCalorieAdjustment(updated);
      final result = store.listCalorieAdjustments().single;
      expect(result.id, updated.id);
      expect(result.calories, updated.calories);
      expect(
        () => store.updateCalorieAdjustment(_adjustment('missing', 1)),
        throwsStateError,
      );
      expect(store.deleteCalorieAdjustment('cal-1'), isTrue);
      expect(store.deleteCalorieAdjustment('cal-1'), isFalse);
      expect(store.listCalorieAdjustments(), isEmpty);
    },
  );
}

class _FailingBox implements Box<String> {
  @override
  String? get(dynamic key, {String? defaultValue}) => defaultValue;

  @override
  Future<void> put(dynamic key, String value) async =>
      throw StateError('storage failed');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DelayedBox implements Box<String> {
  final Map<dynamic, String> visible = {};
  final Map<dynamic, String> persisted = {};
  final List<Completer<void>> _pending = [];

  int get pendingCount => _pending.length;

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      visible[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, String value) async {
    final before = visible[key];
    visible[key] = value;
    final completion = Completer<void>();
    _pending.add(completion);
    try {
      await completion.future;
      persisted[key] = value;
    } catch (_) {
      if (before == null) {
        visible.remove(key);
      } else {
        visible[key] = before;
      }
      rethrow;
    }
  }

  void succeedNext() => _pending.removeAt(0).complete();

  void failNext() =>
      _pending.removeAt(0).completeError(StateError('storage failed'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SyncFailingBox extends _DelayedBox {
  bool _failNext = true;

  @override
  Future<void> put(dynamic key, String value) {
    if (_failNext) {
      _failNext = false;
      throw StateError('storage failed synchronously');
    }
    return super.put(key, value);
  }
}

FoodLogEntry _food(String id, DateTime date) => FoodLogEntry(
  id: id,
  date: date,
  name: 'Mystery soup',
  nutrition: const NutritionValues(calories: 180, proteinG: 8),
);

CalorieAdjustment _adjustment(String id, double calories) =>
    CalorieAdjustment(id: id, date: DateTime(2026, 4, 5), calories: calories);

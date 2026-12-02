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
    'settings and entries persist through JSON in the injected box',
    () async {
      final settings = AppSettings(
        calorieGoal: 2100,
        enabledNutrients: {Nutrient.protein, Nutrient.carbohydrates},
        nutrientGoals: {Nutrient.protein: 120},
      );
      store.saveSettings(settings);
      store.addFoodEntry(_food('food-1', DateTime(2026, 4, 5, 23, 45)));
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
    () {
      store.addFoodEntry(_food('food-1', DateTime(2026, 4, 5)));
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
      store.updateFoodEntry(updated);
      final result = store.listFoodEntries().single;
      expect(result.id, updated.id);
      expect(result.date, updated.date);
      expect(result.name, updated.name);
      expect(result.nutrition.calories, updated.nutrition.calories);
    },
  );

  test('food updates and deletes require an existing id', () {
    expect(
      () => store.updateFoodEntry(_food('missing', DateTime(2026, 4, 5))),
      throwsStateError,
    );
    expect(store.deleteFoodEntry('missing'), isFalse);
    store.addFoodEntry(_food('food-1', DateTime(2026, 4, 5)));
    expect(store.deleteFoodEntry('food-1'), isTrue);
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

FoodLogEntry _food(String id, DateTime date) => FoodLogEntry(
  id: id,
  date: date,
  name: 'Mystery soup',
  nutrition: const NutritionValues(calories: 180, proteinG: 8),
);

CalorieAdjustment _adjustment(String id, double calories) =>
    CalorieAdjustment(id: id, date: DateTime(2026, 4, 5), calories: calories);

import 'dart:async';
import 'dart:convert';

import 'package:hive_ce/hive.dart';

import '../domain/app_settings.dart';
import '../domain/daily_totals.dart';

/// JSON-backed local persistence for macro-tracking data.
///
/// The caller owns and initializes [box]. Dates are stored as local-calendar
/// date components, not instants, so timezone changes cannot shift a log day.
class LocalMacroStore {
  static const _settingsKey = 'settings';
  static const _appearanceKey = 'appearance';

  /// Unknown values are left untouched so a newer app can still read them.
  bool loadForestDusk() => _box.get(_appearanceKey) == 'forestDusk';

  Future<void> saveForestDusk(bool enabled) =>
      _box.put(_appearanceKey, enabled ? 'forestDusk' : 'nighttimeSolarpunk');
  static const _foodsKey = 'foodEntries';
  static const _categoriesKey = 'foodCategories';
  static const _adjustmentsKey = 'calorieAdjustments';
  // A box may be injected into several stores. Keep its read/modify/write
  // operations together without retaining boxes after they are no longer used.
  static final _writeQueues = Expando<_DiaryWriteQueue>();

  final Box<String> _box;

  LocalMacroStore(Box<String> box) : _box = box;

  AppSettings? loadSettings() {
    final encoded = _box.get(_settingsKey);
    if (encoded == null) return null;
    return AppSettings.fromJson(_asJsonMap(jsonDecode(encoded)));
  }

  void saveSettings(AppSettings settings) {
    _box.put(_settingsKey, jsonEncode(settings.toJson()));
  }

  List<FoodLogEntry> listFoodEntries() => _readList(_foodsKey, _foodFromJson);

  /// Categories are shown only on their own calendar day, including in history.
  List<FoodCategory> listFoodCategories(DateTime day) =>
      _readList(_categoriesKey, _categoryFromJson)
          .where((category) => _dateToJson(category.date) == _dateToJson(day))
          .toList();

  Future<void> addFoodCategory(FoodCategory category) {
    if (category.name.trim().isEmpty) {
      throw ArgumentError('Enter a category name');
    }
    return _serializeWrite(() {
      final categories = _readList(_categoriesKey, _categoryFromJson);
      if (categories.any((existing) => existing.id == category.id)) {
        throw StateError('Food category already exists');
      }
      categories.add(
        FoodCategory(
          id: category.id,
          date: category.date,
          name: category.name.trim(),
        ),
      );
      return Future.sync(
        () => _writeList(_categoriesKey, categories, _categoryToJson),
      );
    });
  }

  /// Removes a category on its calendar day without deleting any food.
  /// If category persistence fails after food persistence, the food remains
  /// safely uncategorized and the error is returned to the caller.
  Future<void> deleteFoodCategory(DateTime date, String categoryId) {
    return _serializeWrite(() async {
      final day = _dateToJson(date);
      final categories = _readList(_categoriesKey, (json) => json);
      final matching = categories.where((json) {
        final category = _categoryFromJson(json);
        return category.id == categoryId && _dateToJson(category.date) == day;
      }).toList();
      if (matching.isEmpty) return;
      if (matching.length != 1) {
        throw StateError('Ambiguous food category for selected day');
      }

      final foods = _readList(_foodsKey, (json) => json);
      var changed = false;
      for (var i = 0; i < foods.length; i++) {
        final food = _foodFromJson(foods[i]);
        if (food.categoryId == categoryId && _dateToJson(food.date) == day) {
          foods[i] = {...foods[i], 'categoryId': null};
          changed = true;
        }
      }
      if (changed) await _writeList(_foodsKey, foods, (json) => json);
      categories.removeWhere((json) => matching.contains(json));
      await _writeList(_categoriesKey, categories, (json) => json);
    });
  }

  Future<void> addFoodEntry(FoodLogEntry entry) {
    return _serializeWrite(() {
      _validateFoodCategory(entry);
      final entries = listFoodEntries();
      if (entries.any((existing) => existing.id == entry.id)) {
        throw StateError('Food entry already exists: ${entry.id}');
      }
      entries.add(entry);
      return Future.sync(() => _writeList(_foodsKey, entries, _foodToJson));
    });
  }

  Future<void> updateFoodEntry(FoodLogEntry entry) {
    return _serializeWrite(() {
      _validateFoodCategory(entry);
      final entries = listFoodEntries();
      final index = entries.indexWhere((existing) => existing.id == entry.id);
      if (index < 0) throw StateError('Food entry does not exist: ${entry.id}');
      entries[index] = entry;
      return Future.sync(() => _writeList(_foodsKey, entries, _foodToJson));
    });
  }

  void _validateFoodCategory(FoodLogEntry entry) {
    final id = entry.categoryId;
    if (id != null && !listFoodCategories(entry.date).any((c) => c.id == id)) {
      throw StateError('Food category must belong to the selected day');
    }
  }

  Future<bool> deleteFoodEntry(String id) {
    return _serializeWrite(() async {
      final entries = listFoodEntries();
      final index = entries.indexWhere((entry) => entry.id == id);
      if (index < 0) return false;
      entries.removeAt(index);
      await _writeList(_foodsKey, entries, _foodToJson);
      return true;
    });
  }

  Future<T> _serializeWrite<T>(Future<T> Function() write) {
    final queue = _writeQueues[_box] ??= _DiaryWriteQueue();
    final previous = queue.tail;
    final finished = Completer<void>();
    queue.tail = finished.future;

    void release() {
      if (identical(queue.tail, finished.future)) queue.tail = null;
      finished.complete();
    }

    late final Future<T> result;
    try {
      // Start an idle queue immediately, preserving synchronous validation.
      result = previous == null ? write() : previous.then((_) => write());
    } catch (_) {
      release();
      rethrow;
    }
    // The gate always succeeds; callers still receive the original error.
    result.then<void>(
      (_) => release(),
      onError: (Object _, StackTrace _) {
        release();
      },
    );
    return result;
  }

  List<CalorieAdjustment> listCalorieAdjustments() =>
      _readList(_adjustmentsKey, _adjustmentFromJson);

  void addCalorieAdjustment(CalorieAdjustment entry) {
    final entries = listCalorieAdjustments();
    if (entries.any((existing) => existing.id == entry.id)) {
      throw StateError('Calorie adjustment already exists: ${entry.id}');
    }
    entries.add(entry);
    _writeList(_adjustmentsKey, entries, _adjustmentToJson);
  }

  void updateCalorieAdjustment(CalorieAdjustment entry) {
    final entries = listCalorieAdjustments();
    final index = entries.indexWhere((existing) => existing.id == entry.id);
    if (index < 0) {
      throw StateError('Calorie adjustment does not exist: ${entry.id}');
    }
    entries[index] = entry;
    _writeList(_adjustmentsKey, entries, _adjustmentToJson);
  }

  bool deleteCalorieAdjustment(String id) {
    final entries = listCalorieAdjustments();
    final index = entries.indexWhere((entry) => entry.id == id);
    if (index < 0) return false;
    entries.removeAt(index);
    _writeList(_adjustmentsKey, entries, _adjustmentToJson);
    return true;
  }

  List<T> _readList<T>(String key, T Function(Map<String, dynamic>) decode) {
    final encoded = _box.get(key);
    if (encoded == null) return <T>[];
    final decoded = jsonDecode(encoded);
    if (decoded is! List) {
      throw FormatException('$key must contain a JSON list');
    }
    return decoded
        .map((item) => decode(_asJsonMap(item)))
        .toList(growable: true);
  }

  Future<void> _writeList<T>(
    String key,
    List<T> entries,
    Map<String, Object?> Function(T) encode,
  ) {
    return _box.put(key, jsonEncode(entries.map(encode).toList()));
  }

  static Map<String, dynamic> _asJsonMap(Object? value) {
    if (value is! Map) throw const FormatException('Expected a JSON object');
    return value.map((key, value) {
      if (key is! String) {
        throw const FormatException('JSON object keys must be strings');
      }
      return MapEntry(key, value);
    });
  }

  static Map<String, Object?> _foodToJson(FoodLogEntry entry) => {
    'id': entry.id,
    'date': _dateToJson(entry.date),
    'name': entry.name,
    'categoryId': entry.categoryId,
    'nutrition': {
      'calories': entry.nutrition.calories,
      'fiberG': entry.nutrition.fiberG,
      'proteinG': entry.nutrition.proteinG,
      'fatG': entry.nutrition.fatG,
      'carbsG': entry.nutrition.carbsG,
    },
  };

  static FoodLogEntry _foodFromJson(Map<String, dynamic> json) {
    final nutrition = _asJsonMap(json['nutrition']);
    return FoodLogEntry(
      id: _requiredString(json, 'id'),
      date: _dateFromJson(json['date']),
      name: _requiredString(json, 'name'),
      categoryId: json['categoryId'] as String?,
      nutrition: NutritionValues(
        calories: _nullableNumber(nutrition['calories']),
        fiberG: _nullableNumber(nutrition['fiberG']),
        proteinG: _nullableNumber(nutrition['proteinG']),
        fatG: _nullableNumber(nutrition['fatG']),
        carbsG: _nullableNumber(nutrition['carbsG']),
      ),
    );
  }

  static Map<String, Object?> _categoryToJson(FoodCategory category) => {
    'id': category.id,
    'date': _dateToJson(category.date),
    'name': category.name,
  };

  static FoodCategory _categoryFromJson(Map<String, dynamic> json) =>
      FoodCategory(
        id: _requiredString(json, 'id'),
        date: _dateFromJson(json['date']),
        name: _requiredString(json, 'name'),
      );

  static Map<String, Object?> _adjustmentToJson(CalorieAdjustment entry) => {
    'id': entry.id,
    'date': _dateToJson(entry.date),
    'calories': entry.calories,
  };

  static CalorieAdjustment _adjustmentFromJson(Map<String, dynamic> json) =>
      CalorieAdjustment(
        id: _requiredString(json, 'id'),
        date: _dateFromJson(json['date']),
        calories: _requiredNumber(json['calories'], 'calories'),
      );

  static String _dateToJson(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static DateTime _dateFromJson(Object? value) {
    if (value is! String) throw const FormatException('date must be a string');
    final parts = value.split('-');
    if (parts.length != 3) throw const FormatException('Invalid calendar date');
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) {
      throw const FormatException('Invalid calendar date');
    }
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw const FormatException('Invalid calendar date');
    }
    return date;
  }

  static String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String) throw FormatException('$key must be a string');
    return value;
  }

  static double? _nullableNumber(Object? value) {
    if (value == null) return null;
    if (value is! num || !value.isFinite) {
      throw const FormatException('Expected a finite number or null');
    }
    return value.toDouble();
  }

  static double _requiredNumber(Object? value, String name) {
    final number = _nullableNumber(value);
    if (number == null) throw FormatException('$name must be a number');
    return number;
  }
}

class _DiaryWriteQueue {
  Future<void>? tail;
}

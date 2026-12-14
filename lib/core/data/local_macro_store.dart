import 'dart:async';
import 'dart:convert';
import 'dart:math';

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
  static const _categoryStateKey = 'foodCategoriesState';
  static const _adjustmentsKey = 'calorieAdjustments';
  // A box may be injected into several stores. Keep its read/modify/write
  // operations together without retaining boxes after they are no longer used.
  static final _writeQueues = Expando<_DiaryWriteQueue>();

  final Box<String> _box;

  LocalMacroStore(Box<String> box) : _box = box;

  /// Identity shared by store wrappers over the same open box.
  Object get notificationIdentity => _box;

  AppSettings? loadSettings() {
    final encoded = _box.get(_settingsKey);
    if (encoded == null) return null;
    return AppSettings.fromJson(_asJsonMap(jsonDecode(encoded)));
  }

  void saveSettings(AppSettings settings) {
    _box.put(_settingsKey, jsonEncode(settings.toJson()));
  }

  List<FoodLogEntry> listFoodEntries() => _readList(_foodsKey, _foodFromJson);

  /// Reads without migrating or initializing the selected day.
  List<FoodCategory> listFoodCategories(DateTime day) => _readCategoryState()
      .records
      .map(_categoryFromJson)
      .where((category) => _dateToJson(category.date) == _dateToJson(day))
      .toList();

  /// Adds missing defaults only on the first explicit initialization of a day.
  Future<void> ensureFoodCategoriesForDay(DateTime day) {
    // Only inspect the marker outside the queue when no queued or in-flight
    // category operation can have made Hive's visible state optimistic.
    if ((_writeQueues[_box]?.categoryWrites ?? 0) == 0) {
      try {
        if (_readCategoryState().days.contains(_dateToJson(day))) {
          return Future.value();
        }
      } catch (_) {
        // Validate again in queue order, preserving the existing error timing.
      }
    }
    return _serializeWrite(() {
      final state = _readCategoryState();
      final date = _dateToJson(day);
      if (state.days.contains(date)) return Future.value();
      final names = state.records
          .map(_categoryFromJson)
          .where((c) => _dateToJson(c.date) == date)
          .map((c) => c.name.trim().toLowerCase())
          .toSet();
      names.addAll(state.deletedDefaults[date] ?? const <String>[]);
      final ids = state.records.map((r) => _categoryFromJson(r).id).toSet();
      final random = Random.secure();
      for (final name in ['Breakfast', 'Lunch', 'Dinner']) {
        if (names.contains(name.toLowerCase())) continue;
        String id;
        do {
          id =
              'category-${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
        } while (!ids.add(id));
        state.records.add({'id': id, 'date': date, 'name': name});
      }
      state.days.add(date);
      return Future.sync(() => _writeCategoryState(state));
    }, categoryWrite: true);
  }

  /// Renames exactly one record, retaining its id, date and unknown fields.
  Future<void> renameFoodCategory(DateTime date, String id, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('Enter a category name');
    return _serializeWrite(() {
      final state = _readCategoryState();
      final day = _dateToJson(date);
      final matches = state.records.where((r) {
        final c = _categoryFromJson(r);
        return c.id == id && _dateToJson(c.date) == day;
      }).toList();
      if (matches.length != 1) {
        throw StateError('Missing or ambiguous food category');
      }
      if (state.records.any((r) {
        final c = _categoryFromJson(r);
        return !identical(r, matches.single) &&
            _dateToJson(c.date) == day &&
            c.name.trim().toLowerCase() == trimmed.toLowerCase();
      })) {
        throw StateError('Food category name already exists on this day');
      }
      final oldName = _categoryFromJson(
        matches.single,
      ).name.trim().toLowerCase();
      if (!state.days.contains(day) &&
          oldName != trimmed.toLowerCase() &&
          ['breakfast', 'lunch', 'dinner'].contains(oldName)) {
        final deleted = state.deletedDefaults.putIfAbsent(
          day,
          () => <String>[],
        );
        if (!deleted.contains(oldName)) deleted.add(oldName);
      }
      matches.single['name'] = trimmed;
      return Future.sync(() => _writeCategoryState(state));
    }, categoryWrite: true);
  }

  _CategoryState _readCategoryState() {
    final encoded = _box.get(_categoryStateKey);
    if (encoded == null) {
      final records = _readList(_categoriesKey, (json) => json);
      _validateCategoryRecords(records);
      return _CategoryState({'version': 1}, records, <String>[], {});
    }
    final root = _asJsonMap(jsonDecode(encoded));
    if (root['version'] != 1 ||
        root['records'] is! List ||
        root['days'] is! List) {
      throw const FormatException('Unsupported or invalid food category state');
    }
    final records = (root['records'] as List).map(_asJsonMap).toList();
    _validateCategoryRecords(records);
    final days = <String>[];
    for (final value in root['days'] as List) {
      final parsed = _dateFromJson(value);
      if (value != _dateToJson(parsed) || days.contains(value)) {
        throw const FormatException('Invalid initialized category day');
      }
      days.add(value as String);
    }
    final deleted = <String, List<String>>{};
    if (root.containsKey('deletedDefaults')) {
      final raw = _asJsonMap(root['deletedDefaults']);
      for (final entry in raw.entries) {
        final parsed = _dateFromJson(entry.key);
        if (entry.key != _dateToJson(parsed) || entry.value is! List) {
          throw const FormatException('Invalid category tombstones');
        }
        final names = <String>[];
        for (final name in entry.value as List) {
          if (name is! String ||
              !['breakfast', 'lunch', 'dinner'].contains(name) ||
              names.contains(name)) {
            throw const FormatException('Invalid category tombstone');
          }
          names.add(name);
        }
        deleted[entry.key] = names;
      }
    }
    return _CategoryState(root, records, days, deleted);
  }

  static void _validateCategoryRecords(List<Map<String, dynamic>> records) {
    final ids = <String>{};
    for (final record in records) {
      final category = _categoryFromJson(record);
      if (!ids.add(category.id)) {
        throw FormatException('Duplicate food category id: ${category.id}');
      }
    }
  }

  Future<void> _writeCategoryState(_CategoryState state) => _box.put(
    _categoryStateKey,
    jsonEncode({
      ...state.root,
      'version': 1,
      'records': state.records,
      'days': state.days,
      'deletedDefaults': state.deletedDefaults,
    }),
  );

  /// Persists one category, rejecting duplicate IDs and same-day names.
  ///
  /// A failed Hive write may nevertheless have committed (for example, if
  /// compaction throws afterward). After an error, callers must read
  /// [listFoodCategories] before allowing a retry or further category edits,
  /// and refresh their displayed state from that read. If readback fails,
  /// callers must report the outcome as uncertain and block such edits until
  /// storage can be read reliably. The original write error is still reported.
  Future<void> addFoodCategory(FoodCategory category) {
    if (category.name.trim().isEmpty) {
      throw ArgumentError('Enter a category name');
    }
    return _serializeWrite(() {
      final state = _readCategoryState();
      final categories = state.records.map(_categoryFromJson).toList();
      if (categories.any((existing) => existing.id == category.id)) {
        throw StateError('Food category already exists');
      }
      if (categories.any(
        (existing) =>
            _dateToJson(existing.date) == _dateToJson(category.date) &&
            existing.name.trim().toLowerCase() ==
                category.name.trim().toLowerCase(),
      )) {
        throw StateError('Food category name already exists on this day');
      }
      state.records.add(
        _categoryToJson(
          FoodCategory(
            id: category.id,
            date: category.date,
            name: category.name.trim(),
          ),
        ),
      );
      return Future.sync(() => _writeCategoryState(state));
    }, categoryWrite: true);
  }

  /// Removes a category on its calendar day without deleting any food.
  /// If category persistence fails after food persistence, the food remains
  /// safely uncategorized and the error is returned to the caller.
  Future<void> deleteFoodCategory(DateTime date, String categoryId) {
    return _serializeWrite(() async {
      final day = _dateToJson(date);
      final state = _readCategoryState();
      final categories = state.records;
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
      final deletedName = _categoryFromJson(
        matching.single,
      ).name.trim().toLowerCase();
      categories.removeWhere((json) => matching.contains(json));
      if (!state.days.contains(day) &&
          ['breakfast', 'lunch', 'dinner'].contains(deletedName)) {
        final deleted = state.deletedDefaults.putIfAbsent(
          day,
          () => <String>[],
        );
        if (!deleted.contains(deletedName)) deleted.add(deletedName);
      }
      await _writeCategoryState(state);
    }, categoryWrite: true);
  }

  Future<void> addFoodEntry(FoodLogEntry entry) {
    return _serializeWrite(() {
      _validateFoodCategory(entry);
      final entries = _readList(_foodsKey, (json) => json);
      if (entries.any((existing) => _foodFromJson(existing).id == entry.id)) {
        throw StateError('Food entry already exists: ${entry.id}');
      }
      entries.add(_foodToJson(entry));
      return Future.sync(() => _writeList(_foodsKey, entries, (json) => json));
    });
  }

  /// An omitted serving retains stored metadata. Set clearServing explicitly
  /// to remove it; this protects old edit forms that know nothing about it.
  /// When [expected] is supplied, compare it to the current stored entry inside
  /// the write queue; a stale or deleted entry fails with StateError before any
  /// writes. Callers should reload and let the user resolve the conflict.
  Future<void> updateFoodEntry(
    FoodLogEntry entry, {
    bool clearServing = false,
    FoodLogEntry? expected,
  }) {
    if (clearServing && entry.serving != null) {
      throw ArgumentError('Cannot replace and clear serving at once');
    }
    return _serializeWrite(() {
      if (expected == null) _validateFoodCategory(entry);
      final entries = _readList(_foodsKey, (json) => json);
      final index = entries.indexWhere(
        (existing) => _foodFromJson(existing).id == entry.id,
      );
      if (expected != null &&
          (index < 0 ||
              !_sameFoodEntry(_foodFromJson(entries[index]), expected))) {
        throw StateError('Food entry has changed since it was loaded');
      }
      if (index < 0) throw StateError('Food entry does not exist: ${entry.id}');
      if (expected != null) _validateFoodCategory(entry);
      final raw = entries[index];
      final old = _foodFromJson(raw);
      final encoded = _foodToJson(entry);
      if (_dateToJson(old.date) != _dateToJson(entry.date)) {
        raw['date'] = encoded['date'];
      }
      if (old.name != entry.name) raw['name'] = entry.name;
      if (old.categoryId != entry.categoryId) {
        raw['categoryId'] = entry.categoryId;
      }
      final nutrition = _asJsonMap(raw['nutrition']);
      final oldNutrition =
          _foodToJson(old)['nutrition'] as Map<String, Object?>;
      final newNutrition = encoded['nutrition'] as Map<String, Object?>;
      for (final key in newNutrition.keys) {
        if (oldNutrition[key] != newNutrition[key]) {
          nutrition[key] = newNutrition[key];
        }
      }
      raw['nutrition'] = nutrition;
      if (clearServing) {
        raw.remove('serving');
      } else if (entry.serving != null) {
        final existing = raw['serving'];
        final serving = existing is Map
            ? _asJsonMap(existing)
            : <String, dynamic>{};
        final values = encoded['serving'] as Map<String, Object?>;
        final previous = old.serving;
        final oldValues = previous == null
            ? null
            : <String, Object?>{
                'amount': previous.amount,
                'unit': previous.unit,
                'gramsPerUnit': previous.gramsPerUnit,
                'sourceLabel': previous.sourceLabel,
              };
        for (final key in values.keys) {
          if (oldValues == null || oldValues[key] != values[key]) {
            serving[key] = values[key];
          }
        }
        raw['serving'] = serving;
      }
      return Future.sync(() => _writeList(_foodsKey, entries, (json) => json));
    });
  }

  static bool _sameFoodEntry(FoodLogEntry a, FoodLogEntry b) {
    final an = a.nutrition;
    final bn = b.nutrition;
    final aServing = a.serving;
    final bServing = b.serving;
    return a.id == b.id &&
        _dateToJson(a.date) == _dateToJson(b.date) &&
        a.name == b.name &&
        a.categoryId == b.categoryId &&
        an.calories == bn.calories &&
        an.fiberG == bn.fiberG &&
        an.proteinG == bn.proteinG &&
        an.fatG == bn.fatG &&
        an.carbsG == bn.carbsG &&
        ((aServing == null && bServing == null) ||
            (aServing != null &&
                bServing != null &&
                aServing.amount == bServing.amount &&
                aServing.unit == bServing.unit &&
                aServing.gramsPerUnit == bServing.gramsPerUnit &&
                aServing.sourceLabel == bServing.sourceLabel));
  }

  void _validateFoodCategory(FoodLogEntry entry) {
    final id = entry.categoryId;
    if (id != null && !listFoodCategories(entry.date).any((c) => c.id == id)) {
      throw StateError('Food category must belong to the selected day');
    }
  }

  /// With [expected], reject a deleted or changed entry inside the same
  /// serialized transaction. Without it, return false when the ID is missing.
  Future<bool> deleteFoodEntry(String id, {FoodLogEntry? expected}) {
    return _serializeWrite(() async {
      final entries = _readList(_foodsKey, (json) => json);
      final index = entries.indexWhere(
        (entry) => _foodFromJson(entry).id == id,
      );
      if (expected != null &&
          (index < 0 ||
              !_sameFoodEntry(_foodFromJson(entries[index]), expected))) {
        throw StateError('Food entry has changed since it was loaded');
      }
      if (index < 0) return false;
      entries.removeAt(index);
      await _writeList(_foodsKey, entries, (json) => json);
      return true;
    });
  }

  Future<T> _serializeWrite<T>(
    Future<T> Function() write, {
    bool categoryWrite = false,
  }) {
    final queue = _writeQueues[_box] ??= _DiaryWriteQueue();
    if (categoryWrite) queue.categoryWrites++;
    final previous = queue.tail;
    final finished = Completer<void>();
    queue.tail = finished.future;

    void release() {
      if (categoryWrite) queue.categoryWrites--;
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
    if (entry.serving != null)
      'serving': {
        'amount': entry.serving!.amount,
        'unit': entry.serving!.unit,
        'gramsPerUnit': entry.serving!.gramsPerUnit,
        'sourceLabel': entry.serving!.sourceLabel,
      },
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
      serving: _servingFromJson(json['serving']),
      nutrition: NutritionValues(
        calories: _nullableNumber(nutrition['calories']),
        fiberG: _nullableNumber(nutrition['fiberG']),
        proteinG: _nullableNumber(nutrition['proteinG']),
        fatG: _nullableNumber(nutrition['fatG']),
        carbsG: _nullableNumber(nutrition['carbsG']),
      ),
    );
  }

  // Malformed or future metadata is unknown, never a reason to lose nutrition.
  static FoodServingSnapshot? _servingFromJson(Object? value) {
    try {
      if (value == null) return null;
      final json = _asJsonMap(value);
      final label = json['sourceLabel'];
      if (label != null && label is! String) return null;
      return FoodServingSnapshot(
        amount: _requiredNumber(json['amount'], 'amount'),
        unit: _requiredString(json, 'unit'),
        gramsPerUnit: _nullableNumber(json['gramsPerUnit']),
        sourceLabel: label as String?,
      );
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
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

class _CategoryState {
  _CategoryState(this.root, this.records, this.days, this.deletedDefaults);
  final Map<String, dynamic> root;
  final List<Map<String, dynamic>> records;
  final List<String> days;
  final Map<String, List<String>> deletedDefaults;
}

class _DiaryWriteQueue {
  Future<void>? tail;
  int categoryWrites = 0;
}

import 'dart:collection';

import 'daily_totals.dart';

/// User-editable nutrition goals and nutrient-meter preferences.
///
/// Goals are nullable to represent values the user has not set. No suggested
/// calorie or nutrient goal is implied by the defaults.
class AppSettings {
  static const Set<Nutrient> defaultEnabledNutrients = {
    Nutrient.protein,
    Nutrient.carbohydrates,
    Nutrient.fat,
  };

  static const List<Nutrient> defaultNutrientOrder = [
    Nutrient.carbohydrates,
    Nutrient.fat,
    Nutrient.protein,
    Nutrient.fiber,
  ];

  static const Set<Nutrient> _legacyDefaultEnabledNutrients = {
    Nutrient.fiber,
    Nutrient.protein,
    Nutrient.fat,
  };

  final double? calorieGoal;
  final Set<Nutrient> enabledNutrients;
  final List<Nutrient> nutrientOrder;
  final Map<Nutrient, double?> nutrientGoals;

  AppSettings({
    this.calorieGoal,
    Set<Nutrient> enabledNutrients = defaultEnabledNutrients,
    List<Nutrient> nutrientOrder = defaultNutrientOrder,
    Map<Nutrient, double?> nutrientGoals = const {},
  }) : enabledNutrients = Set.unmodifiable(enabledNutrients),
       nutrientOrder = List.unmodifiable(_completeNutrientOrder(nutrientOrder)),
       nutrientGoals = _completeGoals(nutrientGoals) {
    _validateGoal(calorieGoal, 'calorieGoal');
  }

  double? nutrientGoal(Nutrient nutrient) => nutrientGoals[nutrient];

  static List<Nutrient> _completeNutrientOrder(List<Nutrient> order) {
    final result = LinkedHashSet<Nutrient>.of(order);
    result.addAll(defaultNutrientOrder);
    return result.toList(growable: false);
  }

  /// Returns a copy with one nutrient goal changed; null clears that goal.
  AppSettings withNutrientGoal(Nutrient nutrient, double? goal) {
    _validateGoal(goal, 'nutrient goal');
    return AppSettings(
      calorieGoal: calorieGoal,
      enabledNutrients: enabledNutrients,
      nutrientOrder: nutrientOrder,
      nutrientGoals: {...nutrientGoals, nutrient: goal},
    );
  }

  /// Returns a copy with the calorie goal changed; null clears that goal.
  AppSettings withCalorieGoal(double? goal) => AppSettings(
    calorieGoal: goal,
    enabledNutrients: enabledNutrients,
    nutrientOrder: nutrientOrder,
    nutrientGoals: nutrientGoals,
  );

  AppSettings withEnabledNutrients(Set<Nutrient> nutrients) => AppSettings(
    calorieGoal: calorieGoal,
    enabledNutrients: nutrients,
    nutrientOrder: nutrientOrder,
    nutrientGoals: nutrientGoals,
  );

  AppSettings withNutrientOrder(List<Nutrient> order) => AppSettings(
    calorieGoal: calorieGoal,
    enabledNutrients: enabledNutrients,
    nutrientOrder: order,
    nutrientGoals: nutrientGoals,
  );

  Map<String, Object?> toJson() => {
    'calorieGoal': calorieGoal,
    'enabledNutrients':
        enabledNutrients.map((nutrient) => nutrient.name).toList()..sort(),
    'nutrientOrder': nutrientOrder.map((nutrient) => nutrient.name).toList(),
    'nutrientGoals': {
      for (final nutrient in Nutrient.values)
        nutrient.name: nutrientGoals[nutrient],
    },
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    try {
      final rawCalorieGoal = json['calorieGoal'];
      final calorieGoal = _parseGoal(rawCalorieGoal, 'calorieGoal');
      final rawEnabled = json['enabledNutrients'];
      final enabled = rawEnabled == null
          ? defaultEnabledNutrients
          : _parseEnabledNutrients(rawEnabled);
      final migratedEnabled =
          _setEquals(enabled, _legacyDefaultEnabledNutrients)
          ? defaultEnabledNutrients
          : enabled;
      final rawOrder = json['nutrientOrder'];
      final order = rawOrder == null
          ? defaultNutrientOrder
          : _parseNutrientOrder(rawOrder);
      final rawGoals = json['nutrientGoals'];
      final goals = rawGoals == null
          ? <Nutrient, double?>{}
          : _parseGoals(rawGoals);
      return AppSettings(
        calorieGoal: calorieGoal,
        enabledNutrients: migratedEnabled,
        nutrientOrder: order,
        nutrientGoals: goals,
      );
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('Invalid AppSettings JSON: $error');
    }
  }

  static Map<Nutrient, double?> _completeGoals(Map<Nutrient, double?> goals) {
    final result = <Nutrient, double?>{
      for (final n in Nutrient.values) n: null,
    };
    for (final entry in goals.entries) {
      _validateGoal(entry.value, '${entry.key.name} goal');
      result[entry.key] = entry.value;
    }
    return UnmodifiableMapView(result);
  }

  static void _validateGoal(double? goal, String name) {
    if (goal != null && (!goal.isFinite || goal < 0)) {
      throw ArgumentError.value(goal, name, 'must be finite and nonnegative');
    }
  }

  static double? _parseGoal(Object? value, String name) {
    if (value == null) return null;
    if (value is! num || !value.isFinite || value < 0) {
      throw FormatException(
        '$name must be null or a finite nonnegative number',
      );
    }
    return value.toDouble();
  }

  static Set<Nutrient> _parseEnabledNutrients(Object? value) {
    if (value is! List) {
      throw const FormatException('enabledNutrients must be a list');
    }
    return value.map((item) {
      if (item is! String) {
        throw const FormatException('Nutrient names must be strings');
      }
      return _nutrientFromName(item);
    }).toSet();
  }

  static List<Nutrient> _parseNutrientOrder(Object? value) {
    if (value is! List) {
      throw const FormatException('nutrientOrder must be a list');
    }
    return value.map((item) {
      if (item is! String) {
        throw const FormatException('Nutrient names must be strings');
      }
      return _nutrientFromName(item);
    }).toList();
  }

  static Map<Nutrient, double?> _parseGoals(Object? value) {
    if (value is! Map) {
      throw const FormatException('nutrientGoals must be an object');
    }
    final goals = <Nutrient, double?>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw const FormatException('Nutrient goal keys must be strings');
      }
      goals[_nutrientFromName(entry.key as String)] = _parseGoal(
        entry.value,
        '${entry.key} goal',
      );
    }
    return goals;
  }

  static Nutrient _nutrientFromName(String name) {
    for (final nutrient in Nutrient.values) {
      if (nutrient.name == name) return nutrient;
    }
    throw FormatException('Unknown nutrient: $name');
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.calorieGoal == calorieGoal &&
      _setEquals(other.enabledNutrients, enabledNutrients) &&
      _listEquals(other.nutrientOrder, nutrientOrder) &&
      _mapEquals(other.nutrientGoals, nutrientGoals);

  @override
  int get hashCode => Object.hash(
    calorieGoal,
    Object.hashAllUnordered(enabledNutrients),
    Object.hashAll(nutrientOrder),
    Object.hashAll(
      Nutrient.values.map(
        (nutrient) => Object.hash(nutrient, nutrientGoals[nutrient]),
      ),
    ),
  );

  static bool _setEquals<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);

  static bool _listEquals<T>(List<T> a, List<T> b) =>
      a.length == b.length &&
      List.generate(
        a.length,
        (index) => a[index] == b[index],
      ).every((equal) => equal);

  static bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) =>
      a.length == b.length &&
      a.entries.every((entry) => b[entry.key] == entry.value);
}

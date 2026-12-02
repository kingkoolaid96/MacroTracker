import 'dart:convert';

import 'package:hive_ce/hive.dart';

import '../domain/weight_entry.dart';

/// Persists one weight measurement per local calendar day in its own Hive box.
///
/// Saving a second entry for the same day deterministically replaces the first.
/// Call [open] after Hive has been initialized, or inject an opened box.
class WeightEntryStore {
  static const boxName = 'weightEntries';

  final Box<String> _box;

  WeightEntryStore(Box<String> box) : _box = box;

  static Future<WeightEntryStore> open() async =>
      WeightEntryStore(await Hive.openBox<String>(boxName));

  List<WeightEntry> listEntries() {
    final entries = _box.values.map(_decode).toList(growable: true);
    entries.sort((a, b) => a.date.compareTo(b.date));
    return entries;
  }

  Future<void> saveEntry(WeightEntry entry) =>
      _box.put(_dateKey(entry.date), jsonEncode(_encode(entry)));

  Future<bool> deleteEntry(DateTime date) async {
    final key = _dateKey(date);
    if (!_box.containsKey(key)) return false;
    await _box.delete(key);
    return true;
  }

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static Map<String, Object?> _encode(WeightEntry entry) => {
    'date': _dateKey(entry.date),
    'value': entry.value,
    'unit': entry.unit.name,
  };

  static WeightEntry _decode(String encoded) {
    final value = jsonDecode(encoded);
    if (value is! Map) throw const FormatException('Expected a JSON object');
    final json = value.map((key, value) {
      if (key is! String) {
        throw const FormatException('JSON object keys must be strings');
      }
      return MapEntry(key, value);
    });
    final rawDate = json['date'];
    final rawValue = json['value'];
    final rawUnit = json['unit'];
    if (rawDate is! String || rawValue is! num || !rawValue.isFinite) {
      throw const FormatException('Invalid weight entry');
    }
    final parts = rawDate.split('-');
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
    final unit = WeightUnit.values.where((unit) => unit.name == rawUnit);
    if (unit.isEmpty) throw const FormatException('Invalid weight unit');
    return WeightEntry(
      date: date,
      value: rawValue.toDouble(),
      unit: unit.single,
    );
  }
}

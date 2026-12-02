import 'package:macro_tracker/features/weight/presentation/weight_history_chart.dart';

enum WeightUnit {
  kg('kg'),
  lb('lb');

  const WeightUnit(this.abbreviation);
  final String abbreviation;

  double toKilograms(double value) =>
      this == WeightUnit.kg ? value : value * 0.45359237;
}

/// A dated weight measurement that retains its entered display value and unit.
class WeightEntry {
  WeightEntry({required this.date, required this.value, required this.unit}) {
    if (!value.isFinite || value <= 0) {
      throw ArgumentError.value(
        value,
        'value',
        'Must be finite and greater than zero.',
      );
    }
  }

  final DateTime date;
  final double value;
  final WeightUnit unit;

  double get normalizedKilograms => unit.toKilograms(value);

  WeightHistoryPoint toChartPoint() =>
      WeightHistoryPoint(date: date, value: normalizedKilograms);
}

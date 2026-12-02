import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/weight/domain/weight_entry.dart';
import 'package:macro_tracker/features/weight/presentation/weight_history_chart.dart';

void main() {
  group('WeightEntry', () {
    test('preserves entered unit and converts pounds to chart kilograms', () {
      final entry = WeightEntry(
        date: DateTime(2025, 4, 3),
        value: 150,
        unit: WeightUnit.lb,
      );
      expect(entry.value, 150);
      expect(entry.unit, WeightUnit.lb);
      expect(entry.normalizedKilograms, closeTo(68.0388555, 0.000001));
      expect(entry.toChartPoint(), isA<WeightHistoryPoint>());
      expect(entry.toChartPoint().date, DateTime(2025, 4, 3));
      expect(entry.toChartPoint().value, closeTo(68.0388555, 0.000001));
    });
    test('keeps kilograms unchanged for charting', () {
      final entry = WeightEntry(
        date: DateTime(2025, 4, 3),
        value: 68.5,
        unit: WeightUnit.kg,
      );
      expect(entry.normalizedKilograms, 68.5);
      expect(entry.toChartPoint().value, 68.5);
    });
    test('rejects zero and non-finite values', () {
      for (final invalid in [0.0, -1.0, double.nan, double.infinity]) {
        expect(
          () => WeightEntry(
            date: DateTime(2025, 4, 3),
            value: invalid,
            unit: WeightUnit.kg,
          ),
          throwsArgumentError,
        );
      }
    });
  });
}

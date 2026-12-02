import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// A measured value recorded on a date.
class WeightHistoryPoint {
  final DateTime date;
  final double value;

  const WeightHistoryPoint({required this.date, required this.value});
}

/// A compact, reusable line chart for dated weight measurements.
class WeightHistoryChart extends StatelessWidget {
  final String label;
  final String unit;
  final List<WeightHistoryPoint> points;

  const WeightHistoryChart({
    super.key,
    required this.label,
    required this.unit,
    required this.points,
  });

  @override
  Widget build(BuildContext context) {
    final orderedPoints = [...points]
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.value.compareTo(b.value);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        Text(unit, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        if (orderedPoints.isEmpty)
          const SizedBox(
            height: 180,
            child: Center(child: Text('No weight history yet')),
          )
        else
          SizedBox(height: 180, child: LineChart(_chartData(orderedPoints))),
      ],
    );
  }

  LineChartData _chartData(List<WeightHistoryPoint> orderedPoints) {
    final values = orderedPoints.map((point) => point.value);
    final minimum = values.reduce(math.min);
    final maximum = values.reduce(math.max);
    final padding = minimum == maximum
        ? math.max(minimum.abs() * 0.05, 1)
        : (maximum - minimum) * 0.1;
    final spots = [
      for (var index = 0; index < orderedPoints.length; index++)
        FlSpot(index.toDouble(), orderedPoints[index].value),
    ];

    return LineChartData(
      minX: 0,
      maxX: math.max(orderedPoints.length - 1, 1).toDouble(),
      minY: minimum - padding,
      maxY: maximum + padding,
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: false,
          dotData: const FlDotData(show: true),
        ),
      ],
      titlesData: const FlTitlesData(show: false),
      borderData: FlBorderData(show: false),
      gridData: const FlGridData(show: true),
    );
  }
}

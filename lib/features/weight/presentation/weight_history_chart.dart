import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/solar_tokens.dart';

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

    return Container(
      key: const ValueKey('weight-trend-surface'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SolarColors.glassCanopy,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SolarColors.softHorizon),
      ),
      child: Column(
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
      ),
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
          color: SolarColors.orbitLime,
          barWidth: 3,
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                SolarColors.leafGreen.withValues(alpha: 0.28),
                SolarColors.leafGreen.withValues(alpha: 0.02),
              ],
            ),
          ),
          dotData: const FlDotData(show: true),
        ),
      ],
      titlesData: const FlTitlesData(show: false),
      borderData: FlBorderData(show: false),
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) =>
            FlLine(color: SolarColors.softHorizon, strokeWidth: 1),
      ),
    );
  }
}

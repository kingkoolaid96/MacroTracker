import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/solar_tokens.dart';
import '../../../core/format/numeric_policy.dart';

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
    final palette = SolarPalette.of(context);
    final orderedPoints = [...points]
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.value.compareTo(b.value);
      });

    return Container(
      key: const ValueKey('weight-trend-surface'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: palette.text),
          ),
          Text(
            unit,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.text),
          ),
          const SizedBox(height: 12),
          if (orderedPoints.isEmpty)
            SizedBox(
              height: 180,
              child: Center(
                child: Text(
                  'No weight history yet',
                  style: TextStyle(color: palette.text),
                ),
              ),
            )
          else
            SizedBox(
              height: 180,
              child: Semantics(
                label: orderedPoints
                    .map(
                      (point) =>
                          '${point.date.year}-${point.date.month.toString().padLeft(2, '0')}-${point.date.day.toString().padLeft(2, '0')}: ${formatTwoDecimals(point.value)} $unit',
                    )
                    .join('; '),
                child: ExcludeSemantics(
                  child: LineChart(_chartData(orderedPoints, palette)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  LineChartData _chartData(
    List<WeightHistoryPoint> orderedPoints,
    SolarPalette palette,
  ) {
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
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => palette.twilight,
          getTooltipItems: (spots) => spots
              .map(
                (spot) => LineTooltipItem(
                  formatTwoDecimals(spot.y),
                  TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              )
              .toList(),
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: false,
          color: palette.lime,
          barWidth: 3,
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                palette.green.withValues(alpha: 0.28),
                palette.green.withValues(alpha: 0.02),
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
            FlLine(color: palette.border, strokeWidth: 1),
      ),
    );
  }
}

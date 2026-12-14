import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:macro_tracker/core/format/numeric_policy.dart';
import 'package:macro_tracker/core/theme/solar_tokens.dart';

/// Semicircle calorie gauge. The ring always represents calories only; nutrient
/// targets are rendered separately as gram-based meters.
class CalorieGoalRing extends StatelessWidget {
  final double consumedKcal;
  final double? goalKcal;
  final bool hasIncompleteCalories;

  const CalorieGoalRing({
    super.key,
    required this.consumedKcal,
    required this.goalKcal,
    this.hasIncompleteCalories = false,
  });

  double get progress {
    final goal = goalKcal;
    if (goal == null || goal <= 0) return 0;
    return (consumedKcal / goal).clamp(0.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ringColor = goalKcal != null && consumedKcal > goalKcal!
        ? theme.colorScheme.error
        : SolarPalette.of(context).calories;
    final consumed = formatWhole(consumedKcal);
    final goal = goalKcal == null ? null : formatWhole(goalKcal!);
    final baseDescription = goal == null
        ? '$consumed kcal consumed; calorie goal not set'
        : '$consumed of $goal kcal consumed';
    final description = hasIncompleteCalories
        ? '$baseDescription; known subtotal, incomplete calorie data'
        : baseDescription;

    final valueText = goal == null
        ? '$consumed kcal'
        : '$consumed / $goal kcal';
    final valueStyle = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final textPainter = TextPainter(
      text: TextSpan(text: valueText, style: valueStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: 244);
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    double subtitleHeight(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: subtitleStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: 244);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final ringHeight = math.max(
      124.0,
      textPainter.height +
          (goal == null ? subtitleHeight('Set a calorie goal') : 0) +
          (hasIncompleteCalories
              ? subtitleHeight('Known subtotal · incomplete')
              : 0) +
          60,
    );
    textPainter.dispose();

    return Semantics(
      identifier: 'home-calorie-goal-ring',
      container: true,
      label: description,
      child: SizedBox(
        height: ringHeight,
        width: 260,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _SemicirclePainter(
                  progress: progress,
                  trackColor: SolarPalette.of(context).sky,
                  outlineColor:
                      (theme.extension<SolarPalette>()?.mutedText ??
                              theme.colorScheme.onSurface)
                          .withValues(alpha: .7),
                  progressColor: ringColor,
                ),
              ),
            ),
            Positioned(
              bottom: 8,
              left: 8,
              right: 8,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    valueText,
                    textAlign: TextAlign.center,
                    style: valueStyle,
                  ),
                  if (hasIncompleteCalories)
                    Text(
                      'Known subtotal · incomplete',
                      textAlign: TextAlign.center,
                      style: subtitleStyle,
                    ),
                  if (goal == null)
                    Text(
                      'Set a calorie goal',
                      textAlign: TextAlign.center,
                      style: subtitleStyle,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SemicirclePainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color outlineColor;
  final Color progressColor;

  const _SemicirclePainter({
    required this.progress,
    required this.trackColor,
    required this.outlineColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 10.0;
    final radius = math.min(size.width / 2, size.height) - strokeWidth - 2;
    final center = Offset(size.width / 2, size.height - (strokeWidth + 2) / 2);
    final arcRect = Rect.fromCircle(center: center, radius: radius);
    final outline = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 2
      ..strokeCap = StrokeCap.round;
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(arcRect, math.pi, math.pi, false, outline);
    canvas.drawArc(arcRect, math.pi, math.pi, false, track);
    if (progress > 0) {
      final glow = Paint()
        ..color = progressColor.withValues(alpha: .25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 4
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
      canvas.drawArc(arcRect, math.pi, math.pi * progress, false, glow);
    }
    if (progress > 0) {
      canvas.drawArc(
        arcRect,
        math.pi,
        math.pi * progress,
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SemicirclePainter oldDelegate) =>
      progress != oldDelegate.progress ||
      trackColor != oldDelegate.trackColor ||
      outlineColor != oldDelegate.outlineColor ||
      progressColor != oldDelegate.progressColor;
}

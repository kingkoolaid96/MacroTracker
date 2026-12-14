import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:macro_tracker/core/theme/solar_tokens.dart';

/// Semicircle calorie gauge. The ring always represents calories only; nutrient
/// targets are rendered separately as gram-based meters.
class CalorieGoalRing extends StatelessWidget {
  final double consumedKcal;
  final double? goalKcal;

  const CalorieGoalRing({
    super.key,
    required this.consumedKcal,
    required this.goalKcal,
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
    final consumed = consumedKcal.round();
    final goal = goalKcal?.round();
    final description = goal == null
        ? '$consumed kcal consumed; calorie goal not set'
        : '$consumed of $goal kcal consumed';

    return Semantics(
      identifier: 'home-calorie-goal-ring',
      container: true,
      label: description,
      child: SizedBox(
        height: 124,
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    goal == null ? '$consumed kcal' : '$consumed / $goal kcal',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (goal == null)
                    Text(
                      'Set a calorie goal',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/home/presentation/widgets/calorie_goal_ring.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_garden_sprig.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';

void main() {
  testWidgets('ring and decorative sprig repaint with live palette changes', (
    tester,
  ) async {
    Future<void> show(bool forest) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(forestDusk: forest),
          home: const Scaffold(
            body: Column(
              children: [
                CalorieGoalRing(consumedKcal: 1000, goalKcal: 2000),
                HomeGardenSprig(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    CustomPainter ring() => tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(CalorieGoalRing),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .painter!;
    CustomPainter sprig() => tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(HomeGardenSprig),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .painter!;
    await show(false);
    final oldRing = ring();
    final oldSprig = sprig();
    expect(
      (Canvas c) => oldRing.paint(c, const Size(260, 124)),
      paints
        ..arc(
          color: SolarPalette.nighttime.mutedText.withValues(alpha: .7),
          strokeWidth: 12,
        )
        ..arc(color: SolarPalette.nighttime.sky, strokeWidth: 10)
        ..arc()
        ..arc(color: SolarPalette.nighttime.calories, strokeWidth: 10),
    );
    expect(
      (Canvas c) => oldSprig.paint(c, const Size(30, 26)),
      paints..path(color: SolarPalette.nighttime.green.withValues(alpha: .85)),
    );
    await show(true);
    expect(
      (Canvas c) => ring().paint(c, const Size(260, 124)),
      paints
        ..arc(
          color: SolarPalette.forestDusk.mutedText.withValues(alpha: .7),
          strokeWidth: 12,
        )
        ..arc(color: SolarPalette.forestDusk.sky, strokeWidth: 10)
        ..arc()
        ..arc(color: SolarPalette.forestDusk.calories, strokeWidth: 10),
    );
    expect(
      (Canvas c) => sprig().paint(c, const Size(30, 26)),
      paints..path(color: SolarPalette.forestDusk.green.withValues(alpha: .85)),
    );
    expect(ring().shouldRepaint(oldRing), isTrue);
    expect(sprig().shouldRepaint(oldSprig), isTrue);
    expect(find.byType(ExcludeSemantics), findsWidgets);
  });

  testWidgets('over-goal error arc contrasts with track in both palettes', (
    tester,
  ) async {
    for (final forest in [false, true]) {
      final theme = SolarTheme.build(forestDusk: forest);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: CalorieGoalRing(consumedKcal: 2400, goalKcal: 2000),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final painter = tester
          .widget<CustomPaint>(
            find
                .descendant(
                  of: find.byType(CalorieGoalRing),
                  matching: find.byType(CustomPaint),
                )
                .first,
          )
          .painter!;
      final dynamic data = painter;
      final Color track = data.trackColor as Color;
      final Color fill = data.progressColor as Color;
      expect(fill, theme.colorScheme.error);
      final foreground = Color.alphaBlend(fill, track);
      final a = foreground.computeLuminance(), b = track.computeLuminance();
      final ratio = ((a > b ? a : b) + .05) / ((a > b ? b : a) + .05);
      expect(ratio, greaterThanOrEqualTo(3), reason: 'forest=$forest');
      expect(
        (Canvas canvas) => painter.paint(canvas, const Size(260, 124)),
        paints
          ..arc()
          ..arc(color: track)
          ..arc()
          ..arc(color: fill),
      );
      expect(
        find.bySemanticsLabel(RegExp('2400 of 2000 kcal consumed')),
        findsOneWidget,
      );
    }
  });

  testWidgets('shows calorie intake against only the user-set calorie goal', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalorieGoalRing(consumedKcal: 850, goalKcal: 2000),
        ),
      ),
    );

    expect(find.text('850 / 2000 kcal'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('850 of 2000 kcal consumed')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets(
    'does not invent a calorie target when the user has not set one',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CalorieGoalRing(consumedKcal: 120, goalKcal: null),
          ),
        ),
      );

      expect(find.text('120 kcal'), findsOneWidget);
      expect(find.text('Set a calorie goal'), findsOneWidget);
    },
  );
}

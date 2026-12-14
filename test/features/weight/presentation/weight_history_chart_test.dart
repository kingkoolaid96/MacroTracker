import "package:fl_chart/fl_chart.dart";
import "package:macro_tracker/core/theme/app_theme.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:macro_tracker/features/weight/presentation/weight_history_chart.dart";

void main() {
  testWidgets('tooltip resolves readable colors in both palettes', (
    tester,
  ) async {
    for (final forest in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(forestDusk: forest),
          home: Scaffold(
            body: WeightHistoryChart(
              label: 'Weight',
              unit: 'kg',
              points: [
                WeightHistoryPoint(date: DateTime(2025, 1, 1), value: 70.5),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      final bar = data.lineBarsData.single;
      final spot = LineBarSpot(bar, 0, bar.spots.single);
      final tooltip = data.lineTouchData.touchTooltipData;
      final item = tooltip.getTooltipItems([spot]).single!;
      final background = tooltip.getTooltipColor(spot);
      final foreground = Color.alphaBlend(item.textStyle.color!, background);
      final l1 = foreground.computeLuminance();
      final l2 = background.computeLuminance();
      final ratio =
          (l1 > l2 ? l1 + .05 : l2 + .05) / (l1 > l2 ? l2 + .05 : l1 + .05);
      final palette = forest ? SolarPalette.forestDusk : SolarPalette.nighttime;
      expect(item.text, '70.5');
      expect(item.textStyle.color, palette.text);
      expect(background, palette.twilight);
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: 'forest=$forest, $foreground on $background',
      );
    }
  });

  testWidgets("chart follows live theme and keeps text readable", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> show(bool forest) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(forestDusk: forest),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: WeightHistoryChart(
              label: 'Weight',
              unit: 'kg',
              points: [
                WeightHistoryPoint(date: DateTime(2025, 1, 1), value: 70),
                WeightHistoryPoint(date: DateTime(2025, 1, 2), value: 71),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    void check(SolarPalette palette) {
      final container = tester.widget<Container>(
        find.byKey(const ValueKey('weight-trend-surface')),
      );
      expect((container.decoration! as BoxDecoration).color, palette.card);
      final chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.data.lineBarsData.single.color, palette.lime);
      expect(
        (chart.data.lineBarsData.single.belowBarData.gradient!
                as LinearGradient)
            .colors
            .first,
        palette.green.withValues(alpha: .28),
      );
      final title = tester.widget<Text>(find.text('Weight'));
      expect(title.style!.color, palette.text);
      final subtitle = tester.widget<Text>(find.text('kg'));
      expect(subtitle.style!.color, palette.text);
      final contrast =
          (palette.text.computeLuminance() + .05) /
          (palette.card.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(4.5));
      expect(tester.takeException(), isNull);
    }

    await show(false);
    check(SolarPalette.nighttime);
    await show(true);
    check(SolarPalette.forestDusk);
  });

  testWidgets("plots multiple points in chronological order", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightHistoryChart(
            label: "Weight",
            unit: "kg",
            points: [
              WeightHistoryPoint(date: DateTime(2025, 1, 3), value: 72.5),
              WeightHistoryPoint(date: DateTime(2025, 1, 1), value: 70),
              WeightHistoryPoint(date: DateTime(2025, 1, 2), value: 71.25),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Weight"), findsOneWidget);
    expect(find.text("kg"), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(
      chart.data.lineBarsData.single.color,
      isNotNull,
      reason: "trend line needs an explicit high-contrast accent",
    );
    expect(chart.data.lineBarsData.single.belowBarData.show, isTrue);
    expect(chart.data.lineBarsData.single.spots.map((spot) => spot.y), [
      70,
      71.25,
      72.5,
    ]);
  });

  testWidgets("shows an empty state when there are no points", (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WeightHistoryChart(label: "Weight", unit: "kg", points: []),
        ),
      ),
    );

    expect(find.text("No weight history yet"), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets("renders a single point without crashing", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightHistoryChart(
            label: "Weight",
            unit: "kg",
            points: [
              WeightHistoryPoint(date: DateTime(2025, 1, 1), value: 70.5),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(LineChart), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData.single.spots.single.y, 70.5);
  });
}

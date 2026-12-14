import "package:fl_chart/fl_chart.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:macro_tracker/features/weight/presentation/weight_history_chart.dart";

void main() {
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

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';
import 'package:macro_tracker/features/weight/domain/weight_entry.dart';
import 'package:macro_tracker/features/weight/presentation/weight_history_screen.dart';

void main() {
  late Directory directory;
  late Box<String> box;
  late WeightEntryStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('weight-screen-test-');
    Hive.init(directory.path);
    box = await Hive.openBox<String>('weight-screen-test');
    store = WeightEntryStore(box);
  });

  tearDown(() async {
    await box.close();
    await Hive.deleteBoxFromDisk('weight-screen-test');
    await directory.delete(recursive: true);
  });

  Future<void> showScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: WeightHistoryScreen(store: store)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('shows the chart and empty state without entries', (
    tester,
  ) async {
    await showScreen(tester);

    expect(find.text('Weight history'), findsOneWidget);
    expect(
      find.text('No weight entries yet. Add your first weigh-in.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Add weight'), findsOneWidget);
  });

  testWidgets('opens WeightEntryForm from the add action', (tester) async {
    await showScreen(tester);
    await tester.tap(find.byTooltip('Add weight'));
    await tester.pumpAndSettle();

    expect(find.text('Add weight'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('weight-entry-value')), findsOneWidget);
    expect(find.byKey(const ValueKey('weight-entry-save')), findsOneWidget);
  });

  testWidgets('opens an existing entry in the edit form', (tester) async {
    await tester.runAsync(() async {
      await store.saveEntry(
        WeightEntry(
          date: DateTime(2026, 8, 9),
          value: 72.3,
          unit: WeightUnit.kg,
        ),
      );
    });
    await showScreen(tester);
    await tester.tap(find.byTooltip('Edit weight'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Edit weight'), findsOneWidget);
    expect(find.text('2026-08-09'), findsNWidgets(2));
    expect(find.text('72.3'), findsOneWidget);
  });

  testWidgets('asks before deleting and keeps the entry when canceled', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.saveEntry(
        WeightEntry(
          date: DateTime(2026, 8, 9),
          value: 72.3,
          unit: WeightUnit.kg,
        ),
      );
    });
    await showScreen(tester);
    await tester.tap(find.byTooltip('Delete weight'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Delete weight entry?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(store.listEntries(), hasLength(1));
  });
}

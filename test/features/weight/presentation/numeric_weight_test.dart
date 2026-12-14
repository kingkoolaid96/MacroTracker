import 'dart:io';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';
import 'package:macro_tracker/features/weight/domain/weight_entry.dart';
import 'package:macro_tracker/features/weight/presentation/weight_entry_form.dart';
import 'package:macro_tracker/features/weight/presentation/weight_history_chart.dart';
import 'package:macro_tracker/features/weight/presentation/weight_history_screen.dart';

void main() {
  const valueKey = ValueKey('weight-entry-value');
  const saveKey = ValueKey('weight-entry-save');
  testWidgets('legacy value is truncated for editing but preserved on save', (
    tester,
  ) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialEntry: WeightEntry(
              date: DateTime(2026),
              value: 150.999,
              unit: WeightUnit.lb,
            ),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );
    expect(find.text('150.99'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('weight-entry-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(saveKey));
    expect(saved?.date, DateTime(2026, 1, 2));
    expect(saved?.value, 150.999);
    expect(saved?.normalizedKilograms, 150.999 * 0.45359237);
  });

  testWidgets(
    'existing unit selection requires explicit confirmation and cancel preserves original',
    (tester) async {
      WeightEntry? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeightEntryForm(
              initialEntry: WeightEntry(
                date: DateTime(2026),
                value: 70.5,
                unit: WeightUnit.kg,
              ),
              onSaved: (entry) => saved = entry,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('lb').last);
      await tester.pumpAndSettle();
      expect(find.text('Change weight unit?'), findsOneWidget);
      expect(find.textContaining('70.5 lb'), findsOneWidget);
      expect(find.textContaining('not converted'), findsOneWidget);
      expect(saved, isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(saveKey));
      expect(saved?.value, 70.5);
      expect(saved?.unit, WeightUnit.kg);
      expect(saved?.date, DateTime(2026));
    },
  );

  testWidgets(
    'cancel unit change preserves legacy precision through date edit',
    (tester) async {
      WeightEntry? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeightEntryForm(
              initialEntry: WeightEntry(
                date: DateTime(2026),
                value: 1.239,
                unit: WeightUnit.kg,
              ),
              onSaved: (entry) => saved = entry,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('lb').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('1.23 lb'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('weight-entry-unit')),
          matching: find.text('kg'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('weight-entry-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(saveKey));
      expect(saved?.value, 1.239);
      expect(saved?.unit, WeightUnit.kg);
      expect(saved?.date, DateTime(2026, 1, 2));
    },
  );

  testWidgets('unit confirmation fits a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: WeightEntryForm(
              initialEntry: WeightEntry(
                date: DateTime(2026),
                value: 70.5,
                unit: WeightUnit.kg,
              ),
              onSaved: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lb').last);
    await tester.pumpAndSettle();
    expect(find.text('Proceed'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'changing unit saves the visible value, not hidden legacy precision',
    (tester) async {
      for (final value in [1.239, 70.5]) {
        WeightEntry? saved;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(value),
            home: Scaffold(
              body: WeightEntryForm(
                initialEntry: WeightEntry(
                  date: DateTime(2026),
                  value: value,
                  unit: WeightUnit.kg,
                ),
                onSaved: (entry) => saved = entry,
              ),
            ),
          ),
        );
        final visible = tester
            .widget<TextFormField>(find.byKey(valueKey))
            .controller!
            .text;
        await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('lb').last);
        await tester.pumpAndSettle();
        expect(saved, isNull);
        await tester.tap(find.text('Proceed'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextFormField>(find.byKey(valueKey)).controller!.text,
          visible,
        );
        expect(find.textContaining('does not convert weight'), findsOneWidget);
        await tester.tap(find.byKey(saveKey));
        expect(saved?.unit, WeightUnit.lb);
        expect(saved?.value, double.parse(visible));
      }
    },
  );

  testWidgets('switching unit back retains unchanged original precision', (
    tester,
  ) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialEntry: WeightEntry(
              date: DateTime(2026),
              value: 1.239,
              unit: WeightUnit.kg,
            ),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );
    for (final unit in ['lb', 'kg']) {
      await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(unit).last);
      await tester.pumpAndSettle();
      if (unit == 'kg') {
        expect(find.textContaining('original saved weight'), findsOneWidget);
        expect(find.textContaining('full precision'), findsOneWidget);
        expect(find.textContaining('1.239'), findsNothing);
        expect(
          find.textContaining('displayed number will be saved'),
          findsNothing,
        );
      }
      await tester.tap(find.text('Proceed'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(saveKey));
    expect(saved?.value, 1.239);
    expect(saved?.unit, WeightUnit.kg);
  });

  testWidgets('edited value returning to original unit uses displayed value', (
    tester,
  ) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialEntry: WeightEntry(
              date: DateTime(2026),
              value: 1.239,
              unit: WeightUnit.kg,
            ),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lb').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(valueKey), '1.25');
    await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('kg').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('displayed number will be saved as 1.25 kg'),
      findsOneWidget,
    );
    expect(find.textContaining('original saved weight'), findsNothing);
    await tester.tap(find.text('Proceed'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(saveKey));
    expect(saved?.value, 1.25);
    expect(saved?.unit, WeightUnit.kg);
  });

  testWidgets('unit change cannot save an undisclosed tiny legacy value', (
    tester,
  ) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialEntry: WeightEntry(
              date: DateTime(2026),
              value: 0.001,
              unit: WeightUnit.kg,
            ),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lb').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proceed'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(saveKey));
    await tester.pump();
    expect(saved, isNull);
    expect(find.textContaining('greater than zero'), findsOneWidget);
  });

  testWidgets('typed and pasted values reject excess digits and accept two', (
    tester,
  ) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(onSaved: (entry) => saved = entry),
        ),
      ),
    );
    for (final bad in ['150.999', 'NaN', 'Infinity', '0', '-1']) {
      await tester.enterText(find.byKey(valueKey), bad);
      await tester.tap(find.byKey(saveKey));
      await tester.pump();
      expect(saved, isNull, reason: bad);
      expect(
        find.textContaining('Enter').evaluate().isNotEmpty ||
            find.textContaining('2 decimal').evaluate().isNotEmpty,
        isTrue,
        reason: bad,
      );
    }
    await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lb').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(valueKey), '150.999');
    await tester.tap(find.byKey(saveKey));
    await tester.pump();
    expect(saved, isNull);
    expect(find.textContaining('2 decimal'), findsOneWidget);
    await tester.enterText(find.byKey(valueKey), '150.99');
    await tester.tap(find.byKey(saveKey));
    expect(saved?.value, 150.99);
    expect(saved?.unit, WeightUnit.lb);
  });

  testWidgets('long values and validation fit narrow large-text form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(child: WeightEntryForm(onSaved: (_) {})),
        ),
      ),
    );
    await tester.enterText(find.byKey(valueKey), '123456789012345.999');
    await tester.ensureVisible(find.byKey(saveKey));
    await tester.tap(find.byKey(saveKey));
    await tester.pump();
    expect(find.textContaining('2 decimal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chart tooltip truncates without altering plotted value', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightHistoryChart(
            label: 'Weight',
            unit: 'kg',
            points: [WeightHistoryPoint(date: DateTime(2026), value: 150.999)],
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('150.99 kg')), findsOneWidget);
    semantics.dispose();
    final data = tester.widget<LineChart>(find.byType(LineChart)).data;
    final bar = data.lineBarsData.single;
    expect(bar.spots.single.y, 150.999);
    final spot = LineBarSpot(bar, 0, bar.spots.single);
    expect(
      data.lineTouchData.touchTooltipData.getTooltipItems([spot]).single!.text,
      '150.99',
    );
  });

  testWidgets(
    'history shows truncated value and edit save preserves real storage',
    (tester) async {
      late Directory directory;
      late Box<String> box;
      late WeightEntryStore store;
      await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp('numeric-weight-');
        Hive.init(directory.path);
        box = await Hive.openBox<String>('numeric-weight');
        store = WeightEntryStore(box);
        await store.saveEntry(
          WeightEntry(
            date: DateTime(2026, 1, 1),
            value: 150.999,
            unit: WeightUnit.lb,
          ),
        );
      });
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: WeightHistoryScreen(store: store),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('150.99 lb'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit weight'));
      await tester.pumpAndSettle();
      expect(find.text('150.99'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(saveKey));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await box.close();
        box = await Hive.openBox<String>('numeric-weight');
        store = WeightEntryStore(box);
        expect(store.listEntries(), hasLength(1));
        expect(store.listEntries().single.value, 150.999);
        expect(
          store.listEntries().single.normalizedKilograms,
          150.999 * 0.45359237,
        );
        await box.close();
        await Hive.deleteBoxFromDisk('numeric-weight');
        await directory.delete(recursive: true);
      });
      expect(tester.takeException(), isNull);
    },
  );
}

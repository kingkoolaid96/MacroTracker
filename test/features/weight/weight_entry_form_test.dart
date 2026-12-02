import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/weight/domain/weight_entry.dart';
import 'package:macro_tracker/features/weight/presentation/weight_entry_form.dart';

void main() {
  testWidgets('submits a dated entry with its selected unit', (tester) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialDate: DateTime(2025, 5, 6),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('weight-entry-value')),
      '150.5',
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lb').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('weight-entry-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.date, DateTime(2025, 5, 6));
    expect(saved!.value, 150.5);
    expect(saved!.unit, WeightUnit.lb);
    expect(saved!.normalizedKilograms, closeTo(68.26565, 0.00001));
  });

  testWidgets('prepopulates an existing entry for editing', (tester) async {
    final existing = WeightEntry(
      date: DateTime(2024, 9, 12),
      value: 72.3,
      unit: WeightUnit.kg,
    );
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialEntry: existing,
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );

    expect(find.text('2024-09-12'), findsOneWidget);
    expect(find.text('72.3'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('weight-entry-value')),
      '71.8',
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-save')));
    await tester.pumpAndSettle();

    expect(saved!.date, existing.date);
    expect(saved!.value, 71.8);
    expect(saved!.unit, WeightUnit.kg);
  });

  testWidgets('shows validation error and does not submit an invalid weight', (
    tester,
  ) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialDate: DateTime(2025, 5, 6),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('weight-entry-value')),
      '0',
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-save')));
    await tester.pumpAndSettle();

    expect(
      find.text('Enter a finite weight greater than zero'),
      findsOneWidget,
    );
    expect(saved, isNull);
  });

  testWidgets('allows changing the recorded date', (tester) async {
    WeightEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeightEntryForm(
            initialDate: DateTime(2025, 5, 6),
            onSaved: (entry) => saved = entry,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('weight-entry-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('weight-entry-value')),
      '80',
    );
    await tester.tap(find.byKey(const ValueKey('weight-entry-save')));
    await tester.pumpAndSettle();

    expect(saved!.date, DateTime(2025, 5, 15));
  });
}

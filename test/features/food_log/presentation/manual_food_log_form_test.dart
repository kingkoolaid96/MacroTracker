import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/manual_food_log_form.dart';

void main() {
  Future<void> pumpForm(
    WidgetTester tester, {
    required ValueChanged<FoodLogEntry> onSubmit,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ManualFoodLogForm(onSubmit: onSubmit)),
      ),
    );
  }

  testWidgets('submits calories and keeps omitted nutrients unknown', (
    tester,
  ) async {
    FoodLogEntry? submitted;
    await pumpForm(tester, onSubmit: (entry) => submitted = entry);

    await tester.enterText(
      find.byKey(const Key('food-name-field')),
      '  Oats  ',
    );
    await tester.enterText(find.byKey(const Key('calories-field')), '150');
    await tester.tap(find.text('Add food'));
    await tester.pump();

    expect(submitted, isNotNull);
    expect(submitted!.name, 'Oats');
    expect(submitted!.nutrition.calories, 150);
    expect(submitted!.nutrition.fiberG, isNull);
    expect(submitted!.nutrition.proteinG, isNull);
    expect(submitted!.nutrition.fatG, isNull);
    expect(submitted!.nutrition.carbsG, isNull);
    expect(submitted!.id, isNotEmpty);
    final now = DateTime.now();
    expect(submitted!.date.year, now.year);
    expect(submitted!.date.month, now.month);
    expect(submitted!.date.day, now.day);
    expect(submitted!.date.isUtc, isFalse);
  });

  testWidgets('submits entered nutrient grams including measured zero', (
    tester,
  ) async {
    FoodLogEntry? submitted;
    await pumpForm(tester, onSubmit: (entry) => submitted = entry);
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Yogurt');
    await tester.enterText(find.byKey(const Key('calories-field')), '90.5');
    await tester.enterText(find.byKey(const Key('fiber-field')), '0');
    await tester.enterText(find.byKey(const Key('protein-field')), '12');
    await tester.enterText(find.byKey(const Key('fat-field')), '2.5');
    await tester.enterText(find.byKey(const Key('carbohydrates-field')), '6');
    await tester.tap(find.text('Add food'));
    await tester.pump();

    expect(submitted!.nutrition.calories, 90.5);
    expect(submitted!.nutrition.fiberG, 0);
    expect(submitted!.nutrition.proteinG, 12);
    expect(submitted!.nutrition.fatG, 2.5);
    expect(submitted!.nutrition.carbsG, 6);
  });

  testWidgets(
    'editing prepopulates values and preserves entry identity and date',
    (tester) async {
      final original = FoodLogEntry(
        id: 'existing-id',
        date: DateTime(2024, 5, 6),
        name: 'Existing oats',
        nutrition: const NutritionValues(
          calories: 120,
          fiberG: 0,
          proteinG: null,
          fatG: 3,
          carbsG: 18,
        ),
      );
      FoodLogEntry? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ManualFoodLogForm(
              initialEntry: original,
              onSubmit: (entry) => submitted = entry,
            ),
          ),
        ),
      );

      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('food-name-field')))
            .controller!
            .text,
        'Existing oats',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('calories-field')))
            .controller!
            .text,
        '120.0',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('fiber-field')))
            .controller!
            .text,
        '0.0',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('protein-field')))
            .controller!
            .text,
        '',
      );
      expect(find.text('Save changes'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('food-name-field')),
        'Updated oats',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pump();

      expect(submitted!.id, 'existing-id');
      expect(submitted!.date, DateTime(2024, 5, 6));
      expect(submitted!.name, 'Updated oats');
      expect(submitted!.nutrition.fiberG, 0);
      expect(submitted!.nutrition.proteinG, isNull);
    },
  );

  testWidgets('requires a nonblank name and calories', (tester) async {
    var submitCount = 0;
    await pumpForm(tester, onSubmit: (_) => submitCount++);

    await tester.tap(find.text('Add food'));
    await tester.pump();
    expect(find.text('Enter a food name'), findsOneWidget);
    expect(find.text('Enter calories'), findsOneWidget);
    expect(submitCount, 0);

    await tester.enterText(find.byKey(const Key('food-name-field')), '   ');
    await tester.enterText(find.byKey(const Key('calories-field')), '0');
    await tester.tap(find.text('Add food'));
    await tester.pump();
    expect(find.text('Enter a food name'), findsOneWidget);
    expect(submitCount, 0);
  });

  testWidgets('rejects invalid, negative, and non-finite nutrition values', (
    tester,
  ) async {
    var submitCount = 0;
    await pumpForm(tester, onSubmit: (_) => submitCount++);
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Meal');
    await tester.enterText(find.byKey(const Key('calories-field')), '-1');
    await tester.enterText(find.byKey(const Key('fiber-field')), 'NaN');
    await tester.enterText(find.byKey(const Key('protein-field')), 'oops');
    await tester.tap(find.text('Add food'));
    await tester.pump();

    expect(find.text('Enter a valid non-negative number'), findsNWidgets(3));
    expect(submitCount, 0);
  });
}

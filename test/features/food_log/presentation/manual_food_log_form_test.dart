import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/features/food_log/presentation/food_category_selector.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/manual_food_log_form.dart';

class _MemoryBox implements Box<String> {
  final items = <dynamic, String>{};

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      items[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, String value) async {
    items[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  testWidgets('food values cannot be edited during a pending save', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManualFoodLogForm(isSaving: true, onSubmit: (_) {}),
        ),
      ),
    );
    for (final key in [
      'food-name-field',
      'calories-field',
      'fiber-field',
      'protein-field',
      'fat-field',
      'carbohydrates-field',
    ]) {
      expect(
        tester.widget<TextFormField>(find.byKey(Key(key))).enabled,
        isFalse,
        reason: key,
      );
    }
  });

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

  testWidgets('editing unknown calories keeps the field blank and saves null', (
    tester,
  ) async {
    final original = FoodLogEntry(
      id: 'provider-food',
      date: DateTime(2024, 5, 6),
      name: 'Provider food',
      categoryId: 'category-id',
      nutrition: const NutritionValues(calories: null, proteinG: 5),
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
          .widget<TextFormField>(find.byKey(const Key('calories-field')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.tap(find.text('Save changes'));
    await tester.pump();

    expect(submitted, isNotNull);
    expect(submitted!.nutrition.calories, isNull);
    expect(submitted!.nutrition.proteinG, 5);
    expect(submitted!.id, original.id);
    expect(submitted!.date, original.date);
    expect(submitted!.categoryId, original.categoryId);
  });

  testWidgets('categorizing provider food preserves unknown calories', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 14);
    final box = _MemoryBox();
    final store = LocalMacroStore(box);
    await store.addFoodCategory(
      FoodCategory(id: 'lunch', date: day, name: 'Lunch'),
    );
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'provider-food',
        date: day,
        name: 'Provider food',
        nutrition: const NutritionValues(proteinG: 5),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FoodDiaryScreen(store: store, selectedDate: day),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('edit-food-provider-food')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('calories-field')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lunch').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    final saved = LocalMacroStore(box).listFoodEntries().single;
    expect(saved.categoryId, 'lunch');
    expect(saved.nutrition.calories, isNull);
    expect(saved.nutrition.proteinG, 5);
    expect(
      find.descendant(
        of: find.byKey(const Key('food-category-group-lunch')),
        matching: find.text('Provider food'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('editing validates entered calories and accepts measured zero', (
    tester,
  ) async {
    final original = FoodLogEntry(
      id: 'provider-food',
      date: DateTime(2024, 5, 6),
      name: 'Provider food',
      nutrition: const NutritionValues(),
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

    await tester.enterText(find.byKey(const Key('calories-field')), '-1');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    expect(find.text('Enter a valid non-negative number'), findsOneWidget);
    expect(submitted, isNull);

    await tester.enterText(find.byKey(const Key('calories-field')), '0');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    expect(submitted!.nutrition.calories, 0);
  });

  testWidgets('editing known calories can clear the value to unknown', (
    tester,
  ) async {
    final original = FoodLogEntry(
      id: 'existing-food',
      date: DateTime(2024, 5, 6),
      name: 'Existing food',
      nutrition: const NutritionValues(calories: 120),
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

    await tester.enterText(find.byKey(const Key('calories-field')), ' ');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    expect(submitted, isNotNull);
    expect(submitted!.nutrition.calories, isNull);
  });

  testWidgets('80-pixel form keeps error and submit accessible', (
    tester,
  ) async {
    final original = FoodLogEntry(
      id: 'tiny-form-food',
      date: DateTime(2024, 5, 6),
      name: 'Oats',
      categoryId: 'lunch',
      nutrition: const NutritionValues(calories: 120),
    );
    FoodLogEntry? submitted;
    var categoryTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              height: 80,
              child: ManualFoodLogForm(
                initialEntry: original,
                errorText: 'Unable to save food',
                categorySelector: TextButton(
                  onPressed: () => categoryTaps++,
                  child: const Text('Choose category'),
                ),
                onSubmit: (entry) => submitted = entry,
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Choose category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose category'));
    expect(categoryTaps, 1);

    await tester.ensureVisible(find.byKey(const Key('food-name-field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Oatmeal');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Unable to save food'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to save food').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    final actions = find.ancestor(
      of: find.text('Save changes'),
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(actions, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(find.text('Save changes').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(submitted!.name, 'Oatmeal');
    expect(submitted!.categoryId, 'lunch');
  });

  testWidgets('resizing preserves edits and category selection', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 14);
    final store = LocalMacroStore(_MemoryBox());
    await store.addFoodCategory(
      FoodCategory(id: 'lunch', date: day, name: 'Lunch'),
    );
    await store.addFoodCategory(
      FoodCategory(id: 'dinner', date: day, name: 'Dinner'),
    );
    String? categoryId = 'lunch';
    FoodLogEntry? submitted;
    final original = FoodLogEntry(
      id: 'food',
      date: day,
      name: 'Oats',
      categoryId: categoryId,
      nutrition: const NutritionValues(calories: 120),
    );

    Widget formAtHeight(double height) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            height: height,
            child: StatefulBuilder(
              builder: (context, setState) => ManualFoodLogForm(
                initialEntry: original,
                errorText: height == 80 ? 'Unable to save food' : null,
                categorySelector: FoodCategorySelector(
                  store: store,
                  date: day,
                  selectedId: categoryId,
                  onChanged: (value) => setState(() => categoryId = value),
                ),
                onSubmit: (entry) => submitted = entry,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(formAtHeight(500));
    await tester.enterText(find.byKey(const Key('food-name-field')), 'Oatmeal');
    await tester.pumpAndSettle();
    await tester.pumpWidget(formAtHeight(80));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dinner').last);
    await tester.pumpAndSettle();
    expect(categoryId, 'dinner');
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(formAtHeight(500));
    await tester.pumpAndSettle();
    expect(find.text('Dinner'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(submitted!.name, 'Oatmeal');
    expect(categoryId, 'dinner');
  });

  testWidgets('requires a nonblank name and calories', (tester) async {
    var submitCount = 0;
    await pumpForm(tester, onSubmit: (_) => submitCount++);

    await tester.tap(find.text('Add food'));
    await tester.pump();
    expect(find.text('Enter a food name'), findsOneWidget);
    expect(find.text('Enter calories'), findsOneWidget);
    expect(submitCount, 0);

    await tester.enterText(find.byKey(const Key('food-name-field')), 'Meal');
    await tester.tap(find.text('Add food'));
    await tester.pump();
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

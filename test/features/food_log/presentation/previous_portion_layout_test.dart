import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_log/presentation/food_nutrition_card.dart';

class MemoryBox implements Box<String> {
  final data = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) => data[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    data[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets(
      'selected legacy portion has space and readable heading at 320px scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = LocalMacroStore(MemoryBox());
        await store.addFoodEntry(
          FoodLogEntry(
            id: 'old',
            date: DateTime(2024),
            name: 'Fixture Oats',
            nutrition: const NutritionValues(calories: 123, proteinG: 0),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: SolarTheme.build(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: FoodLogScreen(store: store, selectedDate: DateTime(2026)),
          ),
        );
        await tester.tap(find.byKey(const Key('source-local')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fixture Oats'));
        await tester.pumpAndSettle();
        final previous = find.text('Previous portion · amount unknown');
        final category = find.text('Category for this day');
        await tester.ensureVisible(category);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Breakfast').last);
        await tester.pumpAndSettle();
        expect(find.text('Breakfast'), findsWidgets);
        expect(
          tester.getTopLeft(category).dy - tester.getBottomLeft(previous).dy,
          greaterThanOrEqualTo(8),
        );
        await tester.ensureVisible(find.byKey(const Key('food-amount')));
        await tester.enterText(find.byKey(const Key('food-amount')), '2');
        await tester.pumpAndSettle();
        final heading = find.text('Nutrition for 2× previous portion');
        expect(heading, findsOneWidget);
        await tester.ensureVisible(heading);
        await tester.pumpAndSettle();
        final render = tester.renderObject<RenderParagraph>(heading);
        expect(render.didExceedMaxLines, isFalse);
        expect(tester.getRect(heading).right, lessThanOrEqualTo(320));
        expect(find.text('246.0 kcal'), findsOneWidget);
        expect(find.text('0.0 g'), findsOneWidget);
        expect(find.text('Unknown'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('nutrition card preserves gram and named unit headings', (
    tester,
  ) async {
    for (final item in [
      (50.0, 'g', 'Nutrition for 50 g'),
      (2.0, 'bottle', 'Nutrition for 2 bottle'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FoodNutritionCard(
              amount: item.$1,
              unit: item.$2,
              nutrition: const NutritionValues(),
            ),
          ),
        ),
      );
      expect(find.text(item.$3), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}

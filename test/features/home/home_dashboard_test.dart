import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/home/presentation/widgets/home_dashboard.dart';
import 'package:macro_tracker/features/home/presentation/widgets/calorie_goal_ring.dart';

void main() {
  final day = DateTime(2026, 12, 2);
  DailyTotals totals({
    double? calories = 850,
    double? protein = 42,
    double? fiber,
    double? fat = 14,
    double? carbs = 125,
  }) => DailyTotals.forDay(
    day,
    foods: [
      FoodLogEntry(
        id: 'meal',
        date: day,
        name: 'Meal',
        nutrition: NutritionValues(
          calories: calories,
          proteinG: protein,
          fiberG: fiber,
          fatG: fat,
          carbsG: carbs,
        ),
      ),
    ],
  );

  testWidgets('Solar 320px keeps macro labels on one rendered line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(),
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(),
            calorieGoal: 1987,
            visibleNutrients: const {
              Nutrient.carbohydrates,
              Nutrient.fat,
              Nutrient.protein,
            },
            nutrientGoals: const {},
          ),
        ),
      ),
    );
    for (final label in ['Carbs', 'Fat', 'Protein']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );
      final lines = <double>{};
      for (var i = 0; i < label.length; i++) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: i, extentOffset: i + 1),
        );
        expect(boxes, isNotEmpty, reason: label);
        lines.add(boxes.single.top);
      }
      expect(lines.length, 1, reason: '$label must not split across lines');
    }
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('Solar 320px four macros stay whole and editable at $scale x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final edited = <Nutrient>[];
      var customized = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: HomeDashboard(
              totals: totals(fiber: 8),
              calorieGoal: 2000,
              visibleNutrients: Nutrient.values.toSet(),
              nutrientGoals: const {
                Nutrient.protein: 100,
                Nutrient.carbohydrates: 250,
                Nutrient.fat: 70,
                Nutrient.fiber: 25,
              },
              onEditNutrientGoal: edited.add,
              onCustomizeMacros: () => customized++,
            ),
          ),
        ),
      );
      for (final label in ['Carbs', 'Fat', 'Protein', 'Fiber']) {
        final finder = find.text(label);
        await tester.ensureVisible(finder);
        await tester.pump();
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: finder, matching: find.byType(RichText)),
        );
        final lines = <double>{};
        for (var i = 0; i < label.length; i++) {
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          );
          expect(boxes, isNotEmpty, reason: label);
          lines.add(boxes.single.top);
          expect(
            boxes.single.right,
            lessThanOrEqualTo(paragraph.size.width + .01),
          );
        }
        expect(lines.length, 1, reason: '$label at $scale x');
      }
      for (final entry in {
        'carbohydrates': Nutrient.carbohydrates,
        'fat': Nutrient.fat,
        'protein': Nutrient.protein,
        'fiber': Nutrient.fiber,
      }.entries) {
        expect(
          find.bySemanticsIdentifier('home-${entry.key}-meter'),
          findsOneWidget,
        );
        final button = find.bySemanticsIdentifier(
          'home-edit-${entry.key}-goal',
        );
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
      }
      expect(edited.toSet(), Nutrient.values.toSet());
      final customize = find.byKey(const Key('home-macro-settings'));
      await tester.ensureVisible(customize);
      await tester.pump();
      await tester.tap(customize);
      expect(customized, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Solar uses side-by-side cards when labels fit', (tester) async {
    tester.view.physicalSize = const Size(400, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(),
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(fiber: 8),
            calorieGoal: 2000,
            visibleNutrients: Nutrient.values.toSet(),
            nutrientGoals: const {},
          ),
        ),
      ),
    );
    final carbs = tester.getTopLeft(find.text('Carbs'));
    final fat = tester.getTopLeft(find.text('Fat'));
    expect(carbs.dy, fat.dy);
    expect(carbs.dx, isNot(fat.dx));
    for (final label in ['Carbs', 'Fat', 'Protein', 'Fiber']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );
      final lines = <double>{};
      for (var i = 0; i < label.length; i++) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: i, extentOffset: i + 1),
        );
        expect(boxes, isNotEmpty);
        lines.add(boxes.single.top);
      }
      expect(lines.length, 1, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('calorie summary sits on a rounded night gradient', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(),
            calorieGoal: 2000,
            visibleNutrients: const {},
            nutrientGoals: const {},
          ),
        ),
      ),
    );
    final surface = tester.widget<Container>(
      find.byKey(const Key('home-calorie-surface')),
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(decoration.gradient, isNotNull);
    expect(decoration.borderRadius, isNotNull);
    expect(find.text('850 / 2000 kcal'), findsOneWidget);
  });

  testWidgets('four meters remain readable at 320px and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(fiber: 8),
            calorieGoal: 2000,
            visibleNutrients: Nutrient.values.toSet(),
            nutrientGoals: const {
              Nutrient.protein: 100,
              Nutrient.carbohydrates: 200,
              Nutrient.fat: 70,
              Nutrient.fiber: 25,
            },
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    for (final name in ['protein', 'carbohydrates', 'fat', 'fiber']) {
      expect(
        tester.getSize(find.bySemanticsIdentifier('home-$name-meter')).width,
        greaterThanOrEqualTo(90),
      );
    }
  });

  for (final scenario in [
    (320.0, 1.0),
    (320.0, 1.3),
    (320.0, 2.0),
    (360.0, 1.0),
  ]) {
    testWidgets(
      'nutrient amounts are fully painted at ${scenario.$1}px / ${scenario.$2}x',
      (tester) async {
        tester.view.physicalSize = Size(scenario.$1, 1800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scenario.$2)),
              child: child!,
            ),
            home: Scaffold(
              body: HomeDashboard(
                totals: totals(
                  protein: 12345,
                  carbs: 23456,
                  fat: 34567,
                  fiber: 45678,
                ),
                calorieGoal: 2000,
                visibleNutrients: Nutrient.values.toSet(),
                nutrientGoals: const {
                  Nutrient.protein: 98765,
                  Nutrient.carbohydrates: 87654,
                  Nutrient.fat: 76543,
                  Nutrient.fiber: 65432,
                },
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        for (final label in ['Protein', 'Carbs', 'Fat', 'Fiber']) {
          final finder = find.text(label);
          expect(finder, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: finder, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
          for (var i = 0; i < label.length; i++) {
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            );
            expect(boxes, isNotEmpty, reason: '$label character $i');
            final rect = boxes.single.toRect();
            expect(rect.left, greaterThanOrEqualTo(-0.01), reason: label);
            expect(
              rect.right,
              lessThanOrEqualTo(paragraph.size.width + 0.01),
              reason: label,
            );
            expect(
              rect.bottom,
              lessThanOrEqualTo(paragraph.size.height + 0.01),
              reason: label,
            );
          }
        }
        if (scenario.$1 >= 360 && scenario.$2 == 1.0) {
          final fat = tester.getTopLeft(
            find
                .ancestor(
                  of: find.bySemanticsIdentifier('home-fat-meter'),
                  matching: find.byType(Card),
                )
                .first,
          );
          final carbs = tester.getTopLeft(
            find
                .ancestor(
                  of: find.bySemanticsIdentifier('home-carbohydrates-meter'),
                  matching: find.byType(Card),
                )
                .first,
          );
          expect(fat.dy, carbs.dy);
          expect(fat.dx, isNot(carbs.dx));
        }
        for (final value in ['12345', '23456', '34567', '45678']) {
          final amount = find.byWidgetPredicate(
            (widget) =>
                widget is Text && (widget.data?.startsWith(value) ?? false),
          );
          expect(amount, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: amount, matching: find.byType(RichText)),
          );
          final text = paragraph.text.toPlainText();
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '$text exceeds its line limit',
          );
          for (var i = 0; i < text.length; i++) {
            if (text[i].trim().isEmpty) continue;
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            );
            expect(boxes, isNotEmpty, reason: '$text character $i is missing');
            for (final box in boxes) {
              final rect = box.toRect();
              expect(rect.left, greaterThanOrEqualTo(-0.01), reason: text);
              expect(
                rect.right,
                lessThanOrEqualTo(paragraph.size.width + 0.01),
                reason: text,
              );
              expect(
                rect.bottom,
                lessThanOrEqualTo(paragraph.size.height + 0.01),
                reason: text,
              );
            }
          }
        }
      },
    );
  }

  testWidgets('uses distinct nutrient colors for all four meters', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(fiber: 8),
            calorieGoal: 2000,
            visibleNutrients: Nutrient.values.toSet(),
            nutrientGoals: const {
              Nutrient.protein: 100,
              Nutrient.carbohydrates: 200,
              Nutrient.fat: 70,
              Nutrient.fiber: 25,
            },
          ),
        ),
      ),
    );
    final colors = tester
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .map((meter) => meter.valueColor!.value)
        .toSet();
    expect(colors.length, 4);
  });

  testWidgets(
    'shows exactly three compact macro bars directly below the calorie gauge',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeDashboard(
              totals: totals(),
              calorieGoal: 2000,
              visibleNutrients: const {
                Nutrient.protein,
                Nutrient.carbohydrates,
                Nutrient.fat,
              },
              nutrientGoals: const {
                Nutrient.protein: 100,
                Nutrient.carbohydrates: 250,
                Nutrient.fat: 70,
              },
            ),
          ),
        ),
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
      expect(find.text('42 / 100 g'), findsOneWidget);
      expect(find.text('125 / 250 g'), findsOneWidget);
      expect(find.text('14 / 70 g'), findsOneWidget);
      expect(find.bySemanticsIdentifier('home-fiber-meter'), findsNothing);
      expect(
        tester.getSize(find.byType(CalorieGoalRing)).height,
        lessThanOrEqualTo(132),
      );
      expect(find.byKey(const Key('home-macro-settings')), findsOneWidget);
    },
  );

  testWidgets('shows only selected macro gram meters', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(),
            calorieGoal: 2000,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {Nutrient.protein: 100},
          ),
        ),
      ),
    );

    expect(find.text('850 / 2000 kcal'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-protein-meter'), findsOneWidget);
    expect(find.text('42 / 100 g'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home-fiber-meter'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(1));
    expect(
      tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .first
          .value,
      0.42,
    );
  });

  testWidgets('unknown nutrient values display known subtotal as incomplete', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(protein: null),
            calorieGoal: null,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {Nutrient.protein: 100},
          ),
        ),
      ),
    );

    expect(find.text('0 / 100 g'), findsNothing);
    expect(find.text('0 g known · incomplete'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Protein.*incomplete')),
      findsOneWidget,
    );
  });

  testWidgets(
    'exposes goal, grams, compact selection, and quick-add controls',
    (tester) async {
      Nutrient? editedNutrient;
      var editedCalories = 0;
      var macroSettingsOpened = 0;
      var calorieAdjustmentTriggered = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeDashboard(
              totals: totals(),
              calorieGoal: 2000,
              visibleNutrients: const {Nutrient.protein},
              nutrientGoals: const {Nutrient.protein: 100},
              onEditCalorieGoal: () => editedCalories++,
              onEditNutrientGoal: (nutrient) => editedNutrient = nutrient,
              onCustomizeMacros: () => macroSettingsOpened++,
              onAddCalories: () => calorieAdjustmentTriggered++,
            ),
          ),
        ),
      );

      await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
      await tester.tap(find.bySemanticsIdentifier('home-edit-protein-goal'));
      expect(find.byKey(const Key('home-macro-settings')), findsOneWidget);
      await tester.tap(find.byTooltip('Choose macro bars'));
      expect(macroSettingsOpened, 1);
      await tester.ensureVisible(
        find.bySemanticsIdentifier('home-quick-add-calories'),
      );
      await tester.tap(find.bySemanticsIdentifier('home-quick-add-calories'));

      expect(editedCalories, 1);
      expect(editedNutrient, Nutrient.protein);
      expect(calorieAdjustmentTriggered, 1);
    },
  );
}

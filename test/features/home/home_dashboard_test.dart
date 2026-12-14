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

  testWidgets('partial fills contrast with the unfilled track', (tester) async {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
    }

    for (final forest in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(forestDusk: forest),
          home: Scaffold(
            body: HomeDashboard(
              totals: totals(fiber: 8),
              calorieGoal: 2000,
              visibleNutrients: Nutrient.values.toSet(),
              nutrientGoals: const {
                Nutrient.protein: 100,
                Nutrient.fiber: 25,
                Nutrient.fat: 70,
                Nutrient.carbohydrates: 250,
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final name in ['carbohydrates', 'fat', 'protein', 'fiber']) {
        final finder = find.bySemanticsIdentifier('home-$name-meter');
        final meter = tester.widget<LinearProgressIndicator>(
          find.descendant(
            of: finder,
            matching: find.byType(LinearProgressIndicator),
          ),
        );
        expect(meter.value, greaterThan(0));
        expect(meter.value, lessThan(1));
        final card = tester.widget<Card>(
          find.ancestor(of: finder, matching: find.byType(Card)).first,
        );
        final track = Color.alphaBlend(meter.backgroundColor!, card.color!);
        final fill = Color.alphaBlend(meter.valueColor!.value!, track);
        expect(
          contrast(fill, track),
          greaterThanOrEqualTo(3),
          reason: '$name forest=$forest',
        );
      }
      final painter =
          tester
                  .widget<CustomPaint>(
                    find
                        .descendant(
                          of: find.byType(CalorieGoalRing),
                          matching: find.byType(CustomPaint),
                        )
                        .first,
                  )
                  .painter
              as dynamic;
      final Color ringTrack = painter.trackColor as Color;
      final Color ringFill = painter.progressColor as Color;
      expect(
        contrast(Color.alphaBlend(ringFill, ringTrack), ringTrack),
        greaterThanOrEqualTo(3),
        reason: 'calorie ring forest=$forest',
      );
    }
  });

  testWidgets('unfilled progress tracks contrast with their actual surfaces', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    double contrast(Color a, Color b) {
      final x = a.computeLuminance();
      final y = b.computeLuminance();
      return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
    }

    for (final scenario in <String, ThemeData>{
      'night': SolarTheme.build(),
      'forest': SolarTheme.build(forestDusk: true),
      'bare light': ThemeData.light(),
      'bare dark': ThemeData.dark(),
    }.entries) {
      await tester.pumpWidget(
        MaterialApp(
          theme: scenario.value,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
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
      await tester.pumpAndSettle();
      for (final name in ['carbohydrates', 'fat', 'protein', 'fiber']) {
        final meterFinder = find.bySemanticsIdentifier('home-$name-meter');
        final boundary = tester.widget<Container>(
          find.byKey(Key('home-$name-track')),
        );
        final border =
            (boundary.decoration! as BoxDecoration).border! as Border;
        expect(border.top.width, greaterThan(0));
        final card = tester.widget<Card>(
          find.ancestor(of: meterFinder, matching: find.byType(Card)).first,
        );
        final surface = card.color!;
        final rendered = Color.alphaBlend(border.top.color, surface);
        expect(
          contrast(rendered, surface),
          greaterThanOrEqualTo(3),
          reason: '$name theme=${scenario.key}',
        );
      }
      final surface = tester.widget<Container>(
        find.byKey(const Key('home-calorie-surface')),
      );
      final gradient =
          (surface.decoration! as BoxDecoration).gradient! as LinearGradient;
      final painter =
          tester
                  .widget<CustomPaint>(
                    find
                        .descendant(
                          of: find.byType(CalorieGoalRing),
                          matching: find.byType(CustomPaint),
                        )
                        .first,
                  )
                  .painter
              as dynamic;
      final Color track = painter.outlineColor as Color;
      for (final background in gradient.colors) {
        expect(
          contrast(Color.alphaBlend(track, background), background),
          greaterThanOrEqualTo(3),
          reason: 'calorie ring theme=${scenario.key}',
        );
      }
    }
  });

  testWidgets(
    'nutrient and calorie surfaces follow a live palette switch at 320px',
    (tester) async {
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
              body: HomeDashboard(
                totals: totals(fiber: 8),
                calorieGoal: 2000,
                visibleNutrients: Nutrient.values.toSet(),
                nutrientGoals: const {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      void check() {
        final context = tester.element(find.byType(HomeDashboard));
        final palette = SolarPalette.of(context);
        for (final entry in <String, Color>{
          'carbohydrates': palette.carbs,
          'fat': palette.fat,
          'protein': palette.protein,
          'fiber': palette.fiber,
        }.entries) {
          final meter = tester.widget<LinearProgressIndicator>(
            find.descendant(
              of: find.bySemanticsIdentifier('home-${entry.key}-meter'),
              matching: find.byType(LinearProgressIndicator),
            ),
          );
          expect(meter.valueColor!.value, entry.value, reason: entry.key);
        }
        final surface = tester.widget<Container>(
          find.byKey(const Key('home-calorie-surface')),
        );
        final gradient =
            (surface.decoration! as BoxDecoration).gradient! as LinearGradient;
        expect(gradient.colors, [palette.card, palette.twilight]);
        expect(
          find.bySemanticsIdentifier('home-calorie-goal-ring'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }

      await show(false);
      check();
      final before = tester
          .widget<LinearProgressIndicator>(
            find.descendant(
              of: find.bySemanticsIdentifier('home-protein-meter'),
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .valueColor!
          .value;
      await show(true);
      check();
      final after = tester
          .widget<LinearProgressIndicator>(
            find.descendant(
              of: find.bySemanticsIdentifier('home-protein-meter'),
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .valueColor!
          .value;
      expect(after, isNot(before));
    },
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

  testWidgets('no nutrient goal announces no percentage', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(),
            calorieGoal: 2000,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {},
          ),
        ),
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsIdentifier('home-protein-meter'),
    );
    expect(node.label, contains('Protein: 42 g · goal not set'));
    expect(node.value, isEmpty);
    expect(find.text('42 g · goal not set'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: totals(protein: null),
            calorieGoal: 2000,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {},
          ),
        ),
      ),
    );
    final incomplete = tester.getSemantics(
      find.bySemanticsIdentifier('home-protein-meter'),
    );
    expect(incomplete.label, contains('incomplete'));
    expect(incomplete.label, contains('goal not set'));
    expect(incomplete.value, isEmpty);
    semantics.dispose();
  });

  testWidgets('incomplete nutrient percentage identifies the known subtotal', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final partial = DailyTotals.forDay(
      day,
      foods: [
        FoodLogEntry(
          id: 'known',
          date: day,
          name: 'Known',
          nutrition: const NutritionValues(proteinG: 42),
        ),
        FoodLogEntry(
          id: 'unknown',
          date: day,
          name: 'Unknown',
          nutrition: const NutritionValues(),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDashboard(
            totals: partial,
            calorieGoal: 2000,
            visibleNutrients: const {Nutrient.protein},
            nutrientGoals: const {Nutrient.protein: 100},
          ),
        ),
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsIdentifier('home-protein-meter'),
    );
    expect(node.label, contains('Protein: 42 g known · incomplete'));
    expect(node.value, '42');
    expect(node.getSemanticsData().role, SemanticsRole.progressBar);
    expect(node.label, contains('progress based on known subtotal only'));
    expect(node.label, contains('incomplete'));
    expect(find.text('42 g known · incomplete'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .42,
    );
    semantics.dispose();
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

  testWidgets('exposes goal, grams, and compact selection controls', (
    tester,
  ) async {
    Nutrient? editedNutrient;
    var editedCalories = 0;
    var macroSettingsOpened = 0;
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
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsIdentifier('home-edit-calorie-goal'));
    await tester.tap(find.bySemanticsIdentifier('home-edit-protein-goal'));
    expect(find.byKey(const Key('home-macro-settings')), findsOneWidget);
    await tester.tap(find.byTooltip('Choose macro bars'));
    expect(macroSettingsOpened, 1);
    expect(find.text('Add calories'), findsNothing);

    expect(editedCalories, 1);
    expect(editedNutrient, Nutrient.protein);
  });
}

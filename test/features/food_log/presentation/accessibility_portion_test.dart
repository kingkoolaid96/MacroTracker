import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/food_log/presentation/food_category_selector.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';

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

List<Rect> glyphs(WidgetTester tester, Finder finder, String text) {
  final p = tester.renderObject<RenderParagraph>(finder);
  expect(
    p.didExceedMaxLines,
    isFalse,
    reason: 'text must not be ellipsized: $text',
  );
  final boxes = p.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  expect(boxes, isNotEmpty, reason: text);
  // Individual characters on both ends must be laid out, not replaced by ellipsis.
  for (final index in [0, text.length - 1]) {
    expect(
      p.getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      ),
      isNotEmpty,
      reason: 'missing glyph $index of $text',
    );
  }
  return boxes
      .map(
        (b) =>
            p.localToGlobal(Offset(b.left, b.top)) &
            Size(b.right - b.left, b.bottom - b.top),
      )
      .toList();
}

void main() {
  setUpAll(() async {
    var dir = File(Platform.resolvedExecutable).parent;
    File? font;
    while (true) {
      final candidate = File(
        '${dir.path}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      );
      if (candidate.existsSync()) {
        font = candidate;
        break;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    font ??= File(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    );
    final loader = FontLoader('DeviceRoboto');
    loader.addFont(
      font.readAsBytes().then((data) => ByteData.sublistView(data)),
    );
    await loader.load();
  });
  for (final scale in [1.3, 2.0]) {
    testWidgets(
      '320px selected portion keeps complete labels, value and keyboard at $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final store = LocalMacroStore(MemoryBox());
        const longCategory = 'Evening family celebration meal';
        await store.addFoodCategory(
          FoodCategory(id: 'long', date: DateTime(2026), name: longCategory),
        );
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
            theme: SolarTheme.build().copyWith(
              textTheme: SolarTheme.build().textTheme.apply(
                fontFamily: 'DeviceRoboto',
              ),
            ),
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
        final selector = find.byType(FoodCategorySelector);
        final categoryLabel = find.text('Category for this day');
        await tester.ensureVisible(categoryLabel);
        await tester.pumpAndSettle();
        glyphs(tester, categoryLabel, 'Category for this day');
        glyphs(tester, find.text('Uncategorized'), 'Uncategorized');
        final previous = glyphs(
          tester,
          find.text('Previous portion · amount unknown'),
          'Previous portion · amount unknown',
        );
        final category = glyphs(tester, categoryLabel, 'Category for this day');
        expect(
          category.first.top - previous.last.bottom,
          greaterThanOrEqualTo(8),
        );
        await tester.ensureVisible(find.byKey(const Key('food-amount')));
        await tester.pumpAndSettle();
        final portionLabel = glyphs(
          tester,
          find.text('Number of previous portions'),
          'Number of previous portions',
        );
        expect(
          portionLabel.first.top - tester.getBottomLeft(selector).dy,
          greaterThanOrEqualTo(8),
        );
        await tester.showKeyboard(find.byKey(const Key('food-amount')));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.enterText(find.byKey(const Key('food-amount')), '2');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('food-amount')));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(const Key('food-amount'))).bottom,
          lessThanOrEqualTo(600),
        );
        glyphs(
          tester,
          find.text('Number of previous portions'),
          'Number of previous portions',
        );
        tester.view.resetViewInsets();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        final calories = find.text('246.0 kcal');
        await tester.ensureVisible(calories);
        await tester.pumpAndSettle();
        final calorieGlyphs = glyphs(tester, calories, '246.0 kcal');
        expect(
          calorieGlyphs,
          hasLength(1),
          reason: 'number and unit should share a line',
        );
        final unknown = find.text('Unknown').last;
        await tester.ensureVisible(unknown);
        await tester.pumpAndSettle();
        expect(glyphs(tester, unknown, 'Unknown'), hasLength(1));
        final add = find.byKey(const Key('food-category-add'));
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        await tester.tap(add);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('food-category-name')),
          'Afternoon snack',
        );
        await tester.tap(find.text('Create category'));
        await tester.pumpAndSettle();
        expect(find.text('Afternoon snack'), findsOneWidget);
        final picker = find.byKey(const Key('food-category-picker'));
        await tester.ensureVisible(picker);
        await tester.pumpAndSettle();
        await tester.tap(picker);
        await tester.pumpAndSettle();
        final option = find.text(longCategory).last;
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        glyphs(tester, option, longCategory);
        await tester.tap(option);
        await tester.pumpAndSettle();
        final selectedLong = find.descendant(
          of: picker,
          matching: find.text(longCategory),
        );
        expect(selectedLong, findsOneWidget);
        final selectedGlyphs = glyphs(tester, selectedLong, longCategory);
        final pickerBounds = tester.getRect(picker);
        for (final box in selectedGlyphs) {
          expect(box.left, greaterThanOrEqualTo(pickerBounds.left));
          expect(box.right, lessThanOrEqualTo(pickerBounds.right));
          expect(box.top, greaterThanOrEqualTo(pickerBounds.top));
          expect(box.bottom, lessThanOrEqualTo(pickerBounds.bottom));
        }
        final portionAfterSelection = glyphs(
          tester,
          find.text('Number of previous portions'),
          'Number of previous portions',
        );
        expect(
          portionAfterSelection.first.top - tester.getBottomLeft(selector).dy,
          greaterThanOrEqualTo(8),
        );
        expect(tester.takeException(), isNull);
        final log = find.widgetWithText(FilledButton, 'Log food');
        await tester.ensureVisible(log);
        await tester.pumpAndSettle();
        await tester.tap(log);
        await tester.pumpAndSettle();
        final saved = store.listFoodEntries().last;
        expect(saved.categoryId, 'long');
        expect(saved.nutrition.calories, 246);
        expect(saved.serving, isNull);
      },
    );
  }
}

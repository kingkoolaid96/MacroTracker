import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';

class MemoryBox implements Box<String> {
  final _values = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _values[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async {
    _values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> frames(WidgetTester tester) async {
  for (final ms in [1, 16, 40, 80, 160, 300]) {
    await tester.pump(Duration(milliseconds: ms));
    expect(tester.takeException(), isNull, reason: 'animation frame at $ms ms');
  }
}

Future<void> visible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  final rect = tester.getRect(finder);
  final dialog = tester.getRect(find.byType(AlertDialog));
  expect(rect.top, greaterThanOrEqualTo(dialog.top));
  expect(rect.bottom, lessThanOrEqualTo(dialog.bottom));
  expect(rect.left, greaterThanOrEqualTo(dialog.left));
  expect(rect.right, lessThanOrEqualTo(dialog.right));
  expect(rect.top, greaterThanOrEqualTo(24));
  expect(rect.bottom, lessThanOrEqualTo(407));
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(320));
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

  testWidgets(
    'rename remains reachable with keyboard and 2x text, preserving food',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetViewInsets);
      final store = LocalMacroStore(MemoryBox());
      final day = DateTime(2026, 12, 2);
      await store.addFoodCategory(
        FoodCategory(id: 'breakfast', date: day, name: 'Breakfast'),
      );
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'food',
          date: day,
          name: 'Oats',
          categoryId: 'breakfast',
          nutrition: const NutritionValues(calories: 125, proteinG: 4),
        ),
      );
      final theme = SolarTheme.build();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'DeviceRoboto'),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: FoodDiaryScreen(store: store, selectedDate: day),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rename = find.byTooltip('Rename category Breakfast');
      await tester.ensureVisible(rename);
      await tester.tap(rename);
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('rename-category-name'));
      await tester.showKeyboard(input);
      tester.view.viewInsets = const FakeViewPadding(bottom: 233);
      await frames(tester);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: input, matching: find.byType(EditableText)),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      await visible(tester, find.text('Rename category'));
      final titleRender = tester.renderObject<RenderParagraph>(
        find.text('Rename category'),
      );
      const title = 'Rename category';
      final titleBoxes = titleRender.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: title.length),
      );
      final lastGlyph = titleRender.getBoxesForSelection(
        TextSelection(baseOffset: title.length - 1, extentOffset: title.length),
      );
      expect(lastGlyph, isNotEmpty);
      expect(titleBoxes, isNotEmpty);
      final dialogRect = tester.getRect(find.byType(AlertDialog));
      for (final box in titleBoxes) {
        final topLeft = titleRender.localToGlobal(Offset(box.left, box.top));
        final bottomRight = titleRender.localToGlobal(
          Offset(box.right, box.bottom),
        );
        expect(dialogRect.contains(topLeft), isTrue);
        expect(bottomRight.dx, lessThanOrEqualTo(dialogRect.right));
        expect(bottomRight.dy, lessThanOrEqualTo(dialogRect.bottom));
      }
      await visible(tester, input);
      await visible(tester, find.text('Cancel').last);
      await tester.tap(find.text('Cancel').last);
      await frames(tester);
      tester.view.resetViewInsets();
      await frames(tester);
      expect(
        store
            .listFoodCategories(day)
            .firstWhere((c) => c.id == 'breakfast')
            .name,
        'Breakfast',
      );
      await tester.ensureVisible(rename);
      await tester.tap(rename);
      await tester.pumpAndSettle();
      await tester.showKeyboard(input);
      tester.view.viewInsets = const FakeViewPadding(bottom: 233);
      await frames(tester);
      await visible(tester, find.widgetWithText(FilledButton, 'Save category'));
      await visible(tester, input);
      await tester.enterText(input, 'Lunch');
      await visible(tester, find.widgetWithText(FilledButton, 'Save category'));
      await tester.tap(find.widgetWithText(FilledButton, 'Save category'));
      await frames(tester);
      await visible(
        tester,
        find.text('A category with this name already exists'),
      );
      expect(
        store
            .listFoodCategories(day)
            .firstWhere((c) => c.id == 'breakfast')
            .name,
        'Breakfast',
      );
      await visible(tester, input);
      const longName = 'A long late morning meal for family and friends';
      await tester.enterText(input, longName);
      await visible(tester, find.widgetWithText(FilledButton, 'Save category'));
      await tester.tap(find.widgetWithText(FilledButton, 'Save category'));
      await frames(tester);
      tester.view.resetViewInsets();
      await frames(tester);
      expect(find.text('Rename category'), findsNothing);
      expect(
        store
            .listFoodCategories(day)
            .firstWhere((c) => c.id == 'breakfast')
            .name,
        longName,
      );
      final food = store.listFoodEntries().single;
      expect(food.categoryId, 'breakfast');
      expect(food.nutrition.calories, 125);
      expect(food.nutrition.proteinG, 4);
      expect(tester.takeException(), isNull);
    },
  );
}

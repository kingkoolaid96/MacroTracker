import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_sources_controller.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/food_log/presentation/manual_food_log_form.dart';

class _Box implements Box<String> {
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

class _Credentials implements FoodSourceCredentials {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async => [];
}

Future<void> _pumpRoute(
  WidgetTester tester,
  LocalMacroStore store,
  FoodSourcesController access,
  double scale,
) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 24);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewInsets);
  final theme = SolarTheme.build();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'Roboto'),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: FoodLogScreen(
        store: store,
        selectedDate: DateTime(2026),
        accessController: access,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('source-manual')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('source-manual')));
  await tester.pumpAndSettle();
}

void _expectErrorVisible(WidgetTester tester, Finder field) {
  final error = find.descendant(
    of: field,
    matching: find.text('Use a whole number'),
  );
  expect(error, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(error);
  expect(paragraph.didExceedMaxLines, isFalse);
  final text = paragraph.text.toPlainText();
  for (final index in [0, text.length - 1]) {
    expect(
      paragraph.getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      ),
      isNotEmpty,
    );
  }
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  expect(boxes, isNotEmpty);
  final viewport = tester.getRect(
    find
        .ancestor(of: field, matching: find.byType(SingleChildScrollView))
        .first,
  );
  final footer = tester.getRect(find.widgetWithText(FilledButton, 'Add food'));
  final glyphs = boxes
      .map(
        (box) => Rect.fromPoints(
          paragraph.localToGlobal(Offset(box.left, box.top)),
          paragraph.localToGlobal(Offset(box.right, box.bottom)),
        ),
      )
      .toList();
  for (final rect in glyphs) {
    expect(rect.left, greaterThanOrEqualTo(viewport.left - 1));
    expect(rect.top, greaterThanOrEqualTo(viewport.top - 1));
    expect(rect.right, lessThanOrEqualTo(viewport.right + 1));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom + 1));
    expect(rect.bottom, lessThanOrEqualTo(footer.top));
    expect(rect.bottom, lessThanOrEqualTo(450));
  }
  RenderObject child = paragraph;
  RenderObject? ancestor = child.parent;
  while (ancestor != null) {
    final clip = ancestor.describeApproximatePaintClip(child);
    if (clip != null && ancestor is RenderBox) {
      final globalClip = MatrixUtils.transformRect(
        ancestor.getTransformTo(null),
        clip,
      ).inflate(1);
      for (final rect in glyphs) {
        expect(
          globalClip.contains(rect.topLeft),
          isTrue,
          reason: 'clipped by $ancestor',
        );
        expect(
          globalClip.contains(rect.bottomRight),
          isTrue,
          reason: 'clipped by $ancestor',
        );
      }
    }
    child = ancestor;
    ancestor = child.parent;
  }
  expect(tester.takeException(), isNull);
}

void _expectCaloriesVisible(WidgetTester tester, Finder field) {
  final label = find.descendant(of: field, matching: find.text('Calories'));
  expect(label, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(label);
  final editable = tester
      .state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      )
      .renderEditable;
  expect(paragraph.didExceedMaxLines, isFalse);
  for (final index in [0, 7]) {
    expect(
      paragraph.getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      ),
      isNotEmpty,
    );
  }
  final labelBoxes = paragraph.getBoxesForSelection(
    const TextSelection(baseOffset: 0, extentOffset: 8),
  );
  final valueBoxes = editable.getBoxesForSelection(
    const TextSelection(baseOffset: 0, extentOffset: 5),
  );
  expect(labelBoxes, isNotEmpty);
  expect(valueBoxes, isNotEmpty);
  final viewport = tester.getRect(
    find
        .ancestor(of: field, matching: find.byType(SingleChildScrollView))
        .first,
  );
  final footer = tester.getRect(find.widgetWithText(FilledButton, 'Add food'));
  for (final pair in [
    (paragraph as RenderBox, labelBoxes),
    (editable as RenderBox, valueBoxes),
  ]) {
    final object = pair.$1;
    final rects = pair.$2
        .map(
          (box) => MatrixUtils.transformRect(
            object.getTransformTo(null),
            box.toRect(),
          ),
        )
        .toList();
    for (final rect in rects) {
      expect(
        rect.top,
        greaterThanOrEqualTo(viewport.top),
        reason: 'glyph $rect clipped by viewport $viewport',
      );
      expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
      expect(rect.bottom, lessThanOrEqualTo(footer.top));
      expect(rect.bottom, lessThanOrEqualTo(450));
    }
    RenderObject child = object;
    RenderObject? ancestor = child.parent;
    while (ancestor != null) {
      final clip = ancestor.describeApproximatePaintClip(child);
      if (clip != null && ancestor is RenderBox) {
        final global = MatrixUtils.transformRect(
          ancestor.getTransformTo(null),
          clip,
        ).inflate(0.01);
        for (final rect in rects) {
          expect(
            global.contains(rect.topLeft),
            isTrue,
            reason: 'clipped by $ancestor',
          );
          expect(
            global.contains(rect.bottomRight),
            isTrue,
            reason: 'clipped by $ancestor',
          );
        }
      }
      child = ancestor;
      ancestor = child.parent;
    }
  }
  final labelRect = MatrixUtils.transformRect(
    paragraph.getTransformTo(null),
    labelBoxes.first.toRect(),
  );
  expect(
    labelRect.top,
    greaterThanOrEqualTo(
      tester.getRect(find.byKey(const Key('food-name-field'))).bottom,
    ),
  );
  _expectErrorVisible(tester, field);
  final error = tester.getRect(
    find.descendant(of: field, matching: find.text('Use a whole number')),
  );
  expect(
    error.bottom,
    lessThanOrEqualTo(tester.getRect(find.byKey(const Key('fiber-field'))).top),
  );
}

void main() {
  setUpAll(() async {
    var dir = File(Platform.resolvedExecutable).parent;
    File? file;
    while (true) {
      final candidate = File(
        '${dir.path}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      );
      if (candidate.existsSync()) {
        file = candidate;
        break;
      }
      if (dir.parent.path == dir.path) break;
      dir = dir.parent;
    }
    file ??= File(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    );
    final loader = FontLoader(
      'Roboto',
    )..addFont(file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
    await loader.load();
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    for (final field in ['calories', 'protein']) {
      for (final invalid in ['decimal', 'negative']) {
        testWidgets(
          '$field $invalid error is readable at 320 and $scale with keyboard',
          (tester) async {
            tester.view.physicalSize = const Size(320, 640);
            tester.view.devicePixelRatio = 1;
            tester.view.viewInsets = const FakeViewPadding(bottom: 250);
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            addTearDown(tester.view.resetViewInsets);
            final semantics = tester.ensureSemantics();
            final badValue = invalid == 'decimal' ? '12.9' : '-1';
            final message = invalid == 'decimal'
                ? 'Use a whole number'
                : 'Enter a valid non-negative number';
            FoodLogEntry? saved;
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
                  appBar: AppBar(title: const Text('Log food')),
                  body: ManualFoodLogForm(onSubmit: (entry) => saved = entry),
                ),
              ),
            );
            await tester.enterText(
              find.byKey(const Key('food-name-field')),
              'Oats',
            );
            await tester.enterText(
              find.byKey(const Key('calories-field')),
              field == 'calories' ? badValue : '187',
            );
            if (field == 'protein') {
              await tester.ensureVisible(
                find.byKey(const Key('protein-field')),
              );
              await tester.enterText(
                find.byKey(const Key('protein-field')),
                badValue,
              );
            }
            expect(
              tester
                  .widget<EditableText>(
                    find.descendant(
                      of: find.byKey(Key('$field-field')),
                      matching: find.byType(EditableText),
                    ),
                  )
                  .focusNode
                  .hasFocus,
              isTrue,
            );
            await tester.tap(find.text('Add food'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            await tester.pumpAndSettle();
            expect(saved, isNull);
            final error = find.text(message);
            expect(error, findsOneWidget);
            await tester.ensureVisible(error);
            await tester.pumpAndSettle();
            final paragraph = tester.renderObject<RenderParagraph>(error);
            expect(paragraph.didExceedMaxLines, isFalse);
            final text = paragraph.text.toPlainText();
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: text.length),
            );
            expect(boxes, isNotEmpty);
            for (final index in [0, text.length - 1]) {
              expect(
                paragraph.getBoxesForSelection(
                  TextSelection(baseOffset: index, extentOffset: index + 1),
                ),
                isNotEmpty,
              );
            }
            expect(
              boxes.last.right,
              lessThanOrEqualTo(paragraph.size.width + 1.0),
            );
            expect(
              boxes.last.bottom,
              lessThanOrEqualTo(paragraph.size.height + 1.0),
            );
            final viewport = tester.getRect(
              find
                  .ancestor(
                    of: error,
                    matching: find.byType(SingleChildScrollView),
                  )
                  .first,
            );
            for (final box in boxes) {
              final topLeft = paragraph.localToGlobal(
                Offset(box.left, box.top),
              );
              final bottomRight = paragraph.localToGlobal(
                Offset(box.right, box.bottom),
              );
              expect(topLeft.dx, greaterThanOrEqualTo(viewport.left - 1));
              expect(topLeft.dy, greaterThanOrEqualTo(viewport.top - 1));
              expect(bottomRight.dx, lessThanOrEqualTo(viewport.right + 1));
              expect(bottomRight.dy, lessThanOrEqualTo(viewport.bottom + 1));
            }
            expect(find.bySemanticsLabel(RegExp(message)), findsWidgets);
            expect(tester.takeException(), isNull);
            await tester.ensureVisible(find.byKey(Key('$field-field')));
            await tester.enterText(
              find.byKey(Key('$field-field')),
              field == 'calories' ? '187' : '12',
            );
            await tester.tap(find.text('Add food'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            await tester.pumpAndSettle();
            expect(saved, isNotNull);
            expect(saved!.nutrition.calories, 187);
            if (field == 'protein') expect(saved!.nutrition.proteinG, 12);
            expect(tester.takeException(), isNull);
            semantics.dispose();
          },
        );
      }
    }
  }
  for (final scale in [1.0, 1.3, 2.0]) {
    for (final scenario in ['calories', 'protein', 'multiple']) {
      testWidgets(
        'real route $scenario validation stays visible at $scale with IME',
        (tester) async {
          final store = LocalMacroStore(_Box());
          final access = FoodSourcesController(
            credentials: _Credentials(),
            offSource: _Source(),
            usdaSource: (_) => _Source(),
          );
          addTearDown(access.dispose);
          await _pumpRoute(tester, store, access, scale);
          final name = find.byKey(const Key('food-name-field'));
          final calories = find.byKey(const Key('calories-field'));
          final protein = find.byKey(const Key('protein-field'));
          await tester.ensureVisible(name);
          await tester.enterText(name, 'Fixture Unsaved');
          await tester.pumpAndSettle();
          await tester.ensureVisible(calories);
          await tester.showKeyboard(calories);
          tester.view.viewInsets = const FakeViewPadding(bottom: 190);
          await tester.enterText(
            calories,
            scenario == 'protein' ? '187' : '187.9',
          );
          await tester.pumpAndSettle();
          if (scenario != 'calories') {
            await tester.ensureVisible(protein);
            await tester.showKeyboard(protein);
            await tester.enterText(protein, '12.9');
            await tester.pumpAndSettle();
          }
          final invalid = scenario == 'protein' ? protein : calories;
          await tester.ensureVisible(invalid);
          await tester.pumpAndSettle();
          final scroll = find
              .ancestor(
                of: invalid,
                matching: find.byType(SingleChildScrollView),
              )
              .first;
          await tester.drag(scroll, const Offset(0, 115));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add food'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          expect(store.listFoodEntries(), isEmpty);
          _expectErrorVisible(tester, invalid);
          if (scale == 2 && scenario == 'calories') {
            _expectCaloriesVisible(tester, calories);
            // Repeat while focused; a new validation transition must not hide it.
            await tester.tap(find.text('Add food'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            await tester.pumpAndSettle();
            _expectCaloriesVisible(tester, calories);
          }
          if (scenario == 'multiple') {
            expect(find.text('Use a whole number'), findsNWidgets(2));
          }
          // A closing and reopening keyboard must not lose or obscure the error.
          tester.testTextInput.hide();
          tester.view.viewInsets = FakeViewPadding.zero;
          await tester.pump();
          await tester.pumpAndSettle();
          await tester.showKeyboard(invalid);
          // Model the keyboard animating in, rather than a single settled inset.
          tester.view.viewInsets = const FakeViewPadding(bottom: 90);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          tester.view.viewInsets = const FakeViewPadding(bottom: 190);
          await tester.pump();
          await tester.pumpAndSettle();
          _expectErrorVisible(tester, invalid);
          expect(
            tester
                .widget<EditableText>(
                  find.descendant(
                    of: invalid,
                    matching: find.byType(EditableText),
                  ),
                )
                .focusNode
                .hasPrimaryFocus,
            isTrue,
          );
          if (scale == 2 && scenario == 'calories') {
            _expectCaloriesVisible(tester, calories);
          }
          await tester.ensureVisible(calories);
          await tester.enterText(calories, '187');
          if (scenario != 'calories') {
            await tester.ensureVisible(protein);
            await tester.enterText(protein, '12');
          }
          await tester.tap(find.text('Add food'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
          final saved = store.listFoodEntries();
          expect(saved, hasLength(1));
          expect(saved.single.name, 'Fixture Unsaved');
          expect(saved.single.nutrition.calories, 187);
          if (scenario != 'calories') {
            expect(saved.single.nutrition.proteinG, 12);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'pending reveal tolerates route cover, field hiding and disposal',
    (tester) async {
      final store = LocalMacroStore(_Box());
      final access = FoodSourcesController(
        credentials: _Credentials(),
        offSource: _Source(),
        usdaSource: (_) => _Source(),
      );
      addTearDown(access.dispose);
      await _pumpRoute(tester, store, access, 2);
      await tester.ensureVisible(find.byKey(const Key('food-name-field')));
      await tester.enterText(find.byKey(const Key('food-name-field')), 'Draft');
      final calories = find.byKey(const Key('calories-field'));
      await tester.ensureVisible(calories);
      await tester.showKeyboard(calories);
      tester.view.viewInsets = const FakeViewPadding(bottom: 190);
      await tester.enterText(calories, '187.9');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add food'));
      // Hide the form before post-layout work and later return to its draft.
      await tester.ensureVisible(find.byKey(const Key('source-usda')));
      await tester.tap(find.byKey(const Key('source-usda')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('source-manual')));
      await tester.tap(find.byKey(const Key('source-manual')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(calories).controller!.text, '187.9');
      expect(find.text('Use a whole number'), findsOneWidget);
      await tester.tap(find.text('Add food'));
      await tester.pump();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Cover')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Cover'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(calories).controller!.text, '187.9');
      await tester.tap(find.text('Add food'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(store.listFoodEntries(), isEmpty);
    },
  );
  testWidgets(
    'changing focus after invalid submit does not revive stale error reveal',
    (tester) async {
      final store = LocalMacroStore(_Box());
      final access = FoodSourcesController(
        credentials: _Credentials(),
        offSource: _Source(),
        usdaSource: (_) => _Source(),
      );
      addTearDown(access.dispose);
      await _pumpRoute(tester, store, access, 2);
      final name = find.byKey(const Key('food-name-field'));
      final calories = find.byKey(const Key('calories-field'));
      final carbs = find.byKey(const Key('carbohydrates-field'));
      await tester.ensureVisible(name);
      await tester.enterText(name, 'Draft');
      await tester.ensureVisible(calories);
      await tester.showKeyboard(calories);
      tester.view.viewInsets = const FakeViewPadding(bottom: 190);
      await tester.enterText(calories, '187.9');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add food'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      _expectErrorVisible(tester, calories);
      tester.testTextInput.hide();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.ensureVisible(carbs);
      await tester.showKeyboard(carbs);
      await tester.enterText(carbs, '12');
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 190);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final editable = find.descendant(
        of: carbs,
        matching: find.byType(EditableText),
      );
      final editor = tester.state<EditableTextState>(editable);
      expect(editor.widget.focusNode.hasFocus, isTrue);
      final viewport = tester.getRect(
        find
            .ancestor(of: carbs, matching: find.byType(SingleChildScrollView))
            .first,
      );
      final field = tester.getRect(carbs);
      final footer = tester.getRect(
        find.widgetWithText(FilledButton, 'Add food'),
      );
      expect(field.top, greaterThanOrEqualTo(viewport.top - 1));
      expect(field.bottom, lessThanOrEqualTo(viewport.bottom + 1));
      expect(field.bottom, lessThanOrEqualTo(footer.top));
      expect(field.bottom, lessThanOrEqualTo(450));
      final boxes = editor.renderEditable.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 2),
      );
      expect(boxes, isNotEmpty);
      for (final box in boxes) {
        final topLeft = editor.renderEditable.localToGlobal(
          Offset(box.left, box.top),
        );
        final bottomRight = editor.renderEditable.localToGlobal(
          Offset(box.right, box.bottom),
        );
        expect(topLeft.dy, greaterThanOrEqualTo(viewport.top - 1));
        expect(bottomRight.dy, lessThanOrEqualTo(viewport.bottom + 1));
        expect(bottomRight.dy, lessThanOrEqualTo(footer.top));
      }
      expect(tester.widget<TextFormField>(calories).controller!.text, '187.9');
      expect(find.text('Use a whole number'), findsOneWidget);
      expect(store.listFoodEntries(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}

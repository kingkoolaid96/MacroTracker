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
import 'package:macro_tracker/features/food_log/presentation/food_diary_screen.dart';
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

Future<void> frames(WidgetTester tester) async {
  for (final ms in [1, 16, 40, 80, 160, 300]) {
    await tester.pump(Duration(milliseconds: ms));
    expect(
      tester.takeException(),
      isNull,
      reason: 'during keyboard/dialog animation at $ms ms',
    );
  }
}

Future<void> visible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  final rect = tester.getRect(finder);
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
  for (final path in ['selected food', 'diary edit']) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets(
        'category dialog scrolls above keyboard at 320x640 and ${scale}x in $path',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          tester.view.viewPadding = const FakeViewPadding(top: 24);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewPadding);
          addTearDown(tester.view.resetViewInsets);
          final store = LocalMacroStore(MemoryBox());
          final day = DateTime(2026, 3, 14);
          await store.addFoodEntry(
            FoodLogEntry(
              id: 'fixture',
              date: day,
              name: 'Fixture Oats',
              nutrition: const NutritionValues(calories: 123),
            ),
          );
          final home = path == 'selected food'
              ? FoodLogScreen(store: store, selectedDate: day)
              : Scaffold(
                  body: SingleChildScrollView(
                    child: FoodDiaryScreen(store: store, selectedDate: day),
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
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: home,
            ),
          );
          await tester.pumpAndSettle();
          if (path == 'selected food') {
            await tester.tap(find.byKey(const Key('source-local')));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Fixture Oats'));
            await tester.pumpAndSettle();
          } else {
            await tester.ensureVisible(
              find.byKey(const Key('edit-food-fixture')),
            );
            await tester.tap(find.byKey(const Key('edit-food-fixture')));
            await tester.pumpAndSettle();
          }
          final add = find.byKey(const Key('food-category-add'));
          await tester.ensureVisible(add);
          await tester.pumpAndSettle();
          await tester.tap(add);
          await tester.pumpAndSettle();
          final input = find.byKey(const Key('food-category-name'));
          await tester.showKeyboard(input);
          tester.view.viewInsets = const FakeViewPadding(bottom: 233);
          await frames(tester);
          expect(
            tester
                .widget<EditableText>(
                  find.descendant(
                    of: input,
                    matching: find.byType(EditableText),
                  ),
                )
                .focusNode
                .hasFocus,
            isTrue,
          );
          await visible(tester, find.textContaining('New category').last);
          await visible(tester, input);
          final inputLabel = tester.renderObject<RenderParagraph>(
            find.text('Category name'),
          );
          expect(inputLabel.didExceedMaxLines, isFalse);
          expect(
            inputLabel.getBoxesForSelection(
              const TextSelection(baseOffset: 12, extentOffset: 13),
            ),
            isNotEmpty,
          );
          final emptyCreate = find.widgetWithText(
            FilledButton,
            'Create category',
          );
          await visible(tester, emptyCreate);
          await tester.tap(emptyCreate);
          await frames(tester);
          await visible(tester, find.text('Enter a category name'));
          await visible(tester, find.text('Cancel').last);
          await tester.tap(find.text('Cancel').last);
          await frames(tester);
          tester.view.resetViewInsets();
          await frames(tester);
          expect(
            store
                .listFoodCategories(day)
                .where((x) => x.name == 'Evening snack'),
            isEmpty,
          );
          await tester.ensureVisible(add);
          await tester.pumpAndSettle();
          await tester.tap(add);
          await tester.pumpAndSettle();
          await tester.showKeyboard(input);
          tester.view.viewInsets = const FakeViewPadding(bottom: 233);
          await frames(tester);
          await visible(tester, input);
          await tester.enterText(input, 'Evening snack');
          await frames(tester);
          final create = find.widgetWithText(FilledButton, 'Create category');
          await visible(tester, create);
          await tester.tap(create);
          await frames(tester);
          tester.view.resetViewInsets();
          await frames(tester);
          expect(
            store
                .listFoodCategories(day)
                .where((x) => x.name == 'Evening snack'),
            hasLength(1),
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('food-category-picker')),
              matching: find.text('Evening snack'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets('dismissed selector does not create after its dialog completes', (
    tester,
  ) async {
    final store = LocalMacroStore(MemoryBox());
    final date = DateTime(2026);
    var shown = true;
    late VoidCallback disposeSelector;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              disposeSelector = () => setState(() => shown = false);
              return shown
                  ? FoodCategorySelector(
                      store: store,
                      date: date,
                      selectedId: null,
                      onChanged: (_) {},
                    )
                  : const SizedBox();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-category-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('food-category-name')),
      'Detached category',
    );
    disposeSelector();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Create category'));
    await frames(tester);
    expect(
      store
          .listFoodCategories(date)
          .where((c) => c.name == 'Detached category'),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/core/domain/daily_totals.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

class MemoryBox implements Box<String> {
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
  for (final scale in [1.3, 2.0]) {
    testWidgets('Home nutrition segments stay intact at 320px scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final day = DateTime(2026, 3, 14);
      final store = LocalMacroStore(MemoryBox());
      await store.addFoodEntry(
        FoodLogEntry(
          id: 'oats',
          date: day,
          name: 'Long named breakfast fixture rolled oats with berries',
          nutrition: const NutritionValues(
            calories: 123,
            proteinG: 10,
            fatG: 4,
            carbsG: 15,
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 640),
              textScaler: TextScaler.linear(scale),
            ),
            child: HomeScreen(
              store: store,
              initialDate: day,
              onAddFood: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('edit-food-oats')));
      await tester.pumpAndSettle();
      final card = find
          .ancestor(
            of: find.byKey(const Key('edit-food-oats')),
            matching: find.byType(Card),
          )
          .first;
      final cardRect = tester.getRect(card);
      final editRect = tester.getRect(find.byKey(const Key('edit-food-oats')));
      for (final segment in [
        'Calories 123 kcal',
        'Protein 10 g',
        'Fat 4 g',
        'Carbs 15 g',
      ]) {
        final text = find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                widget.data?.replaceAll('\u00a0', ' ') == segment,
          ),
        );
        final displayed = tester.widget<Text>(text).data!;
        expect(
          text,
          findsOneWidget,
          reason: 'Each labeled value and unit is a separate segment',
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(paragraph.getTransformTo(null).storage[0], closeTo(1, 0.001));
        expect(paragraph.getTransformTo(null).storage[5], closeTo(1, 0.001));
        expect(paragraph.textScaler.scale(14), 14 * scale);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: displayed.indexOf(' ') + 1,
            extentOffset: displayed.length,
          ),
        );
        expect(
          boxes.map((box) => box.top).toSet(),
          hasLength(1),
          reason: segment,
        );
        final rect = tester.getRect(text);
        expect(rect.left, greaterThanOrEqualTo(cardRect.left));
        expect(rect.right, lessThanOrEqualTo(cardRect.right));
        expect(rect.top, greaterThanOrEqualTo(editRect.bottom));
      }
      expect(
        find.descendant(of: card, matching: find.textContaining('Fiber')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('2x long values keep requested text size and full semantics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    final day = DateTime(2026, 3, 14);
    final store = LocalMacroStore(MemoryBox());
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'long',
        date: day,
        name: 'Nutrient test',
        nutrition: const NutritionValues(
          calories: 123456789012345,
          proteinG: 0.000000012345,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: HomeScreen(
            store: store,
            initialDate: day,
            onAddFood: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('edit-food-long')));
    await tester.pumpAndSettle();
    final card = find
        .ancestor(
          of: find.byKey(const Key('edit-food-long')),
          matching: find.byType(Card),
        )
        .first;
    for (final value in ['123456789012345', '1.2345e-8']) {
      final text = find.descendant(
        of: card,
        matching: find.textContaining(value),
      );
      expect(text, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      final transform = paragraph.getTransformTo(null);
      expect(
        transform.storage[0],
        closeTo(1, 0.001),
        reason: 'Do not shrink accessibility text',
      );
      expect(transform.storage[5], closeTo(1, 0.001));
      expect(paragraph.textScaler.scale(14), 28);
      final displayed = tester.widget<Text>(text).data!;
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: displayed.length),
      );
      expect(boxes, isNotEmpty);
      for (final box in boxes) {
        final origin = paragraph.localToGlobal(Offset.zero);
        expect(
          origin.dx + box.left,
          greaterThanOrEqualTo(tester.getRect(card).left),
        );
        expect(
          origin.dx + box.right,
          lessThanOrEqualTo(tester.getRect(card).right),
        );
      }
      if (value == '123456789012345') {
        expect(boxes.map((box) => box.top).toSet().length, greaterThan(1));
      }
      final rect = tester.getRect(text);
      final cardRect = tester.getRect(card);
      expect(rect.left, greaterThanOrEqualTo(cardRect.left));
      expect(rect.right, lessThanOrEqualTo(cardRect.right));
      expect(tester.getSemantics(text).label, contains(value));
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('unknown nutrients stay absent and food actions remain usable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    final day = DateTime(2026, 3, 14);
    final store = LocalMacroStore(MemoryBox());
    await store.addFoodEntry(
      FoodLogEntry(
        id: 'fiber',
        date: day,
        name: 'Seeds',
        nutrition: const NutritionValues(fiberG: 3.5, fatG: 0),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: SolarTheme.build(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: HomeScreen(
            store: store,
            initialDate: day,
            onAddFood: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('edit-food-fiber')));
    await tester.pumpAndSettle();
    final card = find
        .ancestor(
          of: find.byKey(const Key('edit-food-fiber')),
          matching: find.byType(Card),
        )
        .first;
    expect(
      find.descendant(of: card, matching: find.text('Fiber 3.5 g')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Fat 0 g')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('Calories')),
      findsNothing,
    );
    expect(
      tester.getSemantics(find.byKey(const Key('edit-food-fiber'))),
      matchesSemantics(
        isButton: true,
        tooltip: 'Edit Seeds',
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('delete-food-fiber'))),
      matchesSemantics(
        isButton: true,
        tooltip: 'Delete Seeds',
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    await tester.tap(find.byKey(const Key('edit-food-fiber')));
    await tester.pumpAndSettle();
    expect(find.text('Edit food'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('delete-food-fiber')));
    await tester.tap(find.byKey(const Key('delete-food-fiber')));
    await tester.pumpAndSettle();
    expect(find.text('Delete food?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.listFoodEntries(), isEmpty);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}

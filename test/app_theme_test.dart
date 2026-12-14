import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

void main() {
  testWidgets('makes principal text styles modestly larger', (tester) async {
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(_MemoryBox()),
        weightStore: WeightEntryStore(_MemoryBox()),
        searchSources: const <FoodSearchSource>[],
      ),
    );

    final appTheme = tester
        .widget<MaterialApp>(find.byType(MaterialApp))
        .theme!;
    final defaultTheme = ThemeData(
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF426B53),
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
    );
    final defaults = ThemeData.localize(
      defaultTheme,
      defaultTheme.typography.englishLike,
    ).textTheme;
    final actual = Theme.of(tester.element(find.text('Home'))).textTheme;
    expect(appTheme.brightness, Brightness.dark);
    _expectPrincipalTextLarger(actual, defaults);
    for (final category in ScriptCategory.values) {
      final localized = ThemeData.localize(
        appTheme,
        appTheme.typography.geometryThemeFor(category),
      ).textTheme;
      final defaultLocalized = ThemeData.localize(
        defaultTheme,
        defaultTheme.typography.geometryThemeFor(category),
      ).textTheme;
      _expectPrincipalTextLarger(localized, defaultLocalized);
      expect(
        localized.headlineMedium!.fontSize,
        defaultLocalized.headlineMedium!.fontSize,
      );
    }
  });

  for (final (width, scale) in [(320.0, 1.0), (320.0, 1.3), (360.0, 1.3)]) {
    testWidgets('core routes fit at width $width and text scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: LocalMacroStore(_MemoryBox()),
          weightStore: WeightEntryStore(_MemoryBox()),
          searchSources: const <FoodSearchSource>[],
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.text('Macros'));
      expect(
        MediaQuery.textScalerOf(context).scale(15),
        closeTo(15 * scale, 0.01),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text('Macros'),
      );
      final fontSize = paragraph.text.style!.fontSize!;
      expect(fontSize, greaterThanOrEqualTo(15));
      expect(
        paragraph.textScaler.scale(fontSize),
        closeTo(fontSize * scale, 0.01),
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Food diary'));
      await tester.pumpAndSettle();
      expect(find.text('Food diary'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Weight history'));
      await tester.pumpAndSettle();
      expect(find.text('Weight history'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final addFood = find.byKey(const Key('home-food-log-add'));
      await tester.ensureVisible(addFood);
      await tester.tap(addFood);
      await tester.pumpAndSettle();
      expect(find.text('Log food'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Manual entry'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('home remains usable at 320 pixels with larger system text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(_MemoryBox()),
        weightStore: WeightEntryStore(_MemoryBox()),
        searchSources: const <FoodSearchSource>[],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Macros'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses a dark Material 3 theme with readable shared surfaces', (
    tester,
  ) async {
    final app = MacroTrackerApp(
      macroStore: LocalMacroStore(_MemoryBox()),
      weightStore: WeightEntryStore(_MemoryBox()),
      searchSources: const <FoodSearchSource>[],
    );
    await tester.pumpWidget(app);

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final theme = materialApp.theme!;
    final scheme = theme.colorScheme;

    expect(theme.brightness, Brightness.dark);
    expect(theme.useMaterial3, isTrue);
    expect(scheme.brightness, Brightness.dark);
    expect(scheme.primary, isNot(Colors.white));
    expect(scheme.onSurface.computeLuminance(), greaterThan(0.7));
    expect(scheme.surface.computeLuminance(), lessThan(0.2));
    expect(_contrastRatio(scheme.onSurface, scheme.surface), greaterThan(4.5));
    expect(
      _contrastRatio(scheme.onSurface, scheme.surfaceContainerLow),
      greaterThan(4.5),
    );
    expect(
      _contrastRatio(scheme.onSurface, scheme.surfaceContainerHigh),
      greaterThan(4.5),
    );
    expect(theme.scaffoldBackgroundColor, scheme.surface);
    expect(scheme.surface, const Color(0xFF0F1C2E));
    expect(scheme.primary, const Color(0xFF45C6F5));
    expect(scheme.onSurface, const Color(0xFFF6F1E7));
    expect(theme.cardTheme.color, const Color(0xFF193247));
    expect(theme.dialogTheme.backgroundColor, const Color(0xFF193247));
    expect(theme.appBarTheme.backgroundColor, const Color(0xFF13263A));
  });
}

void _expectPrincipalTextLarger(TextTheme actual, TextTheme defaults) {
  for (final (style, defaultStyle) in [
    (actual.bodySmall, defaults.bodySmall),
    (actual.bodyMedium, defaults.bodyMedium),
    (actual.bodyLarge, defaults.bodyLarge),
    (actual.labelSmall, defaults.labelSmall),
    (actual.labelMedium, defaults.labelMedium),
    (actual.labelLarge, defaults.labelLarge),
    (actual.titleSmall, defaults.titleSmall),
    (actual.titleMedium, defaults.titleMedium),
    (actual.titleLarge, defaults.titleLarge),
  ]) {
    expect(style!.fontSize, defaultStyle!.fontSize! + 1);
  }
}

double _contrastRatio(Color foreground, Color background) {
  final luminances = [
    foreground.computeLuminance(),
    background.computeLuminance(),
  ]..sort();
  return (luminances.last + 0.05) / (luminances.first + 0.05);
}

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> _values = {};

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _values[key] ?? defaultValue;

  @override
  Iterable<String> get values => _values.values;

  @override
  Iterable<dynamic> get keys => _values.keys;

  @override
  bool containsKey(dynamic key) => _values.containsKey(key);

  @override
  Future<void> put(dynamic key, String value) async => _values[key] = value;

  @override
  Future<void> delete(dynamic key) async => _values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

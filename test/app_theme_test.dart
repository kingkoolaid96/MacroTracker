import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

void main() {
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
    expect(theme.cardTheme.color, isNull);
    expect(theme.dialogTheme.backgroundColor, isNull);
    expect(theme.appBarTheme.backgroundColor, isNull);
  });
}

double _contrastRatio(Color foreground, Color background) {
  final luminances = [foreground.computeLuminance(), background.computeLuminance()]
    ..sort();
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

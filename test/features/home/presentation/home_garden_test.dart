import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/home/presentation/home_screen.dart';

void main() {
  testWidgets(
    'garden ornament is decorative and date navigation still works at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: HomeScreen(
            store: LocalMacroStore(_MemoryBox()),
            initialDate: DateTime(2026, 12, 2),
          ),
        ),
      );
      final sprig = find.byKey(const Key('home-garden-sprig'));
      expect(sprig, findsOneWidget);
      expect(
        find.ancestor(of: sprig, matching: find.byType(ExcludeSemantics)),
        findsWidgets,
      );
      expect(tester.getSize(sprig).width, lessThanOrEqualTo(32));
      await tester.tap(find.byTooltip('Next day'));
      await tester.pump();
      expect(find.text('Thu, Dec 3'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous day'));
      await tester.pump();
      expect(find.text('Wed, Dec 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> _values = {};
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

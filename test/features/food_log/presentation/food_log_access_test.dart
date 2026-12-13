import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_log/presentation/food_log_screen.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/food_search/food_sources_controller.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

class _MemoryBox implements Box<String> {
  final valuesByKey = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      valuesByKey[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async => valuesByKey[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Credentials implements FoodSourceCredentials {
  String? key;
  @override
  Future<String?> readUsdaKey() async => key;
  @override
  Future<void> saveUsdaKey(String value) async => key = value;
  @override
  Future<void> clearUsdaKey() async => key = null;
  @override
  Future<String> signInOff(String username, String password) async => username;
  @override
  Future<bool> validateOffSession() async => true;
  @override
  Future<void> signOutOff() async {}
}

class _Source implements FoodSearchSource {
  _Source(this.name);
  final String name;
  int calls = 0;
  @override
  Future<List<FoodSearchResult>> search(String query) async {
    calls++;
    return [
      FoodSearchResult(
        source: name,
        id: '$calls',
        name: '$name result',
        caloriesKcalPer100g: 100,
      ),
    ];
  }
}

class _PendingSource implements FoodSearchSource {
  final Completer<List<FoodSearchResult>> pending = Completer();
  @override
  Future<List<FoodSearchResult>> search(String query) => pending.future;
}

class _FailingSource implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async =>
      throw StateError('fake-personal-key-in-remote-error');
}

class _UsdaFailure implements FoodSearchSource {
  @override
  Future<List<FoodSearchResult>> search(String query) async =>
      throw const FoodSearchException('USDA rejected the API key or access.');
}

void main() {
  testWidgets('portion changes update nutrition and disable invalid amounts', (
    tester,
  ) async {
    final access = FoodSourcesController(
      credentials: _Credentials(),
      offSource: _Source('OFF'),
      usdaSource: (_) => _Source('USDA'),
    );
    await access.signInOff('tester', 'fake-password');
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(_MemoryBox()),
          selectedDate: DateTime(2026),
          accessController: access,
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('food-search-query')), 'apple');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OFF result'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-amount')), '0');
    await tester.pump();
    expect(find.text('Enter an amount greater than zero.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byKey(const Key('food-amount')), '50');
    await tester.pump();
    expect(find.textContaining('Calories 50.0 kcal'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('remote source screens explain missing credentials', (
    tester,
  ) async {
    final access = FoodSourcesController(
      credentials: _Credentials(),
      offSource: _Source('OFF'),
      usdaSource: (_) => _Source('USDA'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(_MemoryBox()),
          selectedDate: DateTime(2026),
          accessController: access,
        ),
      ),
    );
    expect(find.text('Sign in to Open Food Facts to search.'), findsOneWidget);
    expect(find.text('Manage food sources'), findsOneWidget);
    await tester.tap(find.byKey(const Key('source-usda')));
    await tester.pumpAndSettle();
    expect(find.text('Add your USDA API key to search.'), findsOneWidget);
  });
  testWidgets('user can manage credentials through the real food-log screen', (
    tester,
  ) async {
    final credentials = _Credentials();
    final access = FoodSourcesController(
      credentials: credentials,
      offSource: _Source('OFF'),
      usdaSource: (_) => _Source('USDA'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(_MemoryBox()),
          selectedDate: DateTime(2026),
          accessController: access,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Food source settings'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Username'),
      'tester',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'fake-password',
    );
    await tester.pump();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Signed in as tester'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'USDA API key'),
      'test-key',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Save key'));
    await tester.tap(find.text('Save key'));
    await tester.pumpAndSettle();
    expect(find.text('Key saved'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(access.hasUsdaKey, isTrue);
    expect(access.offUsername, 'tester');
  });
  testWidgets('USDA reports a safe actionable provider error', (tester) async {
    final access = FoodSourcesController(
      credentials: _Credentials(),
      offSource: _Source('OFF'),
      usdaSource: (_) => _UsdaFailure(),
    );
    await access.saveUsdaKey('fake-personal-key');
    await tester.pumpWidget(
      MaterialApp(
        home: FoodLogScreen(
          store: LocalMacroStore(_MemoryBox()),
          selectedDate: DateTime(2026),
          accessController: access,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('source-usda')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('food-search-query')), 'rice');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('USDA rejected the API key or access.'), findsOneWidget);
    expect(find.textContaining('fake-personal-key'), findsNothing);
  });
  testWidgets(
    'remote errors do not reveal API key details and manual entry is usable',
    (tester) async {
      final access = FoodSourcesController(
        credentials: _Credentials(),
        offSource: _Source('OFF'),
        usdaSource: (_) => _FailingSource(),
      );
      await access.saveUsdaKey('fake-personal-key');
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(_MemoryBox()),
            selectedDate: DateTime(2026),
            accessController: access,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('source-usda')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'rice',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Search failed'), findsOneWidget);
      expect(find.textContaining('fake-personal-key'), findsNothing);
      await tester.tap(find.byKey(const Key('source-manual')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    },
  );

  testWidgets(
    'real app route opens source selection instead of legacy combined search',
    (tester) async {
      final access = FoodSourcesController(
        credentials: _Credentials(),
        offSource: _Source('OFF'),
        usdaSource: (_) => _Source('USDA'),
      );
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: LocalMacroStore(_MemoryBox()),
          weightStore: WeightEntryStore(_MemoryBox()),
          searchSources: const [],
          foodSourcesController: access,
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('source-off')), findsOneWidget);
      expect(find.byKey(const Key('source-usda')), findsOneWidget);
      expect(find.byKey(const Key('source-manual')), findsOneWidget);
    },
  );

  testWidgets(
    'switching sources discards a delayed result from the previous source',
    (tester) async {
      final off = _PendingSource();
      final access = FoodSourcesController(
        credentials: _Credentials(),
        offSource: off,
        usdaSource: (_) => _Source('USDA'),
      );
      await access.signInOff('tester', 'fake-password');
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(_MemoryBox()),
            selectedDate: DateTime(2026),
            accessController: access,
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.text('Search'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('source-usda')));
      await tester.pump();
      off.pending.complete([
        const FoodSearchResult(source: 'OFF', id: '1', name: 'Stale apple'),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Stale apple'), findsNothing);
    },
  );

  testWidgets(
    'only the selected source is searched; manual entry stays available',
    (tester) async {
      final off = _Source('OFF');
      final usda = _Source('USDA');
      final access = FoodSourcesController(
        credentials: _Credentials(),
        offSource: off,
        usdaSource: (_) => usda,
      );
      await access.signInOff('tester', 'fake-password');
      await access.saveUsdaKey('fake-key');
      await tester.pumpWidget(
        MaterialApp(
          home: FoodLogScreen(
            store: LocalMacroStore(_MemoryBox()),
            selectedDate: DateTime(2026, 1, 1),
            accessController: access,
          ),
        ),
      );
      expect(find.byKey(const Key('source-off')), findsOneWidget);
      expect(find.byKey(const Key('source-usda')), findsOneWidget);
      expect(find.byKey(const Key('source-manual')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'apple',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(off.calls, 1);
      expect(usda.calls, 0);
      expect(find.text('OFF result'), findsOneWidget);
      await tester.tap(find.byKey(const Key('source-usda')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'rice',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(usda.calls, 1);
      expect(off.calls, 1);
      expect(find.text('USDA result'), findsOneWidget);
      expect(find.text('OFF result'), findsNothing);
      await tester.tap(find.byKey(const Key('source-manual')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('food-name-field')), findsOneWidget);
    },
  );
}

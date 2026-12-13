import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';
import 'package:macro_tracker/features/food_search/food_sources_controller.dart';
import 'package:macro_tracker/features/food_search/presentation/food_source_access_panel.dart';

class FakeCredentials implements FoodSourceCredentials {
  String? key;
  bool validSession = false;
  bool failLogin = false;
  int validations = 0;

  @override
  Future<String?> readUsdaKey() async => key;
  @override
  Future<void> saveUsdaKey(String value) async => key = value;
  @override
  Future<void> clearUsdaKey() async => key = null;
  @override
  Future<String> signInOff(String username, String password) async {
    if (failLogin) throw StateError('Invalid credentials');
    validSession = true;
    return username;
  }

  @override
  Future<bool> validateOffSession() async {
    validations++;
    return validSession;
  }

  @override
  Future<void> signOutOff() async => validSession = false;
}

class _DelayedSaveCredentials extends FakeCredentials {
  final saveStarted = Completer<void>();
  final finishSave = Completer<void>();
  final operations = <String>[];
  bool failSave = false;

  @override
  Future<void> saveUsdaKey(String value) async {
    operations.add('save');
    saveStarted.complete();
    await finishSave.future;
    if (failSave) throw StateError(value);
    key = value;
  }

  @override
  Future<void> clearUsdaKey() async {
    operations.add('clear');
    key = null;
  }
}

class _DelayedClearCredentials extends FakeCredentials {
  final clearStarted = Completer<void>();
  final finishClear = Completer<void>();
  @override
  Future<void> clearUsdaKey() async {
    clearStarted.complete();
    await finishClear.future;
    key = null;
  }
}

class _DelayedReadCredentials extends FakeCredentials {
  final result = Completer<String?>();
  @override
  Future<String?> readUsdaKey() => result.future;
}

class _FailingClearCredentials extends FakeCredentials {
  @override
  Future<void> clearUsdaKey() async => throw StateError(key ?? '');
}

class _DelayedSource implements FoodSearchSource {
  final result = Completer<List<FoodSearchResult>>();
  @override
  Future<List<FoodSearchResult>> search(String query) => result.future;
}

class _FailingSaveCredentials extends FakeCredentials {
  @override
  Future<void> saveUsdaKey(String value) async => throw StateError(value);
}

class FakeSource implements FoodSearchSource {
  int calls = 0;
  @override
  Future<List<FoodSearchResult>> search(String query) async {
    calls++;
    return [FoodSearchResult(source: 'fake', id: 'id', name: query)];
  }
}

class _BrokenStorageCredentials extends FakeCredentials {
  @override
  Future<String?> readUsdaKey() async =>
      throw StateError('storage unavailable');
}

class _RetryClearCredentials extends FakeCredentials {
  var failuresRemaining = 1;
  @override
  Future<void> clearUsdaKey() async {
    if (failuresRemaining-- > 0) throw StateError('offline');
    key = null;
  }
}

void main() {
  testWidgets(
    'a failed key removal remains retryable without enabling search',
    (tester) async {
      final creds = _RetryClearCredentials()..key = 'old-test-key';
      final controller = FoodSourcesController(
        credentials: creds,
        offSource: FakeSource(),
        usdaSource: (_) => FakeSource(),
      );
      await controller.initialize();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AnimatedBuilder(
                animation: controller,
                builder: (_, _) => FoodSourceAccessPanel(
                  offUsername: controller.offUsername,
                  usdaKeySet: controller.canRemoveUsdaKey,
                  usdaKeyUncertain: controller.usdaKeyUncertain,
                  onSignIn: controller.signInOff,
                  onSignOut: controller.signOutOff,
                  onSaveUsdaKey: controller.saveUsdaKey,
                  onClearUsdaKey: controller.clearUsdaKey,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Remove key'));
      await tester.tap(find.text('Remove key'));
      await tester.pumpAndSettle();
      expect(controller.hasUsdaKey, isFalse);
      expect(
        find.text('Key status uncertain; remove or replace it.'),
        findsOneWidget,
      );
      expect(find.text('Key saved'), findsNothing);
      expect(find.text('Remove key'), findsOneWidget);
      expect(creds.key, 'old-test-key');
      await tester.tap(find.text('Remove key'));
      await tester.pumpAndSettle();
      expect(creds.key, isNull);
      expect(find.text('Remove key'), findsNothing);
    },
  );

  testWidgets(
    'hanging storage read times out and late data cannot restore a key',
    (tester) async {
      final creds = _DelayedReadCredentials();
      final controller = FoodSourcesController(
        credentials: creds,
        offSource: FakeSource(),
        usdaSource: (_) => FakeSource(),
      );
      final initializing = controller.initialize();
      await tester.pump(const Duration(seconds: 6));
      await initializing;
      expect(controller.credentialStorageAvailable, isFalse);
      expect(controller.hasUsdaKey, isFalse);
      creds.result.complete('old-test-key');
      await tester.pump();
      expect(controller.hasUsdaKey, isFalse);
    },
  );
  test(
    'overlapping save then remove is FIFO and disables access immediately',
    () async {
      final creds = _DelayedSaveCredentials()..key = 'old-test-key';
      var sourceCalls = 0;
      final controller = FoodSourcesController(
        credentials: creds,
        offSource: FakeSource(),
        usdaSource: (_) {
          sourceCalls++;
          return FakeSource();
        },
      );
      await controller.initialize();
      final save = controller.saveUsdaKey('new-test-key');
      await creds.saveStarted.future;
      final remove = controller.clearUsdaKey();
      expect(controller.hasUsdaKey, isFalse);
      await expectLater(
        controller.searchUsda('rice'),
        throwsA(isA<FoodSourceAccessException>()),
      );
      expect(sourceCalls, 0);
      expect(creds.operations, ['save']);
      creds.finishSave.complete();
      await save;
      await remove;
      expect(creds.operations, ['save', 'clear']);
      expect(creds.key, isNull);
      expect(controller.hasUsdaKey, isFalse);
    },
  );
  test('queued removal runs after an overlapping save failure', () async {
    final creds = _DelayedSaveCredentials()
      ..key = 'old-test-key'
      ..failSave = true;
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    await controller.initialize();
    final save = controller.saveUsdaKey('new-test-key');
    final failed = expectLater(save, throwsA(isA<FoodSourceAccessException>()));
    await creds.saveStarted.future;
    final removal = controller.clearUsdaKey();
    expect(creds.operations, ['save']);
    creds.finishSave.complete();
    await failed;
    await removal;
    expect(creds.operations, ['save', 'clear']);
    expect(creds.key, isNull);
    expect(controller.hasUsdaKey, isFalse);
  });
  testWidgets('storage failure cannot leave a saved-key claim on the panel', (
    tester,
  ) async {
    final controller = FoodSourcesController(
      credentials: _FailingSaveCredentials()..key = 'old-test-key',
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    await controller.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, _) => FoodSourceAccessPanel(
                offUsername: controller.offUsername,
                usdaKeySet: controller.hasUsdaKey,
                onSignIn: controller.signInOff,
                onSignOut: controller.signOutOff,
                onSaveUsdaKey: controller.saveUsdaKey,
                onClearUsdaKey: controller.clearUsdaKey,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Key saved'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'USDA API key'),
      'new-test-key',
    );
    await tester.pump();
    await tester.tap(find.text('Save key'));
    await tester.pumpAndSettle();
    expect(find.text('Key saved'), findsNothing);
    expect(
      find.text('Could not save the key. Please try again.'),
      findsOneWidget,
    );
    expect(
      find.text('Manual entries do not need an account or API key.'),
      findsOneWidget,
    );
  });
  test(
    'reentrant removal is queued after the save that triggered it',
    () async {
      final creds = FakeCredentials();
      final controller = FoodSourcesController(
        credentials: creds,
        offSource: FakeSource(),
        usdaSource: (_) => FakeSource(),
      );
      Future<void>? removal;
      var removalStarted = false;
      controller.addListener(() {
        if (!removalStarted) {
          removalStarted = true;
          removal = controller.clearUsdaKey();
        }
      });
      final save = controller.saveUsdaKey('new-test-key');
      await save;
      await removal;
      expect(creds.key, isNull);
      expect(controller.hasUsdaKey, isFalse);
    },
  );
  test('initialization during removal cannot restore the old key', () async {
    final creds = _DelayedClearCredentials()..key = 'old-test-key';
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    await controller.initialize();
    final removal = controller.clearUsdaKey();
    await creds.clearStarted.future;
    await controller.initialize();
    expect(controller.hasUsdaKey, isFalse);
    creds.finishClear.complete();
    await removal;
    expect(creds.key, isNull);
  });
  test('late initialization cannot restore a removed key', () async {
    final creds = _DelayedReadCredentials()..key = 'old-test-key';
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    final initializing = controller.initialize();
    await controller.clearUsdaKey();
    creds.result.complete('old-test-key');
    await initializing;
    expect(controller.hasUsdaKey, isFalse);
    expect(creds.key, isNull);
  });
  test('failed removal hides the key and surfaces no secret', () async {
    final creds = _FailingClearCredentials()..key = 'old-test-key';
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    await controller.initialize();
    await expectLater(
      controller.clearUsdaKey(),
      throwsA(
        predicate<Object>(
          (error) =>
              error is FoodSourceAccessException &&
              !error.toString().contains('old-test-key'),
        ),
      ),
    );
    expect(controller.hasUsdaKey, isFalse);
    expect(controller.credentialStorageAvailable, isFalse);
    expect(creds.key, 'old-test-key'); // Failure did not silently erase data.
    await controller.saveUsdaKey('replacement-test-key');
    expect(controller.hasUsdaKey, isTrue);
    expect(creds.key, 'replacement-test-key');
  });
  test('in-flight USDA results are discarded when removal begins', () async {
    final creds = _DelayedClearCredentials()..key = 'old-test-key';
    final source = _DelayedSource();
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => source,
    );
    await controller.initialize();
    final search = controller.searchUsda('rice');
    final failed = expectLater(
      search,
      throwsA(isA<FoodSourceAccessException>()),
    );
    final removal = controller.clearUsdaKey();
    await creds.clearStarted.future;
    source.result.complete([
      FoodSearchResult(source: 'fake', id: 'id', name: 'stale'),
    ]);
    await failed;
    creds.finishClear.complete();
    await removal;
  });
  test(
    'storage failure hides key and queue recovers without leaking errors',
    () async {
      final creds = _FailingSaveCredentials()..key = 'old-test-key';
      final controller = FoodSourcesController(
        credentials: creds,
        offSource: FakeSource(),
        usdaSource: (_) => FakeSource(),
      );
      await controller.initialize();
      final save = controller.saveUsdaKey('sensitive-test-value');
      final failure = expectLater(
        save,
        throwsA(
          predicate<Object>(
            (error) =>
                error is FoodSourceAccessException &&
                !error.toString().contains('sensitive-test-value'),
          ),
        ),
      );
      await failure;
      expect(controller.hasUsdaKey, isFalse);
      expect(controller.credentialStorageAvailable, isFalse);
      await expectLater(
        controller.searchUsda('rice'),
        throwsA(isA<FoodSourceAccessException>()),
      );
      await controller.clearUsdaKey();
      expect(creds.key, isNull);
      expect(controller.credentialStorageAvailable, isTrue);
    },
  );
  test(
    'unavailable secure storage does not prevent offline or OFF use',
    () async {
      final controller = FoodSourcesController(
        credentials: _BrokenStorageCredentials(),
        offSource: FakeSource(),
        usdaSource: (_) => FakeSource(),
      );
      await controller.initialize();
      expect(controller.credentialStorageAvailable, isFalse);
      expect(controller.hasUsdaKey, isFalse);
      await controller.signInOff('tester', 'fake-password');
      expect(await controller.searchOff('apple'), hasLength(1));
    },
  );
  test(
    'OFF search is gated by login and checks live session every time',
    () async {
      final creds = FakeCredentials();
      final off = FakeSource();
      final controller = FoodSourcesController(
        credentials: creds,
        offSource: off,
        usdaSource: (_) => FakeSource(),
      );
      await controller.initialize();
      await expectLater(
        controller.searchOff('apple'),
        throwsA(isA<FoodSourceAccessException>()),
      );
      expect(off.calls, 0);
      await controller.signInOff('tester', 'fake-password');
      expect(controller.offUsername, 'tester');
      expect(await controller.searchOff('apple'), hasLength(1));
      expect(creds.validations, 1);
      creds.validSession = false;
      await expectLater(
        controller.searchOff('apple'),
        throwsA(isA<FoodSourceAccessException>()),
      );
      expect(controller.offUsername, isNull);
      expect(off.calls, 1);
    },
  );

  test('USDA uses only saved personal key and removal disables it', () async {
    final creds = FakeCredentials();
    final source = FakeSource();
    String? usedKey;
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (key) {
        usedKey = key;
        return source;
      },
    );
    await controller.initialize();
    expect(controller.hasUsdaKey, isFalse);
    await expectLater(
      controller.searchUsda('rice'),
      throwsA(isA<FoodSourceAccessException>()),
    );
    await controller.saveUsdaKey('  test-personal-key  ');
    expect(controller.hasUsdaKey, isTrue);
    expect(await controller.searchUsda('rice'), hasLength(1));
    expect(usedKey, 'test-personal-key');
    final reopened = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    await reopened.initialize();
    expect(reopened.hasUsdaKey, isTrue);
    await controller.clearUsdaKey();
    expect(controller.hasUsdaKey, isFalse);
    expect(creds.key, isNull);
    await expectLater(
      controller.searchUsda('rice'),
      throwsA(isA<FoodSourceAccessException>()),
    );
  });

  test('failed OFF login cannot make search available', () async {
    final creds = FakeCredentials()..failLogin = true;
    final controller = FoodSourcesController(
      credentials: creds,
      offSource: FakeSource(),
      usdaSource: (_) => FakeSource(),
    );
    await expectLater(
      controller.signInOff('tester', 'wrong'),
      throwsA(anything),
    );
    expect(controller.offUsername, isNull);
  });
}

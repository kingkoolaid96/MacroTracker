import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';
import 'package:macro_tracker/features/app_updates/data/android_github_update_gateway.dart';
import 'package:macro_tracker/features/app_updates/data/github_update_client.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';

class _FakeGateway implements UpdateGateway {
  UpdateCandidate? update;
  bool failCheck = false;
  Object? checkError;
  Object? installError;
  bool failSettings = false;
  UpdateInstallResult installResult = UpdateInstallResult.installerStarted;
  int checks = 0;
  int installs = 0;
  int settingsOpened = 0;
  Completer<void>? checkBlock;
  Completer<UpdateInstallResult>? installBlock;
  Completer<void>? settingsBlock;
  final candidates = <UpdateCandidate>[];

  @override
  Future<UpdateCandidate?> check() async {
    checks++;
    await checkBlock?.future;
    if (checkError case final error?) throw error;
    if (failCheck) throw StateError('offline');
    return update;
  }

  @override
  Future<UpdateInstallResult> install(UpdateCandidate candidate) async {
    installs++;
    candidates.add(candidate);
    if (installError case final error?) throw error;
    return await installBlock?.future ?? installResult;
  }

  @override
  Future<void> openInstallPermissionSettings() async {
    settingsOpened++;
    await settingsBlock?.future;
    if (failSettings) throw StateError('settings unavailable');
  }
}

void main() {
  const update = UpdateCandidate(
    versionCode: 3,
    url:
        'https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-3/MacroTracker-update-arm64.apk',
    sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    sizeBytes: 100,
  );

  testWidgets("update status has a rounded surface at narrow large text size", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = UpdateController(_FakeGateway());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 700),
            textScaler: TextScaler.linear(1.3),
          ),
          child: AppUpdatesScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("update-status-surface")), findsOneWidget);
    expect(find.text("No newer release found."), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'update permission recovery remains usable at 320px and large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = _FakeGateway()
        ..update = update
        ..installResult = UpdateInstallResult.permissionRequired;
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: SolarTheme.build(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(1.3),
            ),
            child: AppUpdatesScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download and install'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Open settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(gateway.settingsOpened, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('lost installer callback still permits an explicit retry', (
    tester,
  ) async {
    final gateway = _FakeGateway()..update = update;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(gateway.installs, 1);
    expect(find.text('Cancel pending update'), findsNothing);
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(gateway.installs, 2);
    expect(gateway.candidates, [update, update]);
    expect(find.textContaining('successfully installed'), findsNothing);
  });

  testWidgets('permission denial explains settings and permits retry', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installResult = UpdateInstallResult.permissionRequired;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Allow installs from this app'), findsOneWidget);
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(gateway.settingsOpened, 1);
    gateway.installResult = UpdateInstallResult.installerStarted;
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(gateway.installs, 2);
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
  });

  testWidgets('settings failure explains manual permission recovery', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installResult = UpdateInstallResult.permissionRequired
      ..failSettings = true;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Open Android settings manually'),
      findsOneWidget,
    );
    expect(find.text('Download and install'), findsOneWidget);
    gateway.failSettings = false;
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Open Android settings manually'), findsNothing);
  });

  testWidgets('late settings failure cannot overwrite a newer install', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installResult = UpdateInstallResult.permissionRequired
      ..settingsBlock = Completer<void>()
      ..failSettings = true;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open settings'));
    await tester.pump();
    expect(gateway.settingsOpened, 1);
    gateway.installResult = UpdateInstallResult.installerStarted;
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(gateway.installs, 2);
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
    gateway.settingsBlock!.complete();
    await tester.pumpAndSettle();
    expect(controller.settingsFailed, isFalse);
    expect(find.textContaining('Open Android settings manually'), findsNothing);
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
  });

  testWidgets('late settings failure is ignored while retry is installing', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installResult = UpdateInstallResult.permissionRequired
      ..settingsBlock = Completer<void>();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open settings'));
    await tester.pump();
    gateway.installBlock = Completer<UpdateInstallResult>();
    await tester.tap(find.text('Download and install'));
    await tester.pump();
    expect(controller.installing, isTrue);
    gateway.settingsBlock!.completeError(StateError('late settings failure'));
    await tester.pump();
    expect(controller.settingsFailed, isFalse);
    expect(find.textContaining('Open Android settings manually'), findsNothing);
    gateway.installBlock!.complete(UpdateInstallResult.installerStarted);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
  });

  test(
    'older settings failure is ignored after a newer settings request',
    () async {
      final gateway = _FakeGateway()..settingsBlock = Completer<void>();
      final oldBlock = gateway.settingsBlock!;
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      final old = controller.openInstallPermissionSettings();
      gateway.settingsBlock = Completer<void>();
      final current = controller.openInstallPermissionSettings();
      gateway.settingsBlock!.complete();
      await current;
      oldBlock.completeError(StateError('late settings failure'));
      await old;
      expect(controller.settingsFailed, isFalse);
    },
  );

  test('older settings failure is ignored after a new update check', () async {
    final gateway = _FakeGateway()..settingsBlock = Completer<void>();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    final old = controller.openInstallPermissionSettings();
    await controller.check();
    gateway.settingsBlock!.completeError(StateError('late settings failure'));
    await old;
    expect(controller.checked, isTrue);
    expect(controller.settingsFailed, isFalse);
  });

  testWidgets('background-ready update is retried through the gateway', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installResult = UpdateInstallResult.readyToInstall;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(find.textContaining('update was downloaded'), findsOneWidget);
    gateway.installResult = UpdateInstallResult.installerStarted;
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(gateway.candidates, [update, update]);
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
  });

  testWidgets('download in progress stays retryable', (tester) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installResult = UpdateInstallResult.downloadInProgress;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(find.textContaining('still downloading'), findsOneWidget);
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(gateway.installs, 2);
  });

  testWidgets(
    'download network failure explains connection recovery without leaking details',
    (tester) async {
      final gateway = _FakeGateway()
        ..update = update
        ..installError = PlatformException(
          code: 'download_failed',
          message: 'private transport detail',
        );
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download and install'));
      await tester.pumpAndSettle();
      expect(find.textContaining('internet connection'), findsOneWidget);
      expect(find.textContaining('free storage'), findsOneWidget);
      expect(find.textContaining('installer'), findsWidgets);
      expect(find.textContaining('private transport detail'), findsNothing);
    },
  );

  for (final code in [
    'insufficient_storage',
    'no_installer',
    'unexpected_status',
  ]) {
    testWidgets('installer error $code is actionable and retryable', (
      tester,
    ) async {
      final gateway = _FakeGateway()
        ..update = update
        ..installError = PlatformException(code: code);
      final controller = UpdateController(gateway);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download and install'));
      await tester.pumpAndSettle();
      expect(find.textContaining('free storage'), findsOneWidget);
      expect(find.textContaining('installer'), findsWidgets);
      expect(find.textContaining('try again'), findsWidgets);
      expect(find.textContaining('successfully installed'), findsNothing);
      gateway.installError = null;
      await tester.tap(find.text('Download and install'));
      await tester.pumpAndSettle();
      expect(gateway.installs, 2);
      expect(
        find.textContaining('If it did not appear, try again.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('oversized history requires maintainer action instead of retry', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..checkError = const ReleaseHistoryTooLargeException();
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('release history too large'), findsOneWidget);
    expect(
      find.textContaining('maintainer action is required'),
      findsOneWidget,
    );
    expect(find.text('Check again'), findsNothing);
    expect(find.text('No newer release found.'), findsNothing);
    gateway.checkError = null;
    await controller.check();
    await tester.pumpAndSettle();
    expect(find.text('No newer release found.'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
  });

  testWidgets('oversized GitHub response reaches maintainer action UI', (
    tester,
  ) async {
    const channel = MethodChannel('org.macrotracker/update');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getInstalledVersionCode') return 1;
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    var requests = 0;
    final client = GithubUpdateClient(
      client: MockClient.streaming((_, _) async {
        requests++;
        return http.StreamedResponse(
          Stream.value(List<int>.filled(2 * 1024 * 1024 + 1, 32)),
          200,
        );
      }),
    );
    final controller = UpdateController(
      AndroidGithubUpdateGateway(client: client),
    )..checked = true;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.runAsync(controller.check);
    await tester.pump();

    expect(requests, 1);
    expect(find.textContaining('release history too large'), findsOneWidget);
    expect(
      find.textContaining('maintainer action is required'),
      findsOneWidget,
    );
    expect(find.text('Check again'), findsNothing);
    expect(find.text('No newer release found.'), findsNothing);
  });

  testWidgets('invalid channel tag reaches error UI instead of current', (
    tester,
  ) async {
    const channel = MethodChannel('org.macrotracker/update');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getInstalledVersionCode') return 1;
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final tag in ['android-update-03', 'android-update-2100000001']) {
      final client = GithubUpdateClient(
        client: MockClient(
          (_) async =>
              http.Response('[{"tag_name":"$tag","draft":false}]', 200),
        ),
      );
      final controller = UpdateController(
        AndroidGithubUpdateGateway(client: client),
      )..checked = true;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: controller)),
      );
      await tester.runAsync(controller.check);
      await tester.pump();
      expect(
        find.text('Could not check for updates. Please try again.'),
        findsOneWidget,
        reason: tag,
      );
      expect(find.text('No newer release found.'), findsNothing, reason: tag);
      expect(find.text('Download and install'), findsNothing, reason: tag);
    }
  });

  testWidgets('failed check can be retried without reporting up to date', (
    tester,
  ) async {
    final gateway = _FakeGateway()..failCheck = true;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    expect(find.text('No newer release found.'), findsNothing);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not check for updates. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('No newer release found.'), findsNothing);
    gateway.failCheck = false;
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('No newer release found.'), findsOneWidget);
  });

  testWidgets(
    'fresh replacement controller checks before reporting no release',
    (tester) async {
      final first = UpdateController(_FakeGateway());
      final gateway = _FakeGateway()..checkBlock = Completer<void>();
      final second = UpdateController(gateway);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: first)),
      );
      expect(find.text('No newer release found.'), findsNothing);
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: second)),
      );
      await tester.pump();
      expect(gateway.checks, 1);
      expect(find.text('No newer release found.'), findsNothing);
      gateway.checkBlock!.complete();
      await tester.pumpAndSettle();
      expect(find.text('No newer release found.'), findsOneWidget);
    },
  );

  testWidgets(
    'reopening a fresh controller checks before reporting no release',
    (tester) async {
      final gateway = _FakeGateway()..checkBlock = Completer<void>();
      final first = UpdateController(_FakeGateway());
      final second = UpdateController(gateway);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: first)),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(home: AppUpdatesScreen(controller: second)),
      );
      expect(find.text('No newer release found.'), findsNothing);
      await tester.pump();
      expect(gateway.checks, 1);
      expect(find.text('No newer release found.'), findsNothing);
      gateway.checkBlock!.complete();
      await tester.pumpAndSettle();
      expect(find.text('No newer release found.'), findsOneWidget);
    },
  );

  testWidgets('lifecycle resume and disposal do not request installer status', (
    tester,
  ) async {
    final gateway = _FakeGateway()
      ..update = update
      ..installBlock = Completer<UpdateInstallResult>();
    final controller = UpdateController(gateway);
    await tester.pumpWidget(
      MaterialApp(home: AppUpdatesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download and install'));
    await tester.pump();
    expect(gateway.installs, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    gateway.installBlock!.complete(UpdateInstallResult.installerStarted);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('checks automatically and offers update from badge', (
    tester,
  ) async {
    final gateway = _FakeGateway()..update = update;
    final controller = UpdateController(gateway);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [AppUpdateButton(controller: controller)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(gateway.checks, 1);
    expect(find.byKey(const Key('app-update-available')), findsOneWidget);
    await tester.tap(find.byTooltip('App updates'));
    await tester.pumpAndSettle();
    expect(find.text('Build 3'), findsOneWidget);
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:macro_tracker/features/app_updates/data/android_update_platform.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('org.macrotracker/update');
  final calls = <MethodCall>[];
  String result = 'installer_started';

  setUp(() {
    calls.clear();
    result = 'installer_started';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'getInstalledVersionCode') return 2;
          if (call.method == 'downloadAndInstall') return {'status': result};
          if (call.method == 'openInstallPermissionSettings') return null;
          throw MissingPluginException();
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('passes the exact verified update to Android installer', () async {
    const candidate = UpdateCandidate(
      versionCode: 3,
      url:
          'https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-3/MacroTracker-update-arm64.apk',
      sha256:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      sizeBytes: 123,
    );
    final platform = AndroidUpdatePlatform();
    expect(await platform.installedVersionCode(), 2);
    expect(
      await platform.install(candidate),
      UpdateInstallResult.installerStarted,
    );
    expect(calls.last.method, 'downloadAndInstall');
    expect(calls.last.arguments, {
      'url': candidate.url,
      'sha256': candidate.sha256,
      'sizeBytes': 123,
      'versionCode': 3,
    });
  });

  test(
    'permission required is explicit and settings are user initiated',
    () async {
      result = 'permission_required';
      final platform = AndroidUpdatePlatform();
      const candidate = UpdateCandidate(
        versionCode: 3,
        url: 'url',
        sha256: 'hash',
        sizeBytes: 1,
      );
      expect(
        await platform.install(candidate),
        UpdateInstallResult.permissionRequired,
      );
      expect(
        calls.map((call) => call.method),
        isNot(contains('openInstallPermissionSettings')),
      );
      await platform.openInstallPermissionSettings();
      expect(calls.last.method, 'openInstallPermissionSettings');
    },
  );

  test(
    'reports a downloaded update waiting for a foreground installer',
    () async {
      result = 'ready_to_install';
      const candidate = UpdateCandidate(
        versionCode: 3,
        url: 'url',
        sha256: 'hash',
        sizeBytes: 1,
      );
      expect(
        await AndroidUpdatePlatform().install(candidate),
        UpdateInstallResult.readyToInstall,
      );
    },
  );

  test('reports a download still running after activity recreation', () async {
    result = 'download_in_progress';
    const candidate = UpdateCandidate(
      versionCode: 3,
      url: 'url',
      sha256: 'hash',
      sizeBytes: 1,
    );
    expect(
      await AndroidUpdatePlatform().install(candidate),
      UpdateInstallResult.downloadInProgress,
    );
  });

  test('obsolete session status is rejected as an unexpected result', () async {
    result = 'installer_in_progress';
    const candidate = UpdateCandidate(
      versionCode: 3,
      url: 'url',
      sha256: 'hash',
      sizeBytes: 1,
    );
    await expectLater(
      AndroidUpdatePlatform().install(candidate),
      throwsStateError,
    );
  });

  test(
    'unexpected native results do not masquerade as a successful install',
    () async {
      result = 'unexpected';
      const candidate = UpdateCandidate(
        versionCode: 3,
        url: 'url',
        sha256: 'hash',
        sizeBytes: 1,
      );
      await expectLater(
        AndroidUpdatePlatform().install(candidate),
        throwsStateError,
      );
    },
  );
}

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/app_updates/data/android_github_update_gateway.dart';
import 'package:macro_tracker/features/app_updates/data/github_update_client.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('org.macrotracker/update');
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'getInstalledVersionCode') return 2;
          if (call.method == 'downloadAndInstall') {
            return {'status': 'installer_started'};
          }
          throw MissingPluginException();
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'checks installed Android version and passes verified GitHub asset to installer',
    () async {
      const digest =
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      final client = GithubUpdateClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode([
              {
                'tag_name': 'android-update-3',
                'draft': false,
                'published_at': '2026-01-01T00:00:00Z',
                'assets': [
                  {
                    'name': 'MacroTracker-update-arm64.apk',
                    'state': 'uploaded',
                    'size': 123,
                    'digest': 'sha256:$digest',
                    'browser_download_url':
                        'https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-3/MacroTracker-update-arm64.apk',
                  },
                ],
              },
            ]),
            200,
          ),
        ),
      );
      final gateway = AndroidGithubUpdateGateway(client: client);
      final update = await gateway.check();
      expect(update, isNotNull);
      expect(update!.versionCode, 3);
      expect(
        await gateway.install(update),
        UpdateInstallResult.installerStarted,
      );
      expect(calls.first.method, 'getInstalledVersionCode');
      expect(calls.last.arguments, {
        'url': update.url,
        'sha256': digest,
        'sizeBytes': 123,
        'versionCode': 3,
      });
    },
  );
}

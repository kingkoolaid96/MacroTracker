import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/app_updates/data/android_github_update_gateway.dart';
import 'package:macro_tracker/features/app_updates/data/github_update_client.dart';
import 'package:macro_tracker/features/app_updates/presentation/app_update_ui.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

class _MemoryBox implements Box<String> {
  final _values = <dynamic, String>{};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _values[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async => _values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('org.macrotracker/update');
  final calls = <MethodCall>[];
  var status = 'installer_started';
  setUp(() {
    calls.clear();
    status = 'installer_started';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'getInstalledVersionCode') return 2;
          if (call.method == 'downloadAndInstall') {
            return {'status': status};
          }
          throw MissingPluginException();
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  testWidgets('GitHub update check reaches Android installer from app home', (
    tester,
  ) async {
    const digest =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    final httpClient = MockClient(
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
    );
    final controller = UpdateController(
      AndroidGithubUpdateGateway(
        client: GithubUpdateClient(client: httpClient),
      ),
    );
    addTearDown(controller.dispose);
    addTearDown(httpClient.close);
    await tester.runAsync(controller.check);
    await tester.pumpWidget(
      MacroTrackerApp(
        macroStore: LocalMacroStore(_MemoryBox()),
        weightStore: WeightEntryStore(_MemoryBox()),
        searchSources: const [],
        updateController: controller,
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 10 && controller.checking; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(controller.checkFailed, isFalse, reason: 'GitHub check failed');
    expect(
      controller.checking,
      isFalse,
      reason: 'GitHub check remained pending',
    );
    expect(find.byKey(const Key('app-update-available')), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('App updates'));
    await tester.pumpAndSettle();
    expect(find.text('Build 3'), findsOneWidget);
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
    expect(find.text('Cancel pending update'), findsNothing);
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    final installs = calls
        .where((call) => call.method == 'downloadAndInstall')
        .toList();
    expect(installs, hasLength(2));
    expect((installs.first.arguments as Map)['sha256'], digest);
    expect(installs.last.arguments, installs.first.arguments);
    expect(calls.map((call) => call.method), [
      'getInstalledVersionCode',
      'downloadAndInstall',
      'downloadAndInstall',
    ]);
    // Unknown/failed native statuses are errors, never installation success.
    status = 'failed';
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not prepare or open the update'),
      findsOneWidget,
    );
    expect(find.textContaining('free storage'), findsOneWidget);
    expect(find.textContaining('successfully installed'), findsNothing);
    status = 'installer_started';
    await tester.tap(find.text('Download and install'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('If it did not appear, try again.'),
      findsOneWidget,
    );
    expect(
      calls.where((call) => call.method == 'downloadAndInstall'),
      hasLength(4),
    );
  });
}

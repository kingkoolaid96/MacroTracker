import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/food_sources_factory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'production factory wires login, key and both independent search sources',
    () async {
      final hosts = <String>[];
      final steps = <String>[];
      var loggedOut = false;
      final client = MockClient((request) async {
        hosts.add(request.url.host);
        if (request.url.path == '/cgi/session.pl' && request.method == 'POST') {
          steps.add('login');
          return http.Response(
            '',
            200,
            headers: {
              'set-cookie':
                  'session=user_id&tester&user_session&test-session; Path=/',
            },
          );
        }
        if (request.url.path == '/cgi/session.pl') {
          if (request.url.queryParameters['length'] == 'logout') {
            steps.add('logout');
            loggedOut = true;
            expect(
              request.headers['cookie'],
              'session=user_id&tester&user_session&test-session',
            );
            return http.Response('', 200);
          }
          steps.add('validate');
          return http.Response(
            loggedOut ? '{"error":"undefined user"}' : '{"user_id":"tester"}',
            200,
          );
        }
        if (request.url.path == '/cgi/search.pl') {
          steps.add('search');
          expect(request.url.host, 'world.openfoodfacts.org');
          expect(request.followRedirects, isFalse);
          expect(
            request.headers['cookie'],
            'session=user_id&tester&user_session&test-session',
          );
          return http.Response(
            '{"products":[{"code":"1","product_name":"OFF food"}]}',
            200,
          );
        }
        if (request.url.host == 'api.nal.usda.gov') {
          expect(request.headers['cookie'], isNull);
          expect(request.url.queryParameters['api_key'], 'test-key');
          return http.Response(
            jsonEncode({
              'foods': [
                {
                  'fdcId': 2,
                  'description': 'USDA food',
                  'dataType': 'Foundation',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('', 500);
      });
      final controller = await createFoodSourcesController(
        client: client,
        secureStorage: const FlutterSecureStorage(),
      );
      expect(controller.hasUsdaKey, isFalse);
      await controller.signInOff('tester', 'fake-password');
      await controller.saveUsdaKey('test-key');
      expect((await controller.searchOff('apple')).single.name, 'OFF food');
      expect((await controller.searchUsda('rice')).single.name, 'USDA food');
      expect(hosts, contains('world.openfoodfacts.org'));
      expect(hosts, isNot(contains('search.openfoodfacts.org')));
      expect(hosts, contains('api.nal.usda.gov'));
      await controller.signOutOff();
      expect(steps, [
        'login',
        'validate',
        'validate',
        'search',
        'logout',
        'validate',
      ]);
      final before = hosts.length;
      await expectLater(
        controller.searchOff('apple'),
        throwsA(isA<Exception>()),
      );
      expect(hosts.length, before);
    },
  );
}

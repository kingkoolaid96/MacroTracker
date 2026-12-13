import 'dart:async';
// Provided by the Flutter test SDK; package manifest is outside this change.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/device_food_source_credentials.dart';
import 'package:macro_tracker/features/food_search/open_food_facts_auth.dart';
import 'package:macro_tracker/features/food_search/usda_key_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'keeps OFF session in memory, validates it, and clears on signout',
    () async {
      var logoutCalls = 0;
      final client = MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response(
            '',
            200,
            headers: {
              'set-cookie':
                  'session=user_id&tester&user_session&test-session; Path=/',
            },
          );
        }
        expect(request.url.host, 'world.openfoodfacts.org');
        expect(
          request.headers['cookie'],
          'session=user_id&tester&user_session&test-session',
        );
        if (request.url.queryParameters['length'] == 'logout') {
          logoutCalls++;
          expect(request.method, 'GET');
          expect(
            request.url.toString(),
            'https://world.openfoodfacts.org/cgi/session.pl?length=logout',
          );
          expect(request.followRedirects, isFalse);
          return http.Response('', 200);
        }
        return http.Response(
          logoutCalls > 0
              ? '{"error":"undefined user"}'
              : '{"user_id":"tester"}',
          200,
        );
      });
      final backend = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(client: client),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      expect(await backend.validateOffSession(), isFalse);
      expect(await backend.signInOff('tester', 'fake-password'), 'tester');
      expect(await backend.validateOffSession(), isTrue);
      await backend.signOutOff();
      expect(logoutCalls, 1);
      expect(await backend.validateOffSession(), isFalse);
      final reopened = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(client: client),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      expect(await reopened.validateOffSession(), isFalse);
    },
  );

  test(
    'signout invalidates a pending login even if the response arrives later',
    () async {
      final pending = Completer<http.Response>();
      final client = MockClient((_) => pending.future);
      final backend = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(client: client),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      final signIn = backend.signInOff('tester', 'fake-password');
      final result = expectLater(signIn, throwsA(isA<StateError>()));
      await backend.signOutOff();
      pending.complete(
        http.Response(
          '',
          200,
          headers: {
            'set-cookie':
                'session=user_id&tester&user_session&test-session; Path=/',
          },
        ),
      );
      await result;
      expect(await backend.validateOffSession(), isFalse);
    },
  );

  test(
    'revokes a session issued after signout cancelled a pending login',
    () async {
      final pending = Completer<http.Response>();
      var revocations = 0;
      final backend = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(
          client: MockClient((request) {
            if (request.method == 'POST') return pending.future;
            if (request.url.queryParameters['length'] == 'logout') {
              revocations++;
              return Future.value(http.Response('', 200));
            }
            return Future.value(http.Response('{"user_id":"tester"}', 200));
          }),
        ),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      final signIn = backend.signInOff('tester', 'password');
      final failure = expectLater(signIn, throwsA(isA<StateError>()));
      await backend.signOutOff();
      pending.complete(
        http.Response(
          '',
          200,
          headers: {
            'set-cookie': 'session=user_id&tester&user_session&fixture; Path=/',
          },
        ),
      );
      await failure;
      expect(revocations, 1);
      expect(backend.currentOffSession, isNull);
    },
  );

  test('revokes a login cancelled during session validation', () async {
    final validating = Completer<http.Response>();
    final started = Completer<void>();
    var revocations = 0;
    final backend = DeviceFoodSourceCredentials(
      auth: OpenFoodFactsAuth(
        client: MockClient((request) {
          if (request.method == 'POST') {
            return Future.value(
              http.Response(
                '',
                200,
                headers: {
                  'set-cookie':
                      'session=user_id&tester&user_session&fixture; Path=/',
                },
              ),
            );
          }
          if (request.url.queryParameters['length'] == 'logout') {
            revocations++;
            return Future.value(http.Response('', 200));
          }
          started.complete();
          return validating.future;
        }),
      ),
      keys: UsdaKeyStore(const FlutterSecureStorage()),
    );
    final signIn = backend.signInOff('tester', 'password');
    final failure = expectLater(signIn, throwsA(isA<StateError>()));
    await started.future;
    await backend.signOutOff();
    validating.complete(http.Response('{"user_id":"tester"}', 200));
    await failure;
    expect(revocations, 1);
    expect(backend.currentOffSession, isNull);
  });

  test(
    'revokes issued session when validation reports another identity',
    () async {
      var revocations = 0;
      final backend = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              return http.Response(
                '',
                200,
                headers: {
                  'set-cookie':
                      'session=user_id&tester&user_session&fixture; Path=/',
                },
              );
            }
            if (request.url.queryParameters['length'] == 'logout') {
              revocations++;
              return http.Response('', 200);
            }
            return http.Response('{"user_id":"different"}', 200);
          }),
        ),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      await expectLater(
        backend.signInOff('tester', 'password'),
        throwsA(isA<StateError>()),
      );
      expect(revocations, 1);
      expect(backend.currentOffSession, isNull);
    },
  );

  test('revokes issued session when login validation fails', () async {
    var revocations = 0;
    final backend = DeviceFoodSourceCredentials(
      auth: OpenFoodFactsAuth(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            return http.Response(
              '',
              200,
              headers: {
                'set-cookie':
                    'session=user_id&tester&user_session&fixture; Path=/',
              },
            );
          }
          if (request.url.queryParameters['length'] == 'logout') {
            revocations++;
            return http.Response('', 200);
          }
          return http.Response('server failure', 503);
        }),
      ),
      keys: UsdaKeyStore(const FlutterSecureStorage()),
    );
    await expectLater(
      backend.signInOff('tester', 'password'),
      throwsA(isA<StateError>()),
    );
    expect(revocations, 1);
    expect(backend.currentOffSession, isNull);
  });

  test('signout invalidates memory immediately when revocation hangs', () {
    fakeAsync((clock) {
      final backend = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              return http.Response(
                '',
                200,
                headers: {
                  'set-cookie':
                      'session=user_id&tester&user_session&secret-token; Path=/',
                },
              );
            }
            if (request.url.queryParameters['length'] == 'logout') {
              return Completer<http.Response>().future;
            }
            return http.Response('{"user_id":"tester"}', 200);
          }),
        ),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      backend.signInOff('tester', 'password');
      clock.flushMicrotasks();
      expect(backend.currentOffSession, isNotNull);
      Object? failure;
      backend.signOutOff().then(
        (_) {},
        onError: (Object error) {
          failure = error;
        },
      );
      expect(backend.currentOffSession, isNull);
      clock.elapse(const Duration(seconds: 31));
      expect(failure, isA<StateError>());
      expect(failure.toString(), isNot(contains('secret-token')));
    });
  });

  test(
    'failed revocation clears memory and reports a sanitized failure',
    () async {
      final backend = DeviceFoodSourceCredentials(
        auth: OpenFoodFactsAuth(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              return http.Response(
                '',
                200,
                headers: {
                  'set-cookie':
                      'session=user_id&tester&user_session&secret-token; Path=/',
                },
              );
            }
            if (request.url.queryParameters['length'] == 'logout') {
              return http.Response('secret-token', 503);
            }
            return http.Response('{"user_id":"tester"}', 200);
          }),
        ),
        keys: UsdaKeyStore(const FlutterSecureStorage()),
      );
      await backend.signInOff('tester', 'password');
      await expectLater(
        backend.signOutOff(),
        throwsA(
          predicate(
            (error) =>
                error.toString().contains(
                  'server session may still be active',
                ) &&
                !error.toString().contains('secret-token'),
          ),
        ),
      );
      expect(backend.currentOffSession, isNull);
      expect(await backend.validateOffSession(), isFalse);
    },
  );

  test('stores only the USDA key in secure storage', () async {
    final client = MockClient((_) async => http.Response('', 500));
    final backend = DeviceFoodSourceCredentials(
      auth: OpenFoodFactsAuth(client: client),
      keys: UsdaKeyStore(const FlutterSecureStorage()),
    );
    await backend.saveUsdaKey('test-key');
    expect(await backend.readUsdaKey(), 'test-key');
    await backend.clearUsdaKey();
    expect(await backend.readUsdaKey(), isNull);
  });
}

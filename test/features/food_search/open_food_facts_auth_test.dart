import 'dart:async';
import 'dart:convert';
// Provided by the Flutter test SDK; package manifest is outside this change.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/open_food_facts_auth.dart';

void main() {
  test('timeout aborts login and revokes a late session response', () {
    fakeAsync((async) {
      final loginResponse = Completer<http.StreamedResponse>();
      var abortObserved = false;
      var loggedOut = false;
      var verified = false;
      final client = MockClient.streaming((request, body) async {
        await body.drain<void>();
        if (request.method == 'POST') {
          expect(request, isA<http.Abortable>());
          (request as http.Abortable).abortTrigger!.then(
            (_) => abortObserved = true,
          );
          return loginResponse.future;
        }
        if (request.url.queryParameters['length'] == 'logout') {
          loggedOut = true;
          return http.StreamedResponse(Stream.value([]), 200);
        }
        verified = true;
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"error":"undefined user"}')),
          200,
        );
      });
      var failed = false;
      OpenFoodFactsAuth(client: client)
          .signIn(username: 'tester', password: 'test-password')
          .then<void>(
            (_) => fail('Late login must not be delivered.'),
            onError: (Object _) {
              failed = true;
            },
          );
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 16));
      async.flushMicrotasks();
      expect(failed, isTrue);
      expect(abortObserved, isTrue);
      loginResponse.complete(
        http.StreamedResponse(
          Stream.value([]),
          200,
          headers: {
            'set-cookie':
                'session=user_id&tester&user_session&late-token; Path=/',
          },
        ),
      );
      async.flushMicrotasks();
      expect(loggedOut, isTrue);
      expect(verified, isTrue);
    });
  });

  test('timeout revokes issued cookie even if response body hangs', () {
    fakeAsync((async) {
      final body = StreamController<List<int>>();
      var logoutCalls = 0;
      var verified = false;
      final client = MockClient.streaming((request, requestBody) async {
        await requestBody.drain<void>();
        if (request.method == 'POST') {
          return http.StreamedResponse(
            body.stream,
            200,
            headers: {
              'set-cookie':
                  'session=user_id&tester&user_session&late-token; Path=/',
            },
          );
        }
        if (request.url.queryParameters['length'] == 'logout') {
          logoutCalls++;
          return http.StreamedResponse(Stream.value([]), 200);
        }
        verified = true;
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"error":"undefined user"}')),
          200,
        );
      });
      var failed = false;
      OpenFoodFactsAuth(client: client)
          .signIn(username: 'tester', password: 'test-password')
          .then<void>(
            (_) => fail('Hanging login must not succeed.'),
            onError: (Object _) {
              failed = true;
            },
          );
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 16));
      async.flushMicrotasks();
      expect(failed, isTrue);
      expect(logoutCalls, 1);
      expect(verified, isTrue);
      body.close();
      async.flushMicrotasks();
      expect(logoutCalls, 1);
    });
  });

  test('logout fails closed when the server session remains valid', () async {
    const session = OpenFoodFactsSession(
      username: 'tester',
      cookie: 'session=user_id&tester&user_session&fake-token',
    );
    var calls = 0;
    final auth = OpenFoodFactsAuth(
      client: MockClient((request) async {
        calls++;
        if (request.url.queryParameters['length'] == 'logout') {
          return http.Response('', 200);
        }
        return http.Response('{"user_id":"tester"}', 200);
      }),
    );
    await expectLater(auth.signOut(session), throwsA(isA<StateError>()));
    expect(calls, 2);
  });
  test(
    'logout rejects another active identity or an unverifiable response',
    () async {
      const session = OpenFoodFactsSession(
        username: 'tester',
        cookie: 'session=user_id&tester&user_session&fake-token',
      );
      for (final reply in [
        http.Response('{"user_id":"someone-else"}', 200),
        http.Response('offline', 503),
      ]) {
        final auth = OpenFoodFactsAuth(
          client: MockClient((request) async {
            if (request.url.queryParameters['length'] == 'logout') {
              return http.Response('', 200);
            }
            return reply;
          }),
        );
        await expectLater(auth.signOut(session), throwsA(isA<StateError>()));
      }
    },
  );

  test(
    'bounds login, session check and logout waits with sanitized errors',
    () {
      const session = OpenFoodFactsSession(
        username: 'tester',
        cookie: 'secret-token',
      );
      for (var operation = 0; operation < 3; operation++) {
        fakeAsync((clock) {
          final auth = OpenFoodFactsAuth(
            client: MockClient((_) => Completer<http.Response>().future),
          );
          Object? failure;
          final Future<Object?> pending = switch (operation) {
            0 => auth.signIn(username: 'tester', password: 'secret-password'),
            1 => auth.isSessionValid(session),
            _ => auth.signOut(session),
          };
          pending.then(
            (_) {},
            onError: (Object error) {
              failure = error;
            },
          );
          clock.elapse(const Duration(seconds: 31));
          expect(failure, isA<StateError>());
          expect(failure.toString(), isNot(contains('secret')));
        });
      }
    },
  );
  test('signs in using a POST and returns the upstream session cookie', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(
        request.url.toString(),
        'https://world.openfoodfacts.org/cgi/session.pl',
      );
      expect(request.followRedirects, isFalse);
      expect(request.bodyFields, {
        'user_id': 'example-user',
        'password': 'p& ss=word',
      });
      return http.Response(
        '<html>Signed in</html>',
        200,
        headers: {
          'set-cookie':
              'session=user_id&example-user&user_session&abc123; Path=/; HttpOnly',
        },
      );
    });

    final session = await OpenFoodFactsAuth(
      client: client,
    ).signIn(username: 'example-user', password: 'p& ss=word');
    expect(session.username, 'example-user');
    expect(session.cookie, 'session=user_id&example-user&user_session&abc123');
  });

  test(
    'rejects wrong credentials even if an error response contains a cookie',
    () async {
      final client = MockClient(
        (_) async => http.Response(
          'bad password p& ss=word',
          403,
          headers: {
            'set-cookie':
                'session=user_id&example-user&user_session&abc123; Path=/',
          },
        ),
      );
      await expectLater(
        OpenFoodFactsAuth(
          client: client,
        ).signIn(username: 'example-user', password: 'p& ss=word'),
        throwsA(predicate((error) => !error.toString().contains('p& ss=word'))),
      );
    },
  );
  test('does not send empty credentials', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('', 200);
    });
    final auth = OpenFoodFactsAuth(client: client);
    await expectLater(
      auth.signIn(username: '', password: 'password'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      auth.signIn(username: 'example-user', password: ''),
      throwsA(isA<StateError>()),
    );
    expect(calls, 0);
  });

  test('uses the canonical user ID in the issued cookie', () async {
    final client = MockClient(
      (_) async => http.Response(
        '',
        200,
        headers: {
          'set-cookie':
              'session=user_session&token123&user_id&canonical-user; Path=/',
        },
      ),
    );
    final session = await OpenFoodFactsAuth(
      client: client,
    ).signIn(username: 'Canonical-User', password: 'password');
    expect(session.username, 'canonical-user');
  });

  test(
    'extracts an encoded canonical ID when other cookies are present',
    () async {
      final client = MockClient(
        (_) async => http.Response(
          '',
          200,
          headers: {
            'set-cookie':
                'other=1; Expires=Wed, 21 Oct 2030 07:28:00 GMT; Path=/, session=user_id&canonical%2Duser&user_session&token; Path=/',
          },
        ),
      );
      final session = await OpenFoodFactsAuth(
        client: client,
      ).signIn(username: 'input-user', password: 'password');
      expect(session.username, 'canonical-user');
      expect(
        session.cookie,
        'session=user_id&canonical%2Duser&user_session&token',
      );
    },
  );

  test('rejects redirects and server errors on sign-in', () async {
    for (final status in [301, 302, 307, 401, 403, 500]) {
      final client = MockClient(
        (_) async => http.Response(
          'failure',
          status,
          headers: {
            'set-cookie': 'session=user_id&user&user_session&token; Path=/',
            'location': 'https://elsewhere.example/',
          },
        ),
      );
      await expectLater(
        OpenFoodFactsAuth(
          client: client,
        ).signIn(username: 'user', password: 'password'),
        throwsA(isA<StateError>()),
      );
    }
  });

  test('rejects missing or malformed session cookies', () async {
    for (final cookie in <String?>[
      null,
      'other=abc; Path=/',
      'session=; Path=/',
      'session=not-a-session; Path=/',
      'session=user_id&example-user&user_session&; Path=/',
      'session=user_id&&user_session&token; Path=/',
      'session=user_id&example-user&user_id&token; Path=/',
      'session=user_id&example-user&user_session&token\r\nOther: injected',
      'session=user_id&%00&user_session&token; Path=/',
      'session=user_id&name&user_session&token; Path=/, session=user_id&name&user_session&other; Path=/',
    ]) {
      final client = MockClient(
        (_) async => http.Response(
          '',
          200,
          headers: cookie == null ? {} : {'set-cookie': cookie},
        ),
      );
      await expectLater(
        OpenFoodFactsAuth(
          client: client,
        ).signIn(username: 'example-user', password: 'password'),
        throwsA(isA<StateError>()),
        reason: 'Malformed session should not authenticate',
      );
    }
  });

  test(
    'sanitizes transport failures instead of exposing credentials',
    () async {
      final client = MockClient(
        (_) async => throw http.ClientException(
          'password=top-secret',
          Uri.parse('https://example.org/?password=top-secret'),
        ),
      );
      await expectLater(
        OpenFoodFactsAuth(
          client: client,
        ).signIn(username: 'example-user', password: 'top-secret'),
        throwsA(
          predicate(
            (error) =>
                !error.toString().contains('top-secret') &&
                !error.toString().contains('https://'),
          ),
        ),
      );
    },
  );

  test('sanitizes malformed encoded user IDs in response cookies', () async {
    final client = MockClient(
      (_) async => http.Response(
        '',
        200,
        headers: {
          'set-cookie':
              'session=user_id&%bogus-secret&user_session&token; Path=/',
        },
      ),
    );
    await expectLater(
      OpenFoodFactsAuth(
        client: client,
      ).signIn(username: 'name', password: 'pass'),
      throwsA(predicate((error) => !error.toString().contains('bogus-secret'))),
    );
  });

  test(
    'validates a session against the jqm endpoint on the correct host',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          'https://world.openfoodfacts.org/cgi/session.pl?jqm=1',
        );
        expect(
          request.headers['cookie'],
          'session=user_id&canonical-user&user_session&token',
        );
        expect(request.followRedirects, isFalse);
        return http.Response(
          '{"user_id":"canonical-user","name":"Display name"}',
          200,
        );
      });
      const session = OpenFoodFactsSession(
        username: 'canonical-user',
        cookie: 'session=user_id&canonical-user&user_session&token',
      );
      expect(
        await OpenFoodFactsAuth(client: client).isSessionValid(session),
        isTrue,
      );
    },
  );

  test(
    'returns false for a signed-out session or a different identity',
    () async {
      const session = OpenFoodFactsSession(
        username: 'canonical-user',
        cookie: 'session=abc',
      );
      for (final body in [
        '{"error":"undefined user"}',
        '{"user_id":"someone-else"}',
      ]) {
        final client = MockClient((_) async => http.Response(body, 200));
        expect(
          await OpenFoodFactsAuth(client: client).isSessionValid(session),
          isFalse,
        );
      }
    },
  );

  test('rejects malformed session-check responses safely', () async {
    const session = OpenFoodFactsSession(
      username: 'canonical-user',
      cookie: 'session=secret-cookie',
    );
    for (final body in [
      'not-json secret-cookie',
      '{}',
      '[]',
      '{"user_id":5}',
      '{"error":"unexpected"}',
    ]) {
      final client = MockClient((_) async => http.Response(body, 200));
      await expectLater(
        OpenFoodFactsAuth(client: client).isSessionValid(session),
        throwsA(
          predicate((error) => !error.toString().contains('secret-cookie')),
        ),
      );
    }
  });

  test('sanitizes session-check transport and HTTP errors', () async {
    const session = OpenFoodFactsSession(
      username: 'canonical-user',
      cookie: 'session=secret-cookie',
    );
    final clients = [
      MockClient(
        (_) async => throw http.ClientException(
          'secret-cookie',
          Uri.parse('https://secret-cookie.test'),
        ),
      ),
      MockClient((_) async => http.Response('secret-cookie', 503)),
      MockClient(
        (_) async => http.Response(
          'secret-cookie',
          302,
          headers: {'location': 'https://other.example/'},
        ),
      ),
    ];
    for (final client in clients) {
      await expectLater(
        OpenFoodFactsAuth(client: client).isSessionValid(session),
        throwsA(
          predicate(
            (error) =>
                !error.toString().contains('secret-cookie') &&
                !error.toString().contains('https://'),
          ),
        ),
      );
    }
  });
}

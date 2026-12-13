import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A signed-in Open Food Facts identity and its Cookie request header.
///
/// [cookie] is a secret and must not be logged or sent to other hosts.
class OpenFoodFactsSession {
  const OpenFoodFactsSession({required this.username, required this.cookie});

  final String username;
  final String cookie;
}

/// Authenticates with the Open Food Facts session endpoint.
class OpenFoodFactsAuth {
  // Keep the required public argument named client while the field is private.
  // ignore: prefer_initializing_formals
  OpenFoodFactsAuth({required http.Client client}) : _client = client;

  final http.Client _client;
  static const _requestTimeout = Duration(seconds: 15);

  Future<http.Response> _send(
    http.Request request, {
    Completer<void>? abort,
    void Function(http.StreamedResponse)? onLateResponse,
  }) {
    var timedOut = false;
    http.StreamedResponse? received;
    final operation = _client.send(request).then((response) {
      received = response;
      if (timedOut) onLateResponse?.call(response);
      return http.Response.fromStream(response);
    });
    return operation.timeout(
      _requestTimeout,
      onTimeout: () {
        timedOut = true;
        if (received != null) onLateResponse?.call(received!);
        abort?.complete();
        throw TimeoutException('Request timed out.');
      },
    );
  }

  // Some transports cannot abort an already-sent request. Revoke any late
  // session response if it reaches this process, as a best-effort cleanup.
  Future<void> _revokeLateLogin(http.StreamedResponse response) async {
    try {
      if (response.statusCode != 200) return;
      final header = response.headers['set-cookie'] ?? '';
      if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(header)) return;
      final matches = RegExp(
        r'(?:^|,\s*)session=([^;,\s]+)',
      ).allMatches(header).toList();
      if (matches.length != 1) return;
      final value = matches.single.group(1)!;
      final pieces = value.split('&');
      if (pieces.length != 4 ||
          pieces[1].isEmpty ||
          pieces[3].isEmpty ||
          !((pieces[0] == 'user_id' && pieces[2] == 'user_session') ||
              (pieces[0] == 'user_session' && pieces[2] == 'user_id'))) {
        return;
      }
      final username = Uri.decodeComponent(
        pieces[0] == 'user_id' ? pieces[1] : pieces[3],
      );
      if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(username)) return;
      await signOut(
        OpenFoodFactsSession(username: username, cookie: 'session=$value'),
      );
    } catch (_) {
      // Timeout was already reported; never expose a cookie or response.
    }
  }

  static const _userAgent =
      'MacroTracker/0.1 (https://github.com/kingkoolaid96/MacroTracker)';

  /// Signs in without retaining the password. Failures have sanitized messages.
  ///
  /// The upstream non-jqm endpoint returns HTML, not a structured success
  /// body. A 200 response must issue a nonempty, well-formed session cookie.
  Future<OpenFoodFactsSession> signIn({
    required String username,
    required String password,
  }) async {
    try {
      if (username.isEmpty || password.isEmpty) {
        throw StateError('Open Food Facts sign-in failed.');
      }
      final abort = Completer<void>();
      final request =
          http.AbortableRequest(
              'POST',
              Uri.https('world.openfoodfacts.org', '/cgi/session.pl'),
              abortTrigger: abort.future,
            )
            ..followRedirects = false
            ..headers['User-Agent'] = _userAgent
            ..bodyFields = {'user_id': username, 'password': password};
      final response = await _send(
        request,
        abort: abort,
        onLateResponse: (response) => unawaited(_revokeLateLogin(response)),
      );
      if (response.statusCode != 200) {
        throw StateError('Open Food Facts sign-in failed.');
      }
      final cookieHeader = response.headers['set-cookie'] ?? '';
      if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(cookieHeader)) {
        throw StateError('Open Food Facts sign-in failed.');
      }
      final matches = RegExp(
        r'(?:^|,\s*)session=([^;,\s]+)',
      ).allMatches(cookieHeader).toList();
      if (matches.length != 1) {
        throw StateError('Open Food Facts sign-in failed.');
      }
      final value = matches.single.group(1)!;
      final pieces = value.split('&');
      if (pieces.length != 4 ||
          pieces[1].isEmpty ||
          pieces[3].isEmpty ||
          !((pieces[0] == 'user_id' && pieces[2] == 'user_session') ||
              (pieces[0] == 'user_session' && pieces[2] == 'user_id'))) {
        throw StateError('Open Food Facts sign-in failed.');
      }
      final id = pieces[0] == 'user_id' ? pieces[1] : pieces[3];
      final canonicalUsername = Uri.decodeComponent(id);
      if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(canonicalUsername)) {
        throw StateError('Open Food Facts sign-in failed.');
      }
      return OpenFoodFactsSession(
        username: canonicalUsername,
        cookie: 'session=$value',
      );
    } catch (_) {
      throw StateError('Open Food Facts sign-in failed.');
    }
  }

  /// Revokes the server-side session without following redirects.
  Future<void> signOut(OpenFoodFactsSession session) async {
    try {
      final request =
          http.Request(
              'GET',
              Uri.https('world.openfoodfacts.org', '/cgi/session.pl', {
                'length': 'logout',
              }),
            )
            ..followRedirects = false
            ..headers['Cookie'] = session.cookie
            ..headers['User-Agent'] = _userAgent;
      final response = await _send(request);
      if (response.statusCode != 200 || await _sessionUser(session) != null) {
        throw StateError('Logout could not be verified.');
      }
    } catch (_) {
      throw StateError(
        'Open Food Facts sign-out failed; server session may still be active.',
      );
    }
  }

  /// Checks the server's current identity for this session.
  ///
  /// Returns false for a signed-out or different identity; throws a sanitized
  /// [StateError] for network, HTTP, or malformed-response failures.
  Future<bool> isSessionValid(OpenFoodFactsSession session) async =>
      await _sessionUser(session) == session.username;

  Future<String?> _sessionUser(OpenFoodFactsSession session) async {
    try {
      final request =
          http.Request(
              'GET',
              Uri.https('world.openfoodfacts.org', '/cgi/session.pl', {
                'jqm': '1',
              }),
            )
            ..followRedirects = false
            ..headers['Cookie'] = session.cookie
            ..headers['User-Agent'] = _userAgent;
      final response = await _send(request);
      if (response.statusCode != 200) {
        throw StateError('Open Food Facts session check failed.');
      }
      final json = jsonDecode(response.body);
      if (json is Map<String, dynamic>) {
        final userId = json['user_id'];
        if (userId is String &&
            userId.isNotEmpty &&
            !json.containsKey('error')) {
          return userId;
        }
        if (!json.containsKey('user_id') && json['error'] == 'undefined user') {
          return null;
        }
      }
      throw StateError('Open Food Facts session check failed.');
    } catch (_) {
      throw StateError('Open Food Facts session check failed.');
    }
  }
}

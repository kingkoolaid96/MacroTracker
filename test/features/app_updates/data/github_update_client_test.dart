import 'dart:async';
import 'dart:convert';

// Provided by flutter_test; no new package dependency.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/app_updates/data/github_update_client.dart';

const digest =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

Map<String, Object?> release(int code) => {
  'tag_name': 'android-update-$code',
  'draft': false,
  'prerelease': true,
  'published_at': '2026-01-01T00:00:00Z',
  'assets': <Map<String, Object?>>[
    <String, Object?>{
      'name': 'MacroTracker-update-arm64.apk',
      'state': 'uploaded',
      'size': 1234,
      'digest': 'sha256:$digest',
      'browser_download_url':
          'https://github.com/kingkoolaid96/MacroTracker/releases/download/'
          'android-update-$code/MacroTracker-update-arm64.apk',
    },
  ],
};

void main() {
  const api =
      'https://api.github.com/repos/kingkoolaid96/MacroTracker/releases';

  test('malformed release tags make discovery incomplete', () async {
    for (final record in [
      <String, Object?>{},
      {'tag_name': 123},
      null,
      'bad',
    ]) {
      final client = GithubUpdateClient(
        client: MockClient(
          (_) async => http.Response(jsonEncode([record]), 200),
        ),
      );
      await expectLater(
        client.check(installedVersionCode: 1),
        throwsFormatException,
      );
    }
    final unrelated = GithubUpdateClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode([
            {'tag_name': 'v1'},
          ]),
          200,
        ),
      ),
    );
    expect(await unrelated.check(installedVersionCode: 1), isNull);
  });

  test('930 releases are completely checked within a 60-request quota', () async {
    var calls = 0;
    final records = List.generate(930, (i) => release(i + 2));
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        if (calls > 60) return http.Response('rate limit', 403);
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        final pageSize = int.parse(request.url.queryParameters['per_page']!);
        final last = (records.length + pageSize - 1) ~/ pageSize;
        return http.Response(
          jsonEncode(
            records.skip((page - 1) * pageSize).take(pageSize).toList(),
          ),
          200,
          headers: page < last
              ? {
                  'link':
                      '<$api?per_page=$pageSize&page=${page + 1}>; rel="next", <$api?per_page=$pageSize&page=$last>; rel="last"',
                }
              : {},
        );
      }),
    );
    expect((await client.check(installedVersionCode: 1))!.versionCode, 931);
    expect(calls, 20);
  });

  test(
    'advertised oversized history fails immediately with maintainer action',
    () async {
      for (final base in [
        api,
        'https://api.github.com/repositories/1481492864/releases',
      ]) {
        var calls = 0;
        final client = GithubUpdateClient(
          client: MockClient((_) async {
            calls++;
            return http.Response(
              jsonEncode([release(3)]),
              200,
              headers: {
                'link':
                    '<$base?per_page=100&page=2>; rel="next", <$base?page=26&per_page=100>; rel="last"',
              },
            );
          }),
        );
        await expectLater(
          client.check(installedVersionCode: 1),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(contains('history too large'), contains('maintainer')),
            ),
          ),
        );
        expect(calls, 1);
      }
    },
  );

  test('single-page discovery uses one request', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((_) async {
        calls++;
        return http.Response(jsonEncode([release(3)]), 200);
      }),
    );
    expect((await client.check(installedVersionCode: 1))!.versionCode, 3);
    expect(calls, 1);
  });

  test(
    'accepts GitHub numeric repository links but requests the trusted path',
    () async {
      const numeric = 'https://api.github.com/repositories/1481492864/releases';
      final requests = <http.Request>[];
      final client = GithubUpdateClient(
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.queryParameters['page'] == null) {
            return http.Response(
              jsonEncode([release(2)]),
              200,
              headers: {
                'link':
                    '<$numeric?per_page=100&page=2>; rel="next", <$numeric?page=2&per_page=100>; rel="last"',
              },
            );
          }
          return http.Response(jsonEncode([release(7)]), 200);
        }),
      );
      expect((await client.check(installedVersionCode: 1))!.versionCode, 7);
      expect(requests.length, 4);
      expect(requests.last.url.toString(), '$api?per_page=100&page=2');
      expect(requests.last.followRedirects, isFalse);
      expect(requests.last.headers.containsKey('authorization'), isFalse);
    },
  );

  test(
    'rejects hostile numeric repository links before requesting a second page',
    () async {
      const valid =
          'https://api.github.com/repositories/1481492864/releases?per_page=100&page=2';
      final links = [
        valid.replaceFirst('1481492864', '1481492865'),
        valid.replaceFirst('1481492864', '01481492864'),
        valid.replaceFirst('1481492864', '%31%34%38%31%34%39%32%38%36%34'),
        valid.replaceFirst('api.github.com', 'evil.example'),
        valid.replaceFirst('api.github.com', 'api.github.com.evil.example'),
        valid.replaceFirst('api.github.com', 'user@api.github.com'),
        valid.replaceFirst('api.github.com', '@api.github.com'),
        valid.replaceFirst('api.github.com', 'api.github.com:443'),
        valid.replaceFirst('https:', 'http:'),
        valid.replaceFirst('/releases?', '/releases/../releases?'),
        valid.replaceFirst('/releases?', '/%72eleases?'),
        '$valid&token=secret',
        '$valid&page=2',
        '$valid&per_page=100',
        '$valid#fragment',
        '$valid#',
        valid.replaceFirst('page=2', 'page=3'),
        valid.replaceFirst('page=2', 'page=02'),
        valid.replaceFirst('page=2', 'page=%32'),
        valid.replaceFirst('per_page=100', 'per_page=1'),
      ];
      for (final link in links) {
        var calls = 0;
        final client = GithubUpdateClient(
          client: MockClient((_) async {
            calls++;
            return http.Response(
              '[]',
              200,
              headers: {'link': '<$link>; rel="next"'},
            );
          }),
        );
        await expectLater(
          client.check(installedVersionCode: 1),
          throwsA(isA<FormatException>()),
          reason: link,
        );
        expect(calls, 1, reason: link);
      }
    },
  );

  test('rejects an unrelated numeric last link even with a valid next', () async {
    var calls = 0;
    const unrelated = 'https://api.github.com/repositories/1481492865/releases';
    final client = GithubUpdateClient(
      client: MockClient((_) async {
        calls++;
        return http.Response(
          '[]',
          200,
          headers: {
            'link':
                '<$api?per_page=100&page=2>; rel="next", <$unrelated?per_page=100&page=3>; rel="last"',
          },
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<FormatException>()),
    );
    expect(calls, 1);
  });

  test('numeric links are pinned to the exact production endpoint', () async {
    const numeric =
        'https://api.github.com/repositories/1481492864/releases?per_page=100&page=2';
    for (final endpoint in [
      Uri.parse(api),
      Uri.parse('$api?page=1&per_page=100'),
      Uri.parse('https://test.example/releases?per_page=100'),
    ]) {
      var calls = 0;
      final client = GithubUpdateClient(
        endpoint: endpoint,
        client: MockClient((_) async {
          calls++;
          return http.Response(
            '[]',
            200,
            headers: {'link': '<$numeric>; rel="next"'},
          );
        }),
      );
      await expectLater(
        client.check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
        reason: '$endpoint',
      );
      expect(calls, 1);
    }
  });

  test(
    'injected endpoints use their own validated reconstructed page URL',
    () async {
      final requests = <Uri>[];
      final client = GithubUpdateClient(
        endpoint: Uri.parse('https://test.example/releases?per_page=100'),
        client: MockClient((request) async {
          requests.add(request.url);
          return request.url.queryParameters['page'] == null
              ? http.Response(
                  '[]',
                  200,
                  headers: {
                    'link':
                        '<https://test.example/releases?page=2&per_page=100>; rel="next"',
                  },
                )
              : http.Response(jsonEncode([release(4)]), 200);
        }),
      );
      expect((await client.check(installedVersionCode: 1))!.versionCode, 4);
      expect(requests.length, 4);
      expect(
        requests.last.toString(),
        'https://test.example/releases?per_page=100&page=2',
      );
    },
  );

  test('traverses all advertised pages and selects highest code', () async {
    final requests = <http.Request>[];
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        requests.add(request);
        switch (int.parse(request.url.queryParameters['page'] ?? '1')) {
          case 1:
            return http.Response(
              jsonEncode([release(8)]),
              200,
              headers: {
                'link':
                    '<$api?per_page=100&page=2>; rel=next, <$api?page=3&per_page=100>; rel="last"',
              },
            );
          case 2:
            return http.Response(
              jsonEncode([release(3)]),
              200,
              headers: {
                'link':
                    '<$api?per_page=100&page=1>; rel="prev", <$api?page=3&per_page=100>; rel="next", <$api?per_page=100&page=3>; rel="last"',
              },
            );
          default:
            return http.Response(
              jsonEncode([release(12)]),
              200,
              headers: {'link': '<$api?per_page=100&page=2>; rel="prev"'},
            );
        }
      }),
    );
    expect((await client.check(installedVersionCode: 2))!.versionCode, 12);
    expect(requests.length, 6);
    for (final request in requests) {
      expect(request.followRedirects, isFalse);
      expect(request.headers.containsKey('authorization'), isFalse);
    }
  });

  test(
    'rejects hostile and malformed next links before another request',
    () async {
      final good = '$api?per_page=100&page=2';
      final badTargets = [
        good.replaceFirst('https:', 'http:'),
        good.replaceFirst('api.github.com', 'evil.example'),
        good.replaceFirst('api.github.com', 'api.github.com.evil.example'),
        good.replaceFirst('api.github.com', 'user@api.github.com'),
        good.replaceFirst('api.github.com', '@api.github.com'),
        good.replaceFirst('api.github.com', 'api.github.com@evil.example'),
        good.replaceFirst('/releases?', '/releases/../releases?'),
        good.replaceFirst('/releases?', '/%72eleases?'),
        good.replaceFirst('/releases?', '/issues?'),
        '$good#fragment',
        '$good#',
        '$good&token=secret',
        '$good&page=2',
        '$good&per_page=100',
        good.replaceFirst('page=2', 'page=1'),
        good.replaceFirst('page=2', 'page=3'),
        good.replaceFirst('page=2', 'page=02'),
        good.replaceFirst('per_page=100', 'per_page=30'),
        good.replaceFirst('per_page=100', '%70er_page=100'),
        good.replaceFirst('page=2', 'page=%32'),
        good.replaceFirst('api.github.com', 'api.github.com:443'),
      ];
      final headers = <String>[
        for (final target in badTargets) '<$target>; rel="next"',
        '<$good>; rel="next", <$good>; rel="next"',
        '<$good>; rel="next"; rel="next"',
        '<$good>; rel="next"; anchor="https://evil.example/"',
        '<$good>; rel="next',
        '<$good>; rel=',
        '<$good>; rel="last"',
        '<$good>; rel="next",',
        '',
        '<https://evil.example/?per_page=100&page=2>; rel="n\\ext"',
      ];
      for (final header in headers) {
        var calls = 0;
        final client = GithubUpdateClient(
          client: MockClient((_) async {
            calls++;
            return http.Response(
              jsonEncode([release(3)]),
              200,
              headers: {'link': header},
            );
          }),
        );
        await expectLater(
          client.check(installedVersionCode: 1),
          throwsA(isA<FormatException>()),
          reason: header,
        );
        expect(calls, 1, reason: header);
      }
    },
  );

  test('follows a full page when its Link header is missing', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        if (request.url.queryParameters['page'] == null) {
          return http.Response(
            jsonEncode(List.generate(100, (i) => release(i + 1))),
            200,
          );
        }
        expect(request.url.queryParameters['page'], '2');
        return http.Response(jsonEncode([release(155)]), 200);
      }),
    );
    expect((await client.check(installedVersionCode: 1))!.versionCode, 155);
    expect(calls, 4);
  });

  test('throws instead of returning a partial result at page limit', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        return http.Response(
          jsonEncode([release(3)]),
          200,
          headers: {
            'link': '<$api?per_page=100&page=${calls + 1}>; rel="next"',
          },
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<ReleaseHistoryTooLargeException>()),
    );
    expect(calls, 25);
  });

  test('rejects a response exceeding the 100-record page cap', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((_) async {
        calls++;
        return http.Response(
          jsonEncode(List.generate(101, (i) => release(i + 2))),
          200,
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsFormatException,
    );
    expect(calls, 1);
  });

  test('full page at limit without Link fails closed within budget', () async {
    var calls = 0;
    final fullPage = jsonEncode(
      List.generate(100, (i) => {'tag_name': 'other-$i'}),
    );
    final client = GithubUpdateClient(
      client: MockClient((_) async {
        calls++;
        return http.Response(fullPage, 200);
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<ReleaseHistoryTooLargeException>()),
    );
    expect(calls, 25);
  });

  test('accepts 25 stable pages with at most 50 requests', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        return http.Response(
          jsonEncode([release(page + 1)]),
          200,
          headers: page < 25
              ? {
                  'link':
                      '<$api?per_page=100&page=${page + 1}>; rel="next", <$api?per_page=100&page=25>; rel="last"',
                }
              : {},
        );
      }),
    );
    expect((await client.check(installedVersionCode: 1))!.versionCode, 26);
    expect(calls, 50);
  });

  test(
    'revalidation exceeding the page budget reports maintainer action',
    () async {
      var calls = 0;
      final client = GithubUpdateClient(
        client: MockClient((request) async {
          calls++;
          final page = int.parse(request.url.queryParameters['page'] ?? '1');
          final hasNext = page < 25 || calls == 50;
          return http.Response(
            jsonEncode([release(page + 1)]),
            200,
            headers: hasNext
                ? {'link': '<$api?per_page=100&page=${page + 1}>; rel="next"'}
                : {},
          );
        }),
      );
      await expectLater(
        client.check(installedVersionCode: 1),
        throwsA(isA<ReleaseHistoryTooLargeException>()),
      );
      expect(calls, 50);
    },
  );

  test('oversized comparison data needs maintainer action', () async {
    var calls = 0;
    final padding = 'x' * 400000;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        return http.Response(
          jsonEncode([
            {'tag_name': 'other-$page', 'padding': padding},
          ]),
          200,
          headers: {'link': '<$api?per_page=100&page=${page + 1}>; rel="next"'},
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<ReleaseHistoryTooLargeException>()),
    );
    expect(calls, lessThan(25));
  });

  test('revalidation checks later-page release metadata', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        final item = release(page + 3);
        if (calls == 4) asset(item)['size'] = 1235;
        return http.Response(
          jsonEncode([item]),
          200,
          headers: page == 1
              ? {'link': '<$api?per_page=100&page=2>; rel="next"'}
              : {},
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsFormatException,
    );
    expect(calls, 4);
  });

  test(
    'revalidation fails closed on rate limits and malformed responses',
    () async {
      for (final bad in [
        http.Response('rate limit', 429),
        http.Response('{', 200),
      ]) {
        var calls = 0;
        final client = GithubUpdateClient(
          client: MockClient((request) async {
            calls++;
            if (calls == 4) return bad;
            final page = int.parse(request.url.queryParameters['page'] ?? '1');
            return http.Response(
              jsonEncode([release(page + 3)]),
              200,
              headers: page == 1
                  ? {'link': '<$api?per_page=100&page=2>; rel="next"'}
                  : {},
            );
          }),
        );
        await expectLater(
          client.check(installedVersionCode: 1),
          throwsA(anything),
        );
        expect(calls, 4);
      }
    },
  );

  test('validates links again on revalidation', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        return http.Response(
          jsonEncode([release(page + 3)]),
          200,
          headers: page == 1
              ? {
                  'link': calls == 3
                      ? '<https://evil.example/releases?per_page=100&page=2>; rel="next"'
                      : '<$api?per_page=100&page=2>; rel="next"',
                }
              : {},
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsFormatException,
    );
    expect(calls, 3);
  });

  test('revalidation timeout cannot return the first traversal', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        if (calls == 4) return Completer<http.Response>().future;
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        return http.Response(
          jsonEncode([release(page + 3)]),
          200,
          headers: page == 1
              ? {'link': '<$api?per_page=100&page=2>; rel="next"'}
              : {},
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<TimeoutException>()),
    );
    expect(calls, 4);
  });

  test('does not return a partial update when a later page fails', () async {
    for (final second in [
      http.Response('[]', 429),
      http.Response('{', 200),
      http.Response('{}', 200),
    ]) {
      var calls = 0;
      final client = GithubUpdateClient(
        client: MockClient((_) async {
          calls++;
          return calls == 1
              ? http.Response(
                  jsonEncode([release(3)]),
                  200,
                  headers: {'link': '<$api?per_page=100&page=2>; rel="next"'},
                )
              : second;
        }),
      );
      await expectLater(
        client.check(installedVersionCode: 1),
        throwsA(anything),
      );
      expect(calls, 2);
    }
  });

  test(
    'detects first-page deletion or insertion with unchanged last page',
    () async {
      for (final insert in [false, true]) {
        final records = <Map<String, Object?>>[
          for (var i = 140; i >= 1; i--)
            i == 40 ? release(i) : {'id': i, 'tag_name': 'other-$i'},
        ];
        var calls = 0;
        final client = GithubUpdateClient(
          client: MockClient((request) async {
            calls++;
            final page = int.parse(request.url.queryParameters['page'] ?? '1');
            final pageRecords = records
                .skip((page - 1) * 100)
                .take(100)
                .toList();
            if (calls == 1) {
              if (insert) {
                records.insert(0, {'id': 999, 'tag_name': 'other-999'});
              } else {
                records.removeAt(0);
              }
            }
            return http.Response(
              jsonEncode(pageRecords),
              200,
              headers: page == 1
                  ? {
                      'link':
                          '<$api?per_page=100&page=2>; rel="next", <$api?per_page=100&page=2>; rel="last"',
                    }
                  : {},
            );
          }),
        );
        await expectLater(
          client.check(installedVersionCode: 1),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('changed'),
            ),
          ),
          reason: insert ? 'insertion' : 'deletion skips release 40',
        );
        expect(calls, inInclusiveRange(3, 4));
      }
    },
  );

  test('detects a changing advertised last page', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((_) async {
        calls++;
        final last = calls == 1 ? 3 : 4;
        return http.Response(
          '[]',
          200,
          headers: {
            'link':
                '<$api?per_page=100&page=${calls + 1}>; rel="next", <$api?per_page=100&page=$last>; rel="last"',
          },
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<FormatException>()),
    );
    expect(calls, 2);
  });

  test(
    'preserves Android version-code cap and ignores old malformed releases',
    () async {
      final old = release(2)
        ..remove('published_at')
        ..['assets'] = null;
      final draft = release(2100000000)
        ..['draft'] = true
        ..['assets'] = null;
      expect(
        (await fromReleases([
          old,
          draft,
          release(2100000000),
        ]).check(installedVersionCode: 2))!.versionCode,
        2100000000,
      );
    },
  );

  test(
    'invalid channel tags fail closed even alongside a valid update',
    () async {
      for (final tag in [
        'android-update-03',
        'android-update-2100000001',
        'android-update-0',
        'android-update--4',
        'android-update-5-extra',
        'android-update-',
        'android-update-9999999999999999999999999999',
      ]) {
        final bad = release(3)..['tag_name'] = tag;
        for (final records in [
          [bad],
          [release(4), bad],
        ]) {
          await expectLater(
            fromReleases(records).check(installedVersionCode: 2),
            throwsFormatException,
            reason: tag,
          );
        }
      }
    },
  );

  test('drafts with invalid channel tags remain ignored', () async {
    for (final tag in ['android-update-03', 'android-update-2100000001']) {
      final draft = release(3)
        ..['tag_name'] = tag
        ..['draft'] = true;
      expect(
        await fromReleases([draft]).check(installedVersionCode: 2),
        isNull,
      );
    }
  });

  test(
    'missing or malformed newer assets cannot hide behind a valid update',
    () async {
      final missingList = release(7)..remove('assets');
      final malformedList = release(8)..['assets'] = 'bad';
      final emptyList = release(9)..['assets'] = [];
      final missingName = release(10);
      asset(missingName).remove('name');
      final missingState = release(11);
      asset(missingState).remove('state');
      final missingSize = release(12);
      asset(missingSize).remove('size');
      final missingDigest = release(13);
      asset(missingDigest).remove('digest');
      final missingUrl = release(14);
      asset(missingUrl).remove('browser_download_url');
      for (final bad in [
        missingList,
        malformedList,
        emptyList,
        missingName,
        missingState,
        missingSize,
        missingDigest,
        missingUrl,
      ]) {
        await expectLater(
          fromReleases([release(4), bad]).check(installedVersionCode: 1),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('release'),
            ),
          ),
        );
      }
    },
  );

  test(
    'newer bad release on later page blocks an earlier valid update',
    () async {
      var calls = 0;
      final bad = release(6)..['assets'] = [];
      final client = GithubUpdateClient(
        client: MockClient((_) async {
          calls++;
          return calls == 1
              ? http.Response(
                  jsonEncode([release(4)]),
                  200,
                  headers: {'link': '<$api?per_page=100&page=2>; rel="next"'},
                )
              : http.Response(jsonEncode([bad]), 200);
        }),
      );
      await expectLater(
        client.check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
      );
      expect(calls, 2);
    },
  );

  test('applies the full timeout separately to each page', () async {
    var calls = 0;
    final secondStarted = Completer<void>();
    final client = GithubUpdateClient(
      client: MockClient((_) async {
        calls++;
        if (calls == 1) {
          await Future<void>.delayed(const Duration(seconds: 2));
          return http.Response(
            jsonEncode([release(3)]),
            200,
            headers: {'link': '<$api?per_page=100&page=2>; rel="next"'},
          );
        }
        secondStarted.complete();
        return Completer<http.Response>().future;
      }),
    );
    final operation = client.check(installedVersionCode: 1);
    final failure = expectLater(operation, throwsA(isA<TimeoutException>()));
    await secondStarted.future.timeout(const Duration(seconds: 5));
    final watch = Stopwatch()..start();
    await failure;
    expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 14)));
    expect(calls, 2);
  });

  test('bounds every page response, not just the first', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient.streaming((_, _) async {
        calls++;
        if (calls == 1) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode([release(3)]))),
            200,
            headers: {'link': '<$api?per_page=100&page=2>; rel="next"'},
          );
        }
        return http.StreamedResponse(
          Stream.value(List.filled(3 * 1024 * 1024, 32)),
          200,
        );
      }),
    );
    await expectLater(
      client.check(installedVersionCode: 1),
      throwsA(isA<FormatException>()),
    );
    expect(calls, 2);
  });

  test('returns the newer published experimental update', () async {
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.github.com/repos/kingkoolaid96/MacroTracker/releases?per_page=100',
        );
        return http.Response(jsonEncode([release(2)]), 200);
      }),
    );

    final update = await client.check(installedVersionCode: 1);
    expect(update, isNotNull);
    expect(update!.versionCode, 2);
    expect(update.sha256, digest);
    expect(update.sizeBytes, 1234);
    expect(
      update.downloadUrl.toString(),
      'https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-2/MacroTracker-update-arm64.apk',
    );
  });

  test('rejects non-canonical and Android-out-of-range build numbers', () async {
    for (final code in ['03', '2100000001']) {
      final item = release(3);
      item['tag_name'] = 'android-update-$code';
      asset(item)['browser_download_url'] =
          'https://github.com/kingkoolaid96/MacroTracker/releases/download/android-update-$code/MacroTracker-update-arm64.apk';
      await expectLater(
        fromReleases([item]).check(installedVersionCode: 1),
        throwsFormatException,
        reason: code,
      );
    }
  });

  test('follows release pages and finds an update on the next page', () async {
    final urls = <Uri>[];
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        urls.add(request.url);
        if (request.url.queryParameters['page'] == null) {
          return http.Response(
            jsonEncode([release(2)]),
            200,
            headers: {
              'link':
                  '<https://api.github.com/repos/kingkoolaid96/MacroTracker/releases?per_page=100&page=2>; rel="next"',
            },
          );
        }
        return http.Response(jsonEncode([release(7)]), 200);
      }),
    );
    final update = await client.check(installedVersionCode: 1);
    expect(update!.versionCode, 7);
    expect(urls.length, 4);
    expect(urls.last.queryParameters, {'per_page': '100', 'page': '2'});
  });

  test('parses standard Link parameters and quoted commas', () async {
    var calls = 0;
    final client = GithubUpdateClient(
      client: MockClient((request) async {
        calls++;
        return request.url.queryParameters['page'] == null
            ? http.Response(
                '[]',
                200,
                headers: {
                  'link':
                      '<https://api.github.com/repos/kingkoolaid96/MacroTracker/releases?per_page=100&page=2>; type="application/json"; rel="next"; title="page, next"',
                },
              )
            : http.Response(jsonEncode([release(8)]), 200);
      }),
    );
    expect((await client.check(installedVersionCode: 1))!.versionCode, 8);
    expect(calls, 4);
  });

  test(
    'rejects pagination truncated before previously advertised last page',
    () async {
      var calls = 0;
      const api =
          'https://api.github.com/repos/kingkoolaid96/MacroTracker/releases';
      final client = GithubUpdateClient(
        client: MockClient((_) async {
          calls++;
          if (calls == 1) {
            return http.Response(
              jsonEncode([release(3)]),
              200,
              headers: {
                'link':
                    '<$api?per_page=100&page=2>; rel="next", <$api?per_page=100&page=3>; rel="last"',
              },
            );
          }
          return http.Response(jsonEncode([release(4)]), 200);
        }),
      );
      await expectLater(
        client.check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
      );
      expect(calls, 2);
    },
  );

  test('rejects insecure injected endpoints before making a request', () async {
    for (final endpoint in [
      'http://test.example/releases?per_page=100',
      'https://user@test.example/releases?per_page=100',
      'https://test.example/releases?per_page=100#fragment',
      'https://test.example/releases?per_page=100&access_token=secret',
      'https://test.example/releases?per_page=100&page=2',
    ]) {
      var calls = 0;
      final client = GithubUpdateClient(
        endpoint: Uri.parse(endpoint),
        client: MockClient((_) async {
          calls++;
          return http.Response('[]', 200);
        }),
      );
      await expectLater(
        client.check(installedVersionCode: 0),
        throwsA(isA<FormatException>()),
        reason: endpoint,
      );
      expect(calls, 0, reason: endpoint);
    }
  });

  test(
    'newer malformed channel release blocks an older valid update',
    () async {
      final bad = release(7);
      asset(bad)['digest'] = null;
      await expectLater(
        fromReleases([release(4), bad]).check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('returns null for installed or older updates', () async {
    final client = fromReleases([release(1), release(2)]);
    expect(await client.check(installedVersionCode: 2), isNull);
  });

  test('selects the highest valid newer update regardless of order', () async {
    final bad = release(9)..['draft'] = true;
    final client = fromReleases([
      release(3),
      bad,
      release(7),
      release(2),
      release(5),
    ]);
    expect((await client.check(installedVersionCode: 2))!.versionCode, 7);
  });

  test('uses injected endpoint and never follows API redirects', () async {
    final endpoint = Uri.parse('https://test.example/releases');
    http.Request? observed;
    final client = GithubUpdateClient(
      endpoint: endpoint,
      client: MockClient((request) async {
        observed = request;
        return http.Response(
          '',
          302,
          headers: {'location': 'https://evil.example/'},
        );
      }),
    );
    await expectLater(client.check(installedVersionCode: 1), throwsA(anything));
    expect(observed!.url, endpoint.replace(query: 'per_page=100'));
    expect(observed!.followRedirects, isFalse);
    expect(observed!.headers.containsKey('authorization'), isFalse);
  });

  test(
    'ignores drafts but rejects newer releases with missing draft status',
    () async {
      final draft = release(5)
        ..['draft'] = true
        ..['published_at'] = null;
      final missingDraft = release(7)..remove('draft');
      expect(
        await fromReleases([draft]).check(installedVersionCode: 1),
        isNull,
      );
      await expectLater(
        fromReleases([missingDraft]).check(installedVersionCode: 1),
        throwsFormatException,
      );
    },
  );

  test(
    'rejects missing or invalid publication timestamps on newer releases',
    () async {
      for (final value in [null, '', 'not-a-timestamp']) {
        final item = release(6)..['published_at'] = value;
        await expectLater(
          fromReleases([item]).check(installedVersionCode: 1),
          throwsA(isA<FormatException>()),
          reason: '$value',
        );
      }
    },
  );

  test(
    'ignores unrelated release tags regardless of unrelated metadata',
    () async {
      final input = <Object?>[
        release(2)..['tag_name'] = 'v2',
        release(3)..['tag_name'] = 'android-updates-03',
        release(7)
          ..['tag_name'] = 'v7'
          ..['assets'] = 'bad',
      ];
      expect(await fromReleases(input).check(installedVersionCode: 0), isNull);
    },
  );

  test('rejects duplicate matching assets even if one is invalid', () async {
    final item = release(3);
    final assets = item['assets'] as List;
    assets.add({...asset(item), 'state': 'new'});
    await expectLater(
      fromReleases([item]).check(installedVersionCode: 1),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'permits unrelated assets but requires matching uploaded asset',
    () async {
      final good = release(2);
      (good['assets'] as List).add({'name': 'checksums.txt'});
      final notUploaded = release(3);
      asset(notUploaded)['state'] = 'new';
      expect(
        (await fromReleases([
          good,
        ]).check(installedVersionCode: 1))!.versionCode,
        2,
      );
      await expectLater(
        fromReleases([good, notUploaded]).check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('validates size and accepts the inclusive 500 MiB limit', () async {
    for (final size in [0, -1, 524288001, 1.5, null, '12']) {
      final item = release(3);
      asset(item)['size'] = size;
      await expectLater(
        fromReleases([item]).check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
        reason: 'size $size',
      );
    }
    final boundary = release(4);
    asset(boundary)['size'] = 524288000;
    expect(
      (await fromReleases([
        boundary,
      ]).check(installedVersionCode: 1))!.sizeBytes,
      524288000,
    );
  });

  test('requires a valid GitHub sha256 digest', () async {
    for (final value in [
      null,
      '',
      'SHA256:$digest',
      'sha256:xyz',
      'sha256:${digest}0',
      'sha1:$digest',
      'sha256:${'g' * 64}',
    ]) {
      final item = release(3);
      asset(item)['digest'] = value;
      await expectLater(
        fromReleases([item]).check(installedVersionCode: 1),
        throwsA(isA<FormatException>()),
        reason: 'digest $value',
      );
    }
    final upper = release(4);
    asset(upper)['digest'] = 'sha256:${digest.toUpperCase()}';
    expect(
      (await fromReleases([upper]).check(installedVersionCode: 1))!.sha256,
      digest,
    );
  });

  test(
    'rejects spoofed, redirected, encoded and modified asset URLs',
    () async {
      const canonical =
          'https://github.com/kingkoolaid96/MacroTracker/releases/download/'
          'android-update-3/MacroTracker-update-arm64.apk';
      for (final url in [
        canonical.replaceFirst('https://', 'http://'),
        canonical.replaceFirst('github.com', 'evil.example'),
        canonical.replaceFirst('github.com', 'github.com.evil.example'),
        canonical.replaceFirst('github.com', 'github.com@evil.example'),
        canonical.replaceFirst('github.com', 'evil.example@github.com'),
        canonical.replaceFirst('github.com', 'github.com:443'),
        '$canonical?next=https://evil.example',
        '$canonical#fragment',
        canonical.replaceFirst('/download/', '/download/../download/'),
        canonical.replaceFirst('/download/', '/download/%2e%2e/download/'),
        canonical.replaceFirst('android-update-3', 'android-update-4'),
        canonical.replaceFirst(
          'MacroTracker-update-arm64.apk',
          '%4dacroTracker-update-arm64.apk',
        ),
        canonical.replaceFirst('github.com/', 'github.com/redirect/'),
        canonical.replaceFirst('github.com', 'GITHUB.COM'),
      ]) {
        final item = release(3);
        asset(item)['browser_download_url'] = url;
        await expectLater(
          fromReleases([item]).check(installedVersionCode: 1),
          throwsA(isA<FormatException>()),
          reason: url,
        );
      }
    },
  );

  test('errors on rate limit, malformed JSON and non-list response', () async {
    for (final response in [
      http.Response(jsonEncode([release(2)]), 403),
      http.Response(jsonEncode([release(2)]), 429),
      http.Response('{', 200),
      http.Response('{"message":"rate limit"}', 200),
      http.Response('null', 200),
    ]) {
      final client = GithubUpdateClient(
        client: MockClient((_) async => response),
      );
      await expectLater(
        client.check(installedVersionCode: 0),
        throwsA(anything),
      );
    }
  });

  for (final declaredOversize in [true, false]) {
    final source = declaredOversize ? 'declared' : 'streamed';

    test('oversized $source response survives cancellation failure', () {
      fakeAsync((clock) {
        var cancelRequested = false;
        final uncaught = <Object>[];
        final controller = StreamController<List<int>>(
          onCancel: () {
            cancelRequested = true;
            final failure = Future<void>.error(StateError('cancel failed'));
            // Observe the original future even if cleanup is detached.
            failure.ignore();
            return failure;
          },
        );
        if (!declaredOversize) {
          controller.add(List<int>.filled(2 * 1024 * 1024 + 1, 32));
        }
        final client = GithubUpdateClient(
          client: MockClient.streaming(
            (_, _) async => http.StreamedResponse(
              controller.stream,
              200,
              contentLength: declaredOversize ? 2 * 1024 * 1024 + 1 : null,
            ),
          ),
        );
        Object? failure;
        var completed = false;
        runZonedGuarded(() {
          client
              .check(installedVersionCode: 0)
              .then(
                (_) {
                  completed = true;
                },
                onError: (Object error, StackTrace _) {
                  completed = true;
                  failure = error;
                },
              );
        }, (error, _) => uncaught.add(error));
        clock.elapse(const Duration(seconds: 1));
        expect(cancelRequested, isTrue);
        expect(
          uncaught,
          isEmpty,
          reason: 'cancellation errors must be handled',
        );
        expect(
          completed,
          isTrue,
          reason: 'size error must reach caller promptly',
        );
        expect(failure, isA<ReleaseHistoryTooLargeException>());
      });
    });

    test('oversized $source response survives stalled cancellation', () {
      fakeAsync((clock) {
        var cancelRequested = false;
        final uncaught = <Object>[];
        final cancellation = Completer<void>();
        final controller = StreamController<List<int>>(
          onCancel: () {
            cancelRequested = true;
            return cancellation.future;
          },
        );
        if (!declaredOversize) {
          controller.add(List<int>.filled(2 * 1024 * 1024 + 1, 32));
        }
        final client = GithubUpdateClient(
          client: MockClient.streaming(
            (_, _) async => http.StreamedResponse(
              controller.stream,
              200,
              contentLength: declaredOversize ? 2 * 1024 * 1024 + 1 : null,
            ),
          ),
        );
        Object? failure;
        var completed = false;
        runZonedGuarded(() {
          client
              .check(installedVersionCode: 0)
              .then(
                (_) {
                  completed = true;
                },
                onError: (Object error, StackTrace _) {
                  completed = true;
                  failure = error;
                },
              );
        }, (error, _) => uncaught.add(error));
        clock.elapse(const Duration(seconds: 1));
        final completedBeforeCleanup = completed;
        final failureBeforeCleanup = failure;
        final cancelledBeforeCleanup = cancelRequested;
        // Release the simulated stuck cleanup even when the assertions fail.
        cancellation.complete();
        clock.flushMicrotasks();
        expect(cancelledBeforeCleanup, isTrue);
        expect(
          uncaught,
          isEmpty,
          reason: 'cancellation errors must be handled',
        );
        expect(
          completedBeforeCleanup,
          isTrue,
          reason: 'size error must not wait for cancellation',
        );
        expect(failureBeforeCleanup, isA<ReleaseHistoryTooLargeException>());
      });
    });
  }

  for (final contentLength in <int?>[null, 1]) {
    test('oversized stream ($contentLength) needs maintainer action', () async {
      final client = GithubUpdateClient(
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(
            Stream.fromIterable([
              utf8.encode(jsonEncode([release(2)])),
              List<int>.filled(3 * 1024 * 1024, 32),
            ]),
            200,
            contentLength: contentLength,
          ),
        ),
      );
      await expectLater(
        client.check(installedVersionCode: 0),
        throwsA(isA<ReleaseHistoryTooLargeException>()),
        reason: 'declared content length: $contentLength',
      );
    });
  }

  for (final status in [200, 429]) {
    test('HTTP $status cancels response before reading its body', () async {
      var cancelled = false;
      final controller = StreamController<List<int>>(
        onCancel: () {
          cancelled = true;
        },
      );
      final client = GithubUpdateClient(
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(
            controller.stream,
            status,
            contentLength: 3 * 1024 * 1024,
          ),
        ),
      );
      await expectLater(
        client.check(installedVersionCode: 0),
        status == 200
            ? throwsA(isA<ReleaseHistoryTooLargeException>())
            : throwsA(
                isA<http.ClientException>().having(
                  (e) => e.message,
                  'message',
                  contains('HTTP 429'),
                ),
              ),
      );
      expect(cancelled, isTrue, reason: 'HTTP $status');
      await controller.close();
    });
  }

  test('times out when headers never arrive', () {
    fakeAsync((clock) {
      final client = GithubUpdateClient(
        client: MockClient((_) => Completer<http.Response>().future),
      );
      Object? failure;
      client
          .check(installedVersionCode: 0)
          .then(
            (_) {},
            onError: (Object error) {
              failure = error;
            },
          );
      clock.elapse(const Duration(seconds: 31));
      expect(failure, isA<TimeoutException>());
    });
  });

  test('cleans up late headers and aborts on timeout', () {
    fakeAsync((clock) {
      var cancelled = false;
      var aborted = false;
      final controller = StreamController<List<int>>(
        onCancel: () {
          cancelled = true;
        },
      );
      final headers = Completer<http.StreamedResponse>();
      final client = GithubUpdateClient(
        client: MockClient.streaming((request, _) {
          (request as http.AbortableRequest).abortTrigger!.then((_) {
            aborted = true;
          });
          return headers.future;
        }),
      );
      Object? failure;
      client
          .check(installedVersionCode: 0)
          .then(
            (_) {},
            onError: (Object error) {
              failure = error;
            },
          );
      clock.elapse(const Duration(seconds: 16));
      expect(failure, isA<TimeoutException>());
      expect(aborted, isTrue);
      headers.complete(http.StreamedResponse(controller.stream, 200));
      clock.flushMicrotasks();
      expect(cancelled, isTrue);
      controller.close();
    });
  });

  test('deadline includes time waiting for headers and for body', () {
    fakeAsync((clock) {
      final headers = Completer<http.StreamedResponse>();
      final controller = StreamController<List<int>>();
      final client = GithubUpdateClient(
        client: MockClient.streaming((_, _) => headers.future),
      );
      Object? failure;
      client
          .check(installedVersionCode: 0)
          .then(
            (_) {},
            onError: (Object error) {
              failure = error;
            },
          );
      clock.elapse(const Duration(seconds: 10));
      headers.complete(http.StreamedResponse(controller.stream, 200));
      clock.elapse(const Duration(seconds: 6));
      expect(failure, isA<TimeoutException>());
      controller.close();
    });
  });

  test('times out a stalled body and cancels its subscription', () {
    fakeAsync((clock) {
      var cancelled = false;
      final controller = StreamController<List<int>>(
        onCancel: () {
          cancelled = true;
        },
      );
      final client = GithubUpdateClient(
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(controller.stream, 200),
        ),
      );
      Object? failure;
      client
          .check(installedVersionCode: 0)
          .then(
            (_) {},
            onError: (Object error) {
              failure = error;
            },
          );
      clock.elapse(const Duration(seconds: 31));
      expect(failure, isA<TimeoutException>());
      expect(cancelled, isTrue);
      controller.close();
    });
  });
}

Map<String, Object?> asset(Map<String, Object?> item) =>
    (item['assets'] as List).first as Map<String, Object?>;

GithubUpdateClient fromReleases(List<Object?> releases) => GithubUpdateClient(
  client: MockClient((_) async => http.Response(jsonEncode(releases), 200)),
);

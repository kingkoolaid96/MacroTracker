import 'dart:async';
import 'dart:convert';

// Provided by the Flutter test SDK; package manifest is outside this change.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

void main() {
  group('OpenFoodFactsFoodSearchSource', () {
    test('authenticated empty products is a genuine empty result', () async {
      final source = OpenFoodFactsFoodSearchSource(
        sessionCookie: () => 'fixture-cookie',
        client: MockClient((_) async => http.Response('{"products":[]}', 200)),
      );
      expect(await source.search('x'), isEmpty);
    });

    test(
      'fails closed without a current session and sends no request',
      () async {
        var calls = 0;
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient((_) async {
            calls++;
            return http.Response('{}', 200);
          }),
          sessionCookie: () => null,
        );
        await expectLater(
          source.search('x'),
          throwsA(isA<FoodSearchException>()),
        );
        expect(calls, 0);
      },
    );

    test(
      'authenticated search never follows redirects or leaks to another host',
      () async {
        var calls = 0;
        http.Request? captured;
        final source = OpenFoodFactsFoodSearchSource(
          sessionCookie: () => 'fixture-cookie',
          client: MockClient((request) async {
            calls++;
            captured = request;
            return http.Response(
              '',
              302,
              headers: {'location': 'https://other.example/'},
            );
          }),
        );
        await expectLater(
          source.search('x'),
          throwsA(isA<FoodSearchException>()),
        );
        expect(calls, 1);
        expect(captured!.url.scheme, 'https');
        expect(captured!.url.host, 'world.openfoodfacts.org');
        expect(captured!.url.path, '/cgi/search.pl');
        expect(captured!.followRedirects, isFalse);
        expect(captured!.headers['cookie'], 'fixture-cookie');
      },
    );
    test('bounds both unauthenticated primary and fallback waits', () {
      fakeAsync((clock) {
        var calls = 0;
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient((_) {
            calls++;
            return Completer<http.Response>().future;
          }),
        );
        Object? failure;
        source
            .search('x')
            .then(
              (_) {},
              onError: (Object error) {
                failure = error;
              },
            );
        clock.elapse(const Duration(seconds: 31));
        expect(failure, isA<FoodSearchException>());
        expect(calls, 2);
      });
    });

    test('bounds stalled authenticated search without leaking its cookie', () {
      fakeAsync((clock) {
        const secret = 'private-cookie';
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient((_) => Completer<http.Response>().future),
          sessionCookie: () => secret,
        );
        Object? failure;
        source
            .search('apple')
            .then(
              (_) {},
              onError: (Object error) {
                failure = error;
              },
            );
        clock.elapse(const Duration(seconds: 31));
        expect(failure, isA<FoodSearchException>());
        expect(failure.toString(), isNot(contains(secret)));
      });
    });
    test('maps text search results into normalized food records', () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'search.openfoodfacts.org');
        expect(request.url.path, '/search');
        expect(request.headers['user-agent'], contains('MacroTracker/'));
        expect(request.url.queryParameters['q'], 'plain yogurt');
        expect(request.url.queryParameters['fields'], contains('nutriments'));
        expect(request.url.queryParameters['page_size'], '20');
        expect(request.url.queryParameters['page'], '1');
        expect(request.url.queryParameters['langs'], 'en');
        return http.Response(
          jsonEncode({
            'hits': [
              {
                'code': '123',
                'product_name': 'Plain yogurt',
                'brands': 'Dairy Co',
                'serving_size': '170 g',
                'nutriments': {
                  'energy-kcal_100g': 61,
                  'proteins_100g': 3.5,
                  'fat_100g': 3.3,
                  'carbohydrates_100g': 4.7,
                  'fiber_100g': 0,
                },
              },
            ],
          }),
          200,
        );
      });
      final source = OpenFoodFactsFoodSearchSource(client: client);
      final foods = await source.search('plain yogurt');
      expect(foods, hasLength(1));
      expect(foods.single.source, 'open_food_facts');
      expect(foods.single.id, '123');
      expect(foods.single.name, 'Plain yogurt');
      expect(foods.single.brand, 'Dairy Co');
      expect(foods.single.servingBasis, '170 g');
      expect(foods.single.caloriesKcalPer100g, 61);
      expect(foods.single.proteinGramsPer100g, 3.5);
      expect(foods.single.fatGramsPer100g, 3.3);
      expect(foods.single.carbohydrateGramsPer100g, 4.7);
      expect(foods.single.fiberGramsPer100g, 0);
    });

    test('falls back to classic API after a primary network error', () async {
      var requests = 0;
      final source = OpenFoodFactsFoodSearchSource(
        client: MockClient((request) async {
          requests++;
          if (request.url.host == 'search.openfoodfacts.org') {
            throw http.ClientException('offline');
          }
          return http.Response(
            '{"products":[{"code":"net-1","product_name":"Recovered"}]}',
            200,
          );
        }),
      );

      final foods = await source.search('x');

      expect(requests, 2);
      expect(foods.single.id, 'net-1');
      expect(foods.single.name, 'Recovered');
    });

    test('falls back to classic API after primary HTTP failure', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        expect(request.headers['user-agent'], contains('MacroTracker/'));
        if (request.url.host == 'search.openfoodfacts.org') {
          return http.Response('unavailable', 503);
        }
        expect(request.url.host, 'world.openfoodfacts.org');
        expect(request.url.path, '/cgi/search.pl');
        expect(request.url.queryParameters['search_terms'], 'plain yogurt');
        return http.Response(
          jsonEncode({
            'products': [
              {
                'code': 'legacy-1',
                'product_name': 'Legacy yogurt',
                'nutriments': {'energy-kcal_100g': 55},
              },
            ],
          }),
          200,
        );
      });

      final foods = await OpenFoodFactsFoodSearchSource(
        client: client,
      ).search('plain yogurt');

      expect(requests, 2);
      expect(foods, hasLength(1));
      expect(foods.single.id, 'legacy-1');
      expect(foods.single.name, 'Legacy yogurt');
      expect(foods.single.caloriesKcalPer100g, 55);
    });

    test(
      'does not fall back when successful primary search has no hits',
      () async {
        var requests = 0;
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient((_) async {
            requests++;
            return http.Response('{"hits":[]}', 200);
          }),
        );

        expect(await source.search('no match'), isEmpty);
        expect(requests, 1);
      },
    );

    test('falls back after an invalid primary response', () async {
      var requests = 0;
      final source = OpenFoodFactsFoodSearchSource(
        client: MockClient((request) async {
          requests++;
          if (requests == 1) return http.Response('{bad json}', 200);
          return http.Response('{"products":[]}', 200);
        }),
      );

      expect(await source.search('x'), isEmpty);
      expect(requests, 2);
    });

    test('returns empty for empty or invalid product entries', () async {
      final bodies = ['{"products":[]}', '{"products":[null,{}]}'];
      for (final body in bodies) {
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient((_) async => http.Response(body, 200)),
        );
        expect(await source.search('x'), isEmpty);
      }
    });

    test('surfaces sanitized errors when both endpoints fail', () async {
      const secret = 'sensitive-token';
      for (final client in [
        MockClient((_) async => http.Response('failure $secret', 503)),
        MockClient((_) async => http.Response('{bad json $secret}', 200)),
        MockClient((_) async => throw http.ClientException('offline $secret')),
      ]) {
        final source = OpenFoodFactsFoodSearchSource(client: client);
        await expectLater(
          source.search('x'),
          throwsA(
            predicate(
              (error) =>
                  error is FoodSearchException &&
                  !error.toString().contains(secret),
            ),
          ),
        );
      }
    });

    test('sanitizes exceptions from the authenticated transport', () async {
      const secret = 'private-cookie';
      final source = OpenFoodFactsFoodSearchSource(
        client: MockClient(
          (_) async => throw const FoodSearchException(secret),
        ),
        sessionCookie: () => secret,
      );
      await expectLater(
        source.search('x'),
        throwsA(
          predicate(
            (error) =>
                error is FoodSearchException &&
                !error.toString().contains(secret),
          ),
        ),
      );
    });

    test('reports authenticated access rejection as sign-in error', () async {
      for (final status in [401, 403]) {
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient(
            (_) async => http.Response('secret-token', status),
          ),
          sessionCookie: () => 'secret-token',
        );
        await expectLater(
          source.search('x'),
          throwsA(
            predicate(
              (error) =>
                  error is FoodSearchException &&
                  error.toString().toLowerCase().contains('sign in') &&
                  !error.toString().contains('secret-token'),
            ),
          ),
        );
      }
    });

    test(
      'surfaces authenticated HTTP and malformed response failures',
      () async {
        const secret = 'sensitive-token';
        for (final response in [
          http.Response('unauthorized $secret', 401),
          http.Response('forbidden $secret', 403),
          http.Response('unavailable $secret', 503),
          http.Response(
            'redirect $secret',
            302,
            headers: {'location': 'https://other.example/'},
          ),
          http.Response('{bad json $secret}', 200),
          http.Response('{}', 200),
        ]) {
          final source = OpenFoodFactsFoodSearchSource(
            client: MockClient((_) async => response),
            sessionCookie: () => secret,
          );
          await expectLater(
            source.search('x'),
            throwsA(
              predicate(
                (error) =>
                    error is FoodSearchException &&
                    !error.toString().contains(secret),
              ),
            ),
          );
        }
      },
    );
  });

  group('UsdaFoodSearchSource', () {
    test('bounds stalled USDA requests without leaking the key', () {
      fakeAsync((clock) {
        const secret = 'private-usda-key';
        final source = UsdaFoodSearchSource(
          client: MockClient((_) => Completer<http.Response>().future),
          apiKey: secret,
        );
        Object? failure;
        source
            .search('rice')
            .then(
              (_) {},
              onError: (Object error) {
                failure = error;
              },
            );
        clock.elapse(const Duration(seconds: 31));
        expect(failure, isA<FoodSearchException>());
        expect(failure.toString().toLowerCase(), contains('network'));
        expect(failure.toString(), isNot(contains(secret)));
      });
    });
    test(
      'prefers kcal over kJ and ignores invalid or unrelated nutrients',
      () async {
        final source = UsdaFoodSearchSource(
          apiKey: 'test-key',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'foods': [
                  {
                    'fdcId': 1,
                    'description': 'Test food',
                    'dataType': 'Foundation',
                    'foodNutrients': [
                      {
                        'nutrientNumber': '268',
                        'unitName': 'KJ',
                        'value': 418.4,
                      },
                      {
                        'nutrientNumber': '208',
                        'unitName': 'KCAL',
                        'value': 120,
                      },
                      {
                        'nutrientNumber': '268',
                        'unitName': 'KJ',
                        'value': 836.8,
                      },
                      {'nutrientNumber': '203', 'unitName': 'G', 'value': -1},
                      {
                        'nutrientNumber': '204',
                        'unitName': 'G',
                        'value': 'NaN',
                      },
                      {
                        'nutrientNumber': '606',
                        'nutrientName': 'Fatty acids, total saturated',
                        'unitName': 'G',
                        'value': 5,
                      },
                    ],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        final food = (await source.search('test')).single;
        expect(food.caloriesKcalPer100g, 120);
        expect(food.proteinGramsPer100g, isNull);
        expect(food.fatGramsPer100g, isNull);
      },
    );

    test(
      'maps live-shaped branded data without serving-size rescaling',
      () async {
        final source = UsdaFoodSearchSource(
          apiKey: 'test-key',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'foods': [
                  {
                    'fdcId': 2057648,
                    'description': 'CHEDDAR CHEESE',
                    'dataType': 'Branded',
                    'servingSize': 28,
                    'servingSizeUnit': 'g',
                    'foodNutrients': [
                      {
                        'nutrientId': 1003,
                        'nutrientNumber': '203',
                        'nutrientName': 'Protein',
                        'unitName': 'G',
                        'value': 21.4,
                      },
                      {
                        'nutrientId': 1004,
                        'nutrientNumber': '204',
                        'nutrientName': 'Total lipid (fat)',
                        'unitName': 'G',
                        'value': 28.6,
                      },
                      {
                        'nutrientId': 1005,
                        'nutrientNumber': '205',
                        'nutrientName': 'Carbohydrate, by difference',
                        'unitName': 'G',
                        'value': 3.57,
                      },
                      {
                        'nutrientId': 1008,
                        'nutrientNumber': '208',
                        'nutrientName': 'Energy',
                        'unitName': 'KCAL',
                        'value': 393,
                      },
                      {
                        'nutrientId': 1079,
                        'nutrientNumber': '291',
                        'nutrientName': 'Fiber, total dietary',
                        'unitName': 'G',
                        'value': 0,
                      },
                      {
                        'nutrientId': 1258,
                        'nutrientNumber': '606',
                        'nutrientName': 'Fatty acids, total saturated',
                        'unitName': 'G',
                        'value': 21.4,
                      },
                    ],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        final food = (await source.search('cheddar cheese')).single;
        expect(food.servingBasis, '28 g');
        expect(food.caloriesKcalPer100g, 393);
        expect(food.proteinGramsPer100g, 21.4);
        expect(food.fatGramsPer100g, 28.6);
        expect(food.carbohydrateGramsPer100g, 3.57);
        expect(food.fiberGramsPer100g, 0);
      },
    );

    test('ignores non-finite serving sizes from malformed records', () async {
      final source = UsdaFoodSearchSource(
        apiKey: 'test-key',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'foods': [
                {
                  'fdcId': 1,
                  'description': 'Broken serving',
                  'dataType': 'Foundation',
                  'servingSize': 'Infinity',
                  'servingSizeUnit': 'g',
                },
              ],
            }),
            200,
          ),
        ),
      );
      expect((await source.search('x')).single.servingBasis, isNull);
    });

    test(
      'recognizes USDA nutrient IDs if nutrient numbers are missing',
      () async {
        final source = UsdaFoodSearchSource(
          apiKey: 'test-key',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'foods': [
                  {
                    'fdcId': 2057648,
                    'description': 'CHEDDAR CHEESE',
                    'dataType': 'Branded',
                    'servingSize': 28,
                    'servingSizeUnit': 'g',
                    'foodNutrients': [
                      {'nutrientId': 1003, 'unitName': 'G', 'value': 21.4},
                      {'nutrientId': 1004, 'unitName': 'G', 'value': 28.6},
                      {'nutrientId': 1005, 'unitName': 'G', 'value': 3.57},
                      {'nutrientId': 1008, 'unitName': 'KCAL', 'value': 393},
                      {'nutrientId': 1079, 'unitName': 'G', 'value': 0},
                    ],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        final food = (await source.search('cheese')).single;
        expect(food.servingBasis, '28 g');
        expect(food.caloriesKcalPer100g, 393);
        expect(food.proteinGramsPer100g, 21.4);
        expect(food.fatGramsPer100g, 28.6);
        expect(food.carbohydrateGramsPer100g, 3.57);
        expect(food.fiberGramsPer100g, 0);
      },
    );

    test(
      'does not assume a gram basis for an unrecognized data type',
      () async {
        final source = UsdaFoodSearchSource(
          apiKey: 'test-key',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'foods': [
                  {
                    'fdcId': 1,
                    'description': 'Unknown basis',
                    'dataType': 'Future data type',
                    'foodNutrients': [
                      {
                        'nutrientNumber': '208',
                        'unitName': 'KCAL',
                        'value': 100,
                      },
                    ],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        expect((await source.search('x')).single.caloriesKcalPer100g, isNull);
      },
    );

    test('converts nutrient units and rejects incompatible units', () async {
      final source = UsdaFoodSearchSource(
        apiKey: 'test-key',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'foods': [
                {
                  'fdcId': 1,
                  'description': 'Test food',
                  'dataType': 'Foundation',
                  'foodNutrients': [
                    {'nutrientNumber': '268', 'unitName': 'kJ', 'value': 418.4},
                    {'nutrientNumber': '203', 'unitName': 'mg', 'value': 1250},
                    {'nutrientNumber': '204', 'unitName': 'g', 'value': 3},
                    {'nutrientNumber': '205', 'unitName': 'IU', 'value': 100},
                    {'nutrientNumber': '291', 'value': 7},
                  ],
                },
              ],
            }),
            200,
          ),
        ),
      );
      final food = (await source.search('test')).single;
      expect(food.caloriesKcalPer100g, closeTo(100, .001));
      expect(food.proteinGramsPer100g, closeTo(1.25, .001));
      expect(food.fatGramsPer100g, 3);
      expect(food.carbohydrateGramsPer100g, isNull);
      expect(food.fiberGramsPer100g, isNull);
    });

    test(
      'does not label volume-based branded nutrients as per 100 g',
      () async {
        final source = UsdaFoodSearchSource(
          apiKey: 'test-key',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'foods': [
                  {
                    'fdcId': 1,
                    'description': 'Juice',
                    'dataType': 'Branded',
                    'servingSize': 240,
                    'servingSizeUnit': 'ml',
                    'foodNutrients': [
                      {
                        'nutrientNumber': '208',
                        'unitName': 'KCAL',
                        'value': 50,
                      },
                      {'nutrientNumber': '203', 'unitName': 'G', 'value': 1},
                    ],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        final food = (await source.search('juice')).single;
        expect(food.servingBasis, '240 ml');
        expect(food.caloriesKcalPer100g, isNull);
        expect(food.proteinGramsPer100g, isNull);
      },
    );

    test(
      'maps documented abridged nutrient number and amount fields',
      () async {
        final source = UsdaFoodSearchSource(
          apiKey: 'test-key',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'foods': [
                  {
                    'fdcId': 42,
                    'description': 'Cheese',
                    'dataType': 'SR Legacy',
                    'foodNutrients': [
                      {'number': 208, 'amount': 403, 'unitName': 'KCAL'},
                      {'number': 203, 'amount': 24.9, 'unitName': 'G'},
                    ],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        final food = (await source.search('cheese')).single;
        expect(food.caloriesKcalPer100g, 403);
        expect(food.proteinGramsPer100g, 24.9);
      },
    );

    test('maps FDC search results and passes configured API key', () async {
      final client = MockClient((request) async {
        expect(request.url.host, 'api.nal.usda.gov');
        expect(request.url.path, '/fdc/v1/foods/search');
        expect(request.url.queryParameters['query'], 'banana');
        expect(request.url.queryParameters['api_key'], 'test-key');
        return http.Response(
          jsonEncode({
            'foods': [
              {
                'fdcId': 42,
                'description': 'Bananas, raw',
                'dataType': 'SR Legacy',
                'brandOwner': 'USDA',
                'servingSize': 118,
                'servingSizeUnit': 'g',
                'foodNutrients': [
                  {'nutrientNumber': '208', 'value': 89, 'unitName': 'KCAL'},
                  {'nutrientNumber': '203', 'value': 1.09, 'unitName': 'G'},
                  {'nutrientNumber': '204', 'value': 0.33, 'unitName': 'G'},
                  {'nutrientNumber': '205', 'value': 22.84, 'unitName': 'G'},
                  {'nutrientNumber': '291', 'value': 2.6, 'unitName': 'G'},
                ],
              },
            ],
          }),
          200,
        );
      });
      final source = UsdaFoodSearchSource(client: client, apiKey: 'test-key');
      final foods = await source.search('banana');
      expect(foods, hasLength(1));
      expect(foods.single.source, 'usda_fdc');
      expect(foods.single.id, '42');
      expect(foods.single.name, 'Bananas, raw');
      expect(foods.single.brand, 'USDA');
      expect(foods.single.servingBasis, '118 g');
      expect(foods.single.caloriesKcalPer100g, 89);
      expect(foods.single.proteinGramsPer100g, 1.09);
      expect(foods.single.fatGramsPer100g, 0.33);
      expect(foods.single.carbohydrateGramsPer100g, 22.84);
      expect(foods.single.fiberGramsPer100g, 2.6);
    });

    test('maps missing nutrients to null and skips invalid entries', () async {
      final source = UsdaFoodSearchSource(
        apiKey: 'test-key',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'foods': [
                {'fdcId': 1, 'description': 'Unknown', 'foodNutrients': []},
                {'description': 'no id', 'foodNutrients': []},
              ],
            }),
            200,
          ),
        ),
      );
      final foods = await source.search('x');
      expect(foods, hasLength(1));
      expect(foods.single.caloriesKcalPer100g, isNull);
      expect(foods.single.proteinGramsPer100g, isNull);
      expect(foods.single.fatGramsPer100g, isNull);
      expect(foods.single.carbohydrateGramsPer100g, isNull);
      expect(foods.single.fiberGramsPer100g, isNull);
    });

    test(
      'distinguishes HTTP, malformed response and network failures safely',
      () async {
        const secret = 'super-secret-key';
        final cases = <(http.Client, String)>[
          (
            MockClient((_) async => http.Response('invalid $secret', 401)),
            'key',
          ),
          (
            MockClient((_) async => http.Response('invalid $secret', 403)),
            'key',
          ),
          (MockClient((_) async => http.Response('rate $secret', 429)), 'rate'),
          (MockClient((_) async => http.Response('oops $secret', 503)), '503'),
          (
            MockClient((_) async => http.Response('{bad json}', 200)),
            'response',
          ),
          (
            MockClient((_) async => http.Response('{"foods":{}}', 200)),
            'response',
          ),
          (
            MockClient(
              (request) async =>
                  throw http.ClientException('offline $secret', request.url),
            ),
            'network',
          ),
        ];
        for (final (client, expected) in cases) {
          final source = UsdaFoodSearchSource(client: client, apiKey: secret);
          await expectLater(
            source.search('x'),
            throwsA(
              predicate((Object error) {
                final message = error.toString();
                expect(message.toLowerCase(), contains(expected));
                expect(message, isNot(contains(secret)));
                expect(message, isNot(contains('http')));
                return error is Exception;
              }),
            ),
          );
        }
        final empty = UsdaFoodSearchSource(
          client: MockClient((_) async => http.Response('{"foods":[]}', 200)),
          apiKey: secret,
        );
        expect(await empty.search('x'), isEmpty);
      },
    );

    test(
      'does not send a request when the API key is blank or malformed',
      () async {
        var requests = 0;
        for (final key in ['', '  ', 'bad key']) {
          final source = UsdaFoodSearchSource(
            client: MockClient((_) async {
              requests++;
              return http.Response('{}', 200);
            }),
            apiKey: key,
          );
          await expectLater(
            source.search('x'),
            throwsA(isA<FoodSearchException>()),
          );
        }
        expect(requests, 0);
      },
    );
  });
}

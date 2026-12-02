import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/features/food_search/food_search_sources.dart';

void main() {
  group('OpenFoodFactsFoodSearchSource', () {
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
      final bodies = [
        '{"products":[]}',
        '{bad json}',
        '{"products":[null,{}]}',
      ];
      for (final body in bodies) {
        final source = OpenFoodFactsFoodSearchSource(
          client: MockClient((_) async => http.Response(body, 200)),
        );
        expect(await source.search('x'), isEmpty);
      }
    });

    test('returns empty for HTTP failures and client errors', () async {
      final sources = [
        OpenFoodFactsFoodSearchSource(
          client: MockClient((_) async => http.Response('nope', 503)),
        ),
        OpenFoodFactsFoodSearchSource(
          client: MockClient(
            (_) async => throw http.ClientException('offline'),
          ),
        ),
      ];
      for (final source in sources) {
        expect(await source.search('x'), isEmpty);
      }
    });
  });

  group('UsdaFoodSearchSource', () {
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
      'returns empty for empty, invalid, HTTP failure, and client errors',
      () async {
        final clients = [
          MockClient((_) async => http.Response('{"foods":[]}', 200)),
          MockClient((_) async => http.Response('{bad json}', 200)),
          MockClient((_) async => http.Response('nope', 403)),
          MockClient((_) async => throw http.ClientException('offline')),
        ];
        for (final client in clients) {
          final source = UsdaFoodSearchSource(
            client: client,
            apiKey: 'test-key',
          );
          expect(await source.search('x'), isEmpty);
        }
      },
    );
  });
}

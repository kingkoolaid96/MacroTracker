import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:macro_tracker/app.dart';
import 'package:macro_tracker/core/data/local_macro_store.dart';
import 'package:macro_tracker/features/food_search/food_sources_factory.dart';
import 'package:macro_tracker/features/weight/data/weight_entry_store.dart';

class _MemoryBox implements Box<String> {
  final Map<dynamic, String> items = {};
  @override
  String? get(dynamic key, {String? defaultValue}) =>
      items[key] ?? defaultValue;
  @override
  Future<void> put(dynamic key, String value) async => items[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'real app route logs foods through signed-in OFF and personal-key USDA',
    (tester) async {
      const cookie = 'session=user_id&tester&user_session&fake-session';
      var offSearches = 0;
      var usdaSearches = 0;
      final client = MockClient((request) async {
        if (request.url.host == 'world.openfoodfacts.org') {
          if (request.url.path == '/cgi/session.pl' &&
              request.method == 'POST') {
            return http.Response(
              '',
              200,
              headers: {'set-cookie': '$cookie; Path=/'},
            );
          }
          if (request.url.path == '/cgi/session.pl') {
            expect(request.headers['cookie'], cookie);
            return http.Response('{"user_id":"tester"}', 200);
          }
          if (request.url.path == '/cgi/search.pl') {
            offSearches++;
            expect(request.headers['cookie'], cookie);
            return http.Response(
              jsonEncode({
                'products': [
                  {
                    'code': 'empty',
                    'product_name': 'Empty OFF',
                    'nutriments': {},
                  },
                  {
                    'code': '123',
                    'product_name': 'Oats test',
                    'nutriments': {'energy-kcal_100g': 110},
                  },
                ],
              }),
              200,
            );
          }
        }
        if (request.url.host == 'api.nal.usda.gov') {
          usdaSearches++;
          expect(request.headers['cookie'], isNull);
          expect(request.url.queryParameters['api_key'], 'test-personal-key');
          return http.Response(
            jsonEncode({
              'foods': [
                {'fdcId': 43, 'description': 'Empty USDA', 'foodNutrients': []},
                {
                  'fdcId': 42,
                  'description': 'Banana test',
                  'dataType': 'Foundation',
                  'foodNutrients': [
                    {'nutrientNumber': '208', 'value': 89, 'unitName': 'KCAL'},
                  ],
                },
              ],
            }),
            200,
          );
        }
        throw StateError('Unexpected destination ${request.url.host}');
      });
      final sources = await createFoodSourcesController(
        client: client,
        secureStorage: const FlutterSecureStorage(),
      );
      final macroStore = LocalMacroStore(_MemoryBox());
      await tester.pumpWidget(
        MacroTrackerApp(
          macroStore: macroStore,
          weightStore: WeightEntryStore(_MemoryBox()),
          searchSources: const [],
          foodSourcesController: sources,
        ),
      );
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage food sources'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Username'),
        'tester',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'fake-password',
      );
      await tester.pump();
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Signed in as tester'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'USDA API key'),
        'test-personal-key',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Save key'));
      await tester.tap(find.text('Save key'));
      await tester.pumpAndSettle();
      expect(find.text('Key saved'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'oats',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.text('Oats test'), findsOneWidget);
      expect(find.text('Empty OFF'), findsNothing);
      await tester.tap(find.text('Oats test'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Oats test'), findsOneWidget);
      expect(find.text('Back to results'), findsNothing);
      expect(offSearches, 1);
      await tester.tap(find.text('Oats test'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Log food'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('food-basis')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nutrition values per 100 g').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries().single.nutrition.calories, 110);
      await tester.ensureVisible(find.byKey(const Key('home-food-log-add')));
      await tester.tap(find.byKey(const Key('home-food-log-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('source-usda')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('food-search-query')),
        'banana',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.text('Banana test'), findsOneWidget);
      expect(find.text('Empty USDA'), findsNothing);
      await tester.tap(find.text('Banana test'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Banana test'), findsOneWidget);
      expect(find.text('Back to results'), findsNothing);
      expect(usdaSearches, 1);
      await tester.tap(find.text('Banana test'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log food'));
      await tester.pumpAndSettle();
      expect(macroStore.listFoodEntries(), hasLength(2));
      expect(macroStore.listFoodEntries().last.nutrition.calories, 89);
      expect(offSearches, 1);
      expect(usdaSearches, 1);
    },
  );
}

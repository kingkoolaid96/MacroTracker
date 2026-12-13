import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'device_food_source_credentials.dart';
import 'food_search_sources.dart';
import 'food_sources_controller.dart';
import 'open_food_facts_auth.dart';
import 'usda_key_store.dart';

/// Creates the production source controller without placing credentials in Hive.
Future<FoodSourcesController> createFoodSourcesController({
  required http.Client client,
  required FlutterSecureStorage secureStorage,
}) async {
  final credentials = DeviceFoodSourceCredentials(
    auth: OpenFoodFactsAuth(client: client),
    keys: UsdaKeyStore(secureStorage),
  );
  final controller = FoodSourcesController(
    credentials: credentials,
    offSource: OpenFoodFactsFoodSearchSource(
      client: client,
      sessionCookie: () => credentials.currentOffSession?.cookie,
    ),
    usdaSource: (key) => UsdaFoodSearchSource(client: client, apiKey: key),
  );
  await controller.initialize();
  return controller;
}

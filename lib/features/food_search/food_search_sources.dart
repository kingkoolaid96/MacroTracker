import 'dart:convert';

import 'package:http/http.dart' as http;

const _foodRequestTimeout = Duration(seconds: 15);

/// Dimension of the 100-unit reference for normalized nutrient values.
enum FoodNutritionBasis { per100g, per100ml, unknown }

/// Nutrient values are normalized to 100 units of [nutritionBasis].
///
/// The legacy Per100g names are retained for compatibility. Values are per
/// 100 mL if the basis is per100ml, and have an unknown dimension if unknown.
/// Do not scale unknown values until the user selects the reference dimension.
class FoodSearchResult {
  const FoodSearchResult({
    required this.source,
    required this.id,
    required this.name,
    this.brand,
    this.servingBasis,
    this.nutritionBasis = FoodNutritionBasis.per100g,
    this.caloriesKcalPer100g,
    this.proteinGramsPer100g,
    this.fatGramsPer100g,
    this.carbohydrateGramsPer100g,
    this.fiberGramsPer100g,
  });

  final String source;
  final String id;
  final String name;
  final String? brand;
  final String? servingBasis;
  final FoodNutritionBasis nutritionBasis;
  final double? caloriesKcalPer100g;
  final double? proteinGramsPer100g;
  final double? fatGramsPer100g;
  final double? carbohydrateGramsPer100g;
  final double? fiberGramsPer100g;

  /// Whether any reported nutrient is finite and non-negative, including zero.
  bool get hasUsableNutrition =>
      _validNutrient(caloriesKcalPer100g) != null ||
      _validNutrient(proteinGramsPer100g) != null ||
      _validNutrient(fatGramsPer100g) != null ||
      _validNutrient(carbohydrateGramsPer100g) != null ||
      _validNutrient(fiberGramsPer100g) != null;

  /// Copies this result, replacing invalid nutrient values with null.
  FoodSearchResult sanitized() => FoodSearchResult(
    source: source,
    id: id,
    name: name,
    brand: brand,
    servingBasis: servingBasis,
    nutritionBasis: nutritionBasis,
    caloriesKcalPer100g: _validNutrient(caloriesKcalPer100g),
    proteinGramsPer100g: _validNutrient(proteinGramsPer100g),
    fatGramsPer100g: _validNutrient(fatGramsPer100g),
    carbohydrateGramsPer100g: _validNutrient(carbohydrateGramsPer100g),
    fiberGramsPer100g: _validNutrient(fiberGramsPer100g),
  );
}

/// Injectable text-search contract for food data providers.
abstract interface class FoodSearchSource {
  Future<List<FoodSearchResult>> search(String query);
}

/// Searches Open Food Facts using its public text-search endpoint.
class OpenFoodFactsFoodSearchSource implements FoodSearchSource {
  static const defaultUserAgent =
      'MacroTracker/0.1 (https://github.com/kingkoolaid96/MacroTracker)';

  OpenFoodFactsFoodSearchSource({
    required this.client,
    this.userAgent = defaultUserAgent,
    this.sessionCookie,
  });

  final http.Client client;
  final String userAgent;

  /// Supplying a callback requires a live session and uses only the trusted host.
  final String? Function()? sessionCookie;

  @override
  Future<List<FoodSearchResult>> search(String query) async {
    if (sessionCookie != null) {
      final cookie = sessionCookie!();
      if (cookie == null || cookie.isEmpty) {
        throw const FoodSearchException('Sign in to Open Food Facts first.');
      }
      try {
        return await _searchClassic(query, cookie: cookie);
      } on _OffAccessRejected {
        throw const FoodSearchException(
          'Open Food Facts rejected access. Please sign in again.',
        );
      } catch (_) {
        throw const FoodSearchException('Open Food Facts search failed.');
      }
    }
    final primaryResults = await _searchSearchALicious(query);
    if (primaryResults != null) return primaryResults;
    try {
      return await _searchClassic(query);
    } catch (_) {
      throw const FoodSearchException('Open Food Facts search failed.');
    }
  }

  Future<List<FoodSearchResult>?> _searchSearchALicious(String query) async {
    try {
      final uri = Uri.https('search.openfoodfacts.org', '/search', {
        'q': query,
        'fields': 'code,product_name,brands,nutriments,serving_size',
        'page_size': '20',
        'page': '1',
        'langs': 'en',
      });
      final response = await client
          .get(uri, headers: {'User-Agent': userAgent})
          .timeout(_foodRequestTimeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final hits = decoded['hits'];
      if (hits is! List) return null;
      return hits
          .whereType<Map<String, dynamic>>()
          .map(_mapProduct)
          .whereType<FoodSearchResult>()
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<List<FoodSearchResult>> _searchClassic(
    String query, {
    String? cookie,
  }) async {
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
      'search_terms': query,
      'search_simple': '1',
      'action': 'process',
      'json': '1',
    });
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['User-Agent'] = userAgent;
    if (cookie != null) request.headers['Cookie'] = cookie;
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_foodRequestTimeout);
    if (cookie != null &&
        (response.statusCode == 401 || response.statusCode == 403)) {
      throw const _OffAccessRejected();
    }
    if (response.statusCode != 200) throw StateError('Search failed.');
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) throw StateError('Invalid response.');
    final products = decoded['products'];
    if (products is! List) throw StateError('Invalid response.');
    return products
        .whereType<Map<String, dynamic>>()
        .map(_mapProduct)
        .whereType<FoodSearchResult>()
        .toList(growable: false);
  }

  FoodSearchResult? _mapProduct(Map<String, dynamic> product) {
    final id = _text(product['code']);
    final name = _text(product['product_name']);
    if (id == null || name == null) return null;
    final nutrients = product['nutriments'];
    final nutrition = nutrients is Map<String, dynamic>
        ? nutrients
        : const <String, dynamic>{};
    final energyKj =
        _validNutrient(_number(nutrition['energy-kj_100g'])) ??
        _validNutrient(_number(nutrition['energy_100g']));
    final energyKcal =
        _validNutrient(_number(nutrition['energy-kcal_100g'])) ??
        (energyKj == null ? null : energyKj / 4.184);
    return FoodSearchResult(
      source: 'open_food_facts',
      // OFF's legacy _100g fields can instead be per 100 mL. Neither the
      // package entry's nutrition_data_per nor serving size resolves that.
      nutritionBasis: FoodNutritionBasis.unknown,
      id: id,
      name: name,
      brand: _text(product['brands']),
      servingBasis: _text(product['serving_size']),
      caloriesKcalPer100g: energyKcal,
      proteinGramsPer100g: _number(nutrition['proteins_100g']),
      fatGramsPer100g: _number(nutrition['fat_100g']),
      carbohydrateGramsPer100g: _number(nutrition['carbohydrates_100g']),
      fiberGramsPer100g: _number(nutrition['fiber_100g']),
    );
  }
}

class _OffAccessRejected implements Exception {
  const _OffAccessRejected();
}

/// A safe, user-facing provider failure that never includes request secrets.
class FoodSearchException implements Exception {
  const FoodSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Searches USDA FoodData Central. Supply an API key provided by the caller.
class UsdaFoodSearchSource implements FoodSearchSource {
  UsdaFoodSearchSource({required this.client, required this.apiKey});

  final http.Client client;
  final String apiKey;

  @override
  Future<List<FoodSearchResult>> search(String query) async {
    if (apiKey.trim().isEmpty || RegExp(r'\s').hasMatch(apiKey)) {
      throw const FoodSearchException('Add a valid USDA API key to search.');
    }
    final uri = Uri.https('api.nal.usda.gov', '/fdc/v1/foods/search', {
      'query': query,
      'api_key': apiKey,
    });
    final http.Response response;
    try {
      response = await client.get(uri).timeout(_foodRequestTimeout);
    } catch (_) {
      throw const FoodSearchException(
        'USDA network error. Check your connection.',
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const FoodSearchException('USDA rejected the API key or access.');
    }
    if (response.statusCode == 429) {
      throw const FoodSearchException(
        'USDA rate limit reached. Try again later.',
      );
    }
    if (response.statusCode != 200) {
      throw FoodSearchException('USDA search failed (${response.statusCode}).');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw const FoodSearchException('USDA returned an invalid response.');
    }
    if (decoded is! Map<String, dynamic> || decoded['foods'] is! List) {
      throw const FoodSearchException('USDA returned an invalid response.');
    }
    final foods = decoded['foods'] as List;
    return foods
        .whereType<Map<String, dynamic>>()
        .map(_mapFood)
        .whereType<FoodSearchResult>()
        .toList(growable: false);
  }

  FoodSearchResult? _mapFood(Map<String, dynamic> food) {
    final id = _text(food['fdcId']);
    final name = _text(food['description']);
    if (id == null || name == null) return null;
    final nutrientList = food['foodNutrients'];
    final values = <String, double?>{};
    if (nutrientList is List) {
      for (final entry in nutrientList.whereType<Map<String, dynamic>>()) {
        final nutrientNumber =
            _text(entry['nutrientNumber'] ?? entry['number']) ??
            switch (_text(entry['nutrientId'])) {
              '1003' => '203',
              '1004' => '204',
              '1005' => '205',
              '1008' => '208',
              '1079' => '291',
              _ => null,
            };
        final value = _number(entry['value'] ?? entry['amount']);
        final unit = _text(entry['unitName'])?.toLowerCase();
        if (value == null || !value.isFinite || value < 0) continue;
        double? grams;
        if (unit == 'g') grams = value;
        if (unit == 'mg') grams = value / 1000;
        if (unit == 'ug' || unit == 'µg' || unit == 'mcg') {
          grams = value / 1000000;
        }
        switch (nutrientNumber) {
          case '208':
            if (unit == 'kcal') values['calories'] = value;
          case '268':
            if (unit == 'kj') {
              values.putIfAbsent('calories', () => value / 4.184);
            }
          case '203':
            if (grams != null) values['protein'] = grams;
          case '204':
            if (grams != null) values['fat'] = grams;
          case '205':
            if (grams != null) values['carbohydrate'] = grams;
          case '291':
            if (grams != null) values['fiber'] = grams;
        }
      }
    }
    final rawServingSize = _number(food['servingSize']);
    final servingSize =
        rawServingSize != null && rawServingSize.isFinite && rawServingSize > 0
        ? rawServingSize
        : null;
    final servingUnit = _text(food['servingSizeUnit']);
    // Branded nutrients can be per 100 mL; serving size is not a multiplier.
    // Preserve unknowns when the response cannot establish a gram basis.
    final dataType = _text(food['dataType'])?.toLowerCase();
    final hasGramBasis = switch (dataType) {
      'branded' => servingUnit?.toLowerCase() == 'g',
      'foundation' || 'sr legacy' || 'survey (fndds)' => true,
      _ => false,
    };
    if (!hasGramBasis) values.clear();
    final servingBasis = servingSize == null
        ? null
        : '${_formatNumber(servingSize)}${servingUnit == null ? '' : ' $servingUnit'}';
    return FoodSearchResult(
      source: 'usda_fdc',
      id: id,
      name: name,
      brand: _text(food['brandOwner']) ?? _text(food['brandName']),
      servingBasis: servingBasis,
      caloriesKcalPer100g: values['calories'],
      proteinGramsPer100g: values['protein'],
      fatGramsPer100g: values['fat'],
      carbohydrateGramsPer100g: values['carbohydrate'],
      fiberGramsPer100g: values['fiber'],
    );
  }
}

double? _validNutrient(double? value) =>
    value != null && value.isFinite && value >= 0 ? value : null;

String? _text(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double? _number(Object? value) {
  if (value is num) return value.toDouble();
  return value is String ? double.tryParse(value) : null;
}

String _formatNumber(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

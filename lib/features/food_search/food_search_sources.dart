import 'dart:convert';

import 'package:http/http.dart' as http;

/// A food result with nutrient values normalized to 100 g.
class FoodSearchResult {
  const FoodSearchResult({
    required this.source,
    required this.id,
    required this.name,
    this.brand,
    this.servingBasis,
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
  final double? caloriesKcalPer100g;
  final double? proteinGramsPer100g;
  final double? fatGramsPer100g;
  final double? carbohydrateGramsPer100g;
  final double? fiberGramsPer100g;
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
  });

  final http.Client client;
  final String userAgent;

  @override
  Future<List<FoodSearchResult>> search(String query) async {
    final primaryResults = await _searchSearchALicious(query);
    if (primaryResults != null) return primaryResults;
    try {
      return await _searchClassic(query);
    } catch (_) {
      return const [];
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
      final response = await client.get(
        uri,
        headers: {'User-Agent': userAgent},
      );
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

  Future<List<FoodSearchResult>> _searchClassic(String query) async {
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
      'search_terms': query,
      'search_simple': '1',
      'action': 'process',
      'json': '1',
    });
    final response = await client.get(uri, headers: {'User-Agent': userAgent});
    if (response.statusCode != 200) return const [];
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return const [];
    final products = decoded['products'];
    if (products is! List) return const [];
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
    final energyKj = _number(nutrition['energy_100g']);
    final energyKcal =
        _number(nutrition['energy-kcal_100g']) ??
        (energyKj == null ? null : energyKj / 4.184);
    return FoodSearchResult(
      source: 'open_food_facts',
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

/// Searches USDA FoodData Central. Supply an API key provided by the caller.
class UsdaFoodSearchSource implements FoodSearchSource {
  UsdaFoodSearchSource({required this.client, required this.apiKey});

  final http.Client client;
  final String apiKey;

  @override
  Future<List<FoodSearchResult>> search(String query) async {
    try {
      final uri = Uri.https('api.nal.usda.gov', '/fdc/v1/foods/search', {
        'query': query,
        'api_key': apiKey,
      });
      final response = await client.get(uri);
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return const [];
      final foods = decoded['foods'];
      if (foods is! List) return const [];
      return foods
          .whereType<Map<String, dynamic>>()
          .map(_mapFood)
          .whereType<FoodSearchResult>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  FoodSearchResult? _mapFood(Map<String, dynamic> food) {
    final id = _text(food['fdcId']);
    final name = _text(food['description']);
    if (id == null || name == null) return null;
    final nutrientList = food['foodNutrients'];
    final values = <String, double?>{};
    if (nutrientList is List) {
      for (final entry in nutrientList.whereType<Map<String, dynamic>>()) {
        final nutrientNumber = _text(entry['nutrientNumber']);
        final name =
            (_text(entry['nutrientName']) ?? _text(entry['name']) ?? '')
                .toLowerCase();
        final value = _number(entry['value']);
        if (value == null) continue;
        switch (nutrientNumber) {
          case '208':
            values['calories'] = value;
          case '268':
            values.putIfAbsent('calories', () => value * 0.239005736);
          case '203':
            values['protein'] = value;
          case '204':
            values['fat'] = value;
          case '205':
            values['carbohydrate'] = value;
          case '291':
            values['fiber'] = value;
          default:
            if (name.contains('energy') && values['calories'] == null) {
              values['calories'] =
                  _text(entry['unitName'])?.toLowerCase() == 'kj'
                  ? value * 0.239005736
                  : value;
            } else if (name.contains('protein')) {
              values['protein'] = value;
            } else if (name.contains('total lipid') || name == 'fat') {
              values['fat'] = value;
            } else if (name.contains('carbohydrate')) {
              values['carbohydrate'] = value;
            } else if (name.contains('fiber')) {
              values['fiber'] = value;
            }
        }
      }
    }
    final servingSize = _number(food['servingSize']);
    final servingUnit = _text(food['servingSizeUnit']);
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

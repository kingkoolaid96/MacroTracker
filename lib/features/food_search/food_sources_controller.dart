import 'package:flutter/foundation.dart';

import 'food_search_sources.dart';

/// Storage and account operations are separate from the public food sources.
abstract interface class FoodSourceCredentials {
  Future<String?> readUsdaKey();
  Future<void> saveUsdaKey(String value);
  Future<void> clearUsdaKey();
  Future<String> signInOff(String username, String password);
  Future<bool> validateOffSession();
  Future<void> signOutOff();
}

class FoodSourceAccessException implements Exception {
  const FoodSourceAccessException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Gates each remote source independently. Manual entries do not use it.
class FoodSourcesController extends ChangeNotifier {
  FoodSourcesController({
    required this.credentials,
    required this.offSource,
    required this.usdaSource,
  });

  final FoodSourceCredentials credentials;
  final FoodSearchSource offSource;
  final FoodSearchSource Function(String key) usdaSource;
  String? _offUsername;
  String? _usdaKey;
  bool _keyMayExist = false;
  bool _credentialStorageAvailable = true;
  int _offGeneration = 0;
  int _usdaGeneration = 0;
  Future<void> _usdaMutations = Future<void>.value();
  int _pendingUsdaMutations = 0;

  String? get offUsername => _offUsername;
  bool get hasUsdaKey => _usdaKey != null;
  bool get canRemoveUsdaKey => _usdaKey != null || _keyMayExist;
  bool get usdaKeyUncertain => _usdaKey == null && _keyMayExist;
  bool get credentialStorageAvailable => _credentialStorageAvailable;

  Future<void> initialize() async {
    if (_pendingUsdaMutations != 0) return;
    final generation = _usdaGeneration;
    try {
      final key = (await credentials.readUsdaKey().timeout(
        const Duration(seconds: 5),
      ))?.trim();
      if (generation != _usdaGeneration) return;
      _usdaKey = key == null || key.isEmpty ? null : key;
      _keyMayExist = _usdaKey != null;
      _credentialStorageAvailable = true;
    } catch (_) {
      if (generation != _usdaGeneration) return;
      _usdaKey = null;
      _keyMayExist = true;
      _credentialStorageAvailable = false;
    }
    notifyListeners();
  }

  Future<void> signInOff(String username, String password) async {
    if (username.trim().isEmpty || password.isEmpty) {
      throw const FoodSourceAccessException(
        'Enter your Open Food Facts username and password.',
      );
    }
    final generation = ++_offGeneration;
    _offUsername = null;
    notifyListeners();
    final user = await credentials.signInOff(username.trim(), password);
    if (_offGeneration != generation) return;
    _offUsername = user;
    notifyListeners();
  }

  Future<void> signOutOff() async {
    ++_offGeneration;
    _offUsername = null;
    notifyListeners();
    await credentials.signOutOff();
  }

  Future<void> saveUsdaKey(String value) async {
    final key = value.trim();
    if (key.isEmpty) {
      throw const FoodSourceAccessException('Enter a USDA API key.');
    }
    await _mutateUsdaKey(() => credentials.saveUsdaKey(key), key);
  }

  Future<void> clearUsdaKey() => _mutateUsdaKey(credentials.clearUsdaKey, null);

  Future<void> _mutateUsdaKey(Future<void> Function() mutation, String? key) {
    final generation = ++_usdaGeneration;
    _pendingUsdaMutations++;
    _usdaKey = null;
    _keyMayExist = true;
    final operation = _usdaMutations.then((_) async {
      try {
        await mutation();
        _credentialStorageAvailable = true;
        if (generation == _usdaGeneration) {
          _usdaKey = key;
          _keyMayExist = key != null;
        }
        notifyListeners();
      } catch (_) {
        _credentialStorageAvailable = false;
        _keyMayExist = true;
        notifyListeners();
        throw const FoodSourceAccessException(
          'USDA key storage is unavailable.',
        );
      } finally {
        _pendingUsdaMutations--;
      }
    });
    // Keep the queue alive after a failure, while reporting it to that caller.
    _usdaMutations = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    notifyListeners();
    return operation;
  }

  Future<List<FoodSearchResult>> searchOff(String query) async {
    final generation = _offGeneration;
    if (_offUsername == null) {
      throw const FoodSourceAccessException(
        'Sign in to Open Food Facts first.',
      );
    }
    final valid = await credentials.validateOffSession();
    if (generation != _offGeneration) {
      throw const FoodSourceAccessException(
        'Open Food Facts login changed. Please try again.',
      );
    }
    if (!valid) {
      _offUsername = null;
      ++_offGeneration;
      notifyListeners();
      throw const FoodSourceAccessException(
        'Open Food Facts session expired. Please sign in again.',
      );
    }
    final results = await offSource.search(query);
    if (generation != _offGeneration) {
      throw const FoodSourceAccessException(
        'Open Food Facts login changed. Please try again.',
      );
    }
    return results;
  }

  Future<List<FoodSearchResult>> searchUsda(String query) async {
    final key = _usdaKey;
    final generation = _usdaGeneration;
    if (key == null) {
      throw const FoodSourceAccessException('Add your USDA API key first.');
    }
    final results = await usdaSource(key).search(query);
    if (generation != _usdaGeneration) {
      throw const FoodSourceAccessException(
        'USDA key changed. Please try again.',
      );
    }
    return results;
  }
}

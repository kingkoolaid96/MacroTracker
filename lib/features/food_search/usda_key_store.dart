import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the user's USDA key separately from the unencrypted food diary.
class UsdaKeyStore {
  const UsdaKeyStore(this._storage);

  static const _key = 'usda_food_data_central_api_key';
  // Expando keeps web state attached to this session without changing the
  // existing const constructor or persisting anything in browser storage.
  static final Expando<String> _webKeys = Expando<String>();
  final FlutterSecureStorage _storage;

  AndroidOptions get _androidOptions =>
      _storage.aOptions.copyWith(resetOnError: false);

  Future<String?> read() async => kIsWeb
      ? _webKeys[this]
      : _storage.read(key: _key, aOptions: _androidOptions);

  Future<void> save(String value) async {
    final key = value.trim();
    if (key.isEmpty) throw ArgumentError('A USDA API key is required.');
    if (kIsWeb) {
      _webKeys[this] = key;
    } else {
      await _storage.write(key: _key, value: key, aOptions: _androidOptions);
    }
  }

  Future<void> clear() async {
    if (kIsWeb) {
      _webKeys[this] = null;
    } else {
      await _storage.delete(key: _key, aOptions: _androidOptions);
    }
  }
}

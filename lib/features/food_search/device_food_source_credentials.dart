import 'food_sources_controller.dart';
import 'open_food_facts_auth.dart';
import 'usda_key_store.dart';

/// Holds OFF's session only in memory and the USDA key in platform secure storage.
class DeviceFoodSourceCredentials implements FoodSourceCredentials {
  DeviceFoodSourceCredentials({required this.auth, required this.keys});

  final OpenFoodFactsAuth auth;
  final UsdaKeyStore keys;
  OpenFoodFactsSession? _session;
  int _generation = 0;

  /// The validated session currently held in memory, if any.
  OpenFoodFactsSession? get currentOffSession => _session;

  @override
  Future<String?> readUsdaKey() => keys.read();
  @override
  Future<void> saveUsdaKey(String value) => keys.save(value);
  @override
  Future<void> clearUsdaKey() => keys.clear();

  @override
  Future<String> signInOff(String username, String password) async {
    final generation = ++_generation;
    _session = null;
    final session = await auth.signIn(username: username, password: password);
    if (generation != _generation) {
      await auth.signOut(session);
      throw StateError('Sign-in was cancelled.');
    }
    final bool valid;
    try {
      valid = await auth.isSessionValid(session);
    } catch (_) {
      await auth.signOut(session);
      throw StateError('Open Food Facts sign-in failed.');
    }
    if (generation != _generation) {
      await auth.signOut(session);
      throw StateError('Sign-in was cancelled.');
    }
    if (!valid) {
      await auth.signOut(session);
      throw StateError('Open Food Facts sign-in failed.');
    }
    _session = session;
    return session.username;
  }

  @override
  Future<bool> validateOffSession() async {
    final session = _session;
    if (session == null) return false;
    final valid = await auth.isSessionValid(session);
    if (!identical(_session, session)) return false;
    if (!valid) _session = null;
    return valid;
  }

  @override
  Future<void> signOutOff() async {
    _generation++;
    final session = _session;
    _session = null;
    if (session != null) await auth.signOut(session);
  }
}

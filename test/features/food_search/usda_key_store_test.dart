import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:macro_tracker/features/food_search/usda_key_store.dart';

class _RecordingPlatform extends TestFlutterSecureStoragePlatform {
  _RecordingPlatform() : super({});
  final optionsSeen = <Map<String, String>>[];

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) {
    optionsSeen.add(options);
    return super.read(key: key, options: options);
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) {
    optionsSeen.add(options);
    return super.write(key: key, value: value, options: options);
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) {
    optionsSeen.add(options);
    return super.delete(key: key, options: options);
  }
}

class _NeverStorage implements FlutterSecureStorage {
  int calls = 0;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw StateError('Web must not access persistent storage');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('Android storage never silently resets on errors', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final platform = _RecordingPlatform();
    FlutterSecureStoragePlatform.instance = platform;
    final store = UsdaKeyStore(const FlutterSecureStorage());
    await store.read();
    await store.save('android-test-key');
    await store.clear();
    expect(platform.optionsSeen, hasLength(3));
    for (final options in platform.optionsSeen) {
      expect(options['resetOnError'], 'false');
      expect(options['storageCipherAlgorithm'], 'AES_GCM_NoPadding');
    }
  }, skip: kIsWeb);

  test('web key is session-only and never invokes storage', () async {
    final storage = _NeverStorage();
    final session = UsdaKeyStore(storage);
    expect(await session.read(), isNull);
    await session.save('  browser-test-key  ');
    expect(await session.read(), 'browser-test-key');
    final restarted = UsdaKeyStore(storage);
    expect(await restarted.read(), isNull);
    await session.clear();
    expect(await session.read(), isNull);
    expect(storage.calls, 0);
  }, skip: !kIsWeb);

  test(
    'user key is saved, survives a new store instance, changed and removed',
    () async {
      final first = UsdaKeyStore(const FlutterSecureStorage());
      expect(await first.read(), isNull);
      await first.save('  first-test-key  ');
      final reopened = UsdaKeyStore(const FlutterSecureStorage());
      expect(await reopened.read(), 'first-test-key');
      await reopened.save('second-test-key');
      expect(await first.read(), 'second-test-key');
      await reopened.clear();
      expect(await first.read(), isNull);
    },
    skip: kIsWeb,
  );

  test('blank key is rejected rather than silently stored', () async {
    final store = UsdaKeyStore(const FlutterSecureStorage());
    await expectLater(store.save('  '), throwsArgumentError);
    expect(await store.read(), isNull);
  });
}

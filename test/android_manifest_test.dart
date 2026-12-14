import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bootstrap build advances beyond the previously distributed build', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*[^+\s]+\+(\d+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(version, isNotNull);
    expect(int.parse(version!.group(1)!), greaterThan(1));
  });

  test('Android launcher displays the app name as Macro Tracker', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('android:label="Macro Tracker"'));
  });

  test(
    'main Android manifest grants network access for release food searches',
    () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android.permission.INTERNET'));
    },
  );

  test(
    'secure preferences are excluded from backup without excluding diary data',
    () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('@xml/backup_rules'));
      expect(manifest, contains('@xml/data_extraction_rules'));
      for (final file in [
        'android/app/src/main/res/xml/backup_rules.xml',
        'android/app/src/main/res/xml/data_extraction_rules.xml',
      ]) {
        final rules = File(file).readAsStringSync();
        expect(rules, contains('FlutterSecureStorage.xml'));
        expect(rules, contains('FlutterSecureKeyStorage.xml'));
      }
      expect(manifest, isNot(contains('android:allowBackup="false"')));
    },
  );
}

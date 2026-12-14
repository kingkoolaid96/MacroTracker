import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

Future<(int, int, Uint8List)> _pixels(String path) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  final image = (await codec.getNextFrame()).image;
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final result = (image.width, image.height, bytes.buffer.asUint8List());
  image.dispose();
  codec.dispose();
  return result;
}

Future<ui.Image> _decode(String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  return frame.image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const res = 'android/app/src/main/res';
  test(
    'Android launcher icons use the supplied artwork at each density',
    () async {
      expect(File('assets/branding/app-icon-source.png').existsSync(), isTrue);
      const sizes = {
        'mdpi': 48,
        'hdpi': 72,
        'xhdpi': 96,
        'xxhdpi': 144,
        'xxxhdpi': 192,
      };
      for (final entry in sizes.entries) {
        final image = await _decode(
          'android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png',
        );
        expect(image.width, entry.value, reason: entry.key);
        expect(image.height, entry.value, reason: entry.key);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        List<int> pixel(double x, double y) {
          final index =
              ((image.height * y).floor() * image.width +
                  (image.width * x).floor()) *
              4;
          return bytes.buffer.asUint8List(index, 4);
        }

        final yellow = pixel(.5, .3);
        final green = pixel(.5, .72);
        expect(yellow[0], greaterThan(180), reason: entry.key);
        expect(yellow[1], greaterThan(100), reason: entry.key);
        expect(yellow[2], lessThan(100), reason: entry.key);
        expect(green[1], greaterThan(green[0] * 2), reason: entry.key);
        expect(green[1], greaterThan(green[2] * 2), reason: entry.key);
        expect(pixel(0, 0)[3], lessThan(40), reason: entry.key);
        image.dispose();
      }
    },
  );

  test('launcher resolves to adaptive blue background and safe logo', () async {
    final manifest = await File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsString();
    expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
    final adaptiveFile = File('$res/mipmap-anydpi-v26/ic_launcher.xml');
    expect(
      adaptiveFile.existsSync(),
      isTrue,
      reason: 'Android 8+ must not wrap a legacy bitmap in a white tile',
    );
    final adaptive = await adaptiveFile.readAsString();
    expect(adaptive, contains('<adaptive-icon'));
    expect(adaptive, contains('@drawable/ic_launcher_background'));
    expect(adaptive, contains('@mipmap/ic_launcher_foreground'));
    final background = await File(
      '$res/drawable/ic_launcher_background.xml',
    ).readAsString();
    expect(background, contains('#00AEEF'));
    expect(background, isNot(contains('#FFFFFF')));

    const sizes = {
      'mdpi': 108,
      'hdpi': 162,
      'xhdpi': 216,
      'xxhdpi': 324,
      'xxxhdpi': 432,
    };
    for (final entry in sizes.entries) {
      final (w, h, data) = await _pixels(
        '$res/mipmap-${entry.key}/ic_launcher_foreground.png',
      );
      expect((w, h), (entry.value, entry.value));
      var white = 0, green = 0, yellow = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final r = data[i], g = data[i + 1], b = data[i + 2], a = data[i + 3];
          final dx = (x + .5 - w / 2) / w;
          final dy = (y + .5 - h / 2) / h;
          if (dx * dx + dy * dy > (33 / 108) * (33 / 108)) {
            expect(
              a,
              0,
              reason:
                  '${entry.key} artwork extends beyond the 66dp safe circle',
            );
          }
          if (a > 200 && r > 210 && g > 210 && b > 195) white++;
          if (a > 200 && g > r * 1.1 && g > b * 1.1) green++;
          if (a > 200 && r > 180 && g > 100 && b < 100) yellow++;
        }
      }
      expect(
        white,
        greaterThan(w * h ~/ 30),
        reason: 'retain the white medallion',
      );
      expect(green, greaterThan(w * h ~/ 100), reason: 'retain plant and bowl');
      expect(yellow, greaterThan(w * h ~/ 200), reason: 'retain sun');
    }
  });

  test('foreground retains the approved source artwork', () async {
    final (sw, sh, source) = await _pixels(
      'assets/branding/app-icon-source.png',
    );
    expect((sw, sh), (1234, 1274));
    final (w, h, foreground) = await _pixels(
      '$res/mipmap-xxxhdpi/ic_launcher_foreground.png',
    );
    expect((w, h), (432, 432));
    // Compare distinct, interior sun, leaf, bowl and medallion pixels with the
    // corresponding locations in the original. Only scale/antialias is allowed.
    const samples = [
      (617, 260),
      (617, 430),
      (450, 700),
      (617, 950),
      (350, 530),
    ];
    for (final (x, y) in samples) {
      final fx = (w / 2 + (x - 617) * 248 / 1024).floor();
      final fy = (h / 2 + (y - 626) * 248 / 1024).floor();
      final si = (y * sw + x) * 4;
      final fi = (fy * w + fx) * 4;
      expect(foreground[fi + 3], greaterThan(245));
      for (var c = 0; c < 3; c++) {
        expect(
          (foreground[fi + c] - source[si + c]).abs(),
          lessThan(40),
          reason: 'source sample ($x, $y), channel $c',
        );
      }
    }
  });
}

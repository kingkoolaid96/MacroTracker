import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _decode(String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  return frame.image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
}

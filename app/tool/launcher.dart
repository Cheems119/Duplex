// Run with flutter test tool/launcher.dart to refresh legacy Android icons.
// Windows uses the supplied multi-resolution ICO directly.
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('render legacy Android launcher icons', () async {
    final source = File('assets/branding/iperf3-09-icon.png').readAsBytesSync();
    final codec = await instantiateImageCodec(source);
    addTearDown(codec.dispose);
    final original = (await codec.getNextFrame()).image;
    addTearDown(original.dispose);
    expect(original.width, original.height);

    const sizes = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };
    for (final MapEntry(key: density, value: size) in sizes.entries) {
      final recorder = PictureRecorder();
      Canvas(recorder).drawImageRect(
        original,
        Rect.fromLTWH(
          0,
          0,
          original.width.toDouble(),
          original.height.toDouble(),
        ),
        Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final icon = await picture.toImage(size, size);
      picture.dispose();
      final png = await icon.toByteData(format: ImageByteFormat.png);
      icon.dispose();
      File(
        'android/app/src/main/res/mipmap-$density/ic_launcher.png',
      ).writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}

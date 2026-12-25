import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_money/data/aurora_wallpaper.dart';
import 'package:simple_money/state/appearance_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'web wallpaper uses local bytes, reopens, validates and removes',
    () async {
      if (!kIsWeb) return;
      SharedPreferences.setMockInitialValues({});
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 40, 24),
        Paint()..color = Colors.blue,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(40, 24);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      image.dispose();
      picture.dispose();
      final first = await AuroraWallpaper.saveBytes(png.buffer.asUint8List());
      final settings = AppearanceController();
      await settings.setWallpaper(first);
      await settings.setWallpaperDim(.6);
      final restored = AppearanceController();
      await restored.restore();
      expect(restored.wallpaperPath, first);
      expect(restored.wallpaperDim, closeTo(.6, .001));
      expect(AuroraWallpaper.wallpaperImage(first), isA<MemoryImage>());
      await expectLater(
        AuroraWallpaper.saveBytes(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      final second = await AuroraWallpaper.saveBytes(png.buffer.asUint8List());
      await AuroraWallpaper.tidy(keep: second);
      final prefs = await SharedPreferences.getInstance();
      expect(AuroraWallpaper.exists(first, prefs), isFalse);
      expect(AuroraWallpaper.exists(second, prefs), isTrue);
      settings.dispose();
      restored.dispose();
    },
  );
}

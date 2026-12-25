import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'wallpaper_normalize_stub.dart'
    if (dart.library.js_interop) 'wallpaper_normalize_web.dart';

/// The picture behind the Aurora style: one image the user chose, copied
/// into the app's own storage so it stays even if the original moves.
class AuroraWallpaper {
  /// Where the copy goes; tests point it at a temporary folder.
  @visibleForTesting
  static Future<Directory> Function() directory =
      getApplicationSupportDirectory;

  static const _webPrefix = 'web-wallpaper:';
  static final _webImages = <String, Uint8List>{};
  static const maxWebBytes = 1500000;

  static bool exists(String path, SharedPreferences prefs) {
    if (!kIsWeb) return File(path).existsSync();
    if (!path.startsWith(_webPrefix)) return false;
    try {
      final value = prefs.getString(path);
      if (value == null || value.length > maxWebBytes * 2) return false;
      _webImages[path] ??= base64Decode(value);
      return _webImages[path]!.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static ImageProvider wallpaperImage(String path) => kIsWeb
      ? MemoryImage(_webImages[path] ?? Uint8List(0))
      : FileImage(File(path));

  static Future<void> delete(String path) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      if (path.startsWith(_webPrefix)) {
        await prefs.remove(path);
        _webImages.remove(path);
      }
    } else {
      await File(path).delete();
    }
  }

  static Future<Uint8List> normalize(Uint8List data) async {
    if (data.isEmpty || data.length > 20 * 1024 * 1024) {
      throw const FormatException('Image too large');
    }
    bool starts(List<int> signature) =>
        data.length >= signature.length &&
        List.generate(
          signature.length,
          (i) => data[i] == signature[i],
        ).every((v) => v);
    if (!starts([255, 216, 255]) &&
        !starts([137, 80, 78, 71, 13, 10, 26, 10]) &&
        !(starts([82, 73, 70, 70]) &&
            data.length >= 12 &&
            String.fromCharCodes(data.sublist(8, 12)) == 'WEBP')) {
      throw const FormatException('Unsupported image');
    }
    if (kIsWeb) return normalizeBrowserWallpaper(data, maxWebBytes);
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    ui.ImageDescriptor? descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width <= 0 ||
          descriptor.height <= 0 ||
          descriptor.width * descriptor.height > 40000000) {
        throw const FormatException('Image dimensions too large');
      }
      for (final limit in [1600, 1200, 900, 650]) {
        final ratio =
            (limit /
                    (descriptor.width > descriptor.height
                        ? descriptor.width
                        : descriptor.height))
                .clamp(0.0, 1.0);
        final codec = await descriptor.instantiateCodec(
          targetWidth: (descriptor.width * ratio)
              .round()
              .clamp(1, limit)
              .toInt(),
          targetHeight: (descriptor.height * ratio)
              .round()
              .clamp(1, limit)
              .toInt(),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final png = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (png != null && png.lengthInBytes <= maxWebBytes) {
              return png.buffer.asUint8List(
                png.offsetInBytes,
                png.lengthInBytes,
              );
            }
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      }
      throw const FormatException('Image could not be reduced');
    } finally {
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<String> saveBytes(Uint8List data) async {
    final bytes = await normalize(data);
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      final key = '$_webPrefix${DateTime.now().microsecondsSinceEpoch}';
      if (!await prefs.setString(key, base64Encode(bytes))) {
        throw StateError('Browser storage is full');
      }
      _webImages[key] = bytes;
      return key;
    }
    final folder = Directory('${(await directory()).path}/wallpaper');
    await folder.create(recursive: true);
    final file = File(
      '${folder.path}/aurora_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static Future<Uint8List> readBytes(String path) async {
    if (!kIsWeb) return File(path).readAsBytes();
    final prefs = await SharedPreferences.getInstance();
    if (!exists(path, prefs)) throw StateError('Wallpaper unavailable');
    return _webImages[path]!;
  }

  /// Lets the user pick a picture and returns where its copy is saved, or
  /// null when they back out. [pick] stands in for the system picker.
  static Future<String?> choose({Future<String?> Function()? pick}) async {
    if (kIsWeb) {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      final file = result?.firstOrNull;
      if (file == null) return null;
      if (await file.length() > 20 * 1024 * 1024) {
        throw const FormatException('Image too large');
      }
      return saveBytes(await file.readAsBytes());
    }
    final source = await (pick ?? _pick)();
    if (source == null) return null;
    final folder = Directory('${(await directory()).path}/wallpaper');
    await folder.create(recursive: true);
    // A new name each time, so a picture already on screen is never served
    // from the image cache after it was replaced.
    final saved = File(
      '${folder.path}/aurora_${DateTime.now().microsecondsSinceEpoch}'
      '${_extension(source)}',
    );
    await File(source).copy(saved.path);
    return saved.path;
  }

  /// Deletes every saved picture except [keep].
  static Future<void> tidy({String? keep}) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      for (final key
          in prefs
              .getKeys()
              .where((k) => k.startsWith(_webPrefix) && k != keep)
              .toList()) {
        await prefs.remove(key);
        _webImages.remove(key);
      }
      return;
    }
    final folder = Directory('${(await directory()).path}/wallpaper');
    if (!await folder.exists()) return;
    await for (final entry in folder.list()) {
      if (entry is File && _same(entry.path, keep) == false) {
        try {
          await entry.delete();
        } catch (_) {}
      }
    }
  }

  static bool _same(String a, String? b) =>
      b != null && a.replaceAll(r'\', '/') == b.replaceAll(r'\', '/');

  static Future<String?> _pick() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    return files.firstOrNull?.path;
  }

  static String _extension(String path) {
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot).toLowerCase();
    return const {'.jpg', '.jpeg', '.png', '.webp'}.contains(ext)
        ? ext
        : '.jpg';
  }
}

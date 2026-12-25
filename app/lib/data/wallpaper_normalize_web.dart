import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:web/web.dart' as web;

/// Use the browser image decoder and detached 2D canvas, not flutter engine
/// image descriptors or Image.toByteData (these differ across web renderers).
/// Input signatures are checked by the caller; decoder header dimensions are
/// independently bounded before the browser allocates the decoded image.
Future<Uint8List> normalizeBrowserWallpaper(
  Uint8List data,
  int maxBytes,
) async {
  final decoder = img.findDecoderForData(data);
  final info = decoder?.startDecode(data);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.width * info.height > 40000000) {
    throw const FormatException('Invalid or oversized picture.');
  }
  final blob = web.Blob([data.toJS].toJS);
  web.ImageBitmap? bitmap;
  try {
    bitmap = await web.window.createImageBitmap(blob).toDart;
    if (bitmap.width <= 0 ||
        bitmap.height <= 0 ||
        bitmap.width * bitmap.height > 40000000) {
      throw const FormatException('Invalid or oversized picture.');
    }
    for (final limit in [1600, 1200, 900, 650]) {
      final ratio =
          (limit /
                  (bitmap.width > bitmap.height ? bitmap.width : bitmap.height))
              .clamp(0.0, 1.0);
      final width = (bitmap.width * ratio).round().clamp(1, limit).toInt();
      final height = (bitmap.height * ratio).round().clamp(1, limit).toInt();
      final canvas = web.HTMLCanvasElement()
        ..width = width
        ..height = height;
      try {
        final context =
            canvas.getContext('2d') as web.CanvasRenderingContext2D?;
        if (context == null)
          throw StateError('Browser image canvas unavailable.');
        context.drawImage(bitmap, 0, 0, width, height);
        final result = Completer<web.Blob?>();
        canvas.toBlob(
          ((web.Blob? png) {
            result.complete(png);
          }).toJS,
          'image/png',
        );
        final encoded = await result.future.timeout(
          const Duration(seconds: 10),
        );
        if (encoded != null && encoded.size <= maxBytes && encoded.size > 0) {
          final bytes = (await encoded.arrayBuffer().toDart).toDart
              .asUint8List();
          return Uint8List.fromList(bytes);
        }
      } finally {
        canvas.width = 1;
        canvas.height = 1;
      }
    }
  } catch (error) {
    // Older/limited browsers may lack createImageBitmap or canvas encoding.
    // Keep the already validated source and use the same format decoder as
    // a bounded local fallback; never fetch or upload image contents.
    debugBrowserFailure(error);
  } finally {
    bitmap?.close();
  }
  if (info.width * info.height > 16000000) {
    throw const FormatException('Picture is too large for this browser.');
  }
  final decoded = decoder!.decodeFrame(0);
  if (decoded == null)
    throw const FormatException('Could not decode this picture.');
  for (final limit in [1600, 1200, 900, 650]) {
    final longest = decoded.width > decoded.height
        ? decoded.width
        : decoded.height;
    final ratio = (limit / longest).clamp(0.0, 1.0);
    final resized = ratio == 1
        ? decoded
        : img.copyResize(
            decoded,
            width: (decoded.width * ratio).round().clamp(1, limit).toInt(),
            height: (decoded.height * ratio).round().clamp(1, limit).toInt(),
            interpolation: img.Interpolation.average,
          );
    final png = img.encodePng(resized);
    if (png.length <= maxBytes) return png;
  }
  throw const FormatException(
    'Picture could not be reduced for browser storage.',
  );
}

void debugBrowserFailure(Object error) {
  // Only the exception class: no bytes, paths, URI, or file name.
  web.console.warn(
    'Wallpaper browser codec fallback: ${error.runtimeType}'.toJS,
  );
}

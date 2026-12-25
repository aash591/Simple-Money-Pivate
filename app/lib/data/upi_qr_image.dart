import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:qr/qr.dart';

/// Regenerate the original scan without validating or rewriting payment fields.
/// No surrounding photo or ledger content is included.
Future<Uint8List> generateUpiQrPng(String payload) =>
    _generateQrPng(QrPayload.fromString(payload));

/// Preserve non-text QR bytes rather than decoding/re-encoding lossily.
Future<Uint8List> generateUpiQrBytesPng(Uint8List payload) =>
    _generateQrPng(QrPayload.fromTypedData(payload));

Future<Uint8List> _generateQrPng(QrPayload payload) async {
  final QrCode qr;
  try {
    qr = QrCode(
      payload: payload,
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    );
  } on InputTooLongException {
    // Dense original codes can use low error correction. The regenerated
    // image is clean and has a full quiet zone, so low is a safe fallback.
    return _renderQr(
      QrCode(payload: payload, errorCorrectLevel: QrErrorCorrectLevel.low),
    );
  }
  return _renderQr(qr);
}

Future<Uint8List> _renderQr(QrCode qr) async {
  final code = QrImage(qr);
  const quiet = 4;
  final modules = code.moduleCount + quiet * 2;
  final scale = (1024 ~/ modules).clamp(4, 24);
  final size = modules * scale;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  final ink = ui.Paint()
    ..color = const ui.Color(0xff000000)
    ..isAntiAlias = false;
  for (var row = 0; row < code.moduleCount; row++) {
    for (var column = 0; column < code.moduleCount; column++) {
      if (code.isDark(row, column)) {
        canvas.drawRect(
          ui.Rect.fromLTWH(
            ((column + quiet) * scale).toDouble(),
            ((row + quiet) * scale).toDouble(),
            scale.toDouble(),
            scale.toDouble(),
          ),
          ink,
        );
      }
    }
  }
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(size, size);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        throw StateError('Could not create the payment QR image.');
      }
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

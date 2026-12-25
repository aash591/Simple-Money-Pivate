import 'dart:io';

/// Stream compressed rows: only a small image strip is resident at a time.
Sink<List<int>> debtPngCompressor(Sink<List<int>> output) =>
    ZLibCodec(level: 6).encoder.startChunkedConversion(output);

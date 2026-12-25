import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Browser fallback (the native path is streaming).
Sink<List<int>> debtPngCompressor(Sink<List<int>> output) =>
    _WebCompressor(output);

class _WebCompressor implements Sink<List<int>> {
  _WebCompressor(this.output);
  final Sink<List<int>> output;
  final _bytes = BytesBuilder(copy: false);
  @override
  void add(List<int> data) => _bytes.add(data);
  @override
  void close() {
    output.add(const ZLibEncoder().encodeBytes(_bytes.takeBytes()));
    output.close();
  }
}

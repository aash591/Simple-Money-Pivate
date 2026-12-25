import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../domain/account.dart';
import '../domain/debt.dart';
import 'debt_png_compressor_web.dart'
    if (dart.library.io) 'debt_png_compressor_io.dart';

/// A share-safe statement snapshot. Only the person's name, debt entries,
/// amounts, dates and notes are included; never phone or bank account details.
/// The image is independent of the app's wallpaper and theme.
class DebtHistoryImage {
  const DebtHistoryImage({
    required this.png,
    required this.width,
    required this.height,
  });
  final Uint8List png;
  final int width, height;
}

const _width = 720;
const _margin = 38.0;
const _content = _width - 2 * _margin;
const _paper = Color(0xFFFFFFFF);
const _ink = Color(0xFF202038);
const _muted = Color(0xFF66677D);
const _line = Color(0xFFE8E8EF);
const _panel = Color(0xFFF5F3FA);
const _purple = Color(0xFF7954D7);
const _owed = Color(0xFFA95418);
const _owe = Color(0xFFBF414C);
const _settled = Color(0xFF157D57);

TextPainter _text(
  String value,
  double size,
  double width, {
  Color color = _ink,
  FontWeight weight = FontWeight.w500,
  TextAlign align = TextAlign.left,
}) {
  return TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        fontFamily: 'Manrope',
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: 1.35,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      ),
    ),
    textDirection: ui.TextDirection.ltr,
    textAlign: align,
  )..layout(maxWidth: width);
}

void _paint(Canvas canvas, TextPainter text, double x, double y) {
  text.paint(canvas, Offset(x, y));
  text.dispose();
}

class _Block {
  _Block(this.picture, this.height);
  final ui.Picture picture;
  final int height;
}

_Block _block(double Function(Canvas) draw) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final height = draw(canvas).ceil();
  return _Block(recorder.endRecording(), math.max(1, height));
}

String _verb(DebtKind kind) => switch (kind) {
  DebtKind.lend => 'Lent',
  DebtKind.borrow => 'Borrowed',
  DebtKind.collect => 'Received repayment',
  DebtKind.repay => 'Paid back',
};

String _money(int value, int digits, String currency, bool multiple) =>
    '${formatAccountMoney(value.abs(), digits: digits, currency: currency)}${multiple && const {'INR', 'USD', 'EUR', 'GBP', 'JPY'}.contains(currency) ? ' $currency' : ''}';

/// Build a full-length image in bounded-height raster strips instead of taking
/// a screenshot of the scroll view. No entry is clipped or limited to what is
/// visible, and long PNGs do not require a single enormous GPU texture.
Future<DebtHistoryImage> renderDebtHistoryImage(
  PersonDebts debts, {
  required List<DebtEntry> entries,
  DateTime? asOf,
  bool includeNotes = true,
  bool includeBrandIcon = true,
}) => _renderDebtHistory(
  debts,
  entries: entries,
  asOf: asOf,
  includeNotes: includeNotes,
  includeBrandIcon: includeBrandIcon,
  encode: (blocks, height) async => DebtHistoryImage(
    png: await _encodeBlocks(blocks, height),
    width: _width,
    height: height,
  ),
);

/// Same statement artwork, embedded at original resolution in a proper PDF.
/// Long histories are paginated at entry boundaries, not squeezed or
/// resized into a giant bitmap. The PDF image streams use lossless Flate.
Future<Uint8List> renderDebtHistoryPdf(
  PersonDebts debts, {
  required List<DebtEntry> entries,
  DateTime? asOf,
  bool includeNotes = true,
  bool includeBrandIcon = true,
}) => _renderDebtHistory(
  debts,
  entries: entries,
  asOf: asOf,
  includeNotes: includeNotes,
  includeBrandIcon: includeBrandIcon,
  encode: (blocks, _) => _encodePdf(blocks),
);

Future<T> _renderDebtHistory<T>(
  PersonDebts debts, {
  required List<DebtEntry> entries,
  required DateTime? asOf,
  required bool includeNotes,
  required bool includeBrandIcon,
  required Future<T> Function(List<_Block>, int) encode,
}) async {
  final now = asOf ?? DateTime.now();
  final date = DateFormat('d MMM yyyy');
  final list = List<DebtEntry>.of(entries, growable: false);
  final multiple = list.map((e) => e.currency).toSet().length > 1;
  final blocks = <_Block>[];
  ui.Image? brand;
  try {
    if (includeBrandIcon) {
      try {
        final data = await rootBundle.load('assets/images/app_icon.webp');
        final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          targetWidth: 34,
          targetHeight: 34,
        );
        try {
          brand = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } catch (_) {
        /* Branding text remains if asset is unavailable. */
      }
    }
    blocks.add(
      _block((canvas) {
        var y = 36.0;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(_margin, y, 48, 7),
            const Radius.circular(4),
          ),
          Paint()..color = _purple,
        );
        y += 26;
        final kicker = _text(
          'DEBT STATEMENT',
          19,
          _content,
          color: _purple,
          weight: FontWeight.w700,
        );
        final kh = kicker.height;
        _paint(canvas, kicker, _margin, y);
        y += kh + 10;
        final title = _text(
          debts.person.name,
          38,
          _content,
          weight: FontWeight.w700,
        );
        final th = title.height;
        _paint(canvas, title, _margin, y);
        y += th + 10;
        String period;
        if (list.isEmpty) {
          period = 'No entries';
        } else {
          final dates = list.map((e) => e.date).toList()..sort();
          final first = date.format(dates.first),
              last = date.format(dates.last);
          period =
              '${list.length} ${list.length == 1 ? 'entry' : 'entries'}  •  ${first == last ? first : '$first – $last'}';
        }
        final detail = _text(period, 20, _content, color: _muted);
        final dh = detail.height;
        _paint(canvas, detail, _margin, y);
        y += dh + 24;
        return y;
      }),
    );
    blocks.add(
      _block((canvas) {
        const pad = 24.0;
        var y = 18.0;
        final cardRows =
            <
              ({
                TextPainter label,
                TextPainter money,
                Color color,
                double height,
              })
            >[];
        for (final b in debts.balances) {
          final color = b.amountMinor > 0 ? _owed : _owe;
          final label = _text(
            b.amountMinor > 0 ? 'Owed to me' : 'I owe',
            22,
            _content * .38,
            color: _muted,
          );
          final amount = _text(
            _money(b.amountMinor, b.digits, b.currency, multiple),
            32,
            _content * .52,
            color: color,
            weight: FontWeight.w700,
            align: TextAlign.right,
          );
          cardRows.add((
            label: label,
            money: amount,
            color: color,
            height: math.max(label.height, amount.height),
          ));
        }
        final heading = _text(
          'Outstanding balance',
          20,
          _content - pad * 2,
          color: _muted,
          weight: FontWeight.w600,
        );
        final hh = heading.height;
        final settled = cardRows.isEmpty
            ? _text(
                'All settled',
                32,
                _content - pad * 2,
                color: _settled,
                weight: FontWeight.w700,
              )
            : null;
        final bodyHeight =
            settled?.height ??
            cardRows.fold<double>(0, (sum, row) => sum + row.height + 12) - 12;
        final due = debts.dueDate;
        final dueText = due == null
            ? null
            : _text(
                'Due ${date.format(due)}',
                18,
                _content - pad * 2,
                color: _muted,
              );
        final height =
            pad +
            hh +
            14 +
            bodyHeight +
            (dueText == null ? 0 : 14 + dueText.height) +
            pad;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(_margin, y, _content, height),
            const Radius.circular(22),
          ),
          Paint()..color = _panel,
        );
        y += pad;
        _paint(canvas, heading, _margin + pad, y);
        y += hh + 14;
        if (settled != null) {
          _paint(canvas, settled, _margin + pad, y);
          y += bodyHeight;
        } else {
          for (final row in cardRows) {
            _paint(
              canvas,
              row.label,
              _margin + pad,
              y + math.max(0, (row.height - row.label.height) / 2),
            );
            _paint(
              canvas,
              row.money,
              _width - _margin - pad - row.money.width,
              y,
            );
            y += row.height + 12;
          }
          y -= 12;
        }
        if (dueText != null) {
          y += 14;
          final h = dueText.height;
          _paint(canvas, dueText, _margin + pad, y);
          y += h;
        }
        return y + pad + 32;
      }),
    );
    blocks.add(
      _block((canvas) {
        final t = _text('History', 26, _content, weight: FontWeight.w700);
        final h = t.height;
        _paint(canvas, t, _margin, 0);
        canvas.drawLine(
          Offset(_margin, h + 14),
          Offset(_width - _margin, h + 14),
          Paint()
            ..color = _line
            ..strokeWidth = 2,
        );
        return h + 22;
      }),
    );
    if (list.isEmpty) {
      blocks.add(
        _block((canvas) {
          final t = _text('Nothing recorded yet', 22, _content, color: _muted);
          final h = t.height;
          _paint(canvas, t, _margin, 16);
          return h + 32;
        }),
      );
    }
    var renderedEntries = 0;
    for (final e in list) {
      if (renderedEntries++ % 20 == 0)
        await Future<void>.delayed(Duration.zero);
      blocks.add(
        _block((canvas) {
          const left = _margin + 44;
          final color = e.kind.concernsOwedToYou ? _owed : _owe;
          final title = _text(_verb(e.kind), 23, 350, weight: FontWeight.w700);
          final amt = _text(
            _money(e.amountMinor, e.digits, e.currency, multiple),
            24,
            242,
            weight: FontWeight.w700,
            align: TextAlign.right,
          );
          final details = _text(
            '${date.format(e.date)}${e.dueDate == null ? '' : '  •  Due ${date.format(e.dueDate!)}'}',
            19,
            350,
            color: _muted,
          );
          final notes = includeNotes && e.note?.trim().isNotEmpty == true
              ? _text(e.note!.trim(), 19, _content - 44, color: _muted)
              : null;
          final top = 16.0;
          final th = title.height, ah = amt.height, dh = details.height;
          canvas.drawCircle(
            const Offset(_margin + 15, 32),
            15,
            Paint()..color = color.withValues(alpha: .11),
          );
          final center = Offset(_margin + 15, 32);
          final start =
              center +
              (e.kind.paysOut ? const Offset(-5, 5) : const Offset(5, -5));
          final tip =
              center +
              (e.kind.paysOut ? const Offset(5, -5) : const Offset(-5, 5));
          final arrow = Paint()
            ..color = color
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(start, tip, arrow);
          if (e.kind.paysOut) {
            canvas.drawLine(tip, tip + const Offset(-6, 0), arrow);
            canvas.drawLine(tip, tip + const Offset(0, 6), arrow);
          } else {
            canvas.drawLine(tip, tip + const Offset(6, 0), arrow);
            canvas.drawLine(tip, tip + const Offset(0, -6), arrow);
          }
          _paint(canvas, title, left, top);
          _paint(canvas, amt, _width - _margin - amt.width, top);
          _paint(canvas, details, left, top + th + 5);
          var y = top + math.max(th + 5 + dh, ah);
          if (notes != null) {
            y += 7;
            final h = notes.height;
            _paint(canvas, notes, left, y);
            y += h;
          }
          y += 16;
          canvas.drawLine(
            Offset(left, y),
            Offset(_width - _margin, y),
            Paint()
              ..color = _line
              ..strokeWidth = 1.4,
          );
          return y + 2;
        }),
      );
    }
    blocks.add(
      _block((canvas) {
        var y = 25.0;
        if (brand != null) {
          canvas.drawImageRect(
            brand,
            Rect.fromLTWH(
              0,
              0,
              brand.width.toDouble(),
              brand.height.toDouble(),
            ),
            Rect.fromLTWH(_margin, y, 34, 34),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
        final word = _text(
          'SimpleMoney',
          20,
          _content - 44,
          color: _muted,
          weight: FontWeight.w700,
        );
        _paint(canvas, word, _margin + (brand == null ? 0 : 44), y + 2);
        y += 42;
        final stamp = _text(
          'Statement as of ${date.format(now)}  •  From recorded history',
          16,
          _content,
          color: _muted,
        );
        final h = stamp.height;
        _paint(canvas, stamp, _margin, y);
        return y + h + 26;
      }),
    );
    final height = blocks.fold<int>(0, (sum, b) => sum + b.height);
    if (kIsWeb && height * _width > 40000000) {
      throw StateError(
        'This history is too long to export in a browser. Use Android to share the entire history.',
      );
    }
    return await encode(blocks, height);
  } finally {
    for (final block in blocks) {
      block.picture.dispose();
    }
    brand?.dispose();
  }
}

class _OutputSink implements Sink<List<int>> {
  _OutputSink(this.onChunk);
  final void Function(List<int>) onChunk;
  @override
  void add(List<int> data) {
    if (data.isNotEmpty) onChunk(data);
  }

  @override
  void close() {}
}

Uint8List _uint32(int value) =>
    (ByteData(4)..setUint32(0, value, Endian.big)).buffer.asUint8List();

Future<Uint8List> _encodeBlocks(List<_Block> blocks, int height) async {
  final output = BytesBuilder(copy: false)
    ..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String name, List<int> data) {
    final type = ascii.encode(name);
    output.add(_uint32(data.length));
    output.add(type);
    output.add(data);
    output.add(_uint32(getCrc32(data, getCrc32(type))));
  }

  final header = BytesBuilder()
    ..add(_uint32(_width))
    ..add(_uint32(height))
    ..add([8, 2, 0, 0, 0]);
  chunk('IHDR', header.takeBytes());
  final sink = debtPngCompressor(_OutputSink((bytes) => chunk('IDAT', bytes)));
  final previous = Uint8List(_width * 3);
  try {
    await _rasterStrips(blocks, height, (raw, h) {
      sink.add(_filterRows(raw, 0, h, previous));
    });
  } finally {
    sink.close();
  }
  chunk('IEND', const []);
  return output.takeBytes();
}

// Use the same raster boundaries for both formats. Each consumer receives
// at most one bounded RGBA strip; it may split the resulting rows further.
Future<void> _rasterStrips(
  List<_Block> blocks,
  int height,
  void Function(Uint8List, int) consume,
) async {
  const stripMax = 1400;
  var first = 0, firstY = 0;
  for (var y = 0; y < height; y += stripMax) {
    final h = math.min(stripMax, height - y);
    while (first < blocks.length && firstY + blocks[first].height <= y) {
      firstY += blocks[first].height;
      first++;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(_paper, BlendMode.src);
    var by = firstY;
    for (var i = first; i < blocks.length && by < y + h; i++) {
      canvas.save();
      canvas.translate(0, (by - y).toDouble());
      canvas.drawPicture(blocks[i].picture);
      canvas.restore();
      by += blocks[i].height;
    }
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(_width, h);
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) throw StateError('Could not render statement.');
      consume(
        pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
        h,
      );
    } finally {
      image?.dispose();
      picture.dispose();
    }
    await Future<void>.delayed(Duration.zero);
  }
}

Uint8List _filterRows(Uint8List raw, int start, int count, Uint8List previous) {
  final filtered = Uint8List(count * (_width * 3 + 1));
  var p = start * _width * 4, out = 0;
  for (var row = 0; row < count; row++) {
    filtered[out++] = 2;
    for (var col = 0; col < _width; col++) {
      for (var c = 0; c < 3; c++) {
        final v = raw[p + c], index = col * 3 + c;
        filtered[out++] = (v - previous[index]) & 255;
        previous[index] = v;
      }
      p += 4;
    }
  }
  return filtered;
}

// A small, deliberately limited PDF writer for RGB statement pages. A page
// contains one lossless image only. No fonts, user strings or external URLs
// are interpolated into PDF syntax.
Future<Uint8List> _encodePdf(List<_Block> blocks) async {
  const limit = 1400;
  // Prefer boundaries between blocks (entries); only an unusually tall
  // individual block can span pages. Every original pixel is represented.
  final starts = <int>[0];
  var total = 0;
  for (final block in blocks) {
    if (total > starts.last && total + block.height - starts.last > limit) {
      starts.add(total);
    }
    total += block.height;
    while (total - starts.last > limit) {
      starts.add(starts.last + limit);
    }
  }
  final ends = [...starts.skip(1), total];
  final output = BytesBuilder(copy: false);
  final offsets = <int>[0];
  void write(String text) => output.add(ascii.encode(text));
  void object(int id, String body, [Uint8List? stream]) {
    assert(id == offsets.length);
    offsets.add(output.length);
    write('$id 0 obj\n$body');
    if (stream != null) {
      write('\nstream\n');
      output.add(stream);
      write('\nendstream');
    }
    write('\nendobj\n');
  }

  write('%PDF-1.4\n');
  output.add([37, 226, 227, 207, 211, 10]);
  object(1, '<< /Type /Catalog /Pages 2 0 R >>');
  final refs = List.generate(
    starts.length,
    (i) => '${3 + i * 3} 0 R',
  ).join(' ');
  object(2, '<< /Type /Pages /Count ${starts.length} /Kids [$refs] >>');
  var page = 0;
  var writtenRows = 0;
  var previous = Uint8List(_width * 3);
  var compressed = BytesBuilder(copy: false);
  var sink = debtPngCompressor(_OutputSink(compressed.add));
  void finishPage(int h) {
    sink.close();
    final stream = compressed.takeBytes();
    final id = 3 + page * 3;
    // 720px at 96dpi = 540pt; the stored RGB pixels remain untouched.
    const widthPt = 540;
    final heightPt = h * .75;
    object(
      id,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $widthPt $heightPt] '
      '/Resources << /XObject << /Im0 ${id + 1} 0 R >> >> /Contents ${id + 2} 0 R >>',
    );
    object(
      id + 1,
      '<< /Type /XObject /Subtype /Image /Width $_width /Height $h '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode '
      '/DecodeParms << /Predictor 15 /Colors 3 /BitsPerComponent 8 /Columns $_width >> '
      '/Length ${stream.length} >>',
      stream,
    );
    final commands = Uint8List.fromList(
      ascii.encode('q\n$widthPt 0 0 $heightPt 0 0 cm\n/Im0 Do\nQ\n'),
    );
    object(id + 2, '<< /Length ${commands.length} >>', commands);
  }

  await _rasterStrips(blocks, total, (raw, rows) {
    var offset = 0;
    while (offset < rows) {
      final h = ends[page] - starts[page];
      final count = math.min(rows - offset, h - writtenRows);
      sink.add(_filterRows(raw, offset, count, previous));
      offset += count;
      writtenRows += count;
      if (writtenRows == h) {
        finishPage(h);
        page++;
        writtenRows = 0;
        if (page < starts.length) {
          previous = Uint8List(_width * 3);
          compressed = BytesBuilder(copy: false);
          sink = debtPngCompressor(_OutputSink(compressed.add));
        }
      }
    }
  });
  assert(page == starts.length);
  final xref = output.length;
  write('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  write(
    'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
  );
  return output.takeBytes();
}

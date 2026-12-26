import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../domain/account.dart';
import '../domain/currency_scope.dart';
import 'debt_png_compressor_web.dart'
    if (dart.library.io) 'debt_png_compressor_io.dart';
import 'repositories/financial_report_repository.dart';

/// Page-oriented report artwork. Like debt statements, this intentionally
/// embeds Flutter-rendered text rather than guessing fonts for user scripts.
/// Every page is A4 and rendered individually (no enormous texture).
const _pageWidth = 595;
const _pageHeight = 842;
const _scale = 2;
const _margin = 40.0;
const _width = _pageWidth - _margin * 2;
const _ink = Color(0xff24283b);
const _muted = Color(0xff616779);
const _line = Color(0xffe2e5ec);
const _accent = Color(0xff6645c3);

String reportDates(ReportRange range) {
  final f = DateFormat('d MMM yyyy');
  return '${f.format(range.start)} - ${f.format(range.last)}';
}

String reportMoney(FinancialReport report, int value) => formatAccountMoney(
  value,
  digits: report.scope.digits,
  currency: report.scope.code,
);

TextPainter _text(
  String text,
  double width, {
  double size = 11,
  FontWeight weight = FontWeight.w500,
  Color color = _ink,
  TextAlign align = TextAlign.start,
}) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      fontFamily: 'Manrope',
      color: color,
      fontSize: size,
      fontWeight: weight,
      height: 1.35,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    ),
  ),
  textDirection: ui.TextDirection.ltr,
  textAlign: align,
)..layout(minWidth: width, maxWidth: width);

class _PaperRow {
  _PaperRow(this.label, this.value, {this.note = false, this.heading = false});
  final String label, value;
  final bool note, heading;
  double get height {
    final labelWidth = note || heading ? _width : _width * .55;
    final a = _text(
      label,
      labelWidth,
      size: heading
          ? 15
          : note
          ? 10
          : 11,
      weight: heading ? FontWeight.w700 : FontWeight.w500,
    );
    final b = _text(value, _width * .42);
    final h = (a.height > b.height ? a.height : b.height) + (heading ? 20 : 10);
    a.dispose();
    b.dispose();
    return h;
  }

  void draw(Canvas canvas, double y) {
    final wide = note || heading;
    final a = _text(
      label,
      wide ? _width : _width * .55,
      size: heading
          ? 15
          : note
          ? 10
          : 11,
      color: heading
          ? _accent
          : note
          ? _muted
          : _ink,
      weight: heading ? FontWeight.w700 : FontWeight.w500,
    );
    a.paint(canvas, Offset(_margin, y + (heading ? 8 : 4)));
    a.dispose();
    if (!wide) {
      final b = _text(
        value,
        _width * .42,
        weight: FontWeight.w700,
        align: TextAlign.right,
      );
      b.paint(canvas, Offset(_margin + _width * .58, y + 4));
      b.dispose();
      canvas.drawLine(
        Offset(_margin, y + height - 2),
        Offset(_pageWidth - _margin, y + height - 2),
        Paint()
          ..color = _line
          ..strokeWidth = .7,
      );
    }
  }
}

List<_PaperRow> _rows(FinancialReport report) {
  final p = report.current;
  String money(int n) => reportMoney(report, n);
  _PaperRow amount(String label, int n) => _PaperRow(label, money(n));
  return [
    _PaperRow('Cash flow in the selected scope', '', heading: true),
    amount('Recorded income', p.income),
    amount('Debt and loan inflows', p.debtIn),
    amount('Transfers in from outside scope', p.transferIn),
    amount('Total recorded inflows', p.cashIn),
    amount('Recorded spending', p.expense),
    amount('Debt and loan outflows', p.debtOut),
    amount('Transfers out of scope', p.transferOut),
    amount('Total recorded outflows', p.cashOut),
    amount('Net cash flow before corrections', p.netCashFlow),
    amount('Income less spending (excluding other flows)', p.netIncome),
    _PaperRow('Reconciliation to recorded balance movement', '', heading: true),
    amount('Balance corrections (net)', p.adjustments),
    amount('Internal transfer differences', p.transferVariance),
    amount('Net recorded balance movement', p.netMovement),
    _PaperRow(
      'Income and spending exclude debt movements, balance corrections and transfers. Loan payments recorded as expenses are already included. Internal transfers net to zero except recorded or FX-converted value differences. This is movement from recorded entries, not a bank statement or opening/closing balance.',
      '',
      note: true,
    ),
    if (report.scope is CombinedCurrency)
      _PaperRow(
        'Combined values use the saved exchange rates${(report.scope as CombinedCurrency).rateDate == null ? '' : ' dated ${DateFormat('d MMM yyyy').format((report.scope as CombinedCurrency).rateDate!)}'}. Converted totals are approximate, not historical exchange rates.',
        '',
        note: true,
      ),
    if (report.comparable) ...[
      _PaperRow(
        'Compared with previous ${report.range.days} days',
        '',
        heading: true,
      ),
      _PaperRow(reportDates(report.range.previous), '', note: true),
      amount('Previous recorded income', report.previous.income),
      amount('Previous recorded spending', report.previous.expense),
      amount('Spending change', p.expense - report.previous.expense),
      amount('Income change', p.income - report.previous.income),
    ] else
      _PaperRow(
        'No like-for-like comparison: ${report.comparisonNote}',
        '',
        note: true,
      ),
    if (p.categories.isNotEmpty) ...[
      _PaperRow('Spending by category', '', heading: true),
      for (final c in p.categories) amount(c.name, c.amount),
    ],
    if (p.incomeCategories.isNotEmpty) ...[
      _PaperRow('Income by category', '', heading: true),
      for (final c in p.incomeCategories) amount(c.name, c.amount),
    ],
    if (p.loanPayments > 0) ...[
      _PaperRow('Loan payments included in spending', '', heading: true),
      _PaperRow(
        'Loan-only records do not appear. These payments are already included in spending, not an additional cost.',
        '',
        note: true,
      ),
      amount('Principal', p.loanPrincipal),
      amount('Interest', p.loanInterest),
      amount('Fees', p.loanFees),
      if (p.loanUnsplit > 0) amount('No verified breakdown', p.loanUnsplit),
      amount('Total loan payments', p.loanPayments),
    ],
    if (report.includesEntries) ...[
      _PaperRow('Recorded entries (optional detail)', '', heading: true),
      _PaperRow(
        'Dates, movement types, categories and signed amounts only. No transaction titles, notes, account names or original messages. Internal transfer entries show the net difference.',
        '',
        note: true,
      ),
      for (final e in p.entries)
        amount(
          '${DateFormat('d MMM yyyy').format(e.date)}  |  ${e.kind}\n${e.category}',
          e.amount,
        ),
    ],
    if (p.count == 0)
      _PaperRow(
        'No recorded entries in this period. This does not establish that no money moved.',
        '',
        note: true,
      ),
  ];
}

class _BytesSink implements Sink<List<int>> {
  _BytesSink(this.bytes);
  final BytesBuilder bytes;
  @override
  void add(List<int> data) => bytes.add(data);
  @override
  void close() {}
}

/// A page is a compressed RGB image: no private text is inserted into PDF
/// syntax/metadata. The real content is readable visually, but not selectable.
Future<Uint8List> renderFinancialReportPdf(
  FinancialReport report, {
  bool branding = true,
}) async {
  if (!report.current.complete)
    throw StateError('Resolve missing rates or records before exporting.');
  final rows = _rows(report);
  final pages = <List<_PaperRow>>[[]];
  const contentTop = 112.0, contentBottom = 790.0;
  double y = contentTop;
  String? section;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    final next = row.heading && i + 1 < rows.length ? rows[i + 1].height : 0;
    if (row.height > contentBottom - contentTop) {
      throw StateError('A report label is too long to fit on one page.');
    }
    if (pages.last.isNotEmpty && y + row.height + next > contentBottom) {
      pages.add([]);
      y = contentTop;
      if (!row.heading && section != null) {
        final continuation = _PaperRow(
          '$section (continued)',
          '',
          heading: true,
        );
        pages.last.add(continuation);
        y += continuation.height;
      }
    }
    if (row.heading) section = row.label;
    pages.last.add(row);
    y += row.height;
  }

  // Bound device work before rasterization. Do not silently truncate entries.
  if (pages.length > 200) {
    throw StateError(
      'Choose a shorter report period or leave entry details off.',
    );
  }
  final output = BytesBuilder(copy: false), offsets = <int>[0];
  void write(String text) => output.add(ascii.encode(text));
  void object(int id, String body, [Uint8List? stream]) {
    if (id != offsets.length) throw StateError('PDF object order');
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
  final refs = List.generate(pages.length, (i) => '${3 + i * 3} 0 R').join(' ');
  object(2, '<< /Type /Pages /Count ${pages.length} /Kids [$refs] >>');
  for (final (index, page) in pages.indexed) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(_scale.toDouble());
    canvas.drawColor(Colors.white, BlendMode.src);
    void text(
      String label,
      double x,
      double top,
      double width, {
      double size = 11,
      Color color = _ink,
      FontWeight weight = FontWeight.w500,
      TextAlign align = TextAlign.start,
    }) {
      final p = _text(
        label,
        width,
        size: size,
        color: color,
        weight: weight,
        align: align,
      );
      p.paint(canvas, Offset(x, top));
      p.dispose();
    }

    text(
      'Financial report',
      _margin,
      34,
      _width,
      size: 24,
      weight: FontWeight.w800,
    );
    text(
      reportDates(report.range),
      _margin,
      68,
      _width,
      color: _muted,
      size: 12,
    );
    text(report.scopeLabel, _margin, 86, _width, color: _muted, size: 11);
    y = contentTop;
    for (final row in page) {
      row.draw(canvas, y);
      y += row.height;
    }
    canvas.drawLine(
      const Offset(_margin, 800),
      const Offset(_pageWidth - _margin, 800),
      Paint()..color = _line,
    );
    if (branding)
      text('Simple Money', _margin, 808, _width / 2, color: _muted, size: 10);
    text(
      'Page ${index + 1} of ${pages.length}',
      _pageWidth / 2,
      808,
      _width / 2,
      color: _muted,
      size: 10,
      align: TextAlign.right,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      _pageWidth * _scale,
      _pageHeight * _scale,
    );
    picture.dispose();
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    final raw = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final width = _pageWidth * _scale;
    final height = _pageHeight * _scale;
    final compressed = BytesBuilder(copy: false);
    final sink = debtPngCompressor(_BytesSink(compressed));
    // PNG Up filter: compress clean text pages efficiently.
    final previous = Uint8List(width * 3);
    final line = Uint8List(width * 3 + 1);
    for (var row = 0; row < height; row++) {
      line[0] = 2;
      for (var col = 0; col < width; col++) {
        for (var c = 0; c < 3; c++) {
          final idx = col * 3 + c;
          final value = raw[(row * width + col) * 4 + c];
          line[idx + 1] = (value - previous[idx]) & 255;
          previous[idx] = value;
        }
      }
      // The Web compressor retains chunks rather than consuming them now.
      sink.add(Uint8List.fromList(line));
    }
    sink.close();
    final stream = compressed.takeBytes(), id = 3 + index * 3;
    object(
      id,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $_pageWidth $_pageHeight] /Resources << /XObject << /Im0 ${id + 1} 0 R >> >> /Contents ${id + 2} 0 R >>',
    );
    object(
      id + 1,
      '<< /Type /XObject /Subtype /Image /Width $width /Height $height /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /DecodeParms << /Predictor 15 /Colors 3 /BitsPerComponent 8 /Columns $width >> /Length ${stream.length} >>',
      stream,
    );
    final commands = Uint8List.fromList(
      ascii.encode('q\n$_pageWidth 0 0 $_pageHeight 0 0 cm\n/Im0 Do\nQ\n'),
    );
    object(id + 2, '<< /Length ${commands.length} >>', commands);
  }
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

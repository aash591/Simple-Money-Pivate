import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'chart_data.dart';
import 'chart_palette.dart';

/// The scaffolding every plotted chart sits in: value ticks down the left,
/// recessive gridlines behind the marks, and slot labels underneath, thinned
/// until they stop colliding.
///
/// [plot] is painted into the area right of the ticks and is handed exactly
/// the same [bounds], so a painter maps a value to a y with
/// `rect.bottom - bounds.fraction(value) * rect.height` and lands on the grid.
class ChartFrame extends StatelessWidget {
  const ChartFrame({
    super.key,
    required this.bounds,
    required this.height,
    required this.plot,
    this.formatValue,
    this.labels = const [],
  });

  final ChartBounds bounds;
  final double height;
  final Widget plot;

  /// Null hides the value axis — right for a chart whose marks are directly
  /// labelled, and for anything small.
  final ChartValueFormatter? formatValue;

  /// One label per slot. They are dropped at a fixed interval when they
  /// cannot all fit, never overlapped or rotated.
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final palette = ChartPalette.of(context);
    final style = chartLabelStyle(context);
    final scaler = MediaQuery.textScalerOf(context);
    final format = formatValue;
    final ticks = format == null
        ? const <String>[]
        : bounds.ticks.map(format).toList();
    final gutter = ticks.isEmpty
        ? 0.0
        : ticks
                  .map((t) => measureChartText(t, style, scaler).width)
                  .reduce(math.max) +
              8;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _GridPainter(
                    bounds: bounds,
                    ticks: ticks,
                    gutter: gutter,
                    grid: palette.grid,
                    style: style,
                    scaler: scaler,
                  ),
                ),
              ),
              Positioned.fill(left: gutter, child: plot),
            ],
          ),
        ),
        if (labels.isNotEmpty) ...[
          const SizedBox(height: 6),
          Padding(
            padding: EdgeInsets.only(left: gutter),
            child: _SlotLabels(labels: labels, style: style, scaler: scaler),
          ),
        ],
      ],
    );
  }
}

/// Axis text, tick text and tooltip text all wear this — a text token, never
/// the series colour, which is illegible at label sizes in half the palette.
TextStyle chartLabelStyle(BuildContext context) =>
    (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(
      fontSize: 12,
      color: ChartPalette.of(context).label,
    );

Size measureChartText(String text, TextStyle style, TextScaler scaler) =>
    (TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout()).size;

class _SlotLabels extends StatelessWidget {
  const _SlotLabels({
    required this.labels,
    required this.style,
    required this.scaler,
  });
  final List<String> labels;
  final TextStyle style;
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final widest = labels
          .map((l) => measureChartText(l, style, scaler).width)
          .fold(0.0, math.max);
      final height = measureChartText('0', style, scaler).height;
      final step = math.max(
        1,
        (labels.length * (widest + 10) / math.max(1, constraints.maxWidth))
            .ceil(),
      );
      return Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              // A kept label may be wider than its slot; thinning left the
              // neighbouring slots blank, so it centres over them unclipped.
              child: SizedBox(
                height: height,
                child: OverflowBox(
                  maxWidth: double.infinity,
                  child: Text(
                    i % step == 0 ? labels[i] : '',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    style: style,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.bounds,
    required this.ticks,
    required this.gutter,
    required this.grid,
    required this.style,
    required this.scaler,
  });
  final ChartBounds bounds;
  final List<String> ticks;
  final double gutter;
  final Color grid;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = grid;
    for (var i = 0; i <= bounds.divisions; i++) {
      final y = size.height * (1 - i / bounds.divisions);
      canvas.drawLine(Offset(gutter, y), Offset(size.width, y), line);
      if (i >= ticks.length) continue;
      final painter = TextPainter(
        text: TextSpan(text: ticks[i], style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      painter.paint(
        canvas,
        Offset(gutter - 8 - painter.width, y - painter.height / 2),
      );
    }
    // The baseline only earns extra ink when there is something below it.
    if (bounds.min < 0) {
      final y = size.height * (1 - bounds.baseline);
      canvas.drawLine(
        Offset(gutter, y),
        Offset(size.width, y),
        Paint()
          ..color = grid
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.bounds != bounds ||
      old.gutter != gutter ||
      old.grid != grid ||
      !listEquals(old.ticks, ticks);
}

/// One line of a tooltip: the series' colour as a dot, its name, its value.
@immutable
class ChartTooltipRow {
  const ChartTooltipRow({
    required this.color,
    required this.label,
    required this.value,
  });
  final Color color;
  final String label, value;
}

/// The readout for the selected slot, measured and placed: [rect] is where it
/// belongs, nudged to stay inside the plot so it never hangs off the edge of
/// the card. Shared by the bar and line charts so a tap reads the same in
/// both. [rows] must not be empty.
class ChartTooltip {
  ChartTooltip({
    required Rect plot,
    required Offset anchor,
    required this.rows,
    required this.palette,
    required TextStyle style,
    required TextScaler scaler,
    String? title,
  }) {
    TextPainter text(String value, {bool strong = false}) => TextPainter(
      text: TextSpan(
        text: value,
        style: strong ? style.copyWith(fontWeight: FontWeight.w600) : style,
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();

    final heading = _heading = title == null ? null : text(title, strong: true);
    _labels = [for (final row in rows) text(row.label)];
    _values = [for (final row in rows) text(row.value, strong: true)];
    _lineHeight = [
      _dot,
      for (var i = 0; i < rows.length; i++)
        math.max(_labels[i].height, _values[i].height),
    ].fold(0.0, math.max);
    final width =
        _padding * 2 +
        [
          if (heading != null) heading.width,
          for (var i = 0; i < rows.length; i++)
            _dot + _gap + _labels[i].width + _columnGap + _values[i].width,
        ].fold(0.0, math.max);
    final height =
        _padding * 2 +
        (heading == null ? 0.0 : heading.height + 4) +
        _lineHeight * rows.length +
        4 * (rows.length - 1);

    final left = math.min(
      math.max(anchor.dx - width / 2, plot.left),
      math.max(plot.left, plot.right - width),
    );
    var top = anchor.dy - height - 10;
    if (top < plot.top) top = math.min(anchor.dy + 12, plot.bottom - height);
    rect = Rect.fromLTWH(left, top, width, height);
  }

  static const _padding = 8.0, _dot = 7.0, _gap = 6.0, _columnGap = 14.0;

  final List<ChartTooltipRow> rows;
  final ChartPalette palette;
  late final Rect rect;
  late final TextPainter? _heading;
  late final List<TextPainter> _labels, _values;
  late final double _lineHeight;

  /// Draws into [at], or into [rect]. A chart that glides the card between
  /// slots passes the in-between box.
  void paint(Canvas canvas, [Rect? at]) {
    final box = at ?? rect;
    final shape = RRect.fromRectAndRadius(box, const Radius.circular(10));
    canvas.drawRRect(shape, Paint()..color = palette.surface);
    canvas.drawRRect(
      shape,
      Paint()
        ..color = palette.grid
        ..style = PaintingStyle.stroke,
    );

    canvas.save();
    // Mid-glide the box can be smaller than what it is about to hold.
    canvas.clipRRect(shape);
    var y = box.top + _padding;
    final heading = _heading;
    if (heading != null) {
      heading.paint(canvas, Offset(box.left + _padding, y));
      y += heading.height + 4;
    }
    for (var i = 0; i < rows.length; i++) {
      final center = y + _lineHeight / 2;
      canvas.drawCircle(
        Offset(box.left + _padding + _dot / 2, center),
        _dot / 2,
        Paint()..color = rows[i].color,
      );
      _labels[i].paint(
        canvas,
        Offset(
          box.left + _padding + _dot + _gap,
          center - _labels[i].height / 2,
        ),
      );
      _values[i].paint(
        canvas,
        Offset(
          box.right - _padding - _values[i].width,
          center - _values[i].height / 2,
        ),
      );
      y += _lineHeight + 4;
    }
    canvas.restore();
  }
}

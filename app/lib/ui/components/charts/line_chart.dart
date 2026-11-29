import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../dashed_outline.dart' show dashPath;
import 'chart_data.dart';
import 'chart_frame.dart';
import 'chart_legend.dart';
import 'chart_palette.dart';
import 'chart_motion.dart';

/// A horizontal marker across the plot: a budget limit, a target, an average.
@immutable
class ChartReferenceLine {
  const ChartReferenceLine({required this.value, this.label, this.color});
  final double value;
  final String? label;
  final Color? color;
}

/// Values over an ordered run of slots — days of a month, months of a year.
/// [cumulative] plots each series' running total instead, which is how a
/// month-to-date cash flow reads.
///
/// Dragging or tapping moves a crosshair and shows every series' value at
/// that slot. The crosshair, its dots and the readout glide between slots.
class LineChart extends StatefulWidget {
  const LineChart({
    super.key,
    required this.series,
    this.labels = const [],
    this.cumulative = false,
    this.filled = false,
    this.formatValue,
    this.formatAxis,
    this.height = 160,
    this.divisions = 3,
    this.referenceLines = const [],
    this.showAxis = true,
    this.showLegend = true,
    this.showEndMarkers = true,
    this.onSelect,
  });

  final List<ChartSeries> series;
  final List<String> labels;

  /// Plots running totals. The series still carry per-slot amounts, so the
  /// same data can feed a bar chart without being reshaped.
  final bool cumulative;

  /// Washes the area under each line at 10% — readable for one series, muddy
  /// for several.
  final bool filled;

  final ChartValueFormatter? formatValue;
  final ChartValueFormatter? formatAxis;
  final double height;
  final int divisions;
  final List<ChartReferenceLine> referenceLines;
  final bool showAxis, showLegend, showEndMarkers;
  final ValueChanged<int?>? onSelect;

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> {
  int? _selected;

  List<ChartSeries> get _plotted => [
    for (final s in widget.series)
      if (!widget.cumulative)
        s
      else
        ChartSeries(
          label: s.label,
          values: _runningTotal(s.values),
          color: s.color,
          negativeColor: s.negativeColor,
          dashed: s.dashed,
        ),
  ];

  static List<double> _runningTotal(List<double> values) {
    var sum = 0.0;
    return [for (final value in values) sum += value];
  }

  void _select(int? slot) {
    if (slot == _selected) return;
    setState(() => _selected = slot);
    widget.onSelect?.call(slot);
  }

  /// The crosshair, its dots and the card for [slot], easing there from
  /// wherever they are. The first touch shows them in place.
  Widget _readout(
    BuildContext context,
    Size size, {
    required int slot,
    required int slots,
    required List<ChartSeries> series,
    required ChartBounds bounds,
    required ChartPalette palette,
  }) {
    double x(int i) => size.width * (i + .5) / slots;
    double y(double value) => size.height * (1 - bounds.fraction(value));

    final shown = [
      for (final s in series)
        if (slot < s.values.length) s,
    ];
    final format = widget.formatValue;
    final card = format == null || shown.isEmpty
        ? null
        : ChartTooltip(
            plot: Offset.zero & size,
            anchor: Offset(
              x(slot),
              shown.map((s) => y(s.values[slot])).reduce(math.min),
            ),
            palette: palette,
            style: chartLabelStyle(context),
            scaler: MediaQuery.textScalerOf(context),
            title: slot < widget.labels.length ? widget.labels[slot] : null,
            rows: [
              for (final s in shown)
                ChartTooltipRow(
                  color: s.color,
                  label: s.label,
                  value: format(s.values[slot]),
                ),
            ],
          );
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : ChartMotion.follow;
    return IgnorePointer(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: slot.toDouble()),
          duration: duration,
          curve: ChartMotion.followCurve,
          builder: (context, position, _) => TweenAnimationBuilder<Rect?>(
            tween: RectTween(end: card?.rect ?? Rect.zero),
            duration: duration,
            curve: ChartMotion.followCurve,
            builder: (context, box, _) => CustomPaint(
              painter: _ReadoutPainter(
                position: position,
                series: shown,
                slots: slots,
                bounds: bounds,
                palette: palette,
                card: card,
                box: box,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = ChartPalette.of(context);
    final series = _plotted;
    final slots = series.fold(0, (n, s) => math.max(n, s.values.length));
    final bounds = ChartBounds.of([
      ...series.expand((s) => s.values),
      ...widget.referenceLines.map((r) => r.value),
    ], divisions: widget.divisions);
    final plot = LayoutBuilder(
      builder: (context, constraints) {
        void pick(Offset position) {
          if (slots == 0) return;
          _select(
            ((position.dx / constraints.maxWidth) * slots).floor().clamp(
              0,
              slots - 1,
            ),
          );
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => pick(d.localPosition),
          onTapUp: (_) => _select(null),
          onTapCancel: () => _select(null),
          onHorizontalDragStart: (d) => pick(d.localPosition),
          onHorizontalDragUpdate: (d) => pick(d.localPosition),
          onHorizontalDragEnd: (_) => _select(null),
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              // Separate layers: scrubbing repaints the readout, not the lines.
              RepaintBoundary(
                child: RevealOnView(
                  builder: (context, reveal) => ClipRect(
                    clipper: RevealClipper(reveal),
                    child: CustomPaint(
                      painter: _LinePainter(
                        series: series,
                        slots: slots,
                        bounds: bounds,
                        filled: widget.filled,
                        showEndMarkers: widget.showEndMarkers,
                        referenceLines: widget.referenceLines,
                        palette: palette,
                        style: chartLabelStyle(context),
                        scaler: MediaQuery.textScalerOf(context),
                      ),
                    ),
                  ),
                ),
              ),
              if (_selected case final slot? when slot < slots)
                _readout(
                  context,
                  constraints.biggest,
                  slot: slot,
                  slots: slots,
                  series: series,
                  bounds: bounds,
                  palette: palette,
                ),
            ],
          ),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showLegend && widget.series.length > 1) ...[
          ChartLegend.ofSeries(series),
          const SizedBox(height: 12),
        ],
        ChartFrame(
          bounds: bounds,
          height: widget.height,
          labels: widget.labels,
          formatValue: widget.showAxis
              ? widget.formatAxis ?? widget.formatValue
              : null,
          plot: plot,
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.series,
    required this.slots,
    required this.bounds,
    required this.filled,
    required this.showEndMarkers,
    required this.referenceLines,
    required this.palette,
    required this.style,
    required this.scaler,
  });

  final List<ChartSeries> series;
  final int slots;
  final ChartBounds bounds;
  final bool filled, showEndMarkers;
  final List<ChartReferenceLine> referenceLines;
  final ChartPalette palette;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (slots == 0 || size.width <= 0) return;
    double x(int slot) => size.width * (slot + .5) / slots;
    double y(double value) => size.height * (1 - bounds.fraction(value));

    for (final reference in referenceLines) {
      final at = y(reference.value);
      _dashed(
        canvas,
        Path()
          ..moveTo(0, at)
          ..lineTo(size.width, at),
        Paint()
          ..color = (reference.color ?? palette.label).withValues(alpha: .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      final label = reference.label;
      if (label == null) continue;
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      painter.paint(
        canvas,
        Offset(size.width - painter.width, at - painter.height - 2),
      );
    }

    for (final s in series) {
      if (s.values.isEmpty) continue;
      final path = Path();
      for (var i = 0; i < s.values.length; i++) {
        final point = Offset(x(i), y(s.values[i]));
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      if (filled && !s.dashed) {
        final base = y(math.max(bounds.min, 0));
        canvas.drawPath(
          Path.from(path)
            ..lineTo(x(s.values.length - 1), base)
            ..lineTo(x(0), base)
            ..close(),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                s.color.withValues(alpha: .23),
                s.color.withValues(alpha: .015),
              ],
            ).createShader(Offset.zero & size),
        );
      }
      final stroke = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      if (s.dashed) {
        _dashed(canvas, path, stroke);
      } else {
        canvas.drawPath(path, stroke);
      }
      if (showEndMarkers && s.values.length > 1) {
        _marker(
          canvas,
          Offset(x(s.values.length - 1), y(s.values.last)),
          s.color,
          palette.surface,
        );
      }
    }
  }

  // One path for all the dashes: one stroke to draw rather than dozens.
  void _dashed(Canvas canvas, Path path, Paint paint) =>
      canvas.drawPath(dashPath(path, every: 9), paint);

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.bounds != bounds ||
      old.filled != filled ||
      old.slots != slots ||
      old.palette.surface != palette.surface ||
      old.referenceLines.length != referenceLines.length ||
      !listEquals(old.series, series);
}

/// A dot wears a ring in the surface colour so it stays legible where lines
/// cross or markers overlap.
void _marker(Canvas canvas, Offset at, Color color, Color ring) {
  canvas.drawCircle(at, 6, Paint()..color = ring);
  canvas.drawCircle(at, 4.5, Paint()..color = color);
}

/// What a touch lays over the lines. [position] may be part-way between two
/// slots, so the dots ride along their lines as the crosshair moves.
class _ReadoutPainter extends CustomPainter {
  _ReadoutPainter({
    required this.position,
    required this.series,
    required this.slots,
    required this.bounds,
    required this.palette,
    required this.card,
    required this.box,
  });

  final double position;

  /// Only the series with a value at the selected slot.
  final List<ChartSeries> series;
  final int slots;
  final ChartBounds bounds;
  final ChartPalette palette;
  final ChartTooltip? card;
  final Rect? box;

  @override
  void paint(Canvas canvas, Size size) {
    if (slots == 0 || size.width <= 0) return;
    double x(double slot) => size.width * (slot + .5) / slots;
    double y(double value) => size.height * (1 - bounds.fraction(value));

    canvas.drawLine(
      Offset(x(position), 0),
      Offset(x(position), size.height),
      Paint()..color = palette.label.withValues(alpha: .35),
    );
    for (final s in series) {
      // A line that stops short keeps its dot on its last point.
      final at = position.clamp(0.0, s.values.length - 1.0);
      final from = s.values[at.floor()];
      final value = from + (s.values[at.ceil()] - from) * (at - at.floor());
      _marker(canvas, Offset(x(at), y(value)), s.color, palette.surface);
    }
    card?.paint(canvas, box);
  }

  @override
  bool shouldRepaint(_ReadoutPainter old) => true;
}

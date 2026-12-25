import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../money_amount_text.dart';

import 'chart_data.dart';
import 'chart_motion.dart';
import 'chart_palette.dart';

/// Horizontal bars, one per entry, longest first: the form for "which of
/// these is biggest" — spending by category, balances by account.
///
/// It is a separate widget from [BarChart] on purpose. Rotating columns is
/// not the whole job: names need room to sit and to ellipsize, and each row
/// wants to be tappable, which plain widgets do better than a painter.
class RankedBarChart extends StatefulWidget {
  const RankedBarChart({
    super.key,
    required this.entries,
    this.formatValue,
    this.showShare = false,
    this.compact = false,
    this.barHeight = 8,
    this.maxValue,
    this.onTap,
  });

  final List<ChartEntry> entries;
  final ChartValueFormatter? formatValue;

  /// Shows each entry's percentage of the total next to its value.
  final bool showShare;
  final bool compact;
  final double barHeight;

  /// What a full-width bar means. Defaults to the largest entry, so the top
  /// bar always fills — pass a total or a budget to scale against that
  /// instead, and the bars become comparable across cards.
  final double? maxValue;

  final ValueChanged<int>? onTap;

  @override
  State<RankedBarChart> createState() => _RankedBarChartState();
}

/// One animation for every bar, not one each: the bars fill together once
/// the chart is in view (see [InViewTrigger]), as [SettledProgress] does
/// for a single bar, and each eases from where it was when the figures
/// change.
class _RankedBarChartState extends State<RankedBarChart>
    with SingleTickerProviderStateMixin, InViewTrigger {
  late final _controller = AnimationController(vsync: this);
  List<double> _from = const [];
  late List<double> _to = _fills();

  /// Each bar's share of a full width.
  List<double> _fills() {
    final entries = widget.entries;
    final max =
        widget.maxValue ??
        entries.fold<double>(0, (n, e) => math.max(n, e.value.abs()));
    return [
      for (final e in entries)
        max <= 0 ? 0 : (e.value.abs() / max).clamp(0.0, 1.0),
    ];
  }

  double _fill(int i) {
    if (_controller.isCompleted) return _to[i];
    final from = i < _from.length ? _from[i] : 0.0;
    return from +
        (_to[i] - from) * ChartMotion.curve.transform(_controller.value);
  }

  @override
  void onInView() {
    _from = const [];
    _controller.duration = ChartMotion.reveal;
    playChart(_controller, from: 0);
  }

  @override
  void didUpdateWidget(RankedBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _fills();
    if (listEquals(next, _to)) return;
    if (!hasBeenInView) {
      _to = next;
      return;
    }
    _from = [for (var i = 0; i < _to.length; i++) _fill(i)];
    _to = next;
    _controller.duration = ChartMotion.change;
    playChart(_controller, from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) return const SizedBox.shrink();
    final palette = ChartPalette.of(context);
    final total = entries.fold<double>(0, (sum, e) => sum + e.value.abs());
    final format = widget.formatValue;
    final showShare = widget.showShare;
    final barHeight = widget.barHeight;
    final onTap = widget.onTap;
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < entries.length; i++)
          InkWell(
            onTap: onTap == null ? null : () => onTap(i),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: widget.compact ? 5 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.compact)
                    LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          Expanded(
                            child: Text(
                              entries[i].label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          if (format != null) ...[
                            const SizedBox(width: 10),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * .45,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: MoneyAmountText(
                                  format(entries[i].value),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(
                            entries[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        if (showShare && total > 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            '${(entries[i].value.abs() / total * 100).round()}%',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        if (format != null) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            flex: 2,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: MoneyAmountText(
                                format(entries[i].value),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  SizedBox(height: widget.compact ? 4 : 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(barHeight),
                    child: Stack(
                      children: [
                        Container(height: barHeight, color: palette.track),
                        // Its own layer, so a filling bar repaints alone.
                        RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _controller,
                            builder: (context, _) => FractionallySizedBox(
                              widthFactor: still ? _to[i] : _fill(i),
                              child: Container(
                                height: barHeight,
                                color: entries[i].color,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

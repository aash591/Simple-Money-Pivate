import 'package:flutter/material.dart';

import 'charts/chart_motion.dart';

/// Hands [builder] a progress value that fills smoothly once the bar is on
/// screen: it waits at empty until at least [ChartMotion.visibleShare] of it
/// shows (its page done opening, its tab showing), then eases to [value]
/// with the same timing and curve as the charts. Later changes ease from
/// wherever the bar is. With reduced motion it is always at [value].
class SettledProgress extends StatefulWidget {
  const SettledProgress({
    super.key,
    required this.value,
    required this.builder,
  });
  final double value;
  final Widget Function(BuildContext context, double value) builder;

  @override
  State<SettledProgress> createState() => _SettledProgressState();
}

class _SettledProgressState extends State<SettledProgress>
    with SingleTickerProviderStateMixin, InViewTrigger {
  late final _controller = AnimationController(vsync: this);
  double _from = 0;
  late double _to = widget.value;

  double get _value =>
      _from + (_to - _from) * ChartMotion.curve.transform(_controller.value);

  @override
  void onInView() {
    _controller.duration = ChartMotion.reveal;
    playChart(_controller, from: 0);
  }

  @override
  void didUpdateWidget(SettledProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == _to) return;
    if (!hasBeenInView) {
      _to = widget.value;
      return;
    }
    _from = _value;
    _to = widget.value;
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
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.builder(context, widget.value);
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => widget.builder(
          context,
          // Exactly the target once done, free of rounding.
          _controller.isCompleted ? _to : _value,
        ),
      ),
    );
  }
}

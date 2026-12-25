import 'package:flutter/material.dart';

import 'row_reveal.dart';

/// A list row that uses the same reveal as conditional form rows. A newly
/// arrived transaction also glows with the accent for a moment to show where
/// it landed; an existing row never replays merely because it was rebuilt.
class RowTransition extends StatefulWidget {
  const RowTransition({
    super.key,
    required this.child,
    this.entering = false,
    this.leaving = false,
  });
  final Widget child;

  /// True only for the first presentation of a newly arrived transaction.
  final bool entering;

  /// Deleted: folds away (and can't be tapped meanwhile).
  final bool leaving;

  static const duration = RowReveal.duration;
  static const glow = Duration(milliseconds: 1400);

  @override
  State<RowTransition> createState() => _RowTransitionState();
}

class _RowTransitionState extends State<RowTransition>
    with SingleTickerProviderStateMixin {
  late final _glow = AnimationController(
    vsync: this,
    duration: RowTransition.glow,
  );
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _glow.value = 0;
    } else if (!_initialized && widget.entering && !widget.leaving) {
      _glow.reverse(from: 1);
    }
    _initialized = true;
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return RowReveal(
      animateInitial: widget.entering && !widget.leaving,
      child: widget.leaving
          ? null
          : AnimatedBuilder(
              animation: _glow,
              builder: (context, child) => DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(
                    alpha: .14 * Curves.easeIn.transform(_glow.value),
                  ),
                ),
                child: child,
              ),
              child: widget.child,
            ),
    );
  }
}

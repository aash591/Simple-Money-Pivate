import 'package:flutter/material.dart';

import 'modal_transition.dart' show SheetMotion;

/// A conditionally present row or section that opens and closes with the
/// shared, gently accelerating and decelerating sheet motion. Keep the
/// wrapper mounted and pass null for [child] to hide it. The outgoing row
/// remains painted during its collapse but cannot be focused or tapped.
class RowReveal extends StatefulWidget {
  const RowReveal({
    super.key,
    required this.child,
    this.animateInitial = false,
  });

  static const duration = Duration(milliseconds: 320);

  /// Null collapses and removes the row. Initially visible rows do not
  /// animate unless [animateInitial] explicitly identifies a new arrival.
  final Widget? child;
  final bool animateInitial;

  @override
  State<RowReveal> createState() => _RowRevealState();
}

class _RowRevealState extends State<RowReveal>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: RowReveal.duration,
  )..addStatusListener(_onStatus);
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: SheetMotion.glide,
  );
  Widget? _retained;
  bool _initialized = false;
  bool _reducedMotion = false;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.child == null &&
        _retained != null &&
        mounted) {
      setState(() => _retained = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!_initialized) {
      _initialized = true;
      _reducedMotion = reduced;
      _retained = widget.child;
      if (_retained != null) {
        if (widget.animateInitial && !reduced) {
          _controller.forward();
        } else {
          _controller.value = 1;
        }
      }
      return;
    }
    if (_reducedMotion != reduced) {
      _reducedMotion = reduced;
      if (reduced) {
        _retained = widget.child;
        _controller.value = widget.child == null ? 0 : 1;
      }
    }
  }

  @override
  void didUpdateWidget(RowReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.child;
    final wasVisible = oldWidget.child != null;
    if (next != null) {
      _retained = next;
      if (_reducedMotion) {
        _controller.value = 1;
      } else if (!wasVisible) {
        _controller.forward();
      }
    } else if (_reducedMotion) {
      _retained = null;
      _controller.value = 0;
    } else if (wasVisible) {
      // Reverse from the current value so a rapid toggle never jumps.
      _controller.reverse();
      if (_controller.isDismissed) _retained = null;
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = _retained;
    if (child == null) return const SizedBox.shrink();
    final hiding = widget.child == null;
    return SizeTransition(
      sizeFactor: _curve,
      axisAlignment: -1,
      child: FadeTransition(
        opacity: _curve,
        child: IgnorePointer(
          ignoring: hiding,
          child: ExcludeFocus(
            excluding: hiding,
            child: ExcludeSemantics(excluding: hiding, child: child),
          ),
        ),
      ),
    );
  }
}

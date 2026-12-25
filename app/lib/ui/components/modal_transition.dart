import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import 'popup_zoom.dart' show PopupReveal;

/// Shared sheet motion tuning. Keep the speed at zero at both ends, so the
/// very first and last frames never look like a jump. Sheet steps use the
/// same glide but travel farther sideways than full-screen navigation.
abstract final class SheetMotion {
  static const duration = Duration(milliseconds: 460);
  static const reverseDuration = Duration(milliseconds: 300);
  static const riseDistance = 32.0;
  static const glide = Cubic(.42, 0, .35, 1);
  static const reveal = Interval(0, .9, curve: glide);
  static const stepShift = .16;
  static const stepCoveredShift = .06;
}

/// Shared opening and closing motion for sheets and alerts: the surface
/// fades in while rising and gently easing to a stop, and drops away faster than it
/// arrived.
///
/// The fade goes through [PopupReveal] rather than an opacity layer: a
/// backdrop blur inside an opacity layer samples that empty layer instead of
/// the page, so the frost would snap on as the fade finished and snap off as
/// a close began. The frosted surface fades its own blur, tint and content.
class ModalTransition extends StatefulWidget {
  const ModalTransition({
    super.key,
    required this.animation,
    required this.child,
    this.sheet = false,
  });

  static const duration = Duration(milliseconds: 560);
  static const reverseDuration = Duration(milliseconds: 220);
  static const riseDistance = SheetMotion.riseDistance;

  final bool sheet;
  final Animation<double> animation;
  final Widget child;

  @override
  State<ModalTransition> createState() => _ModalTransitionState();
}

class _ModalTransitionState extends State<ModalTransition> {
  late CurvedAnimation _rise, _fade;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(ModalTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation ||
        oldWidget.sheet != widget.sheet) {
      _unbind();
      _bind();
    }
  }

  void _bind() {
    _rise = CurvedAnimation(
      parent: widget.animation,
      curve: widget.sheet ? SheetMotion.glide : AppMotion.enter,
      reverseCurve: widget.sheet ? SheetMotion.glide : AppMotion.exit,
    );
    // Fully visible before the rise settles, so the glide into place is
    // seen rather than faded through.
    _fade = CurvedAnimation(
      parent: widget.animation,
      curve: widget.sheet
          ? SheetMotion.reveal
          : const Interval(0, .4, curve: Curves.easeOut),
      reverseCurve: widget.sheet ? SheetMotion.glide : AppMotion.exit,
    );
  }

  void _unbind() {
    _rise.dispose();
    _fade.dispose();
  }

  @override
  void dispose() {
    _unbind();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return PopupReveal(
      opacity: _fade,
      child: AnimatedBuilder(
        animation: _rise,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, ModalTransition.riseDistance * (1 - _rise.value)),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// All sheets settle from just below their resting position, using the same
/// frost-aware fade as the app's alerts. No full-height travel, and no
/// opacity wrapper around the backdrop filter itself.
class SheetTransition extends StatelessWidget {
  const SheetTransition({
    super.key,
    required this.animation,
    required this.child,
  });

  static const duration = SheetMotion.duration;
  static const reverseDuration = SheetMotion.reverseDuration;

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ModalTransition(animation: animation, sheet: true, child: child);
}

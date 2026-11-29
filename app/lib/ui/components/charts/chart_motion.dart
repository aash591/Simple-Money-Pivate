import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_motion.dart';

/// How every chart and progress bar in the app moves: the same length and
/// the same easing everywhere, so they read as one system.
abstract final class ChartMotion {
  /// Drawing in for the first time.
  static const reveal = Duration(milliseconds: 900);

  /// Easing to new values once shown.
  static const change = Duration(milliseconds: 450);

  /// The app's shared settle, as the rolling amounts use.
  static const curve = AppMotion.enter;

  /// A crosshair and its readout catching up with a finger. Short, and easing
  /// out only, so a drag that keeps retargeting it never feels held back.
  static const follow = Duration(milliseconds: 180);
  static const followCurve = Curves.easeOutCubic;

  /// How much of a chart has to be on screen before it draws in: of the
  /// chart, or of the screen for one bigger than it.
  static const visibleShare = .6;
}

/// Calls [onInView] once, the first time at least
/// [ChartMotion.visibleShare] of this widget is on screen, its page has
/// finished opening, and its tab is the one showing.
///
/// Nothing animates off screen, so opening the app or scrolling never pays
/// for charts no one can see yet: each one draws in as it arrives. Until it
/// fires, the cost is one rectangle check per scrolled frame; after, none.
mixin InViewTrigger<T extends StatefulWidget> on State<T> {
  bool _inView = false, _queued = false, _ticking = true;
  ScrollPosition? _position;
  Animation<double>? _route;
  Size _screen = Size.zero;

  /// Whether [onInView] has run.
  bool get hasBeenInView => _inView;

  /// Starts the animation; called once.
  void onInView();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_inView) return;
    _ticking = TickerMode.valuesOf(context).enabled;
    _screen = MediaQuery.sizeOf(context);
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (!identical(position, _position)) {
      _position?.removeListener(_queueCheck);
      _position = position?..addListener(_queueCheck);
    }
    final route = ModalRoute.of(context)?.animation;
    if (!identical(route, _route)) {
      _route?.removeStatusListener(_routeChanged);
      _route = route?..addStatusListener(_routeChanged);
    }
    _queueCheck();
  }

  void _routeChanged(AnimationStatus status) {
    if (status.isCompleted) _queueCheck();
  }

  /// Positions settle in layout, so measure after the frame.
  void _queueCheck() {
    if (_inView || _queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _check();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _check() {
    if (_inView || !_ticking) return;
    if (_route != null && !_route!.isCompleted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final size = box.size;
    if (size.isEmpty) return;
    final rect = box.localToGlobal(Offset.zero) & size;
    final seen = rect.intersect(Offset.zero & _screen);
    if (seen.width <= 0 || seen.height <= 0) return;
    // Against what could show at most, so one taller or wider than the
    // screen still counts once it fills enough of it.
    final share =
        (seen.width / math.min(size.width, _screen.width)) *
        (seen.height / math.min(size.height, _screen.height));
    if (share < ChartMotion.visibleShare) return;
    _inView = true;
    _detach();
    onInView();
  }

  void _detach() {
    _position?.removeListener(_queueCheck);
    _route?.removeStatusListener(_routeChanged);
    _position = null;
    _route = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }
}

/// Hands [builder] an animation that runs 0 → 1 along [ChartMotion.curve]
/// once this widget comes into view (see [InViewTrigger]). [builder] runs
/// once per build, not per frame: pass the animation to a painter's
/// `repaint`, or to a transition, so only the painting is redone.
///
/// With reduced motion it is complete from the start.
class RevealOnView extends StatefulWidget {
  const RevealOnView({super.key, required this.builder});
  final Widget Function(BuildContext context, Animation<double> reveal) builder;

  @override
  State<RevealOnView> createState() => _RevealOnViewState();
}

class _RevealOnViewState extends State<RevealOnView>
    with SingleTickerProviderStateMixin, InViewTrigger {
  late final _controller = AnimationController(
    vsync: this,
    duration: ChartMotion.reveal,
  );
  late final _curved = CurvedAnimation(
    parent: _controller,
    curve: ChartMotion.curve,
  );

  @override
  void didChangeDependencies() {
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
    super.didChangeDependencies();
  }

  @override
  void onInView() {
    if (_controller.isDismissed) _controller.forward();
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _curved);
}

/// Clips to the part of the width [reveal] has reached, so a line draws
/// itself in from the left (from the right in right-to-left text). Once
/// done it clips nothing.
class RevealClipper extends CustomClipper<Rect> {
  RevealClipper(this.reveal, {this.rtl = false}) : super(reclip: reveal);
  final Animation<double> reveal;
  final bool rtl;

  @override
  Rect getClip(Size size) {
    const spill = 1e5;
    if (reveal.value >= 1)
      return const Rect.fromLTRB(-spill, -spill, spill, spill);
    final edge = size.width * reveal.value;
    return rtl
        ? Rect.fromLTRB(size.width - edge, -spill, spill, spill)
        : Rect.fromLTRB(-spill, -spill, edge, spill);
  }

  @override
  bool shouldReclip(RevealClipper old) =>
      !identical(old.reveal, reveal) || old.rtl != rtl;
}

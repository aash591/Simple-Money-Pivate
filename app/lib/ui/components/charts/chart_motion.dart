import 'dart:math' as math;

import 'package:flutter/material.dart';

/// How every chart and progress bar in the app moves: the same length and
/// the same easing everywhere, so they read as one system.
abstract final class ChartMotion {
  /// Drawing in for the first time.
  static const reveal = Duration(milliseconds: 900);

  /// Easing to new values once shown.
  static const change = Duration(milliseconds: 450);

  /// An eased beginning and ending: chart motion starts gently after a scroll.
  static const Curve curve = Cubic(.33, 0, .22, 1);

  /// A crosshair and its readout catching up with a finger. Short, and easing
  /// out only, so a drag that keeps retargeting it never feels held back.
  static const follow = Duration(milliseconds: 180);
  static const followCurve = Curves.easeOutCubic;

  /// How much of a chart has to be on screen before it draws in: of the
  /// chart, or of the screen for one bigger than it.
  static const visibleShare = .6;
}

/// Starts chart motion once most of the chart is visible, its route is open,
/// its tab is active, and its vertical scroll position is at rest.
/// If scrolling begins during a reveal or a data animation, keep its current
/// value and resume only after the drag, fling and bounce settle. Interactive
/// tooltip/selection motion is deliberately not routed through this gate.
mixin InViewTrigger<T extends StatefulWidget> on State<T> {
  bool _inView = false, _queued = false, _ticking = true;
  bool _pending = false, _listeningOffset = false;
  ScrollPosition? _position;
  Animation<double>? _route;
  AnimationController? _chart;
  Size _screen = Size.zero;

  bool get hasBeenInView => _inView;

  /// Starts the animation; called once.
  void onInView();

  bool get _scrolling => _position?.isScrollingNotifier.value ?? false;
  bool get _canPlay =>
      _ticking && !_scrolling && (_route == null || _route!.isCompleted);

  /// Use for a reveal or non-interactive value change, not a tooltip or other
  /// animation that must directly follow the user's touch.
  void playChart(AnimationController controller, {double? from}) {
    _chart = controller;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
      _pending = false;
      _syncOffsetListener();
      return;
    }
    if (from != null) controller.value = from;
    _pending = true;
    _syncOffsetListener();
    _queueCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticking = TickerMode.valuesOf(context).enabled;
    _screen = MediaQuery.sizeOf(context);
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (!identical(position, _position)) {
      _detachPosition();
      _position = position;
      _position?.isScrollingNotifier.addListener(_activityChanged);
    }
    final route = ModalRoute.of(context)?.animation;
    if (!identical(route, _route)) {
      _route?.removeStatusListener(_routeChanged);
      _route = route?..addStatusListener(_routeChanged);
    }
    _syncOffsetListener();
    _activityChanged();
  }

  void _routeChanged(AnimationStatus _) => _activityChanged();

  void _activityChanged() {
    if (!_canPlay) {
      final chart = _chart;
      if (chart != null && chart.isAnimating) {
        chart.stop(canceled: false);
        _pending = true;
        _syncOffsetListener();
      }
      return;
    }
    _queueCheck();
  }

  // During a drag/fling, the activity notifier alone tells us when to check
  // again. After the first reveal, an idle chart needs no scroll-frame work.
  void _syncOffsetListener() {
    final shouldListen = _position != null && (!_inView || _pending);
    if (shouldListen == _listeningOffset) return;
    _listeningOffset = shouldListen;
    if (shouldListen) {
      _position!.addListener(_queueCheck);
    } else {
      _position?.removeListener(_queueCheck);
    }
  }

  /// Positions settle in layout, so measure after the frame.
  void _queueCheck() {
    if ((_inView && !_pending) || _queued || !_canPlay) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _check();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _check() {
    if (!_canPlay || (_inView && !_pending)) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final size = box.size;
    if (size.isEmpty) return;
    final rect = box.localToGlobal(Offset.zero) & size;
    final seen = rect.intersect(Offset.zero & _screen);
    if (seen.width <= 0 || seen.height <= 0) return;
    final share =
        (seen.width / math.min(size.width, _screen.width)) *
        (seen.height / math.min(size.height, _screen.height));
    // An entrance needs 60% visibility; an animation that was interrupted
    // can finish when any of it remains visible, rather than freeze midway.
    if (!_inView && share < ChartMotion.visibleShare) return;
    if (!_inView) {
      _inView = true;
      onInView();
    }
    if (_pending) {
      _pending = false;
      _chart?.forward();
    }
    _syncOffsetListener();
  }

  void _detachPosition() {
    if (_listeningOffset) _position?.removeListener(_queueCheck);
    _listeningOffset = false;
    _position?.isScrollingNotifier.removeListener(_activityChanged);
    _position = null;
  }

  @override
  void dispose() {
    _detachPosition();
    _route?.removeStatusListener(_routeChanged);
    _route = null;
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
    if (_controller.isDismissed) playChart(_controller);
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

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared geometry of the floating navigation bar and desktop modal dock.
/// The nav occupies its own bottom strip; sheet/alert padding adds the same
/// 4dp margin as on phones, and safe area/keyboard are counted only once.
abstract final class SheetBottomAnchor {
  static const wideBreakpoint = 720.0;
  static const navHeight = 53.0;
  static const navVerticalMargin = 8.0;
  static const navClearance = navHeight + 2 * navVerticalMargin;
  static const margin = 4.0;

  // Routes are separate overlay subtrees, so an InheritedWidget in Home
  // cannot reach every sheet or alert. Mark only routes whose visible
  // underlying screen actually has the navigation bar. Weak keys do not
  // retain closed routes; pushing a feature page never inherits this flag.
  static final _navRoutes = Expando<bool>();

  static bool wide(MediaQueryData media) => media.size.width >= wideBreakpoint;

  static void markNavigation(Route<dynamic>? route) {
    if (route != null) _navRoutes[route] = true;
  }

  static void inheritNavigation(BuildContext context, Route<dynamic> child) {
    final parent = ModalRoute.of(context);
    if (parent != null && _navRoutes[parent] == true) markNavigation(child);
  }

  static double reservedNavigation(BuildContext context) {
    final media = MediaQuery.of(context);
    final route = ModalRoute.of(context);
    return wide(media) && route != null && _navRoutes[route] == true
        ? navClearance
        : 0.0;
  }

  /// The sheet's opening/closing transform must not paint through the
  /// navigation strip. A stable clip wrapper also keeps the form mounted
  /// when keyboard/viewport changes make the strip appear or disappear.
  static Widget clipAboveNavigation(
    BuildContext context, {
    required Widget child,
  }) {
    final media = MediaQuery.of(context);
    final nav = reservedNavigation(context);
    final reserve = nav > 0 ? media.viewPadding.bottom + nav : 0.0;
    final clip = reserve > media.viewInsets.bottom ? reserve : 0.0;
    return ClipRect(
      clipper: _NavigationStripClipper(clip),
      clipBehavior: clip > 0 ? Clip.hardEdge : Clip.none,
      child: child,
    );
  }

  /// Gap for a floating surface outside a keyboard. A keyboard already
  /// covering the bar must not move the sheet up a second nav height.
  static double bottomInset({
    required double safe,
    required double keyboard,
    required double navigation,
  }) => math.max(keyboard, safe + navigation) + margin;
}

class _NavigationStripClipper extends CustomClipper<Rect> {
  const _NavigationStripClipper(this.bottom);
  final double bottom;

  @override
  Rect getClip(Size size) =>
      Offset.zero & Size(size.width, math.max(0.0, size.height - bottom));

  @override
  bool shouldReclip(_NavigationStripClipper oldClipper) =>
      bottom != oldClipper.bottom;
}

import 'package:flutter/material.dart';

/// Keep the system end-float vertical positioning (navigation bar, keyboard,
/// safe areas, snackbars) while aligning the horizontal margin with the edge
/// of a centered, width-limited content column.
class ContentEndFloatLocation extends FloatingActionButtonLocation {
  const ContentEndFloatLocation({required this.maxContentWidth});

  final double maxContentWidth;

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry geometry) {
    final base = FloatingActionButtonLocation.endFloat.getOffset(geometry);
    final gutter = (geometry.scaffoldSize.width - maxContentWidth) / 2;
    final rtl = geometry.textDirection == TextDirection.rtl;
    final safeEnd = rtl ? geometry.minInsets.left : geometry.minInsets.right;
    final shift = (gutter - safeEnd).clamp(0.0, double.infinity);
    // Preserve the original safe inset if it already exceeds the content
    // gutter, e.g. a cutout on a phone in landscape.
    return Offset(base.dx + (rtl ? shift : -shift), base.dy);
  }

  // Scaffold animates only real location changes, not ordinary parent rebuilds.
  @override
  bool operator ==(Object other) =>
      other is ContentEndFloatLocation &&
      maxContentWidth == other.maxContentWidth;

  @override
  int get hashCode => maxContentWidth.hashCode;
}

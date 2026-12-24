import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../common.dart';

/// A vertically-scrolling, lazy sliver list with one continuous MoneyCard
/// behind its entire extent. Unlike a Column in a MoneyCard, the list only
/// mounts rows in the viewport and its cache region.
///
/// The card uses the same background/wallpaper frost and rim as every other
/// MoneyCard. The viewport clips the painting to its visible portion, while
/// the full logical card extent is used for its gradient and round corners.
class SliverMoneyCard extends MultiChildRenderObjectWidget {
  SliverMoneyCard({super.key, required Widget sliver})
    : super(
        children: [
          const ExcludeSemantics(
            child: IgnorePointer(
              child: MoneyCard(
                padding: EdgeInsets.zero,
                child: SizedBox.expand(),
              ),
            ),
          ),
          sliver,
        ],
      );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverMoneyCard();
}

class _CardParentData extends SliverPhysicalParentData
    with ContainerParentDataMixin<RenderObject> {}

class _RenderSliverMoneyCard extends RenderSliver
    with ContainerRenderObjectMixin<RenderObject, _CardParentData> {
  RenderBox get _background => firstChild! as RenderBox;
  RenderSliver get _rows => lastChild! as RenderSliver;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _CardParentData) {
      child.parentData = _CardParentData();
    }
  }

  @override
  void performLayout() {
    // Transaction day groups are always vertical, in forward scroll order.
    assert(constraints.axisDirection == AxisDirection.down);
    assert(constraints.growthDirection == GrowthDirection.forward);
    _rows.layout(constraints, parentUsesSize: true);
    geometry = _rows.geometry;
    // A lazy list may request a scroll correction when estimated row heights
    // are revised. Forward it without laying out an invalid background.
    if (geometry!.scrollOffsetCorrection != null) return;
    final extent = math.max(geometry!.scrollExtent, geometry!.paintExtent);
    assert(extent.isFinite);
    _background.layout(
      BoxConstraints.tightFor(
        width: constraints.crossAxisExtent,
        height: extent,
      ),
      parentUsesSize: true,
    );
    (_background.parentData! as _CardParentData).paintOffset = Offset(
      0,
      -constraints.scrollOffset,
    );
    (_rows.parentData! as _CardParentData).paintOffset = Offset.zero;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!geometry!.visible) return;
    final card = Offset(0, -constraints.scrollOffset) & _background.size;
    // The viewport already clips the screen. Do not clip the surface to
    // its own bounds here, or its normal MoneyCard shadow gets cut off.
    context.paintChild(_background, offset + card.topLeft);
    context.pushClipRRect(
      needsCompositing,
      offset,
      card,
      BorderRadius.circular(appCardRadius).toRRect(card),
      (context, offset) => context.paintChild(_rows, offset),
    );
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) =>
      _rows.geometry!.hitTestExtent > 0 &&
      _rows.hitTest(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );

  @override
  double childMainAxisPosition(RenderObject child) =>
      child == _rows ? 0 : -constraints.scrollOffset;

  @override
  double? childScrollOffset(RenderObject child) => 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      (child.parentData! as _CardParentData).applyPaintTransform(transform);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => visitor(_rows);
}

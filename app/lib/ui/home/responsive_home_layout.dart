import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/surface_style.dart';

/// Width breakpoints are in logical pixels, based on the actual room Home has,
/// not on the device type (tablet split-screen and resized web windows work).
abstract final class HomeResponsiveLayout {
  static const tabletWidth = 760.0;
  static const desktopWidth = 1200.0;
  static const phoneMaxWidth = 620.0;
  static const wideMaxWidth = 1480.0;

  static int columnsForWidth(double viewportWidth) =>
      viewportWidth >= desktopWidth
      ? 3
      : viewportWidth >= tabletWidth
      ? 2
      : 1;

  static double maxContentWidthFor(double viewportWidth) =>
      columnsForWidth(viewportWidth) == 1 ? phoneMaxWidth : wideMaxWidth;
}

/// Width-only row packing for Home's wide screen. Each child remains mounted,
/// measures its own real height (including its existing vertical spacing), and
/// a self-hiding card uses no column. This matters for due/SMS cards that listen
/// for changes even when currently invisible.
///
/// Only used inside Home's existing vertical ListView with a bounded width.
/// Unlike an aspect-ratio grid, it never stretches short cards or clips tall
/// ones. The phone keeps its original lazy ListView of individual cards.
class HomeResponsiveGrid extends MultiChildRenderObjectWidget {
  const HomeResponsiveGrid({
    super.key,
    required this.columns,
    required super.children,
    this.gap = homeCardGap,
  }) : assert(columns >= 2 && columns <= 3);

  final int columns;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHomeGrid(columns, gap, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, _RenderHomeGrid renderObject) {
    renderObject
      ..columns = columns
      ..gap = gap
      ..textDirection = Directionality.of(context);
  }
}

/// A tile can occupy one or two columns; span zero means the full row.
class HomeGridTile extends ParentDataWidget<HomeGridParentData> {
  const HomeGridTile({
    super.key,
    this.span = 1,
    this.emptyHeight = 0,
    required super.child,
  }) : assert(span >= 0 && span <= 3),
       assert(emptyHeight >= 0);

  final int span;

  /// A card can have a top-padding wrapper around an empty child. Its existing
  /// spacing also collapses in the wide grid instead of reserving a blank tile.
  final double emptyHeight;

  @override
  Type get debugTypicalAncestorWidgetClass => HomeResponsiveGrid;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as HomeGridParentData;
    if (data.span == span && data.emptyHeight == emptyHeight) return;
    data
      ..span = span
      ..emptyHeight = emptyHeight;
    renderObject.parent?.markNeedsLayout();
  }
}

/// Render metadata for a [HomeGridTile].
class HomeGridParentData extends ContainerBoxParentData<RenderBox> {
  int span = 1;
  double emptyHeight = 0;
}

class _RenderHomeGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, HomeGridParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, HomeGridParentData> {
  _RenderHomeGrid(this._columns, this._gap, this._textDirection);

  int _columns;
  double _gap;
  TextDirection _textDirection;

  set columns(int value) {
    if (_columns == value) return;
    _columns = value;
    markNeedsLayout();
  }

  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! HomeGridParentData) {
      child.parentData = HomeGridParentData();
    }
  }

  @override
  void performLayout() {
    assert(constraints.hasBoundedWidth);
    final width = constraints.maxWidth;
    final gap = math.min(_gap, width / _columns);
    final columnWidth = (width - gap * (_columns - 1)) / _columns;
    var column = 0;
    var top = 0.0;
    var rowHeight = 0.0;

    void nextRow() {
      top += rowHeight;
      rowHeight = 0;
      column = 0;
    }

    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as HomeGridParentData;
      final span = data.span == 0 ? _columns : math.min(data.span, _columns);
      final tileWidth = columnWidth * span + gap * (span - 1);
      child.layout(
        BoxConstraints.tightFor(width: tileWidth),
        parentUsesSize: true,
      );
      if (child.size.height <= data.emptyHeight) {
        data.offset = Offset.zero;
        continue;
      }
      if (column + span > _columns) nextRow();
      final left = column * (columnWidth + gap);
      data.offset = Offset(
        _textDirection == TextDirection.ltr ? left : width - tileWidth - left,
        top,
      );
      rowHeight = math.max(rowHeight, child.size.height);
      column += span;
      if (column == _columns) nextRow();
    }
    size = constraints.constrain(Size(width, top + rowHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

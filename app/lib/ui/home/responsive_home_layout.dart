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
/// Wide Home can align related card edges and use the whole row, without
/// stretching short cards into a large empty block. The phone keeps its
/// original lazy ListView of individual cards.
class HomeResponsiveGrid extends MultiChildRenderObjectWidget {
  const HomeResponsiveGrid({
    super.key,
    required this.columns,
    required super.children,
    this.gap = homeCardGap,
    this.balanced = false,
  }) : assert(columns >= 2 && columns <= 3);

  final int columns;
  final double gap;
  final bool balanced;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHomeGrid(columns, gap, Directionality.of(context), balanced);

  @override
  void updateRenderObject(BuildContext context, _RenderHomeGrid renderObject) {
    renderObject
      ..columns = columns
      ..gap = gap
      ..textDirection = Directionality.of(context)
      ..balanced = balanced;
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
  _RenderHomeGrid(
    this._columns,
    this._gap,
    this._textDirection,
    this._balanced,
  );

  int _columns;
  double _gap;
  TextDirection _textDirection;
  bool _balanced;

  set balanced(bool value) {
    if (_balanced == value) return;
    _balanced = value;
    markNeedsLayout();
  }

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
    var top = 0.0;
    var used = 0;
    final row = <(RenderBox, int)>[];
    // Related rows receive matching visual edges. When cards differ by more
    // than this much, start a new row: never create a tall empty surface merely
    // to match a very different, content-rich card.
    const maxStretch = 108.0;

    double tileWidth(int span) => columnWidth * span + gap * (span - 1);
    void flush() {
      if (row.isEmpty) return;
      final unit = _balanced && used < _columns
          ? (width - gap * (used - 1)) / used
          : columnWidth;
      var left = 0.0;
      var rowHeight = 0.0;
      for (final (child, span) in row) {
        final w = unit * span + gap * (span - 1);
        if ((child.size.width - w).abs() > .01) {
          child.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
        }
        rowHeight = math.max(rowHeight, child.size.height);
      }
      final minHeight = row.map((e) => e.$1.size.height).reduce(math.min);
      final align = _balanced && rowHeight - minHeight <= maxStretch;
      for (final (child, span) in row) {
        final data = child.parentData! as HomeGridParentData;
        final w = unit * span + gap * (span - 1);
        if (align && child.size.height < rowHeight) {
          child.layout(
            BoxConstraints.tightFor(width: w, height: rowHeight),
            parentUsesSize: true,
          );
        }
        data.offset = Offset(
          _textDirection == TextDirection.ltr ? left : width - w - left,
          top,
        );
        left += w + gap;
      }
      top += rowHeight;
      row.clear();
      used = 0;
    }

    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as HomeGridParentData;
      final span = data.span == 0 ? _columns : math.min(data.span, _columns);
      child.layout(
        BoxConstraints.tightFor(width: tileWidth(span)),
        parentUsesSize: true,
      );
      if (child.size.height <= data.emptyHeight) {
        data.offset = Offset.zero;
        continue;
      }
      // Keep the saved order: only row boundaries change, not card positions
      // within the user's sequence. Full-width cards always get their own row.
      if (used + span > _columns) flush();
      if (_balanced && row.isNotEmpty) {
        final heights = [
          child.size.height,
          for (final e in row) e.$1.size.height,
        ];
        if (heights.reduce(math.max) - heights.reduce(math.min) > maxStretch) {
          flush();
        }
      }
      row.add((child, span));
      used += span;
      if (used == _columns) flush();
    }
    flush();
    size = constraints.constrain(Size(width, top));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

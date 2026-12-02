import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'vertical_align_box.dart';

/// One row of `display:table-cell` boxes: every cell stretches to the tallest
/// cell, as in a CSS table row.
///
/// Column widths follow the CSS auto table layout closely enough for email:
/// a percentage cell takes its share of the row first, then the auto cells
/// share what is left, each between its min-content and max-content width.
/// Only a row whose min-content widths cannot fit is scaled down as a whole,
/// so it never overflows.
class EqualHeightRow extends MultiChildRenderObjectWidget {
  /// Creates a row of equal-height cells. [widthPercents] holds each cell's
  /// percentage width, or null for an auto-width cell.
  const EqualHeightRow({
    super.key,
    required this.mainAxisAlignment,
    required this.textDirection,
    required this.widthPercents,
    required super.children,
  });

  /// Where the cells sit when they do not fill the row.
  final MainAxisAlignment mainAxisAlignment;

  /// The direction the cells are placed in; the ambient one when null.
  final TextDirection? textDirection;

  /// Each cell's percentage width, or null for an auto-width cell.
  final List<double?> widthPercents;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeightRow(
        mainAxisAlignment: mainAxisAlignment,
        textDirection: textDirection ?? Directionality.of(context),
        widthPercents: widthPercents,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderEqualHeightRow)
      ..mainAxisAlignment = mainAxisAlignment
      ..textDirection = textDirection ?? Directionality.of(context)
      ..widthPercents = widthPercents;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('mainAxisAlignment', mainAxisAlignment))
      ..add(EnumProperty('textDirection', textDirection, defaultValue: null))
      ..add(IterableProperty('widthPercents', widthPercents));
  }
}

class _EqualHeightParentData extends ContainerBoxParentData<RenderBox> {
  /// The constraints the child was last measured with, and the size it
  /// reported for them. See [_RenderEqualHeightRow.performLayout].
  BoxConstraints? measuredConstraints;
  Size? measuredSize;
}

class _RenderEqualHeightRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EqualHeightParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EqualHeightParentData> {
  _RenderEqualHeightRow({
    required this._mainAxisAlignment,
    required this._textDirection,
    required this._widthPercents,
  });

  MainAxisAlignment _mainAxisAlignment;

  set mainAxisAlignment(MainAxisAlignment value) {
    if (_mainAxisAlignment == value) return;
    _mainAxisAlignment = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;

  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  List<double?> _widthPercents;

  set widthPercents(List<double?> value) {
    if (listEquals(_widthPercents, value)) return;
    _widthPercents = value;
    markNeedsLayout();
  }

  /// Whether a child (or a property) may have changed since the last layout.
  /// While false, a child's measurement for unchanged constraints is reused
  /// instead of laying the child out again; see [performLayout].
  bool _mayHaveChanged = true;

  @override
  void markNeedsLayout() {
    _mayHaveChanged = true;
    super.markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualHeightParentData) {
      child.parentData = _EqualHeightParentData();
    }
  }

  double? _percentAt(int index) {
    if (index >= _widthPercents.length) return null;
    final percent = _widthPercents[index];
    return percent == null || percent <= 0 || !percent.isFinite
        ? null
        : percent;
  }

  List<RenderBox> get _children {
    final children = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      children.add(child);
      child = childAfter(child);
    }
    return children;
  }

  /// Each cell's width in a row at most [available] wide (infinite when the
  /// row is unbounded).
  List<double> _columnWidths(List<RenderBox> children, double available) {
    final bounded = available.isFinite;
    final widths = List<double>.filled(children.length, 0);
    final minimums = List<double>.filled(children.length, 0);
    final maximums = List<double>.filled(children.length, 0);
    final auto = <int>[];
    var percentTotal = 0.0;
    for (var i = 0; i < children.length; i++) {
      final percent = bounded ? _percentAt(i) : null;
      if (percent != null) {
        widths[i] = available * percent / 100;
        percentTotal += widths[i];
        minimums[i] = children[i].getMinIntrinsicWidth(double.infinity);
      } else {
        auto.add(i);
        minimums[i] = children[i].getMinIntrinsicWidth(double.infinity);
        maximums[i] = math.max(
          minimums[i],
          children[i].getMaxIntrinsicWidth(double.infinity),
        );
      }
    }
    if (!bounded) {
      for (final i in auto) {
        widths[i] = maximums[i];
      }
      return widths;
    }
    // Percentages over 100% are reduced to fit, as in a CSS table.
    if (percentTotal > available && percentTotal > 0) {
      final scale = available / percentTotal;
      for (var i = 0; i < widths.length; i++) {
        widths[i] *= scale;
      }
      percentTotal = available;
    }
    final remaining = available - percentTotal;
    var minTotal = 0.0;
    var maxTotal = 0.0;
    for (final i in auto) {
      minTotal += minimums[i];
      maxTotal += maximums[i];
    }
    for (final i in auto) {
      if (maxTotal <= remaining) {
        widths[i] = maximums[i];
      } else if (minTotal < remaining && maxTotal > minTotal) {
        final fraction = (remaining - minTotal) / (maxTotal - minTotal);
        widths[i] = minimums[i] + (maximums[i] - minimums[i]) * fraction;
      } else {
        widths[i] = minimums[i];
      }
    }
    // A row whose minimum widths overflow is scaled to fit rather than
    // painted past its container.
    final total = widths.fold<double>(0, (sum, width) => sum + width);
    if (total > available && total > 0) {
      final scale = available / total;
      for (var i = 0; i < widths.length; i++) {
        widths[i] *= scale;
      }
    }
    return widths;
  }

  /// The constraints a cell is measured with: its width, and an unbounded
  /// height (a CSS cell grows to its content).
  static BoxConstraints _measureConstraints(double width) =>
      BoxConstraints.tightFor(width: width);

  @override
  double computeMinIntrinsicWidth(double height) {
    var width = 0.0;
    for (final child in _children) {
      width += child.getMinIntrinsicWidth(double.infinity);
    }
    return width;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var width = 0.0;
    for (final child in _children) {
      width += math.max(
        child.getMinIntrinsicWidth(double.infinity),
        child.getMaxIntrinsicWidth(double.infinity),
      );
    }
    return width;
  }

  double _intrinsicHeight(
    double width,
    double Function(RenderBox child, double width) measure,
  ) {
    final children = _children;
    final widths = _columnWidths(children, width);
    var height = 0.0;
    for (var i = 0; i < children.length; i++) {
      height = math.max(height, measure(children[i], widths[i]));
    }
    return height;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(
    width,
    (child, width) => child.getMinIntrinsicHeight(width),
  );

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(
    width,
    (child, width) => child.getMaxIntrinsicHeight(width),
  );

  double _available(BoxConstraints constraints) =>
      constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity;

  Size _sizeFor(
    BoxConstraints constraints,
    List<double> widths,
    double contentHeight,
  ) {
    final total = widths.fold<double>(0, (sum, width) => sum + width);
    return constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : total,
        contentHeight,
      ),
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final children = _children;
    if (children.isEmpty) return constraints.smallest;
    final widths = _columnWidths(children, _available(constraints));
    var height = 0.0;
    for (var i = 0; i < children.length; i++) {
      height = math.max(
        height,
        children[i].getDryLayout(_measureConstraints(widths[i])).height,
      );
    }
    return _sizeFor(constraints, widths, height);
  }

  // The row reports no baseline (see computeDistanceToActualBaseline), and
  // its dry layout must agree.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => null;

  @override
  void performLayout() {
    final children = _children;
    if (children.isEmpty) {
      size = constraints.smallest;
      _mayHaveChanged = false;
      return;
    }
    // Measuring a cell and then stretching it gives the cell two different
    // constraints. A nested row would then lay its own cells out twice per
    // layout of this row, doubling the work at every nesting level. A clean
    // cell measured with the same constraints before has not changed, so its
    // measurement is reused and only the stretch below lays it out (and that
    // layout returns at once when the constraints have not changed either).
    final reuse = !_mayHaveChanged;
    _mayHaveChanged = false;
    final widths = _columnWidths(children, _available(constraints));
    final heights = List<double>.filled(children.length, 0);
    var contentHeight = 0.0;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final data = child.parentData! as _EqualHeightParentData;
      final measure = _measureConstraints(widths[i]);
      if (!reuse ||
          data.measuredConstraints != measure ||
          data.measuredSize == null) {
        child.layout(measure, parentUsesSize: true);
        data
          ..measuredConstraints = measure
          ..measuredSize = child.size;
      }
      heights[i] = data.measuredSize!.height;
      contentHeight = math.max(contentHeight, heights[i]);
    }
    size = _sizeFor(constraints, widths, contentHeight);
    final rowHeight = size.height;

    var totalWidth = 0.0;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      // Every cell is stretched to the row, so its backgrounds fill it and
      // percentage heights inside resolve against it, as in a browser. The
      // constraints are not tight, so a later change inside the cell (an image
      // decoding) still reaches this row; see [stretchedCellConstraints].
      child.layout(
        stretchedCellConstraints(widths[i], rowHeight),
        parentUsesSize: true,
      );
      totalWidth += widths[i];
    }

    final freeSpace = math.max(0.0, size.width - totalWidth);
    final startOffset = switch (_mainAxisAlignment) {
      MainAxisAlignment.end => freeSpace,
      MainAxisAlignment.center => freeSpace / 2,
      _ => 0.0,
    };

    final rtl = _textDirection == TextDirection.rtl;
    var x = rtl ? size.width - startOffset : startOffset;
    for (var i = 0; i < children.length; i++) {
      final data = children[i].parentData! as _EqualHeightParentData;
      if (rtl) {
        x -= widths[i];
        data.offset = Offset(x, 0);
      } else {
        data.offset = Offset(x, 0);
        x += widths[i];
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('mainAxisAlignment', _mainAxisAlignment))
      ..add(EnumProperty('textDirection', _textDirection))
      ..add(IterableProperty('widthPercents', _widthPercents));
  }
}

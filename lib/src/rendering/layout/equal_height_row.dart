import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'vertical_align_box.dart';

/// One row of `display:table-cell` boxes, as in a CSS table row.
///
/// Column widths follow the CSS auto table layout closely enough for email:
/// a percentage cell takes its share of the row first; the remaining width
/// goes to fixed-width cells (their px width, a preference) and auto cells
/// (between their min-content and max-content widths). When that does not fit,
/// fixed cells narrow toward their min-content widths, as browsers narrow px
/// columns on a small screen. Only a row whose min-content widths cannot fit
/// is scaled down as a whole, so it never overflows.
///
/// With [crossAxisAlignment] `stretch` (the default) every cell stretches to
/// the tallest cell; otherwise cells keep their heights and are aligned.
class EqualHeightRow extends MultiChildRenderObjectWidget {
  /// Creates a row of cells. [widthPercents] holds each cell's percentage
  /// width, and [fixedWidths] its px width; a cell with neither is auto.
  const EqualHeightRow({
    super.key,
    required this.mainAxisAlignment,
    required this.textDirection,
    required this.widthPercents,
    this.fixedWidths = const [],
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    required super.children,
  });

  /// Where the cells sit when they do not fill the row.
  final MainAxisAlignment mainAxisAlignment;

  /// The direction the cells are placed in; the ambient one when null.
  final TextDirection? textDirection;

  /// Each cell's percentage width, or null.
  final List<double?> widthPercents;

  /// Each cell's preferred px width (its border box), or null.
  final List<double?> fixedWidths;

  /// How cells of different heights are placed: `stretch` makes every cell
  /// as tall as the row; `start`, `center` and `end` keep their heights.
  final CrossAxisAlignment crossAxisAlignment;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeightRow(
        mainAxisAlignment: mainAxisAlignment,
        textDirection: textDirection ?? Directionality.of(context),
        widthPercents: widthPercents,
        fixedWidths: fixedWidths,
        crossAxisAlignment: crossAxisAlignment,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderEqualHeightRow)
      ..mainAxisAlignment = mainAxisAlignment
      ..textDirection = textDirection ?? Directionality.of(context)
      ..widthPercents = widthPercents
      ..fixedWidths = fixedWidths
      ..crossAxisAlignment = crossAxisAlignment;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(EnumProperty('mainAxisAlignment', mainAxisAlignment))
      ..add(EnumProperty('crossAxisAlignment', crossAxisAlignment))
      ..add(EnumProperty('textDirection', textDirection, defaultValue: null))
      ..add(IterableProperty('widthPercents', widthPercents))
      ..add(IterableProperty('fixedWidths', fixedWidths));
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
    required this._fixedWidths,
    required this._crossAxisAlignment,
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

  List<double?> _fixedWidths;

  set fixedWidths(List<double?> value) {
    if (listEquals(_fixedWidths, value)) return;
    _fixedWidths = value;
    markNeedsLayout();
  }

  CrossAxisAlignment _crossAxisAlignment;

  set crossAxisAlignment(CrossAxisAlignment value) {
    if (_crossAxisAlignment == value) return;
    _crossAxisAlignment = value;
    markNeedsLayout();
  }

  bool get _stretch => _crossAxisAlignment == CrossAxisAlignment.stretch;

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

  static double? _positive(List<double?> values, int index) {
    if (index >= values.length) return null;
    final value = values[index];
    return value == null || value <= 0 || !value.isFinite ? null : value;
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

  static double _sum(Iterable<double> values) =>
      values.fold(0.0, (sum, value) => sum + value);

  /// Each cell's width in a row at most [available] wide (infinite when the
  /// row is unbounded).
  List<double> _columnWidths(List<RenderBox> children, double available) {
    final bounded = available.isFinite;
    final count = children.length;
    final widths = List<double>.filled(count, 0);
    final minimums = List<double>.filled(count, 0);
    final preferred = List<double>.filled(count, 0);
    final auto = <int>[];
    final fixed = <int>[];
    var percentTotal = 0.0;
    for (var i = 0; i < count; i++) {
      final child = children[i];
      minimums[i] = child.getMinIntrinsicWidth(double.infinity);
      final percent = bounded ? _positive(_widthPercents, i) : null;
      final px = _positive(_fixedWidths, i);
      if (percent != null) {
        widths[i] = available * percent / 100;
        percentTotal += widths[i];
      } else if (px != null) {
        fixed.add(i);
        preferred[i] = math.max(px, minimums[i]);
      } else {
        auto.add(i);
        preferred[i] = math.max(
          minimums[i],
          child.getMaxIntrinsicWidth(double.infinity),
        );
      }
    }
    if (!bounded) {
      for (final i in [...fixed, ...auto]) {
        widths[i] = preferred[i];
      }
      return widths;
    }
    // Percentages over 100% are reduced to fit, as in a CSS table.
    if (percentTotal > available && percentTotal > 0) {
      final scale = available / percentTotal;
      for (var i = 0; i < count; i++) {
        widths[i] *= scale;
      }
      percentTotal = available;
    }
    final remaining = available - percentTotal;
    final fixedPreferred = _sum(fixed.map((i) => preferred[i]));
    final fixedMinimum = _sum(fixed.map((i) => minimums[i]));
    final autoPreferred = _sum(auto.map((i) => preferred[i]));
    final autoMinimum = _sum(auto.map((i) => minimums[i]));
    double share(double minimum, double maximum, double fraction) =>
        minimum + (maximum - minimum) * fraction.clamp(0.0, 1.0);
    if (fixedPreferred + autoPreferred <= remaining) {
      for (final i in [...fixed, ...auto]) {
        widths[i] = preferred[i];
      }
    } else if (fixedPreferred + autoMinimum <= remaining) {
      // Fixed cells keep their widths; auto cells share the rest between
      // their min-content and max-content widths.
      final fraction = autoPreferred > autoMinimum
          ? (remaining - fixedPreferred - autoMinimum) /
                (autoPreferred - autoMinimum)
          : 0.0;
      for (final i in fixed) {
        widths[i] = preferred[i];
      }
      for (final i in auto) {
        widths[i] = share(minimums[i], preferred[i], fraction);
      }
    } else {
      // Auto cells are at their min-content widths; fixed cells narrow from
      // their widths toward theirs.
      final fraction = fixedPreferred > fixedMinimum
          ? (remaining - autoMinimum - fixedMinimum) /
                (fixedPreferred - fixedMinimum)
          : 0.0;
      for (final i in fixed) {
        widths[i] = share(minimums[i], preferred[i], fraction);
      }
      for (final i in auto) {
        widths[i] = minimums[i];
      }
    }
    // A row whose minimum widths overflow is scaled to fit rather than
    // painted past its container.
    final total = _sum(widths);
    if (total > available && total > 0) {
      final scale = available / total;
      for (var i = 0; i < count; i++) {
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
  double computeMinIntrinsicWidth(double height) => _sum(
    _children.map((child) => child.getMinIntrinsicWidth(double.infinity)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) {
    final children = _children;
    var width = 0.0;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final minimum = child.getMinIntrinsicWidth(double.infinity);
      final px = _positive(_fixedWidths, i);
      width += math.max(
        minimum,
        px ?? child.getMaxIntrinsicWidth(double.infinity),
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
  ) => constraints.constrain(
    Size(
      constraints.hasBoundedWidth ? constraints.maxWidth : _sum(widths),
      contentHeight,
    ),
  );

  /// The widths, measured heights and size a layout under [constraints]
  /// produces, from dry layouts.
  ({List<double> widths, List<double> heights, Size size}) _dryRow(
    List<RenderBox> children,
    BoxConstraints constraints,
  ) {
    final widths = _columnWidths(children, _available(constraints));
    final heights = [
      for (var i = 0; i < children.length; i++)
        children[i].getDryLayout(_measureConstraints(widths[i])).height,
    ];
    final height = heights.fold(0.0, math.max);
    return (
      widths: widths,
      heights: heights,
      size: _sizeFor(constraints, widths, height),
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final children = _children;
    if (children.isEmpty) return constraints.smallest;
    return _dryRow(children, constraints).size;
  }

  BoxConstraints _finalConstraints(double width, double rowHeight) => _stretch
      ? stretchedCellConstraints(width, rowHeight)
      : _measureConstraints(width);

  double _cellTop(double rowHeight, double cellHeight) {
    final free = math.max(0.0, rowHeight - cellHeight);
    return switch (_crossAxisAlignment) {
      CrossAxisAlignment.center => free / 2,
      CrossAxisAlignment.end => free,
      _ => 0.0,
    };
  }

  // Like a CSS table, the row's baseline is its first cell's (the first, in
  // child order, that has one). Mirrors computeDistanceToActualBaseline.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final children = _children;
    if (children.isEmpty) return null;
    final row = _dryRow(children, constraints);
    for (var i = 0; i < children.length; i++) {
      final result = children[i].getDryBaseline(
        _finalConstraints(row.widths[i], row.size.height),
        baseline,
      );
      if (result != null) {
        return result + _cellTop(row.size.height, row.heights[i]);
      }
    }
    return null;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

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
      // A stretched cell fills the row, so its backgrounds fill it and
      // percentage heights inside resolve against it, as in a browser. The
      // constraints are not tight, so a later change inside the cell (an image
      // decoding) still reaches this row; see [stretchedCellConstraints].
      children[i].layout(
        _finalConstraints(widths[i], rowHeight),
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
      final y = _cellTop(rowHeight, heights[i]);
      if (rtl) {
        x -= widths[i];
        data.offset = Offset(x, y);
      } else {
        data.offset = Offset(x, y);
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
      ..add(EnumProperty('crossAxisAlignment', _crossAxisAlignment))
      ..add(EnumProperty('textDirection', _textDirection))
      ..add(IterableProperty('widthPercents', _widthPercents))
      ..add(IterableProperty('fixedWidths', _fixedWidths));
  }
}

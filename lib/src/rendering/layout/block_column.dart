import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../html_build_result.dart';
import 'dry_baseline.dart';
import 'positioned_box.dart' show cssPaintOrder;

/// The space of a collapsed vertical margin between two boxes of a block
/// flow, resolved during layout: its percentages (`margin-top: 10%`,
/// `calc(10% + 20px)`) against the width of the containing block, which is
/// the width this gap is laid out at.
///
/// In a [CssBlockColumn] (and a float flow) a negative margin moves the
/// boxes after it up: the column advances by [RenderCssMarginGap.extent],
/// which may be negative. Anywhere else the gap is a spacer of the
/// margin's positive size.
class CssMarginGap extends LeafRenderObjectWidget {
  /// Creates the space of [margin].
  const CssMarginGap(
    this.margin, {
    super.key,
    this.allowNegative = true,
    this.less = HtmlCollapsedMargin.zero,
  });

  /// The collapsed margin.
  final HtmlCollapsedMargin margin;

  /// A margin already placed before the gap: the gap is what [margin]
  /// adds to it (the space between a float placed after the margin of the
  /// block before it and the block after it).
  final HtmlCollapsedMargin less;

  /// Whether a negative margin moves the boxes after it up; when false it
  /// takes no space.
  final bool allowNegative;

  @override
  RenderCssMarginGap createRenderObject(BuildContext context) =>
      RenderCssMarginGap(margin, allowNegative: allowNegative, less: less);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssMarginGap renderObject,
  ) {
    renderObject
      ..margin = margin
      ..allowNegative = allowNegative
      ..less = less;
  }
}

/// The render object of a [CssMarginGap].
class RenderCssMarginGap extends RenderBox {
  /// Creates the gap of [margin].
  RenderCssMarginGap(
    this._margin, {
    this._allowNegative = true,
    this._less = HtmlCollapsedMargin.zero,
  });

  HtmlCollapsedMargin _less;
  set less(HtmlCollapsedMargin value) {
    if (value == _less) return;
    _less = value;
    markNeedsLayout();
  }

  HtmlCollapsedMargin _margin;

  /// The collapsed margin.
  HtmlCollapsedMargin get margin => _margin;
  set margin(HtmlCollapsedMargin value) {
    if (value == _margin) return;
    _margin = value;
    markNeedsLayout();
  }

  bool _allowNegative;
  set allowNegative(bool value) {
    if (value == _allowNegative) return;
    _allowNegative = value;
    markNeedsLayout();
  }

  /// The signed space the margin takes in a containing block [width] px
  /// wide.
  double extentAt(double width) {
    final base = width.isFinite ? width : 0.0;
    final value = _margin.resolve(base) - _less.resolve(base);
    if (!value.isFinite) return 0;
    return _allowNegative ? value : math.max(0, value);
  }

  /// The signed space the margin took at the last layout.
  double get extent => _extent;
  double _extent = 0;

  @override
  bool get sizedByParent => false;

  @override
  void performLayout() {
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
    _extent = extentAt(width);
    size = constraints.constrain(Size(width, math.max(0, _extent)));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
    return constraints.constrain(Size(width, math.max(0, extentAt(width))));
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      math.max(0, extentAt(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      math.max(0, extentAt(width));

  @override
  bool hitTestSelf(Offset position) => false;
}

/// [child] with the space of [top] and [bottom] margins above and below it
/// (negative margins take none): [Padding] for fixed margins, a
/// [CssBlockColumn] of gaps for margins with a percentage.
Widget withVerticalMargins(
  Widget child, {
  HtmlCollapsedMargin top = HtmlCollapsedMargin.zero,
  HtmlCollapsedMargin bottom = HtmlCollapsedMargin.zero,
}) {
  if (top.dependsOnWidth || bottom.dependsOnWidth) {
    return CssBlockColumn(
      children: [
        if (!top.isZero) CssMarginGap(top, allowNegative: false),
        child,
        if (!bottom.isZero) CssMarginGap(bottom, allowNegative: false),
      ],
    );
  }
  final before = math.max(0.0, top.size);
  final after = math.max(0.0, bottom.size);
  if (before == 0 && after == 0) return child;
  return Padding(
    padding: EdgeInsets.only(top: before, bottom: after),
    child: child,
  );
}

/// The boxes of a block flow top to bottom, each as wide as the column,
/// with the [CssMarginGap]s between them resolved during layout.
///
/// Unlike a [Column], a negative gap moves the boxes after it up over the
/// ones before it, and the next box starts at the bottom of the box before
/// it even when an earlier box reaches lower: the column ends at the bottom
/// of its last box (CSS 2.1 §10.6.3), never above its top.
class CssBlockColumn extends MultiChildRenderObjectWidget {
  /// Creates the column.
  const CssBlockColumn({super.key, required super.children});

  @override
  RenderCssBlockColumn createRenderObject(BuildContext context) =>
      RenderCssBlockColumn();
}

/// The render object of a [CssBlockColumn].
class RenderCssBlockColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BlockColumnParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BlockColumnParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BlockColumnParentData) {
      child.parentData = _BlockColumnParentData();
    }
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) =>
      constraints.maxWidth.isFinite
      ? BoxConstraints.tightFor(width: constraints.maxWidth)
      : const BoxConstraints();

  /// Runs over the children top to bottom: [measure] gives a box's height,
  /// [place] is told each child's top. Returns the bottom of the last box.
  double _run(
    double width,
    double Function(RenderBox child) measure, {
    void Function(RenderBox child, double top)? place,
  }) {
    var y = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      place?.call(child, y);
      if (child is RenderCssMarginGap) {
        y += child.extentAt(width);
      } else {
        y += measure(child);
      }
    }
    return y;
  }

  double _widest(double Function(RenderBox child) measure) {
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is! RenderCssMarginGap) {
        widest = math.max(widest, measure(child));
      }
    }
    return widest;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _widest((child) => child.getMinIntrinsicWidth(double.infinity));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _widest((child) => child.getMaxIntrinsicWidth(double.infinity));

  @override
  double computeMinIntrinsicHeight(double width) =>
      math.max(0, _run(width, (child) => child.getMinIntrinsicHeight(width)));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      math.max(0, _run(width, (child) => child.getMaxIntrinsicHeight(width)));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final inner = _childConstraints(constraints);
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _widest((child) => child.getDryLayout(inner).width);
    final height = _run(
      constraints.maxWidth,
      (child) => child.getDryLayout(inner).height,
    );
    return constraints.constrain(Size(width, math.max(0, height)));
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final inner = _childConstraints(constraints);
    double? result;
    _run(
      constraints.maxWidth,
      (child) => child.getDryLayout(inner).height,
      place: (child, top) {
        if (result != null || child is RenderCssMarginGap) return;
        final childBaseline = cssDryBaselineOf(child, inner, baseline);
        if (childBaseline != null) result = top + childBaseline;
      },
    );
    return result;
  }

  @override
  void performLayout() {
    final inner = _childConstraints(constraints);
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(inner, parentUsesSize: true);
      if (child is! RenderCssMarginGap) {
        widest = math.max(widest, child.size.width);
      }
    }
    final height = _run(
      constraints.maxWidth,
      (child) => child.size.height,
      place: (child, top) =>
          (child.parentData! as _BlockColumnParentData).offset = Offset(0, top),
    );
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : widest;
    size = constraints.constrain(Size(width, math.max(0, height)));
    _paintOrder = cssPaintOrder(_children(), (_) => false, deep: false);
  }

  Iterable<RenderBox> _children() sync* {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      yield child;
    }
  }

  // The children in painting order when some draw an outline (painted
  // after the boxes around them), else null.
  List<RenderBox>? _paintOrder;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) continue;
      final result = child.getDistanceToActualBaseline(baseline);
      if (result != null) {
        return result + (child.parentData! as _BlockColumnParentData).offset.dy;
      }
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final order = _paintOrder;
    if (order == null) {
      defaultPaint(context, offset);
      return;
    }
    for (final child in order) {
      final data = child.parentData! as _BlockColumnParentData;
      context.paintChild(child, data.offset + offset);
    }
  }

  // A box moved up by a negative margin, or one reaching below the column,
  // is still hit where it is drawn.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final order = _paintOrder;
    if (order == null) {
      return defaultHitTestChildren(result, position: position);
    }
    for (final child in order.reversed) {
      final data = child.parentData! as _BlockColumnParentData;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}

class _BlockColumnParentData extends ContainerBoxParentData<RenderBox> {}

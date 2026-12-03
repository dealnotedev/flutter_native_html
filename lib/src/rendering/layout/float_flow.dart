import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import 'block_column.dart';
import 'dry_baseline.dart';

/// CSS floats with the block content after them, at block granularity.
///
/// The first child is a float ([right], [floatWidth]); a child wrapped in
/// a [FloatFlowItem] with a `float` side is another float, placed like a
/// browser places it: on its side, beside the floats already there, below
/// them when the line has no room left, never above an earlier float.
/// Every other child is a block of the flow: it sits beside the floats
/// that are next to its top edge, narrowed to the space between them, and
/// takes the full width below them. A [FloatFlowItem] with `clear` starts
/// below the floats of those sides, and a block that must not overlap
/// floats ([FloatAvoider]: a table, a block image, a box with its own
/// formatting context) that does not fit beside them moves below.
///
/// Browsers wrap per line; a block that starts beside a float stays narrow
/// here to its end. A block that would mostly run on below the floats
/// starts beneath them. Auto-sized floats also move a block below when the
/// remaining column is narrow and measurably increases the block's height.
class FloatFlow extends MultiChildRenderObjectWidget {
  const FloatFlow({
    super.key,
    this.floatWidth,
    required this.right,
    this.exactWidth = false,
    required super.children,
  });

  /// The first float's known width: a legacy `align` table's, kept to at
  /// most half the line, or with [exactWidth] a CSS float's, kept to the
  /// line. Null sizes the float to its own (intrinsic) width, up to the
  /// line.
  final double? floatWidth;

  /// Whether the first float floats right.
  final bool right;

  /// Whether [floatWidth] is the first float's CSS width rather than an
  /// estimate kept to half the line.
  final bool exactWidth;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderFloatFlow(
    floatWidth: floatWidth,
    right: right,
    exactWidth: exactWidth,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as RenderFloatFlow)
      ..floatWidth = floatWidth
      ..right = right
      ..exactWidth = exactWidth;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('floatWidth', floatWidth, ifNull: 'intrinsic'))
      ..add(
        FlagProperty('right', value: right, ifTrue: 'right', ifFalse: 'left'),
      );
  }
}

/// The CSS `clear` sides of a block or float in a [FloatFlow].
enum FloatClear {
  /// Clears no float.
  none,

  /// Starts below the left floats.
  left,

  /// Starts below the right floats.
  right,

  /// Starts below every float.
  both;

  /// The value of a CSS `clear` keyword, or [none].
  static FloatClear parse(String? value) => switch (value) {
    'left' => left,
    'right' => right,
    'both' || 'all' => both,
    _ => none,
  };

  /// Whether a float on [side] (`left` or `right`) is cleared.
  bool clears(String side) =>
      this == both || (side == 'left' ? this == left : this == right);
}

/// Places a child of a [FloatFlow]: as another float ([float] is `left` or
/// `right`, [width] its CSS width or null for its own width), or as a
/// block that clears floats ([clear]).
class FloatFlowItem extends ParentDataWidget<FloatFlowParentData> {
  /// Configures [child] in its [FloatFlow].
  const FloatFlowItem({
    super.key,
    this.float,
    this.width,
    this.halfLine = false,
    this.clear = FloatClear.none,
    required super.child,
  });

  /// The float's side, or null for a block of the flow.
  final String? float;

  /// The float's width, or null to size it to its content.
  final double? width;

  /// Whether [width] is an estimate kept to at most half the line (a
  /// legacy `align` table).
  final bool halfLine;

  /// The floats this float or block starts below.
  final FloatClear clear;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as FloatFlowParentData;
    if (data.float == float &&
        data.width == width &&
        data.halfLine == halfLine &&
        data.clear == clear) {
      return;
    }
    data
      ..float = float
      ..width = width
      ..halfLine = halfLine
      ..clear = clear;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => FloatFlow;
}

/// A block that must not overlap floats (CSS 2.1 §9.5: a table, a
/// block-level replaced element or a box with its own formatting context):
/// in a [FloatFlow] it moves below the floats when it is wider than the
/// space beside them. Elsewhere it changes nothing.
///
/// Its width is [width] px, or [fraction] of the flow's width, or with
/// neither its min-content width (it shrinks to the space beside the
/// floats).
class FloatAvoider extends SingleChildRenderObjectWidget {
  /// Marks [child] as a block that avoids floats.
  const FloatAvoider({super.key, this.width, this.fraction, super.child});

  /// The block's width in px, margins included.
  final double? width;

  /// The block's width as a fraction of the flow's width.
  final double? fraction;

  @override
  RenderFloatAvoider createRenderObject(BuildContext context) =>
      RenderFloatAvoider(width: width, fraction: fraction);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFloatAvoider renderObject,
  ) {
    renderObject
      ..width = width
      ..fraction = fraction;
  }
}

/// The render object of a [FloatAvoider].
class RenderFloatAvoider extends RenderProxyBox {
  /// Creates the marker.
  RenderFloatAvoider({double? width, double? fraction})
    : _width = width, // ignore: prefer_initializing_formals
      _fraction = fraction; // ignore: prefer_initializing_formals

  double? _width;
  set width(double? value) {
    if (value == _width) return;
    _width = value;
    parent?.markNeedsLayout();
  }

  double? _fraction;
  set fraction(double? value) {
    if (value == _fraction) return;
    _fraction = value;
    parent?.markNeedsLayout();
  }

  /// The width the block needs in a flow [flowWidth] px wide.
  double requiredWidth(double flowWidth) {
    final fixed = _width;
    if (fixed != null) return fixed;
    final fraction = _fraction;
    if (fraction != null && flowWidth.isFinite) return fraction * flowWidth;
    return getMinIntrinsicWidth(double.infinity);
  }
}

const _epsilon = 1e-6;

/// The [FloatAvoider] that [child] is, or wraps in single-child proxies
/// (semantics, link regions), or null.
RenderFloatAvoider? _avoiderOf(RenderBox child) {
  RenderObject? node = child;
  for (var depth = 0; node != null && depth < 8; depth++) {
    if (node is RenderFloatAvoider) return node;
    if (node is! RenderProxyBox) return null;
    node = node.child;
  }
  return null;
}

/// [box], the border box of a block with [style] that must not overlap
/// floats, marked with the width it needs (its CSS `width` and
/// horizontal margins; with an auto width, its min-content width).
Widget avoidingFloats(Widget box, HtmlStyle style, double rootFontSize) {
  final width = style.width;
  final fontSize = style.resolvedFontSize;
  double px(CssLength? length) {
    if (length == null || length.isAuto || length.hasPercentage) return 0;
    final value = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    return value != null && value.isFinite && value > 0 ? value : 0;
  }

  if (width == null || width.isAuto || width.isCalc) {
    return FloatAvoider(child: box);
  }
  if (width.unit == CssLengthUnit.percent) {
    return FloatAvoider(fraction: width.value / 100, child: box);
  }
  double border(CssBorderSide? side) =>
      side == null || side.style.isNone || !side.width.isFinite
      ? 0
      : math.max(0.0, side.width);
  final edges =
      style.boxSizing == CssBoxSizing.borderBox ||
          style.display == CssDisplay.table
      ? 0.0
      : px(style.padding?.left) +
            px(style.padding?.right) +
            border(style.borders?.left) +
            border(style.borders?.right);
  return FloatAvoider(
    width: px(width) + edges + px(style.margin?.left) + px(style.margin?.right),
    child: box,
  );
}

/// The parent data of a [FloatFlow]'s children (see [FloatFlowItem]).
class FloatFlowParentData extends ContainerBoxParentData<RenderBox> {
  /// The float's side, or null for a block.
  String? float;

  /// The float's width, or null for its own.
  double? width;

  /// Whether [width] is kept to at most half the line.
  bool halfLine = false;

  /// The floats the child starts below.
  FloatClear clear = FloatClear.none;
}

/// A float placed by [RenderFloatFlow._run].
class _Placed {
  _Placed(this.rect, this.side, {required this.sized});

  final Rect rect;
  final String side;

  /// Whether the float has a known width (not sized to its content).
  final bool sized;

  bool overlaps(double top, double bottom) =>
      rect.top < bottom - _epsilon && rect.bottom > top + _epsilon;
}

class RenderFloatFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, FloatFlowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, FloatFlowParentData> {
  RenderFloatFlow({
    required double? floatWidth,
    required bool right,
    bool exactWidth = false,
  }) : _floatWidth = floatWidth, // ignore: prefer_initializing_formals
       _right = right, // ignore: prefer_initializing_formals
       _exactWidth = exactWidth; // ignore: prefer_initializing_formals

  double? _floatWidth;
  set floatWidth(double? value) {
    if (value == _floatWidth) return;
    _floatWidth = value;
    markNeedsLayout();
  }

  bool _right;
  set right(bool value) {
    if (value == _right) return;
    _right = value;
    markNeedsLayout();
  }

  bool _exactWidth;
  set exactWidth(bool value) {
    if (value == _exactWidth) return;
    _exactWidth = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FloatFlowParentData) {
      child.parentData = FloatFlowParentData();
    }
  }

  /// The side of [child] when it is a float, else null.
  String? _floatSide(RenderBox child) {
    final data = child.parentData! as FloatFlowParentData;
    if (data.float != null) return data.float;
    if (identical(child, firstChild)) return _right ? 'right' : 'left';
    return null;
  }

  /// The width [child], a float, may take in a line [width] px wide, and
  /// whether it has a known width.
  (double, bool) _floatSlot(RenderBox child, double width) {
    final data = child.parentData! as FloatFlowParentData;
    final first = data.float == null;
    final fixed = first ? _floatWidth : data.width;
    final half = first ? !_exactWidth : data.halfLine;
    if (fixed != null) {
      if (!width.isFinite) return (fixed, true);
      return (math.min(fixed, half ? width / 2 : width), true);
    }
    final own = child.getMaxIntrinsicWidth(double.infinity);
    return (width.isFinite ? math.min(own, width) : own, false);
  }

  /// Lays out every child for [width] (or, when [measure], only estimates
  /// heights from intrinsics, as Column does); returns the total height.
  /// Offsets are written only for a real layout; a measuring run reports each
  /// child's estimated position and constraints to [place] instead.
  double _run(
    double width, {
    required bool measure,
    void Function(RenderBox child, double y, BoxConstraints constraints)? place,
  }) {
    if (firstChild == null) return 0;
    if (!width.isFinite) width = computeMaxIntrinsicWidth(double.infinity);
    final floats = <_Placed>[];
    var floatTop = 0.0;

    double clearance(FloatClear clear) {
      var y = 0.0;
      if (clear == FloatClear.none) return y;
      for (final float in floats) {
        if (clear.clears(float.side)) y = math.max(y, float.rect.bottom);
      }
      return y;
    }

    // The space between the floats next to the band [top, bottom).
    ({double left, double right, double? bottom, bool sized}) band(
      double top,
      double bottom,
    ) {
      var left = 0.0;
      var right = width;
      double? lowest;
      var sized = true;
      for (final float in floats) {
        if (!float.overlaps(top, bottom)) continue;
        if (float.side == 'left') {
          left = math.max(left, float.rect.right);
        } else {
          right = math.min(right, float.rect.left);
        }
        lowest = math.max(lowest ?? 0, float.rect.bottom);
        sized = sized && float.sized;
      }
      return (left: left, right: right, bottom: lowest, sized: sized);
    }

    // The nearest float bottom below [y] among the floats next to it.
    double? nextBottom(double y) {
      double? next;
      for (final float in floats) {
        if (float.rect.top <= y + _epsilon &&
            float.rect.bottom > y + _epsilon) {
          next = math.min(next ?? double.infinity, float.rect.bottom);
        }
      }
      return next;
    }

    void setOffset(RenderBox child, Offset offset) =>
        (child.parentData! as FloatFlowParentData).offset = offset;

    double heightFor(RenderBox child, double childWidth) {
      if (measure) return child.getMaxIntrinsicHeight(childWidth);
      child.layout(
        BoxConstraints.tightFor(width: childWidth),
        parentUsesSize: true,
      );
      return child.size.height;
    }

    var y = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) {
        // A collapsed margin between the blocks: resolved against the
        // whole width, and a negative one moves the next block up.
        if (measure) {
          place?.call(child, y, BoxConstraints.tightFor(width: width));
        } else {
          child.layout(
            BoxConstraints.tightFor(width: width),
            parentUsesSize: true,
          );
          setOffset(child, Offset(0, y));
        }
        y += child.extentAt(width);
        continue;
      }
      final data = child.parentData! as FloatFlowParentData;
      final side = _floatSide(child);
      if (side != null) {
        final (slot, sized) = _floatSlot(child, width);
        final Size size;
        if (measure) {
          final w = math.min(child.getMaxIntrinsicWidth(double.infinity), slot);
          size = Size(w, child.getMaxIntrinsicHeight(w));
          place?.call(child, 0, BoxConstraints(maxWidth: slot));
        } else {
          child.layout(BoxConstraints(maxWidth: slot), parentUsesSize: true);
          size = child.size;
        }
        // A float's top is not above an earlier float's, nor above the
        // content before it; it moves down until the line has room.
        var top = math.max(math.max(y, floatTop), clearance(data.clear));
        var room = band(top, top + math.max(size.height, 1));
        while (room.bottom != null &&
            room.right - room.left < size.width - 0.5) {
          final next = nextBottom(top);
          if (next == null || next <= top) break;
          top = next;
          room = band(top, top + math.max(size.height, 1));
        }
        final x = side == 'right' ? room.right - size.width : room.left;
        floats.add(_Placed(Offset(x, top) & size, side, sized: sized));
        floatTop = top;
        if (!measure) setOffset(child, Offset(x, top));
        continue;
      }
      y = math.max(y, clearance(data.clear));
      final avoider = _avoiderOf(child);
      var left = 0.0;
      var childWidth = width;
      double height;
      while (true) {
        final room = band(y, y + 1);
        if (room.bottom == null) {
          left = 0;
          childWidth = width;
          height = heightFor(child, width);
          break;
        }
        final beside = math.max(0.0, room.right - room.left);
        final below = room.bottom!;
        // No room, or a block that must not overlap floats and is wider
        // than the space beside them: below the floats.
        if (beside <= 0 ||
            (avoider != null && avoider.requiredWidth(width) > beside + 0.5)) {
          y = nextBottom(y) ?? below;
          continue;
        }
        height = heightFor(child, beside);
        // A browser wraps only the lines beside the floats; a block can't
        // split here, so one that would mostly run on below them starts
        // under them at full width instead of staying narrow to its end.
        if (avoider == null && height > 2 * (below - y)) {
          y = below;
          continue;
        }
        // Next to an auto-sized float, check actual layout in a narrow
        // slot so a short caption can still sit beside it.
        if (!room.sized && beside < math.max(120.0, width * 0.3)) {
          final full = heightFor(child, width);
          if (height > full + 0.5) {
            y = below;
            continue;
          }
          if (!measure) height = heightFor(child, beside);
        }
        left = room.left;
        childWidth = beside;
        break;
      }
      if (measure) {
        place?.call(child, y, BoxConstraints.tightFor(width: childWidth));
      } else {
        setOffset(child, Offset(left, y));
      }
      y += height;
    }
    var bottom = y;
    for (final float in floats) {
      bottom = math.max(bottom, float.rect.bottom);
    }
    return bottom;
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    size = constraints.constrain(Size(width, _run(width, measure: false)));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    return constraints.constrain(Size(width, _run(width, measure: true)));
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) continue;
      widest = math.max(widest, child.getMinIntrinsicWidth(height));
    }
    return widest;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var floats = 0.0;
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child is RenderCssMarginGap) continue;
      if (_floatSide(child) != null) {
        final data = child.parentData! as FloatFlowParentData;
        final fixed = data.float == null ? _floatWidth : data.width;
        floats += fixed ?? child.getMaxIntrinsicWidth(height);
      } else {
        widest = math.max(widest, child.getMaxIntrinsicWidth(height));
      }
    }
    return floats + widest;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _run(width, measure: true);

  @override
  double computeMaxIntrinsicHeight(double width) => _run(width, measure: true);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  // Mirrors computeDistanceToActualBaseline: the first child (in child order,
  // so the float first) that has a baseline, at the position the measuring
  // run of computeDryLayout gives it.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    final placements = <(RenderBox, double, BoxConstraints)>[];
    _run(
      width,
      measure: true,
      place: (child, y, childConstraints) =>
          placements.add((child, y, childConstraints)),
    );
    for (final (child, y, childConstraints) in placements) {
      if (child is RenderCssMarginGap) continue;
      final result = cssDryBaselineOf(child, childConstraints, baseline);
      if (result != null) return result + y;
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('floatWidth', _floatWidth, ifNull: 'intrinsic'))
      ..add(
        FlagProperty('right', value: _right, ifTrue: 'right', ifFalse: 'left'),
      );
  }
}

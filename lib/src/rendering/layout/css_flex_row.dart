import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import 'dry_baseline.dart';
import 'vertical_align_box.dart';

/// A horizontal flex container with CSS sizes resolved at layout time, so a
/// percentage uses the row inside a cell or padded block as its basis.
class CssFlexRow extends MultiChildRenderObjectWidget {
  /// Creates a flex row; [itemStyles] holds each child's computed style.
  const CssFlexRow({
    super.key,
    required this.itemStyles,
    required this.rootFontSize,
    required this.wraps,
    required this.mainAxisAlignment,
    required this.crossAxisAlignment,
    required this.textDirection,
    required super.children,
  }) : assert(itemStyles.length == children.length);

  /// Each child's computed style (widths, flex factors, box edges).
  final List<HtmlStyle> itemStyles;

  /// The root font size, for `rem` lengths.
  final double rootFontSize;

  /// Whether items wrap onto further lines (`flex-wrap:wrap`).
  final bool wraps;

  /// `justify-content`.
  final MainAxisAlignment mainAxisAlignment;

  /// `align-items`.
  final CrossAxisAlignment crossAxisAlignment;

  /// The direction items are placed in; the ambient one when null.
  final TextDirection? textDirection;

  _FlexOptions _options(BuildContext context) => (
    styles: itemStyles,
    rootFontSize: rootFontSize,
    wraps: wraps,
    main: mainAxisAlignment,
    cross: crossAxisAlignment,
    direction: textDirection ?? Directionality.of(context),
  );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCssFlexRow(_options(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderCssFlexRow).options = _options(context);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(FlagProperty('wraps', value: wraps, ifTrue: 'wraps'))
      ..add(EnumProperty('mainAxisAlignment', mainAxisAlignment))
      ..add(EnumProperty('crossAxisAlignment', crossAxisAlignment))
      ..add(EnumProperty('textDirection', textDirection, defaultValue: null));
  }
}

typedef _FlexOptions = ({
  List<HtmlStyle> styles,
  double rootFontSize,
  bool wraps,
  MainAxisAlignment main,
  CrossAxisAlignment cross,
  TextDirection direction,
});

class _FlexParentData extends ContainerBoxParentData<RenderBox> {
  /// The constraints the child was last measured with, and what it reported
  /// for them. See [_RenderCssFlexRow.performLayout].
  BoxConstraints? measuredConstraints;
  Size? measuredSize;
  double? measuredBaseline;
}

/// Where layout puts one child: its final constraints and offset.
typedef _Placement = ({
  RenderBox child,
  BoxConstraints constraints,
  Offset offset,
});

class _FlexItem {
  _FlexItem({
    required this.child,
    required this.basis,
    required this.innerBasis,
    required this.minWidth,
    required this.maxWidth,
    required this.grow,
    required this.shrink,
    required this.autoHeight,
  }) : width = basis.clamp(minWidth, maxWidth);

  final RenderBox child;
  final double basis, innerBasis, minWidth, maxWidth, grow, shrink;
  final bool autoHeight;
  double width;
}

class _RenderCssFlexRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FlexParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FlexParentData> {
  _RenderCssFlexRow(this._options);

  _FlexOptions _options;
  set options(_FlexOptions value) {
    // The record holds a list, which a record compares by identity.
    if (value.rootFontSize == _options.rootFontSize &&
        value.wraps == _options.wraps &&
        value.main == _options.main &&
        value.cross == _options.cross &&
        value.direction == _options.direction &&
        listEquals(value.styles, _options.styles)) {
      return;
    }
    _options = value;
    markNeedsLayout();
  }

  /// Whether a child (or a property) may have changed since the last layout.
  /// While false, a child's measurement for unchanged constraints is reused.
  bool _mayHaveChanged = true;

  @override
  void markNeedsLayout() {
    _mayHaveChanged = true;
    super.markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FlexParentData) {
      child.parentData = _FlexParentData();
    }
  }

  Iterable<_FlexItem> _items(double? rowWidth, {bool minimum = false}) sync* {
    var child = firstChild;
    for (final style in _options.styles) {
      final box = child!;
      child = childAfter(box);
      final fontSize = style.resolvedFontSize;
      final rootFontSize = _options.rootFontSize;
      // Percentages refer to the container's width.
      final padding = style.padding?.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        percentBase: rowWidth,
      );
      final margin = style.margin?.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        percentBase: rowWidth,
      );
      final boxEdges =
          math.max(0, padding?.left ?? 0) +
          math.max(0, padding?.right ?? 0) +
          (style.borders?.left?.width ?? 0) +
          (style.borders?.right?.width ?? 0);
      final margins = margin?.horizontal ?? 0;
      final floor = math.max(0.0, boxEdges + margins);

      double? outerWidth(CssLength? length) {
        final pixels = length?.resolve(
          fontSize: fontSize,
          rootFontSize: rootFontSize,
          percentBase: rowWidth,
        );
        if (pixels == null) return null;
        final borderBox = style.boxSizing == CssBoxSizing.borderBox
            ? pixels
            : pixels + boxEdges;
        return math.max(floor, borderBox + margins);
      }

      final preferred = outerWidth(style.width);
      final maxWidth = outerWidth(style.maxWidth) ?? double.infinity;
      final minWidth =
          outerWidth(style.minWidth) ??
          (style.overflowHidden == true
              ? floor
              : box
                    .getMinIntrinsicWidth(double.infinity)
                    .clamp(floor, math.min(preferred ?? maxWidth, maxWidth)));
      final preferredBasis = (style.flexBasis?.isAuto ?? true)
          ? preferred
          : outerWidth(style.flexBasis);
      final basis =
          preferredBasis ??
          (minimum ? minWidth : box.getMaxIntrinsicWidth(double.infinity));
      yield _FlexItem(
        child: box,
        basis: basis,
        innerBasis: math.max(0.0, basis - floor),
        minWidth: minWidth,
        maxWidth: math.max(minWidth, maxWidth),
        grow: style.flexGrow ?? 0,
        shrink: style.flexShrink ?? 1,
        autoHeight: style.height?.isAuto ?? true,
      );
    }
  }

  Iterable<List<_FlexItem>> _lines(double? rowWidth) sync* {
    var line = <_FlexItem>[];
    var lineWidth = 0.0;
    for (final item in _items(rowWidth)) {
      if (_options.wraps &&
          rowWidth != null &&
          line.isNotEmpty &&
          lineWidth + item.width > rowWidth + precisionErrorTolerance) {
        _distribute(line, rowWidth, lineWidth);
        yield line;
        line = [];
        lineWidth = 0;
      }
      line.add(item);
      lineWidth += item.width;
    }
    if (line.isEmpty) return;
    if (rowWidth != null) _distribute(line, rowWidth, lineWidth);
    yield line;
  }

  void _distribute(List<_FlexItem> line, double rowWidth, double lineWidth) {
    if ((rowWidth - lineWidth).abs() <= precisionErrorTolerance) return;
    final grow = rowWidth > lineWidth;
    double factor(_FlexItem item) => grow ? item.grow : item.shrink;
    double weight(_FlexItem item) =>
        grow ? item.grow : item.shrink * item.innerBasis;

    // Inflexible items and sizes already limited in the opposite direction
    // keep their clamped width. The other items distribute space from the basis.
    var unassigned = rowWidth;
    final remaining = <_FlexItem>[];
    for (final item in line) {
      if (factor(item) == 0 ||
          (grow ? item.basis > item.width : item.basis < item.width)) {
        unassigned -= item.width;
      } else {
        remaining.add(item);
      }
    }
    double freeSpace() =>
        remaining.fold(unassigned, (space, item) => space - item.basis);
    final initialFreeSpace = freeSpace();
    while (remaining.isNotEmpty) {
      var totalFactor = 0.0;
      var totalWeight = 0.0;
      for (final item in remaining) {
        totalFactor += factor(item);
        totalWeight += weight(item);
      }
      if (totalWeight == 0) return;
      var free = freeSpace();
      final partial = initialFreeSpace * totalFactor;
      if (totalFactor < 1 && partial.abs() < free.abs()) free = partial;
      final change = grow ? free : -free.abs();

      final violations = <_FlexItem, double>{};
      var totalViolation = 0.0;
      for (final item in remaining) {
        final desired = item.basis + change * (weight(item) / totalWeight);
        item.width = desired.clamp(item.minWidth, item.maxWidth);
        final violation = item.width - desired;
        violations[item] = violation;
        totalViolation += violation;
      }
      if (totalViolation.abs() <= precisionErrorTolerance) return;
      // Freeze the items that reached the constraining bound, then share
      // their unused space among the remaining flexible items.
      remaining.removeWhere((item) {
        if (violations[item]! * totalViolation <= 0) return false;
        unassigned -= item.width;
        return true;
      });
    }
  }

  /// Measures the items and places them in lines. With [dry] set it only
  /// asks for dry layouts; otherwise it lays the children out for measuring,
  /// reusing a clean child's earlier measurement when [reuse] is set.
  ({Size size, List<_Placement> placements}) _compute(
    BoxConstraints constraints, {
    required bool dry,
    bool reuse = false,
  }) {
    final available = constraints.hasBoundedWidth ? constraints.maxWidth : null;
    final width =
        available ??
        constraints.constrainWidth(computeMaxIntrinsicWidth(double.infinity));
    final baselineAligned = _options.cross == CrossAxisAlignment.baseline;
    final placements = <_Placement>[];
    var y = 0.0;
    for (final line in _lines(available)) {
      var height = _options.wraps ? 0.0 : constraints.minHeight;
      var lineWidth = 0.0;
      var ascent = 0.0, descent = 0.0;
      final heights = <double>[];
      final baselines = <double?>[];
      final measures = <BoxConstraints>[];
      for (final item in line) {
        final child = item.child;
        final measure = BoxConstraints(
          minWidth: item.width,
          maxWidth: item.width,
          maxHeight: constraints.maxHeight,
        );
        final Size size;
        final double? baseline;
        if (dry) {
          size = child.getDryLayout(measure);
          baseline = baselineAligned
              ? cssDryBaselineOf(child, measure, TextBaseline.alphabetic)
              : null;
        } else {
          final data = child.parentData! as _FlexParentData;
          if (!reuse ||
              data.measuredConstraints != measure ||
              data.measuredSize == null ||
              measure.isTight) {
            child.layout(measure, parentUsesSize: true);
            data
              ..measuredConstraints = measure
              ..measuredSize = child.size
              ..measuredBaseline = baselineAligned
                  ? child.getDistanceToBaseline(
                      TextBaseline.alphabetic,
                      onlyReal: true,
                    )
                  : null;
          }
          size = data.measuredSize!;
          baseline = data.measuredBaseline;
        }
        measures.add(measure);
        heights.add(size.height);
        baselines.add(baseline);
        height = math.max(height, size.height);
        lineWidth += item.width;
        if (baseline != null) {
          ascent = math.max(ascent, baseline);
          descent = math.max(descent, size.height - baseline);
        }
      }
      height = math.max(height, ascent + descent);
      _place(
        placements,
        line,
        measures,
        heights,
        baselines,
        width,
        lineWidth,
        height,
        ascent,
        y,
      );
      y += height;
    }
    return (
      size: constraints.constrain(Size(width, y)),
      placements: placements,
    );
  }

  void _place(
    List<_Placement> placements,
    List<_FlexItem> line,
    List<BoxConstraints> measures,
    List<double> heights,
    List<double?> baselines,
    double width,
    double lineWidth,
    double height,
    double ascent,
    double y,
  ) {
    final free = math.max(0.0, width - lineWidth);
    final count = line.length;
    final (leading, gap) = switch (_options.main) {
      MainAxisAlignment.start => (0.0, 0.0),
      MainAxisAlignment.end => (free, 0.0),
      MainAxisAlignment.center => (free / 2, 0.0),
      MainAxisAlignment.spaceBetween => (
        0.0,
        count > 1 ? free / (count - 1) : 0.0,
      ),
      MainAxisAlignment.spaceAround => (free / count / 2, free / count),
      MainAxisAlignment.spaceEvenly => (free / (count + 1), free / (count + 1)),
    };
    var x = leading;
    for (var i = 0; i < count; i++) {
      final item = line[i];
      final crossFree = height - heights[i];
      final dy = switch (_options.cross) {
        CrossAxisAlignment.end => crossFree,
        CrossAxisAlignment.center => crossFree / 2,
        CrossAxisAlignment.baseline =>
          baselines[i] == null ? 0.0 : ascent - baselines[i]!,
        _ => 0.0,
      };
      // A stretched item fills its line. The constraints are not tight, so a
      // later change inside the item (an image decoding) still reaches this
      // row; see [stretchedCellConstraints].
      final stretch =
          _options.cross == CrossAxisAlignment.stretch &&
          item.autoHeight &&
          crossFree > 0;
      final dx = _options.direction == TextDirection.ltr
          ? x
          : width - x - item.width;
      placements.add((
        child: item.child,
        constraints: stretch
            ? stretchedCellConstraints(item.width, height)
            : measures[i],
        offset: Offset(dx, y + dy),
      ));
      x += item.width + gap;
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) => _items(null, minimum: true)
      .map((item) => item.shrink == 0 ? item.width : item.minWidth)
      .fold(
        0.0,
        (total, width) =>
            _options.wraps ? math.max(total, width) : total + width,
      );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _items(null).fold(0.0, (total, item) => total + item.width);

  double _intrinsicHeight(double width, {required bool minimum}) =>
      _lines(width.isFinite ? width : null).fold(0.0, (total, line) {
        return total +
            line.fold(
              0.0,
              (height, item) => math.max(
                height,
                minimum
                    ? item.child.getMinIntrinsicHeight(item.width)
                    : item.child.getMaxIntrinsicHeight(item.width),
              ),
            );
      });

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, minimum: true);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, minimum: false);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _compute(constraints, dry: true).size;

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    // Mirrors defaultComputeDistanceToFirstActualBaseline: the first child,
    // in child order, that has a baseline.
    for (final placement in _compute(constraints, dry: true).placements) {
      final result = cssDryBaselineOf(
        placement.child,
        placement.constraints,
        baseline,
      );
      if (result != null) return result + placement.offset.dy;
    }
    return null;
  }

  @override
  void performLayout() {
    // Measuring an item and then stretching it gives the item two different
    // constraints, so a nested flex row inside an item would lay its own items
    // out twice per layout of this row, doubling the work per nesting level.
    // A clean item measured with the same constraints before has not changed:
    // its measurement is reused, and the final layout below returns at once
    // when its constraints have not changed either.
    final reuse = !_mayHaveChanged;
    _mayHaveChanged = false;
    final result = _compute(constraints, dry: false, reuse: reuse);
    for (final placement in result.placements) {
      placement.child.layout(placement.constraints, parentUsesSize: true);
      (placement.child.parentData! as _FlexParentData).offset =
          placement.offset;
    }
    size = result.size;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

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
      ..add(FlagProperty('wraps', value: _options.wraps, ifTrue: 'wraps'))
      ..add(EnumProperty('mainAxisAlignment', _options.main))
      ..add(EnumProperty('crossAxisAlignment', _options.cross))
      ..add(EnumProperty('textDirection', _options.direction))
      ..add(DoubleProperty('rootFontSize', _options.rootFontSize));
  }
}

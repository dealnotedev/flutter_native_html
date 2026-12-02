import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A box [percent] of its container's bounded height tall; without a bound
/// the child keeps its own height.
class PercentHeightBox extends SingleChildRenderObjectWidget {
  /// Creates a box [percent] (0..1) of the container's height.
  const PercentHeightBox({
    super.key,
    required this.percent,
    required super.child,
  });

  /// The fraction of the container's height (1.0 for `100%`).
  final double percent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPercentHeightBox(percent);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPercentHeightBox).percent = percent;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('percent', percent));
  }
}

class _RenderPercentHeightBox extends RenderProxyBox {
  _RenderPercentHeightBox(double percent) : _percent = percent;

  double _percent;

  set percent(double value) {
    if (_percent == value) return;
    _percent = value;
    markNeedsLayout();
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    if (!constraints.hasBoundedHeight) return constraints;
    final height = constraints.constrainHeight(
      constraints.maxHeight * _percent.clamp(0.0, 1.0),
    );
    return constraints.copyWith(minHeight: height, maxHeight: height);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final childSize = child.getDryLayout(_childConstraints(constraints));
    return constraints.constrain(childSize);
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = constraints.constrain(child.size);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('percent', _percent));
  }
}

/// A column whose [spacers] (empty `height:100%` rows) share the height its
/// container leaves after the other rows.
class PercentSpacerColumn extends MultiChildRenderObjectWidget {
  /// Creates a column; [spacers] marks the children that are spacer rows.
  const PercentSpacerColumn({
    super.key,
    required this.spacers,
    required super.children,
  });

  /// Whether each child is a spacer row.
  final List<bool> spacers;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPercentSpacerColumn(spacers);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPercentSpacerColumn).spacers = spacers;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IterableProperty('spacers', spacers));
  }
}

class _PercentSpacerColumnParentData
    extends ContainerBoxParentData<RenderBox> {}

class _RenderPercentSpacerColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PercentSpacerColumnParentData>,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          _PercentSpacerColumnParentData
        > {
  _RenderPercentSpacerColumn(List<bool> spacers) : _spacers = spacers;

  List<bool> _spacers;

  set spacers(List<bool> value) {
    if (listEquals(_spacers, value)) return;
    _spacers = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PercentSpacerColumnParentData) {
      child.parentData = _PercentSpacerColumnParentData();
    }
  }

  bool _isSpacer(int index) => index < _spacers.length && _spacers[index];

  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsicWidth((child) => child.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicWidth((child) => child.getMaxIntrinsicWidth(height));

  double _intrinsicWidth(double Function(RenderBox child) getter) {
    var width = 0.0;
    var index = 0;
    var child = firstChild;
    while (child != null) {
      if (!_isSpacer(index)) {
        final childWidth = getter(child);
        if (childWidth > width) width = childWidth;
      }
      final data = child.parentData! as _PercentSpacerColumnParentData;
      child = data.nextSibling;
      index++;
    }
    return width;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight((child) => child.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight((child) => child.getMaxIntrinsicHeight(width));

  double _intrinsicHeight(double Function(RenderBox child) getter) {
    var height = 0.0;
    var index = 0;
    var child = firstChild;
    while (child != null) {
      if (!_isSpacer(index)) height += getter(child);
      final data = child.parentData! as _PercentSpacerColumnParentData;
      child = data.nextSibling;
      index++;
    }
    return height;
  }

  /// Each child's final constraints and the size a layout under
  /// [constraints] produces, from dry layouts. Mirrors [performLayout].
  ({List<BoxConstraints> children, Size size}) _dryColumn(
    BoxConstraints constraints,
  ) {
    final looseChildConstraints = BoxConstraints(
      minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
      maxWidth: constraints.maxWidth,
    );
    var width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    var nonSpacerHeight = 0.0;
    var spacerCount = 0;
    final firstSizes = <Size?>[];
    var index = 0;
    var child = firstChild;
    while (child != null) {
      if (_isSpacer(index)) {
        spacerCount++;
        firstSizes.add(null);
      } else {
        final size = child.getDryLayout(looseChildConstraints);
        firstSizes.add(size);
        nonSpacerHeight += size.height;
        if (!constraints.hasBoundedWidth && size.width > width) {
          width = size.width;
        }
      }
      final data = child.parentData! as _PercentSpacerColumnParentData;
      child = data.nextSibling;
      index++;
    }
    final remaining = constraints.hasBoundedHeight
        ? (constraints.maxHeight - nonSpacerHeight).clamp(0.0, double.infinity)
        : 0.0;
    final spacerHeight = spacerCount == 0 ? 0.0 : remaining / spacerCount;
    final laidOutWidth = constraints.constrainWidth(width);
    final finalConstraints = <BoxConstraints>[];
    var y = 0.0;
    index = 0;
    child = firstChild;
    while (child != null) {
      final first = firstSizes[index];
      final BoxConstraints childConstraints;
      if (first == null) {
        childConstraints = BoxConstraints.tightFor(
          width: laidOutWidth,
          height: spacerHeight,
        );
      } else if (first.width != laidOutWidth) {
        childConstraints = BoxConstraints(
          minWidth: laidOutWidth,
          maxWidth: laidOutWidth,
        );
      } else {
        childConstraints = looseChildConstraints;
      }
      finalConstraints.add(childConstraints);
      y += first == null || first.width != laidOutWidth
          ? child.getDryLayout(childConstraints).height
          : first.height;
      final data = child.parentData! as _PercentSpacerColumnParentData;
      child = data.nextSibling;
      index++;
    }
    final height = constraints.hasBoundedHeight ? constraints.maxHeight : y;
    return (
      children: finalConstraints,
      size: constraints.constrain(Size(laidOutWidth, height)),
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _dryColumn(constraints).size;

  // The first child with a baseline gives the column's, as for a Column.
  // Mirrors computeDistanceToActualBaseline.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final column = _dryColumn(constraints);
    var y = 0.0;
    var index = 0;
    var child = firstChild;
    while (child != null) {
      final childConstraints = column.children[index];
      final result = child.getDryBaseline(childConstraints, baseline);
      if (result != null) return result + y;
      y += child.getDryLayout(childConstraints).height;
      final data = child.parentData! as _PercentSpacerColumnParentData;
      child = data.nextSibling;
      index++;
    }
    return null;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  void performLayout() {
    var width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    var nonSpacerHeight = 0.0;
    var spacerCount = 0;
    var index = 0;
    var child = firstChild;
    final looseChildConstraints = BoxConstraints(
      minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
      maxWidth: constraints.maxWidth,
    );

    while (child != null) {
      final data = child.parentData! as _PercentSpacerColumnParentData;
      if (_isSpacer(index)) {
        spacerCount++;
      } else {
        child.layout(looseChildConstraints, parentUsesSize: true);
        nonSpacerHeight += child.size.height;
        if (!constraints.hasBoundedWidth && child.size.width > width) {
          width = child.size.width;
        }
      }
      child = data.nextSibling;
      index++;
    }

    final remaining = constraints.hasBoundedHeight
        ? (constraints.maxHeight - nonSpacerHeight).clamp(0.0, double.infinity)
        : 0.0;
    final spacerHeight = spacerCount == 0 ? 0.0 : remaining / spacerCount;
    final laidOutWidth = constraints.constrainWidth(width);

    var y = 0.0;
    index = 0;
    child = firstChild;
    while (child != null) {
      final data = child.parentData! as _PercentSpacerColumnParentData;
      if (_isSpacer(index)) {
        child.layout(
          BoxConstraints.tightFor(width: laidOutWidth, height: spacerHeight),
          parentUsesSize: true,
        );
      } else if (child.size.width != laidOutWidth) {
        child.layout(
          BoxConstraints(
            minWidth: laidOutWidth,
            maxWidth: laidOutWidth,
            minHeight: 0,
            maxHeight: double.infinity,
          ),
          parentUsesSize: true,
        );
      }
      data.offset = Offset(0, y);
      y += child.size.height;
      child = data.nextSibling;
      index++;
    }

    final height = constraints.hasBoundedHeight ? constraints.maxHeight : y;
    size = constraints.constrain(Size(laidOutWidth, height));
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
    properties.add(IterableProperty('spacers', _spacers));
  }
}

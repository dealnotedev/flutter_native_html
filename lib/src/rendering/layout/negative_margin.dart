import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Horizontal negative CSS margins expand an auto-width block and shift its
/// content, rather than merely translating paint within the old line width.
class NegativeHorizontalMargin extends SingleChildRenderObjectWidget {
  const NegativeHorizontalMargin({
    super.key,
    required this.left,
    required this.right,
    required super.child,
  });

  final double left;
  final double right;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNegativeHorizontalMargin(left, right);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderNegativeHorizontalMargin)
      ..left = left
      ..right = right;
  }
}

class _RenderNegativeHorizontalMargin extends RenderShiftedBox {
  _RenderNegativeHorizontalMargin(this._left, this._right) : super(null);

  double _left;
  double _right;

  set left(double value) {
    if (_left == value) return;
    _left = value;
    markNeedsLayout();
  }

  set right(double value) {
    if (_right == value) return;
    _right = value;
    markNeedsLayout();
  }

  double get _extent => _left + _right;

  BoxConstraints _inner(BoxConstraints constraints) => constraints.copyWith(
    minWidth: (constraints.minWidth - _extent).clamp(0, double.infinity),
    maxWidth: (constraints.maxWidth - _extent).clamp(0, double.infinity),
  );

  Size _outer(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          (childSize.width + _extent).clamp(0, double.infinity),
          childSize.height,
        ),
      );

  @override
  void performLayout() {
    final currentChild = child;
    if (currentChild == null) {
      size = constraints.smallest;
      return;
    }
    currentChild.layout(_inner(constraints), parentUsesSize: true);
    size = _outer(constraints, currentChild.size);
    (currentChild.parentData! as BoxParentData).offset = Offset(_left, 0);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => child == null
      ? constraints.smallest
      : _outer(constraints, child!.getDryLayout(_inner(constraints)));

  // The child sits at the top, laid out with the inner constraints.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_inner(constraints), baseline);

  @override
  double computeMinIntrinsicWidth(double height) =>
      ((child?.getMinIntrinsicWidth(height) ?? 0) + _extent).clamp(
        0,
        double.infinity,
      );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      ((child?.getMaxIntrinsicWidth(height) ?? 0) + _extent).clamp(
        0,
        double.infinity,
      );

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(
        (width - _extent).clamp(0, double.infinity),
      ) ??
      0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(
        (width - _extent).clamp(0, double.infinity),
      ) ??
      0;
}

/// Negative vertical CSS margins after margin collapsing: the box is
/// [top] px higher than where the flow places it (a negative collapsed
/// margin before it) and takes [bottom] px less space below it, so it
/// overlaps the boxes around it as in a browser. Both are zero or negative;
/// the space the box takes never goes below zero.
class NegativeVerticalMargin extends SingleChildRenderObjectWidget {
  /// Creates the shift; [top] and [bottom] must not be positive.
  const NegativeVerticalMargin({
    super.key,
    this.top = 0,
    this.bottom = 0,
    required super.child,
  }) : assert(top <= 0),
       assert(bottom <= 0);

  /// The negative margin above the box.
  final double top;

  /// The negative margin below the box.
  final double bottom;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNegativeVerticalMargin(top, bottom);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderNegativeVerticalMargin)
      ..top = top
      ..bottom = bottom;
  }
}

class _RenderNegativeVerticalMargin extends RenderShiftedBox {
  _RenderNegativeVerticalMargin(this._top, this._bottom) : super(null);

  double _top;
  double _bottom;

  set top(double value) {
    if (_top == value) return;
    _top = value;
    markNeedsLayout();
  }

  set bottom(double value) {
    if (_bottom == value) return;
    _bottom = value;
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints constraints) =>
      constraints.copyWith(minHeight: 0, maxHeight: double.infinity);

  Size _outer(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          childSize.width,
          (childSize.height + _top + _bottom).clamp(0, double.infinity),
        ),
      );

  @override
  void performLayout() {
    final currentChild = child;
    if (currentChild == null) {
      size = constraints.smallest;
      return;
    }
    currentChild.layout(_inner(constraints), parentUsesSize: true);
    size = _outer(constraints, currentChild.size);
    (currentChild.parentData! as BoxParentData).offset = Offset(0, _top);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => child == null
      ? constraints.smallest
      : _outer(constraints, child!.getDryLayout(_inner(constraints)));

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final result = child?.getDryBaseline(_inner(constraints), baseline);
    return result == null ? null : result + _top;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(double.infinity) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(double.infinity) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      ((child?.getMinIntrinsicHeight(width) ?? 0) + _top + _bottom).clamp(
        0,
        double.infinity,
      );

  @override
  double computeMaxIntrinsicHeight(double width) =>
      ((child?.getMaxIntrinsicHeight(width) ?? 0) + _top + _bottom).clamp(
        0,
        double.infinity,
      );

  // The child overflows the box it moved out of: hit test it wherever it
  // is drawn.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final currentChild = child;
    if (currentChild == null) return false;
    final offset = (currentChild.parentData! as BoxParentData).offset;
    return result.addWithPaintOffset(
      offset: offset,
      position: position,
      hitTest: (result, transformed) =>
          currentChild.hitTest(result, position: transformed),
    );
  }
}

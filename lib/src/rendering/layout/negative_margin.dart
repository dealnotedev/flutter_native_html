import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../widget/html_ink_overflow.dart';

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

///
/// The content drawn beyond the box (and its parents) is part of the box
/// for hit testing, as in a browser: a tap on the part of a block link
/// that a negative margin pulls past its parent's content box reaches the
/// link. The box registers that part with the view's
/// [HtmlInkOverflowScope], which routes such taps to it.
class _RenderNegativeHorizontalMargin extends RenderShiftedBox
    implements HtmlInkOverflow {
  _RenderNegativeHorizontalMargin(this._left, this._right) : super(null);

  Rect? _overflow;
  RenderHtmlInkOverflowScope? _scope;

  @override
  Rect? get inkOverflowRect => _overflow;

  void _updateOverflow() {
    final child = this.child;
    Rect? overflow;
    if (child != null && child.hasSize) {
      final rect = Offset(_left, 0) & child.size;
      if (rect.left < -0.01 || rect.right > size.width + 0.01) overflow = rect;
    }
    _overflow = overflow;
    if (overflow != null) {
      final scope = _scope ??= RenderHtmlInkOverflowScope.of(this);
      scope?.register(this);
    } else {
      _scope?.unregister(this);
      _scope = null;
    }
  }

  @override
  void detach() {
    _scope?.unregister(this);
    _scope = null;
    super.detach();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    final overflow = _overflow;
    if (overflow == null || !overflow.contains(position)) return false;
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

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
      _updateOverflow();
      return;
    }
    currentChild.layout(_inner(constraints), parentUsesSize: true);
    size = _outer(constraints, currentChild.size);
    (currentChild.parentData! as BoxParentData).offset = Offset(_left, 0);
    _updateOverflow();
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

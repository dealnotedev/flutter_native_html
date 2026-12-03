import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// CSS percentage padding: every side is a fraction of the containing
/// block's width (vertical sides included).
class PercentPadding extends SingleChildRenderObjectWidget {
  /// Creates padding of [fractions] of the containing block's width.
  const PercentPadding({
    super.key,
    required this.fractions,
    required Widget child,
  }) : super(child: child);

  /// Each side's padding as a fraction (0.1 for `10%`) of the width.
  final EdgeInsets fractions;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPercentPadding(fractions);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPercentPadding).fractions = fractions;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<EdgeInsets>('fractions', fractions));
  }
}

/// Resolves a percentage width against the containing block, optionally capped
/// by a fixed `max-width`.
///
/// Nesting Flutter's [FractionallySizedBox] inside a [ConstrainedBox] reverses
/// that CSS order: `width:37%;max-width:230px` becomes 37% of 230px. This
/// render object receives the containing block's loose constraint, computes
/// the percentage from it, and only then clamps the result to [maxWidth]. It
/// also supports intrinsic measurement, which [LayoutBuilder] cannot provide
/// when the box lives inside a Flutter [Table]. An uncapped box uses its
/// content's natural width when a paragraph measures it without a line width.
class PercentMaxWidthBox extends SingleChildRenderObjectWidget {
  /// Creates a box [widthFactor] of its containing block wide, at most
  /// [maxWidth].
  const PercentMaxWidthBox({
    super.key,
    required this.widthFactor,
    this.maxWidth = double.infinity,
    required Widget child,
  }) : super(child: child);

  /// The fraction of the containing block's width (0.37 for `37%`).
  final double widthFactor;

  /// The `max-width` cap in px, applied after the percentage.
  final double maxWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPercentMaxWidthBox(widthFactor, maxWidth);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPercentMaxWidthBox)
      ..widthFactor = widthFactor
      ..maxWidth = maxWidth;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('widthFactor', widthFactor))
      ..add(DoubleProperty('maxWidth', maxWidth));
  }
}

class _RenderPercentMaxWidthBox extends RenderProxyBox {
  _RenderPercentMaxWidthBox(this._widthFactor, this._maxWidth);

  double _widthFactor;
  double _maxWidth;

  set widthFactor(double value) {
    if (value == _widthFactor) return;
    _widthFactor = value;
    markNeedsLayout();
  }

  set maxWidth(double value) {
    if (value == _maxWidth) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  /// The box's width inside a containing block [available] px wide
  /// (infinite when unbounded), before the incoming constraints apply.
  double _widthIn(double available) {
    final double width;
    if (available.isFinite) {
      width = available * _widthFactor;
    } else {
      final intrinsicWidth =
          child?.getMaxIntrinsicWidth(double.infinity) ?? 0.0;
      width = _maxWidth.isFinite
          ? intrinsicWidth * _widthFactor
          : intrinsicWidth;
    }
    return width.clamp(0.0, _maxWidth);
  }

  double _targetWidth(BoxConstraints constraints) => constraints.constrainWidth(
    _widthIn(
      constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity,
    ),
  );

  BoxConstraints _childConstraints(BoxConstraints constraints, double width) =>
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        minHeight: 0,
        maxHeight: constraints.maxHeight,
      );

  @override
  double computeMinIntrinsicWidth(double height) =>
      _maxWidth.isFinite ? 0 : super.computeMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) {
    if (!_maxWidth.isFinite) return super.computeMaxIntrinsicWidth(height);
    return _widthFactor > 0 ? _maxWidth / _widthFactor.clamp(0.0, 1.0) : 0;
  }

  // The child is measured at the width layout gives it: the percentage of
  // the containing block, then capped by max-width.
  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(_widthIn(width)) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(_widthIn(width)) ?? 0;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = _targetWidth(constraints);
    final childSize = child?.getDryLayout(
      _childConstraints(constraints, width),
    );
    return constraints.constrain(Size(width, childSize?.height ?? 0));
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(
    _childConstraints(constraints, _targetWidth(constraints)),
    baseline,
  );

  @override
  void performLayout() {
    final width = _targetWidth(constraints);
    child?.layout(_childConstraints(constraints, width), parentUsesSize: true);
    size = constraints.constrain(Size(width, child?.size.height ?? 0));
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('widthFactor', _widthFactor))
      ..add(DoubleProperty('maxWidth', _maxWidth));
  }
}

/// Applies `max-width` to an auto-width inline-block without turning the cap
/// into the element's min-content width.
///
/// Flutter's [ConstrainedBox] reports its max width as intrinsic width. Inside
/// a table column that makes `display:inline-block;max-width:800px` expand a
/// narrower email column to 800px. In CSS, `max-width` is only an upper bound:
/// the containing block still wins.
class ShrinkableMaxWidthBox extends SingleChildRenderObjectWidget {
  /// Creates a box at most [maxWidth] wide that shrinks with its container.
  const ShrinkableMaxWidthBox({
    super.key,
    required this.maxWidth,
    required Widget child,
  }) : super(child: child);

  /// The `max-width` cap in px.
  final double maxWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShrinkableMaxWidthBox(maxWidth);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderShrinkableMaxWidthBox).maxWidth = maxWidth;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('maxWidth', maxWidth));
  }
}

class _RenderShrinkableMaxWidthBox extends RenderProxyBox {
  _RenderShrinkableMaxWidthBox(this._maxWidth);

  double _maxWidth;

  set maxWidth(double value) {
    if (value == _maxWidth) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  double _cap(BoxConstraints constraints) =>
      constraints.maxWidth.isFinite && constraints.maxWidth < _maxWidth
      ? constraints.maxWidth
      : _maxWidth;

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    final cap = _cap(constraints);
    return BoxConstraints(
      minWidth: 0,
      maxWidth: cap,
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    );
  }

  // CSS: the min-content contribution of a box with `max-width` is its
  // content's min-content width, capped by the max-width (a table column
  // holding it must keep that much, e.g. beside a `width:100%` cell).
  @override
  double computeMinIntrinsicWidth(double height) {
    final childWidth = child?.getMinIntrinsicWidth(height) ?? 0;
    return childWidth.clamp(0.0, _maxWidth);
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final childWidth = child?.getMaxIntrinsicWidth(height) ?? 0;
    return childWidth.clamp(0.0, _maxWidth);
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(width.clamp(0.0, _maxWidth)) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(width.clamp(0.0, _maxWidth)) ?? 0;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final childSize = child?.getDryLayout(_childConstraints(constraints));
    return constraints.constrain(
      Size(
        (childSize?.width ?? 0).clamp(0.0, _cap(constraints)),
        childSize?.height ?? 0,
      ),
    );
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
    size = constraints.constrain(
      Size(child.size.width.clamp(0.0, _cap(constraints)), child.size.height),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('maxWidth', _maxWidth));
  }
}

class _RenderPercentPadding extends RenderShiftedBox {
  _RenderPercentPadding(this._fractions) : super(null);

  EdgeInsets _fractions;

  set fractions(EdgeInsets value) {
    if (_fractions == value) return;
    _fractions = value;
    markNeedsLayout();
  }

  EdgeInsets _insets(double width) => EdgeInsets.fromLTRB(
    width * _fractions.left,
    width * _fractions.top,
    width * _fractions.right,
    width * _fractions.bottom,
  );

  /// The share of the containing block's width left for the content.
  double get _contentShare =>
      (1 - _fractions.left - _fractions.right).clamp(0.0, 1.0);

  /// The containing block's width for a box [width] wide. Without a bound
  /// it is the width at which the content gets its max-content width.
  double _base(double width) {
    if (width.isFinite) return width;
    final content = child?.getMaxIntrinsicWidth(double.infinity) ?? 0;
    final share = _contentShare;
    return share > 0 ? content / share : content;
  }

  // Intrinsic widths: the width at which the content, inside its percentage
  // padding, gets its own intrinsic width (percentages resolve against the
  // box's containing block, approximated here by the box itself).
  double _outerWidth(double content) {
    final share = _contentShare;
    return share > 0 ? content / share : content;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _outerWidth(child?.getMinIntrinsicWidth(height) ?? 0);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _outerWidth(child?.getMaxIntrinsicWidth(height) ?? 0);

  double _intrinsicHeight(
    double width,
    double Function(RenderBox child, double width) measure,
  ) {
    final child = this.child;
    final insets = _insets(_base(width));
    if (child == null) return insets.vertical;
    final inner = width.isFinite
        ? math.max(0.0, width - insets.horizontal)
        : double.infinity;
    return measure(child, inner) + insets.vertical;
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

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final insets = _insets(_base(constraints.maxWidth));
    final childSize = child.getDryLayout(constraints.deflate(insets));
    return constraints.constrain(
      Size(
        childSize.width + insets.horizontal,
        childSize.height + insets.vertical,
      ),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    final insets = _insets(_base(constraints.maxWidth));
    final result = child.getDryBaseline(constraints.deflate(insets), baseline);
    return result == null ? null : result + insets.top;
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final insets = _insets(_base(constraints.maxWidth));
    child.layout(constraints.deflate(insets), parentUsesSize: true);
    (child.parentData as BoxParentData).offset = Offset(
      insets.left,
      insets.top,
    );
    size = constraints.constrain(
      Size(
        child.size.width + insets.horizontal,
        child.size.height + insets.vertical,
      ),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<EdgeInsets>('fractions', _fractions));
  }
}

/// [FractionallySizedBox] for a percentage `width`, except that an unbounded
/// containing block (a horizontal scroll host) leaves the width to the child,
/// as CSS treats a percentage of an indefinite width as `auto`. With a
/// bounded width it lays out exactly like `FractionallySizedBox(widthFactor:)`.
class FractionalWidthBox extends SingleChildRenderObjectWidget {
  /// Creates a box [widthFactor] of the incoming maximum width wide.
  const FractionalWidthBox({
    super.key,
    required this.widthFactor,
    this.alignment = Alignment.center,
    super.child,
  });

  /// The fraction of the incoming maximum width (0.5 for `50%`).
  final double widthFactor;

  /// Where the child sits inside a box larger than the child.
  final Alignment alignment;

  @override
  RenderFractionalWidthBox createRenderObject(BuildContext context) =>
      RenderFractionalWidthBox(widthFactor: widthFactor, alignment: alignment);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFractionalWidthBox renderObject,
  ) {
    renderObject
      ..widthFactor = widthFactor
      ..alignment = alignment;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DoubleProperty('widthFactor', widthFactor))
      ..add(DiagnosticsProperty<Alignment>('alignment', alignment));
  }
}

/// The render object behind [FractionalWidthBox].
class RenderFractionalWidthBox extends RenderAligningShiftedBox {
  /// Creates the render object; see [FractionalWidthBox].
  RenderFractionalWidthBox({
    required this._widthFactor,
    super.alignment = Alignment.center,
    super.child,
  }) : super(textDirection: null);

  /// See [FractionalWidthBox.widthFactor].
  double get widthFactor => _widthFactor;
  double _widthFactor;
  set widthFactor(double value) {
    if (value == _widthFactor) return;
    _widthFactor = value;
    markNeedsLayout();
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    if (!constraints.hasBoundedWidth) return constraints;
    final width = constraints.maxWidth * _widthFactor;
    return constraints.copyWith(minWidth: width, maxWidth: width);
  }

  double _childWidth(double width) =>
      width.isFinite ? width * _widthFactor : width;

  // Like FractionallySizedBox: the box must be child / factor wide to give
  // the child its own intrinsic width.
  double _boxWidth(double childWidth) =>
      _widthFactor > 0 ? childWidth / _widthFactor : childWidth;

  @override
  double computeMinIntrinsicWidth(double height) =>
      _boxWidth(child?.getMinIntrinsicWidth(height) ?? 0);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _boxWidth(child?.getMaxIntrinsicWidth(height) ?? 0);

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(_childWidth(width)) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(_childWidth(width)) ?? 0;

  Size _emptySize(BoxConstraints constraints) =>
      constraints.constrain(_childConstraints(constraints).smallest);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return _emptySize(constraints);
    return constraints.constrain(
      child.getDryLayout(_childConstraints(constraints)),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    final childConstraints = _childConstraints(constraints);
    final result = child.getDryBaseline(childConstraints, baseline);
    if (result == null) return null;
    final childSize = child.getDryLayout(childConstraints);
    final size = constraints.constrain(childSize);
    return result +
        resolvedAlignment.alongOffset((size - childSize) as Offset).dy;
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = _emptySize(constraints);
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = constraints.constrain(child.size);
    alignChild();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('widthFactor', _widthFactor));
  }
}

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';

/// CSS percentage padding: every side is a fraction of the containing
/// block's width (vertical sides included), plus a fixed [offsets] part for
/// math functions such as `calc(5% + 10px)`.
class PercentPadding extends SingleChildRenderObjectWidget {
  /// Creates padding of [fractions] of the containing block's width plus
  /// [offsets] px; a side that computes below zero is zero, except a left
  /// or right side with [negativeSides] (a margin), which then widens the
  /// child and moves it out of the box.
  const PercentPadding({
    super.key,
    required this.fractions,
    this.offsets = EdgeInsets.zero,
    this.functions = const PercentMathSides(),
    this.negativeSides = false,
    this.fromContainingBlock = false,
    required Widget child,
  }) : super(child: child);

  /// Whether a left or right side may be negative, as a margin may.
  final bool negativeSides;

  /// Whether the percentages resolve against the width of the nearest
  /// [CssContainingBlock] above the box instead of the box's own
  /// constraints: the margins and padding of a flex item, which the flex
  /// container lays out at the item's own width.
  final bool fromContainingBlock;

  /// Each side's padding as a fraction (0.1 for `10%`) of the width.
  final EdgeInsets fractions;

  /// Each side's fixed part in px (`10px` of `calc(5% + 10px)`); may be
  /// negative (`calc(10% - 4px)`).
  final EdgeInsets offsets;

  /// The sides given by a math function that is not linear in the
  /// percentage (`max(10px, 5%)`, `clamp(...)`), resolved against the width
  /// at layout; added to [fractions] and [offsets] of the same side.
  final PercentMathSides functions;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPercentPadding(
        fractions,
        offsets,
        functions,
        negativeSides,
        fromContainingBlock,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderPercentPadding)
      ..fractions = fractions
      ..offsets = offsets
      ..functions = functions
      ..negativeSides = negativeSides
      ..fromContainingBlock = fromContainingBlock;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<EdgeInsets>('fractions', fractions))
      ..add(DiagnosticsProperty<EdgeInsets>('offsets', offsets));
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

/// The sides of a box edge that are math functions with a percentage that
/// layout resolves against the containing block's width (see
/// [PercentPadding.functions]).
@immutable
class PercentMathSides {
  /// Creates the sides; [fontSize] and [rootFontSize] resolve their `em`
  /// and `rem` parts.
  const PercentMathSides({
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.fontSize = 16,
    this.rootFontSize = 16,
  });

  /// The left side, or null.
  final CssLength? left;

  /// The top side, or null.
  final CssLength? top;

  /// The right side, or null.
  final CssLength? right;

  /// The bottom side, or null.
  final CssLength? bottom;

  /// The font size `em` resolves against.
  final double fontSize;

  /// The font size `rem` resolves against.
  final double rootFontSize;

  /// Whether no side is set.
  bool get isEmpty =>
      left == null && top == null && right == null && bottom == null;

  /// Each side's px value for a containing block [width] wide.
  EdgeInsets resolve(double width) {
    double side(CssLength? length) {
      if (length == null) return 0;
      final px = length.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        percentBase: width.isFinite ? width : 0,
        fallback: 0,
      );
      return px != null && px.isFinite ? px : 0;
    }

    return EdgeInsets.fromLTRB(
      side(left),
      side(top),
      side(right),
      side(bottom),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PercentMathSides &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.fontSize == fontSize &&
      other.rootFontSize == rootFontSize;

  @override
  int get hashCode =>
      Object.hash(left, top, right, bottom, fontSize, rootFontSize);
}

/// The containing block of the boxes inside it that resolve their
/// percentages against it ([PercentPadding.fromContainingBlock]): a flex
/// container's content box, whose width its items' margins and padding
/// refer to although the container lays each item out at its own width.
class CssContainingBlock extends SingleChildRenderObjectWidget {
  /// Creates the containing block of [child].
  const CssContainingBlock({
    super.key,
    this.shrinkWrap = false,
    required super.child,
  });

  /// Whether the block is as wide as its content (an inline-flex box): its
  /// width is measured with the percentages inside it as zero, and they
  /// then resolve against that width, as in Chrome.
  final bool shrinkWrap;

  @override
  RenderCssContainingBlock createRenderObject(BuildContext context) =>
      RenderCssContainingBlock(shrinkWrap: shrinkWrap);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssContainingBlock renderObject,
  ) {
    renderObject.shrinkWrap = shrinkWrap;
  }
}

/// The render object of a [CssContainingBlock].
class RenderCssContainingBlock extends RenderProxyBox {
  /// Creates the containing block.
  RenderCssContainingBlock({bool shrinkWrap = false})
    : _shrinkWrap = shrinkWrap, // ignore: prefer_initializing_formals
      super(null);

  bool _shrinkWrap;

  /// See [CssContainingBlock.shrinkWrap].
  set shrinkWrap(bool value) {
    if (value == _shrinkWrap) return;
    _shrinkWrap = value;
    markNeedsLayout();
  }

  /// The width of the containing block at its last layout, or null before
  /// it (or when unbounded).
  double? get width => _width;
  double? _width;

  // The boxes that resolved a percentage against [width]: they lay out
  // again (and drop their cached intrinsic sizes) when it changes.
  final _dependents = <RenderBox>{};

  void _useWidth(double? width) {
    if (width == _width) return;
    _width = width;
    if (_dependents.isNotEmpty) {
      invokeLayoutCallback<BoxConstraints>((_) {
        for (final dependent in _dependents.toList()) {
          dependent.markNeedsLayout();
        }
      });
    }
  }

  @override
  void performLayout() {
    final child = this.child;
    if (!_shrinkWrap || child == null) {
      _useWidth(constraints.maxWidth.isFinite ? constraints.maxWidth : null);
      super.performLayout();
      return;
    }
    // A shrink-to-fit block: its width with the percentages as zero, then
    // the percentages of that width.
    _useWidth(0);
    child.layout(constraints, parentUsesSize: true);
    if (_dependents.isNotEmpty) {
      _useWidth(child.size.width);
      child.layout(constraints, parentUsesSize: true);
    }
    size = constraints.constrain(child.size);
  }
}

class _RenderPercentPadding extends RenderShiftedBox {
  _RenderPercentPadding(
    this._fractions,
    this._offsets,
    this._functions,
    this._negativeSides,
    this._fromContainingBlock,
  ) : super(null);

  bool _fromContainingBlock;
  set fromContainingBlock(bool value) {
    if (_fromContainingBlock == value) return;
    _fromContainingBlock = value;
    _leaveContainingBlock();
    markNeedsLayout();
  }

  RenderCssContainingBlock? _containingBlock;

  /// The width of the containing block from [CssContainingBlock], or null
  /// when the box resolves against its own constraints.
  double? get _containingWidth {
    if (!_fromContainingBlock) return null;
    var block = _containingBlock;
    if (block == null) {
      RenderObject? node = parent;
      for (var depth = 0; node != null && depth < 64; depth++) {
        if (node is RenderCssContainingBlock) {
          block = node;
          break;
        }
        node = node.parent;
      }
      if (block == null) return null;
      _containingBlock = block.._dependents.add(this);
    }
    return block.width;
  }

  void _leaveContainingBlock() {
    _containingBlock?._dependents.remove(this);
    _containingBlock = null;
  }

  @override
  void detach() {
    _leaveContainingBlock();
    super.detach();
  }

  EdgeInsets _fractions;
  EdgeInsets _offsets;
  PercentMathSides _functions;
  bool _negativeSides;

  set negativeSides(bool value) {
    if (_negativeSides == value) return;
    _negativeSides = value;
    markNeedsLayout();
  }

  set functions(PercentMathSides value) {
    if (_functions == value) return;
    _functions = value;
    markNeedsLayout();
  }

  set fractions(EdgeInsets value) {
    if (_fractions == value) return;
    _fractions = value;
    markNeedsLayout();
  }

  set offsets(EdgeInsets value) {
    if (_offsets == value) return;
    _offsets = value;
    markNeedsLayout();
  }

  static double _side(double width, double fraction, double offset) {
    final value = width * fraction + offset;
    return value.isFinite && value > 0 ? value : 0;
  }

  double _horizontal(double width, double fraction, double offset) {
    if (!_negativeSides) return _side(width, fraction, offset);
    final value = width * fraction + offset;
    return value.isFinite ? value : 0;
  }

  EdgeInsets _insets(double width) {
    final functions = _functions.isEmpty
        ? EdgeInsets.zero
        : _functions.resolve(width);
    return EdgeInsets.fromLTRB(
      _horizontal(width, _fractions.left, _offsets.left + functions.left),
      _side(width, _fractions.top, _offsets.top + functions.top),
      _horizontal(width, _fractions.right, _offsets.right + functions.right),
      _side(width, _fractions.bottom, _offsets.bottom + functions.bottom),
    );
  }

  /// The fixed part of the horizontal sides for intrinsic sizing: the math
  /// functions at a zero-width containing block (`max(16px, 5%)` is 16px).
  double get _fixedHorizontal =>
      _offsets.horizontal +
      (_functions.isEmpty ? 0 : _functions.resolve(0).horizontal);

  /// The share of the containing block's width left for the content.
  double get _contentShare =>
      (1 - _fractions.left - _fractions.right).clamp(0.0, 1.0);

  /// The containing block's width for a box [width] wide. Without a bound
  /// it is the width at which the content gets its max-content width.
  double _base(double width) {
    final containing = _containingWidth;
    if (containing != null) return containing;
    if (width.isFinite) return width;
    final content =
        (child?.getMaxIntrinsicWidth(double.infinity) ?? 0) +
        math.max(0.0, _fixedHorizontal);
    final share = _contentShare;
    return share > 0 ? content / share : content;
  }

  // Intrinsic widths: the width at which the content, inside its percentage
  // padding, gets its own intrinsic width (percentages resolve against the
  // box's containing block, approximated here by the box itself).
  double _outerWidth(double content) {
    final containing = _containingWidth;
    if (containing != null) {
      return math.max(0.0, content + _insets(containing).horizontal);
    }
    final share = _contentShare;
    final fixed = content + math.max(0.0, _fixedHorizontal);
    return share > 0 ? fixed / share : fixed;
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
    properties
      ..add(DiagnosticsProperty<EdgeInsets>('fractions', _fractions))
      ..add(DiagnosticsProperty<EdgeInsets>('offsets', _offsets));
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

/// Sizes a block from CSS `width`, `min-width` and `max-width` values that
/// depend on the containing block: percentages and math functions such as
/// `calc(100% - 40px)` or the "Fab Four" `calc((480px - 100%) * 480)`.
///
/// Every value resolves against the containing block's width during layout,
/// and the used width is `max(min, min(width, max))`, never negative, as in
/// CSS. `auto` (or a null [width]) fills the containing block. [extra] is
/// added to each resolved value: the padding and border of a content-box and
/// the horizontal margins the child already includes. With an unbounded
/// containing block the percentages resolve as `auto` and `none`. With
/// [shrinkWrap] (an inline-block) `auto` is the content's width instead.
class CssWidthBox extends SingleChildRenderObjectWidget {
  /// Creates a box sized by [width], [minWidth] and [maxWidth].
  const CssWidthBox({
    super.key,
    this.width,
    this.minWidth,
    this.maxWidth,
    required this.fontSize,
    required this.rootFontSize,
    this.extra = 0,
    this.shrinkWrap = false,
    this.alignment = Alignment.topLeft,
    super.child,
  });

  /// The `width`; null or `auto` fills the containing block.
  final CssLength? width;

  /// The `min-width`; null or `auto` is none.
  final CssLength? minWidth;

  /// The `max-width`; null or `auto` (`none`) is none.
  final CssLength? maxWidth;

  /// The element's font size, for `em` lengths.
  final double fontSize;

  /// The root font size, for `rem` lengths.
  final double rootFontSize;

  /// Px added to every resolved length (box-sizing and margins).
  final double extra;

  /// Whether `auto` is the content's width (an inline-block) rather than the
  /// containing block's; the box is then as wide as its child.
  final bool shrinkWrap;

  /// Where the sized child sits in the containing block.
  final Alignment alignment;

  @override
  RenderCssWidthBox createRenderObject(BuildContext context) =>
      RenderCssWidthBox(
        width: width,
        minWidth: minWidth,
        maxWidth: maxWidth,
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        extra: extra,
        shrinkWrap: shrinkWrap,
        alignment: alignment,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssWidthBox renderObject,
  ) {
    renderObject
      ..cssWidth = width
      ..cssMinWidth = minWidth
      ..cssMaxWidth = maxWidth
      ..fontSize = fontSize
      ..rootFontSize = rootFontSize
      ..extra = extra
      ..shrinkWrap = shrinkWrap
      ..alignment = alignment;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<CssLength>('width', width))
      ..add(DiagnosticsProperty<CssLength>('minWidth', minWidth))
      ..add(DiagnosticsProperty<CssLength>('maxWidth', maxWidth))
      ..add(DoubleProperty('extra', extra));
  }
}

/// The render object behind [CssWidthBox].
class RenderCssWidthBox extends RenderAligningShiftedBox {
  /// Creates the render object; see [CssWidthBox].
  RenderCssWidthBox({
    this._width,
    this._minWidth,
    this._maxWidth,
    required this._fontSize,
    required this._rootFontSize,
    this._extra = 0,
    this._shrinkWrap = false,
    super.alignment = Alignment.topLeft,
    super.child,
  }) : super(textDirection: null);

  CssLength? _width;
  CssLength? _minWidth;
  CssLength? _maxWidth;
  double _fontSize;
  double _rootFontSize;
  double _extra;
  bool _shrinkWrap;

  /// See [CssWidthBox.shrinkWrap].
  set shrinkWrap(bool value) {
    if (value == _shrinkWrap) return;
    _shrinkWrap = value;
    markNeedsLayout();
  }

  /// See [CssWidthBox.width].
  set cssWidth(CssLength? value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  /// See [CssWidthBox.minWidth].
  set cssMinWidth(CssLength? value) {
    if (value == _minWidth) return;
    _minWidth = value;
    markNeedsLayout();
  }

  /// See [CssWidthBox.maxWidth].
  set cssMaxWidth(CssLength? value) {
    if (value == _maxWidth) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  /// See [CssWidthBox.fontSize].
  set fontSize(double value) {
    if (value == _fontSize) return;
    _fontSize = value;
    markNeedsLayout();
  }

  /// See [CssWidthBox.rootFontSize].
  set rootFontSize(double value) {
    if (value == _rootFontSize) return;
    _rootFontSize = value;
    markNeedsLayout();
  }

  /// See [CssWidthBox.extra].
  set extra(double value) {
    if (value == _extra) return;
    _extra = value;
    markNeedsLayout();
  }

  /// [length] against a containing block [base] px wide, or null for
  /// `auto`/`none` and for percentages of an unbounded block.
  double? _resolve(CssLength? length, double base) {
    if (length == null || length.isAuto) return null;
    final value = length.resolve(
      fontSize: _fontSize,
      rootFontSize: _rootFontSize,
      percentBase: base.isFinite ? base : null,
    );
    if (value == null || !value.isFinite) return null;
    return math.max(0.0, value) + _extra;
  }

  /// The used width in a containing block [base] px wide (infinite when
  /// unbounded), or null when it is the child's own width.
  double? usedWidth(double base) {
    var width =
        _resolve(_width, base) ?? (base.isFinite && !_shrinkWrap ? base : null);
    if (width == null) return null;
    final max = _resolve(_maxWidth, base);
    final min = _resolve(_minWidth, base);
    if (max != null && width > max) width = max;
    if (min != null && width < min) width = min;
    return width;
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    final base = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : double.infinity;
    final width = usedWidth(base);
    if (width == null) {
      final min = _resolve(_minWidth, base) ?? 0;
      final max = _resolve(_maxWidth, base) ?? double.infinity;
      return BoxConstraints(
        minWidth: min,
        maxWidth: math.max(min, max),
        maxHeight: constraints.maxHeight,
      );
    }
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      usedWidth(double.infinity) ?? child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      usedWidth(double.infinity) ?? child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(usedWidth(width) ?? width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(usedWidth(width) ?? width) ?? 0;

  Size _size(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          constraints.hasBoundedWidth && !_shrinkWrap
              ? constraints.maxWidth
              : childSize.width,
          childSize.height,
        ),
      );

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final childConstraints = _childConstraints(constraints);
    final child = this.child;
    if (child == null) return constraints.constrain(childConstraints.smallest);
    return _size(constraints, child.getDryLayout(childConstraints));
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
    final size = _size(constraints, childSize);
    return result +
        resolvedAlignment.alongOffset((size - childSize) as Offset).dy;
  }

  @override
  void performLayout() {
    final child = this.child;
    final childConstraints = _childConstraints(constraints);
    if (child == null) {
      size = constraints.constrain(childConstraints.smallest);
      return;
    }
    child.layout(childConstraints, parentUsesSize: true);
    // The box spans its containing block so the child can be aligned in it
    // (auto margins, `align`); an overflowing child keeps its used width.
    size = _size(constraints, child.size);
    alignChild();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<CssLength>('width', _width))
      ..add(DiagnosticsProperty<CssLength>('minWidth', _minWidth))
      ..add(DiagnosticsProperty<CssLength>('maxWidth', _maxWidth))
      ..add(DoubleProperty('extra', _extra));
  }
}

/// CSS `min-width` of an inline box: the box is at least [minWidth] wide
/// even when its line is narrower, as in a browser (where it overflows the
/// line). The text engine cannot take a placeholder wider than the line, so
/// the box reports the line's width and paints (and is hit) past it.
class InlineMinWidthBox extends SingleChildRenderObjectWidget {
  /// Keeps [child] at least [minWidth] px wide.
  const InlineMinWidthBox({
    super.key,
    required this.minWidth,
    required super.child,
  });

  /// The smallest width of the box, in px.
  final double minWidth;

  @override
  RenderInlineMinWidthBox createRenderObject(BuildContext context) =>
      RenderInlineMinWidthBox(minWidth);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderInlineMinWidthBox renderObject,
  ) {
    renderObject.minWidth = minWidth;
  }
}

/// The render object of [InlineMinWidthBox].
class RenderInlineMinWidthBox extends RenderProxyBox {
  /// Keeps its child at least [minWidth] px wide.
  RenderInlineMinWidthBox(this._minWidth);

  double _minWidth;

  /// The smallest width of the box, in px.
  double get minWidth => _minWidth;
  set minWidth(double value) {
    if (value == _minWidth) return;
    _minWidth = value;
    markNeedsLayout();
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    final min = math.max(constraints.minWidth, _minWidth);
    return BoxConstraints(
      minWidth: min,
      maxWidth: math.max(min, constraints.maxWidth),
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(_minWidth, super.computeMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      math.max(_minWidth, super.computeMaxIntrinsicWidth(height));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.constrain(Size(_minWidth, 0));
    return constraints.constrain(
      child.getDryLayout(_childConstraints(constraints)),
    );
  }

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(Size(_minWidth, 0));
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = constraints.constrain(child.size);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    // The overflowing part is hit like the rest of the box.
    if (!(Offset.zero & child.size).contains(position)) return false;
    if (hitTestChildren(result, position: position) || hitTestSelf(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

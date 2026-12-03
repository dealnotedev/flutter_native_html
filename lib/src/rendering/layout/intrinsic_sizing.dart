import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import 'dry_baseline.dart';

/// The intrinsic sizing keywords (`min-content`, `max-content`,
/// `fit-content`, `stretch`; see [CssSizingKeyword]) of a box's `width`,
/// `min-width` and `max-width`.
///
/// The declaration mapper reads such a value as `auto` (`none` for
/// `max-width`), so the box's style carries no width; [CssIntrinsicWidth]
/// sizes the box from its min-content and max-content widths instead.
@immutable
class CssIntrinsicSizes {
  /// The keywords of the three properties; null where a property has none.
  const CssIntrinsicSizes({this.width, this.minWidth, this.maxWidth});

  /// The keyword of `width`.
  final CssSizingKeyword? width;

  /// The keyword of `min-width`.
  final CssSizingKeyword? minWidth;

  /// The keyword of `max-width`.
  final CssSizingKeyword? maxWidth;

  /// The keywords an element's cascaded [declarations] give its widths, or
  /// null when they give none.
  static CssIntrinsicSizes? of(Map<String, String> declarations) {
    CssSizingKeyword? read(String property) {
      final value = declarations[property];
      if (value == null || !_mayBeKeyword(value)) return null;
      return CssValues.sizingKeyword(value);
    }

    final width = read('width');
    final minWidth = read('min-width');
    final maxWidth = read('max-width');
    if (width == null && minWidth == null && maxWidth == null) return null;
    return CssIntrinsicSizes(
      width: width,
      minWidth: minWidth,
      maxWidth: maxWidth,
    );
  }

  /// A cheap test that [value] may be a sizing keyword: each of them ends
  /// in `content`, `available` or `stretch`.
  static bool _mayBeKeyword(String value) {
    final trimmed = value.trimRight();
    if (trimmed.length < 7) return false;
    final last = trimmed.codeUnitAt(trimmed.length - 1) | 0x20;
    return last == 0x74 /* t */ || last == 0x65 /* e */ || last == 0x68 /* h */;
  }

  /// Whether a block-level box (whose `auto` width already fills its
  /// containing block) is sized by these keywords: `stretch` alone is its
  /// `auto` width.
  bool get sizesBlock =>
      (width != null && width != CssSizingKeyword.stretch) ||
      (minWidth != null && minWidth != CssSizingKeyword.stretch) ||
      (maxWidth != null && maxWidth != CssSizingKeyword.stretch);

  /// The border-box width (margins included) of a box whose min-content
  /// and max-content widths are [minContent] and [maxContent], in a
  /// containing block [available] px wide (infinite when unknown). The
  /// `auto` width of a [block] box fills the containing block; that of an
  /// inline-level box or a float shrinks to fit. A `min-width` wins over a
  /// `max-width`, as in CSS.
  double resolve({
    required double minContent,
    required double maxContent,
    required double available,
    required bool block,
  }) {
    double fit() => math.max(minContent, math.min(maxContent, available));
    double of(CssSizingKeyword keyword) => switch (keyword) {
      CssSizingKeyword.minContent => minContent,
      CssSizingKeyword.maxContent => maxContent,
      CssSizingKeyword.fitContent => fit(),
      CssSizingKeyword.stretch => available.isFinite ? available : fit(),
    };
    final width = this.width;
    var result = width != null
        ? of(width)
        : block && available.isFinite
        ? available
        : fit();
    if (maxWidth case final max?) result = math.min(result, of(max));
    if (minWidth case final min?) result = math.max(result, of(min));
    return math.max(0.0, result);
  }

  @override
  bool operator ==(Object other) =>
      other is CssIntrinsicSizes &&
      other.width == width &&
      other.minWidth == minWidth &&
      other.maxWidth == maxWidth;

  @override
  int get hashCode => Object.hash(width, minWidth, maxWidth);

  @override
  String toString() =>
      'CssIntrinsicSizes(width: $width, minWidth: $minWidth, '
      'maxWidth: $maxWidth)';
}

/// [results], built for an element with [style] and the cascaded
/// [declarations], with its block box sized by the intrinsic sizing
/// keywords of its widths ([CssIntrinsicSizes], [CssIntrinsicWidth]) and
/// placed in its containing block where [alignment] puts a block with
/// [style] (its auto margins); [results] themselves without such
/// keywords.
///
/// Only the box of a block-level element built as one block is sized: an
/// element built as anything else (inline content, an inline-block, a
/// float, or a box split around blocks) is left as it is; inline-blocks
/// and floats size themselves.
List<HtmlBuildResult> withIntrinsicWidths(
  List<HtmlBuildResult> results,
  HtmlStyle style,
  Map<String, String> declarations, {
  required Alignment Function(HtmlStyle style) alignment,
}) {
  if (results.length != 1 || style.float != null) return results;
  final sizes = CssIntrinsicSizes.of(declarations);
  // A table's auto width shrinks to fit: `stretch` sizes it too.
  if (sizes == null ||
      (!sizes.sizesBlock && style.display != CssDisplay.table)) {
    return results;
  }
  switch (style.display) {
    case CssDisplay.block ||
        CssDisplay.flex ||
        CssDisplay.listItem ||
        CssDisplay.table:
      break;
    default:
      return results;
  }
  final result = results.single;
  if (result is! BlockResult) return results;
  final at = alignment(style);
  Widget sized(Widget box) =>
      CssIntrinsicWidth(sizes: sizes, alignment: at, child: box);
  if (identical(result.widget, result.box)) {
    return [
      BlockResult(
        sized(result.widget),
        clears: result.clears,
        clearSide: result.clearSide,
      ),
    ];
  }
  return [
    BlockResult.collapsible(
      sized(result.box),
      margins: result.margins,
      clears: result.clears,
      clearSide: result.clearSide,
    ),
  ];
}

/// Sizes [child], a box whose width has intrinsic sizing keywords
/// ([sizes]), from its min-content and max-content widths: `min-content`
/// and `max-content` are those widths (a `max-content` box may overflow
/// its containing block), `fit-content` is the shrink-to-fit width and
/// `stretch` the containing block's width. The child's min-content and
/// max-content widths include its padding, borders and horizontal margins,
/// so they are its margin box's.
///
/// A [block] box takes the whole width of its containing block, as a
/// block-level box does, and places the narrower child by [alignment] (a
/// box with `margin: 0 auto` is centred); a box wider than its containing
/// block starts at its start edge. An inline-level box ([block] false) is
/// as wide as the child.
class CssIntrinsicWidth extends SingleChildRenderObjectWidget {
  /// Sizes [child] by [sizes].
  const CssIntrinsicWidth({
    super.key,
    required this.sizes,
    this.alignment = Alignment.topLeft,
    this.block = true,
    super.child,
  });

  /// The keywords of the box's widths.
  final CssIntrinsicSizes sizes;

  /// Where a [block] box narrower than its containing block sits.
  final Alignment alignment;

  /// Whether the box is block-level (it fills its containing block's
  /// width) rather than inline-level or a float.
  final bool block;

  @override
  RenderCssIntrinsicWidth createRenderObject(BuildContext context) =>
      RenderCssIntrinsicWidth(sizes: sizes, alignment: alignment, block: block);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssIntrinsicWidth renderObject,
  ) {
    renderObject
      ..sizes = sizes
      ..alignment = alignment
      ..block = block;
  }
}

/// The render object of [CssIntrinsicWidth].
class RenderCssIntrinsicWidth extends RenderShiftedBox {
  /// Creates the box.
  RenderCssIntrinsicWidth({
    required this._sizes,
    this._alignment = Alignment.topLeft,
    this._block = true,
    RenderBox? child,
  }) : super(child);

  CssIntrinsicSizes _sizes;
  set sizes(CssIntrinsicSizes value) {
    if (value == _sizes) return;
    _sizes = value;
    markNeedsLayout();
  }

  Alignment _alignment;
  set alignment(Alignment value) {
    if (value == _alignment) return;
    _alignment = value;
    markNeedsLayout();
  }

  bool _block;
  set block(bool value) {
    if (value == _block) return;
    _block = value;
    markNeedsLayout();
  }

  /// The child's border-box width in a containing block [available] px
  /// wide.
  double _childWidth(RenderBox child, double available) => _sizes.resolve(
    minContent: child.getMinIntrinsicWidth(double.infinity),
    maxContent: child.getMaxIntrinsicWidth(double.infinity),
    available: available,
    block: _block,
  );

  /// The constraints the child is laid out with under [constraints].
  BoxConstraints _childConstraints(
    RenderBox child,
    BoxConstraints constraints,
  ) {
    final width = _childWidth(child, constraints.maxWidth);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      minHeight: constraints.minHeight,
      maxHeight: constraints.maxHeight,
    );
  }

  /// This box's size for a child of [childSize] under [constraints].
  Size _sizeFor(Size childSize, BoxConstraints constraints) =>
      constraints.constrain(
        Size(
          _block && constraints.hasBoundedWidth
              ? constraints.maxWidth
              : childSize.width,
          childSize.height,
        ),
      );

  /// Where the child sits in a box of [size].
  Offset _childOffset(Size childSize, Size size) {
    final free = size.width - childSize.width;
    if (!_block || free <= 0) return Offset.zero;
    return Offset(free * (_alignment.x + 1) / 2, 0);
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_childConstraints(child, constraints), parentUsesSize: true);
    size = _sizeFor(child.size, constraints);
    (child.parentData! as BoxParentData).offset = _childOffset(
      child.size,
      size,
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _sizeFor(
      child.getDryLayout(_childConstraints(child, constraints)),
      constraints,
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    return cssDryBaselineOf(
      child,
      _childConstraints(child, constraints),
      baseline,
    );
  }

  // The box's contribution to its container's min-content and max-content
  // widths: `stretch` and an auto width count as `fit-content`.
  double _intrinsicWidth(double available) {
    final child = this.child;
    if (child == null) return 0;
    return CssIntrinsicSizes(
      width: _sizes.width == CssSizingKeyword.stretch ? null : _sizes.width,
      minWidth: _sizes.minWidth == CssSizingKeyword.stretch
          ? null
          : _sizes.minWidth,
      maxWidth: _sizes.maxWidth == CssSizingKeyword.stretch
          ? null
          : _sizes.maxWidth,
    ).resolve(
      minContent: child.getMinIntrinsicWidth(double.infinity),
      maxContent: child.getMaxIntrinsicWidth(double.infinity),
      available: available,
      block: false,
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => _intrinsicWidth(0);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicWidth(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) {
    final child = this.child;
    if (child == null) return 0;
    return child.getMinIntrinsicHeight(_childWidth(child, width));
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final child = this.child;
    if (child == null) return 0;
    return child.getMaxIntrinsicHeight(_childWidth(child, width));
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<CssIntrinsicSizes>('sizes', _sizes))
      ..add(DiagnosticsProperty<Alignment>('alignment', _alignment))
      ..add(FlagProperty('block', value: _block, ifTrue: 'block'));
  }
}

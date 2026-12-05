import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import 'css_table/render_css_table.dart' show RenderCssTableCellContent;
import 'dry_baseline.dart';

/// The intrinsic sizing keywords (`min-content`, `max-content`,
/// `fit-content`, `stretch`; see [CssSizingKeyword]) of a box's `width`,
/// `min-width` and `max-width`.
///
/// The declaration mapper reads such a value as `auto` (`none` for
/// `max-width`), so the box's style carries no width; [CssIntrinsicWidth]
/// sizes the box from its min-content and max-content widths instead.
///
/// A box with such a keyword is sized by all three properties together, as
/// in Chrome: the lengths and percentages of the others ([widthLength],
/// [minWidthLength], [maxWidthLength]; `width:300px; max-width:
/// max-content`) are resolved with the keyword, and the box is built
/// without them ([withoutWidths]) so that it does not apply them again.
@immutable
class CssIntrinsicSizes {
  /// The keywords of the three properties; null where a property has none.
  const CssIntrinsicSizes({
    this.width,
    this.minWidth,
    this.maxWidth,
    this.widthLength,
    this.minWidthLength,
    this.maxWidthLength,
    this.edges = CssIntrinsicEdges.none,
  });

  /// The keywords of an element's cascaded [declarations] with the lengths
  /// its computed [style] gives the other widths, or null when no width
  /// has a keyword. [rootFontSize] resolves `rem`.
  static CssIntrinsicSizes? forBox(
    Map<String, String> declarations,
    HtmlStyle style, {
    required double rootFontSize,
  }) {
    final keywords = of(declarations);
    if (keywords == null) return null;
    CssLength? length(CssLength? value) =>
        value == null || value.isAuto ? null : value;
    return CssIntrinsicSizes(
      width: keywords.width,
      minWidth: keywords.minWidth,
      maxWidth: keywords.maxWidth,
      widthLength: keywords.width == null ? length(style.width) : null,
      minWidthLength: keywords.minWidth == null ? length(style.minWidth) : null,
      maxWidthLength: keywords.maxWidth == null ? length(style.maxWidth) : null,
      edges: CssIntrinsicEdges.of(style, rootFontSize: rootFontSize),
    );
  }

  /// [style] without its widths: the box sized by these keywords is laid
  /// out at the width they give. A [table] fills that width.
  static HtmlStyle withoutWidths(HtmlStyle style, {bool table = false}) =>
      style.merge(
        HtmlStyle(
          width: table
              ? const CssLength(100, CssLengthUnit.percent)
              : CssLength.auto,
          minWidth: CssLength.auto,
          maxWidth: CssLength.auto,
        ),
      );

  /// The length or percentage of `width` when it has no keyword.
  final CssLength? widthLength;

  /// The length or percentage of `min-width` when it has no keyword.
  final CssLength? minWidthLength;

  /// The length or percentage of `max-width` when it has no keyword.
  final CssLength? maxWidthLength;

  /// What a length of the box adds up to in its margin box.
  final CssIntrinsicEdges edges;

  /// Whether a width other than the keywords takes part.
  bool get hasLengths =>
      widthLength != null || minWidthLength != null || maxWidthLength != null;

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
    return CssIntrinsicSizes._keywords(
      width: width,
      minWidth: minWidth,
      maxWidth: maxWidth,
    );
  }

  const CssIntrinsicSizes._keywords({this.width, this.minWidth, this.maxWidth})
    : widthLength = null,
      minWidthLength = null,
      maxWidthLength = null,
      edges = CssIntrinsicEdges.none;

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
      (maxWidth != null && maxWidth != CssSizingKeyword.stretch) ||
      // `stretch` beside a length: both decide the width.
      hasLengths;

  /// The border-box width (margins included) of a box whose min-content
  /// and max-content widths are [minContent] and [maxContent], in a
  /// containing block [available] px wide (infinite when unknown). The
  /// `auto` width of a [block] box fills the containing block; that of an
  /// inline-level box or a float shrinks to fit. A `min-width` wins over a
  /// `max-width`, as in CSS.
  ///
  /// The lengths of the other widths count in the margin box too;
  /// percentages count only against a finite [available] width (and not
  /// for an intrinsic contribution, [percentages] false), as in CSS.
  double resolve({
    required double minContent,
    required double maxContent,
    required double available,
    required bool block,
    bool percentages = true,
  }) {
    double fit() => math.max(minContent, math.min(maxContent, available));
    double of(CssSizingKeyword keyword) => switch (keyword) {
      CssSizingKeyword.minContent => minContent,
      CssSizingKeyword.maxContent => maxContent,
      CssSizingKeyword.fitContent => fit(),
      CssSizingKeyword.stretch => available.isFinite ? available : fit(),
    };
    double? length(CssLength? value) => edges.marginBoxWidth(
      value,
      percentBase: percentages && available.isFinite ? available : null,
    );
    final width = this.width;
    var result = width != null
        ? of(width)
        : length(widthLength) ??
              (block && available.isFinite ? available : fit());
    if (maxWidth case final max?) {
      result = math.min(result, of(max));
    } else if (length(maxWidthLength) case final max?) {
      result = math.min(result, max);
    }
    if (minWidth case final min?) {
      result = math.max(result, of(min));
    } else if (length(minWidthLength) case final min?) {
      result = math.max(result, min);
    }
    return math.max(0.0, result);
  }

  @override
  bool operator ==(Object other) =>
      other is CssIntrinsicSizes &&
      other.width == width &&
      other.minWidth == minWidth &&
      other.maxWidth == maxWidth &&
      other.widthLength == widthLength &&
      other.minWidthLength == minWidthLength &&
      other.maxWidthLength == maxWidthLength &&
      other.edges == edges;

  @override
  int get hashCode => Object.hash(
    width,
    minWidth,
    maxWidth,
    widthLength,
    minWidthLength,
    maxWidthLength,
    edges,
  );

  @override
  String toString() =>
      'CssIntrinsicSizes(width: ${width ?? widthLength}, '
      'minWidth: ${minWidth ?? minWidthLength}, '
      'maxWidth: ${maxWidth ?? maxWidthLength})';
}

/// How a CSS width of a box becomes the width of its margin box (what
/// [CssIntrinsicWidth] sizes): its horizontal padding and borders (unless
/// it is `box-sizing: border-box`) and its horizontal margins, fixed and in
/// percent of the containing block.
@immutable
class CssIntrinsicEdges {
  /// Describes the edges.
  const CssIntrinsicEdges({
    this.fontSize = 16,
    this.rootFontSize = 16,
    this.borderBox = false,
    this.paddingAndBorder = 0,
    this.paddingPercent = 0,
    this.margins = 0,
    this.marginPercent = 0,
  });

  /// No edges.
  static const none = CssIntrinsicEdges();

  /// The edges of a box with [style].
  factory CssIntrinsicEdges.of(
    HtmlStyle style, {
    required double rootFontSize,
  }) {
    final fontSize = style.resolvedFontSize;
    var fixedPadding = 0.0;
    var percentPadding = 0.0;
    var fixedMargins = 0.0;
    var percentMargins = 0.0;
    for (final (length, padding) in [
      (style.padding?.left, true),
      (style.padding?.right, true),
      (style.margin?.left, false),
      (style.margin?.right, false),
    ]) {
      if (length == null || length.isAuto) continue;
      if (length.unit == CssLengthUnit.percent) {
        if (padding) {
          percentPadding += length.value;
        } else {
          percentMargins += length.value;
        }
        continue;
      }
      final px =
          length.resolve(fontSize: fontSize, rootFontSize: rootFontSize) ?? 0;
      if (padding) {
        fixedPadding += math.max(0, px);
      } else {
        fixedMargins += px;
      }
    }
    double border(CssBorderSide? side) =>
        side == null || side.style.isNone ? 0 : math.max(0, side.width);
    final borders = style.borders;
    return CssIntrinsicEdges(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      borderBox: style.boxSizing == CssBoxSizing.borderBox,
      paddingAndBorder:
          fixedPadding + border(borders?.left) + border(borders?.right),
      paddingPercent: percentPadding,
      margins: fixedMargins,
      marginPercent: percentMargins,
    );
  }

  /// The font sizes `em` and `rem` resolve against.
  final double fontSize;

  /// See [fontSize].
  final double rootFontSize;

  /// Whether a width is the border box's (`box-sizing: border-box`).
  final bool borderBox;

  /// Fixed horizontal padding and borders, in px.
  final double paddingAndBorder;

  /// Horizontal padding in percent of the containing block.
  final double paddingPercent;

  /// Fixed horizontal margins, in px.
  final double margins;

  /// Horizontal margins in percent of the containing block.
  final double marginPercent;

  /// The margin-box width of a box whose CSS width is [length], in a
  /// containing block [percentBase] px wide (null: percentages do not
  /// apply); null when [length] does not resolve.
  double? marginBoxWidth(CssLength? length, {required double? percentBase}) {
    if (length == null || length.isAuto) return null;
    final px = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      percentBase: percentBase,
    );
    if (px == null) return null;
    final base = percentBase ?? 0;
    final box = paddingAndBorder + paddingPercent * base / 100;
    final outer = margins + marginPercent * base / 100;
    return (borderBox ? math.max(px, box) : px + box) + outer;
  }

  @override
  bool operator ==(Object other) =>
      other is CssIntrinsicEdges &&
      other.fontSize == fontSize &&
      other.rootFontSize == rootFontSize &&
      other.borderBox == borderBox &&
      other.paddingAndBorder == paddingAndBorder &&
      other.paddingPercent == paddingPercent &&
      other.margins == margins &&
      other.marginPercent == marginPercent;

  @override
  int get hashCode => Object.hash(
    fontSize,
    rootFontSize,
    borderBox,
    paddingAndBorder,
    paddingPercent,
    margins,
    marginPercent,
  );
}

/// [results], built for an element with [style], with its block box sized
/// by the intrinsic sizing keywords of its widths, [sizes]
/// ([CssIntrinsicSizes], [CssIntrinsicWidth]) and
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
  CssIntrinsicSizes? sizes, {
  required Alignment Function(HtmlStyle style) alignment,
}) {
  if (sizes == null || results.length != 1 || style.float != null) {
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

/// [results], built for a block-level element whose `height` is
/// `stretch` (`-webkit-fill-available`), with its block box filling the
/// height its containing block offers ([CssFillHeight]); [results]
/// themselves for anything else (an inline-level box, a float, a box split
/// around blocks).
List<HtmlBuildResult> withFillHeight(
  List<HtmlBuildResult> results,
  HtmlStyle style, {
  double? definiteHeight,
  double? rootFontSize,
}) {
  if (results.length != 1 || style.float != null) return results;
  switch (style.display) {
    case CssDisplay.block || CssDisplay.flex || CssDisplay.listItem:
      break;
    default:
      return results;
  }
  final result = results.single;
  if (result is! BlockResult) return results;
  final boxHeight = definiteHeight == null
      ? null
      : math
            .max(
              0,
              definiteHeight -
                  (style.margin
                          ?.resolve(
                            fontSize: style.resolvedFontSize,
                            rootFontSize:
                                rootFontSize ?? style.resolvedFontSize,
                          )
                          .vertical ??
                      0),
            )
            .toDouble();
  if (identical(result.widget, result.box)) {
    return [
      BlockResult(
        CssFillHeight(height: boxHeight, child: result.widget),
        clears: result.clears,
        clearSide: result.clearSide,
      ),
    ];
  }
  return [
    BlockResult.collapsible(
      CssFillHeight(height: boxHeight, child: result.box),
      margins: result.margins,
      clears: result.clears,
      clearSide: result.clearSide,
    ),
  ];
}

/// A box with `height: stretch` (`-webkit-fill-available`): as tall as a
/// definite height its parent offers (a block of a fixed height, a table
/// cell stretched to its row, a stretched flex item), and its content's
/// height otherwise (a containing block of an indefinite height, as in
/// CSS: a message's body, or a cell while its row is measured).
class CssFillHeight extends SingleChildRenderObjectWidget {
  /// Fills the bounded height offered to [child].
  const CssFillHeight({super.key, this.height, super.child});

  /// A containing block height already resolved during the build.
  final double? height;

  @override
  RenderCssFillHeight createRenderObject(BuildContext context) =>
      RenderCssFillHeight(height: height);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssFillHeight renderObject,
  ) {
    renderObject.height = height;
  }
}

/// The render object behind [CssFillHeight].
class RenderCssFillHeight extends RenderProxyBox {
  /// Creates the render object; see [CssFillHeight].
  RenderCssFillHeight({this._height, RenderBox? child}) : super(child);

  double? _height;
  set height(double? value) {
    if (_height == value) return;
    _height = value;
    markNeedsLayout();
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) =>
      _height != null
      ? BoxConstraints.tightFor(height: _height).enforce(constraints)
      : _definite(constraints)
      ? constraints.copyWith(minHeight: constraints.maxHeight)
      : constraints;

  /// Whether [constraints] offer a definite height: a tight one (or the
  /// almost tight one of a stretched cell or flex item,
  /// [stretchedCellConstraints]), or the bounded height of a table cell's
  /// content box that holds only this box. Any other bounded height (a
  /// view that does not scroll) is no containing block's height.
  bool _definite(BoxConstraints constraints) {
    if (!constraints.hasBoundedHeight) return false;
    final slack = math.max(2e-6, constraints.minHeight * 2e-9);
    if (constraints.maxHeight - constraints.minHeight <= slack) return true;
    RenderObject? node = parent;
    for (var i = 0; node != null && i < 16; i++) {
      if (node is RenderCssTableCellContent) return true;
      if (node is! RenderObjectWithChildMixin<RenderBox>) return false;
      node = node.parent;
    }
    return false;
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return constraints.constrain(
      child.getDryLayout(_childConstraints(constraints)),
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
    size = constraints.constrain(child.size);
  }
}

/// A definite or minimum block height sizes the box independently of its
/// content. If the content is taller, the box's overflow policy clips it.
class CssLooseBlockHeight extends SingleChildRenderObjectWidget {
  const CssLooseBlockHeight({super.key, super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _LooseBlockHeight();
}

class _LooseBlockHeight extends RenderProxyBox {
  static BoxConstraints _loose(BoxConstraints constraints) =>
      constraints.copyWith(minHeight: 0, maxHeight: double.infinity);

  @override
  void performLayout() {
    final child = this.child;
    child?.layout(_loose(constraints), parentUsesSize: true);
    size = constraints.constrain(child?.size ?? Size.zero);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    child?.getDryLayout(_loose(constraints)) ?? Size.zero,
  );

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_loose(constraints), baseline);

  @override
  Rect get paintBounds =>
      super.paintBounds.expandToInclude(child?.paintBounds ?? Rect.zero);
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
      widthLength: _sizes.widthLength,
      minWidthLength: _sizes.minWidthLength,
      maxWidthLength: _sizes.maxWidthLength,
      edges: _sizes.edges,
    ).resolve(
      minContent: child.getMinIntrinsicWidth(double.infinity),
      maxContent: child.getMaxIntrinsicWidth(double.infinity),
      available: available,
      block: false,
      percentages: false,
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

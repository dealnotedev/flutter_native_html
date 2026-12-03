import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal, listEquals;
import 'package:flutter/widgets.dart';

import '../css/css_length.dart';
import 'layout/block_column.dart';

/// The product of building a DOM node: either an inline fragment (merged into a
/// surrounding text run) or a standalone block widget.
///
/// The tree builder collects a list of these for an element's children, then
/// "flows" them — coalescing runs of [InlineResult] into a single rich-text
/// paragraph and emitting [BlockResult]s as separate widgets.
sealed class HtmlBuildResult {
  const HtmlBuildResult();
}

/// Inline content contributing an [InlineSpan] to the current text run.
class InlineResult extends HtmlBuildResult {
  const InlineResult(this.span, {this.isWhitespaceOnly = false});

  final InlineSpan span;

  /// Marks spans that are pure collapsible whitespace, so the flow step can
  /// drop them at block boundaries.
  final bool isWhitespaceOnly;
}

/// Horizontal padding or margin in a text run. It reserves width without
/// changing the line-height distribution of the surrounding text.
class InlineSpacerSpan extends WidgetSpan {
  const InlineSpacerSpan({required super.child, super.alignment});
}

/// A block-level widget that breaks the current text run.
///
/// A block built with the default constructor draws everything it occupies,
/// its margins included, and nothing collapses with those margins. A block
/// built with [BlockResult.collapsible] reports its vertical margins instead
/// ([margins]); the block flow that places it collapses them with the
/// margins of adjacent blocks, and of its parent, as CSS 2.1 §8.3.1 does.
/// `HtmlRenderContext.decorateBlock` and `HtmlRenderContext.flowBlock` build
/// such blocks.
class BlockResult extends HtmlBuildResult {
  /// A block drawn entirely by [widget]; its margins do not collapse.
  const BlockResult(this.widget, {this.clears = false, this.clearSide})
    : box = widget,
      margins = HtmlBlockMargins.none;

  /// A block drawn by [box] without its vertical [margins], which collapse
  /// with adjoining margins in the block flow.
  ///
  /// [widget] is [box] with the margins added as space above and below, for
  /// code that places the block without a block flow.
  BlockResult.collapsible(
    this.box, {
    required this.margins,
    this.clears = false,
    this.clearSide,
  }) : widget = _withMargins(box, margins);

  /// The whole block: [box] plus the space of its [margins].
  final Widget widget;

  /// The block's border box: [widget] without the vertical [margins]. The
  /// same widget as [widget] for a block built with the default
  /// constructor.
  final Widget box;

  /// The vertical margins the block flow collapses with adjoining margins;
  /// [HtmlBlockMargins.none] for a block built with the default constructor.
  final HtmlBlockMargins margins;

  /// CSS `clear`: the block starts below pending floats instead of beside.
  final bool clears;

  /// The floats [clears] starts below: `left` or `right` ones, or all
  /// of them when null.
  final String? clearSide;

  /// This block with its [box] wrapped by [wrap]: the same [margins],
  /// [clears] and [clearSide]. The vertical margins stay outside the
  /// wrapper and keep collapsing with the blocks around it. For a block
  /// built with the default constructor the whole [widget] is wrapped.
  ///
  /// ```dart
  /// final block = context.buildDefault(element).whereType<BlockResult>();
  /// block.first.mapBox((box) => DecoratedBox(decoration: d, child: box));
  /// ```
  BlockResult mapBox(Widget Function(Widget box) wrap) =>
      identical(box, widget) && margins == HtmlBlockMargins.none
      ? BlockResult(wrap(widget), clears: clears, clearSide: clearSide)
      : BlockResult.collapsible(
          wrap(box),
          margins: margins,
          clears: clears,
          clearSide: clearSide,
        );

  static Widget _withMargins(Widget box, HtmlBlockMargins margins) =>
      withVerticalMargins(
        box,
        top: margins.top,
        bottom: margins.collapsesThrough
            ? HtmlCollapsedMargin.zero
            : margins.bottom,
      );
}

/// One vertical margin after margin collapsing (CSS 2.1 §8.3.1): the largest
/// positive and the most negative of the margins that collapsed into it.
///
/// Its [size] is their sum, so `margin-bottom:20px` collapsing with
/// `margin-top:-5px` leaves 15px.
///
/// A margin with a percentage (`margin-top:10%`, `calc(10% + 20px)`)
/// depends on the width of its containing block, known only during layout:
/// [dependsOnWidth] is then true and [resolve] gives the size for a width.
/// [positive], [negative] and [size] count such margins as zero.
@immutable
class HtmlCollapsedMargin {
  /// A single margin of [size] logical pixels; negative sizes pull the
  /// boxes on either side closer together.
  const HtmlCollapsedMargin(double size)
    : positive = size > 0 ? size : 0.0,
      negative = size < 0 ? size : 0.0,
      _relative = const [];

  /// A margin of [length], whose percentage resolves against the width of
  /// the containing block during layout; [fontSize] and [rootFontSize]
  /// resolve its `em` and `rem` parts.
  @internal
  HtmlCollapsedMargin.relative(
    CssLength length, {
    required double fontSize,
    required double rootFontSize,
  }) : positive = 0,
       negative = 0,
       _relative = [
         _RelativeMargin(length, fontSize, rootFontSize, inset: 0, base: null),
       ];

  const HtmlCollapsedMargin._(
    this.positive,
    this.negative, [
    this._relative = const [],
  ]);

  /// No margin.
  static const zero = HtmlCollapsedMargin._(0, 0);

  /// The largest positive fixed margin that collapsed into this one (0 if
  /// none).
  final double positive;

  /// The most negative fixed margin that collapsed into this one (0 if
  /// none).
  final double negative;

  final List<_RelativeMargin> _relative;

  /// The space the margin occupies: [positive] plus [negative], without
  /// the margins that depend on the containing block's width.
  double get size => positive + negative;

  /// Whether a margin with a percentage collapsed into this one; its size
  /// is then known only for a width ([resolve]).
  bool get dependsOnWidth => _relative.isNotEmpty;

  /// Whether no non-zero margin collapsed into this one.
  bool get isZero => positive == 0 && negative == 0 && _relative.isEmpty;

  /// The space the margin occupies in a containing block [width] px wide:
  /// the largest positive plus the most negative of all the margins that
  /// collapsed into it.
  double resolve(double width) {
    if (_relative.isEmpty) return size;
    var most = positive;
    var least = negative;
    for (final margin in _relative) {
      final value = margin.resolve(width);
      if (value > most) most = value;
      if (value < least) least = value;
    }
    return most + least;
  }

  /// The margin this one and [other] collapse into.
  HtmlCollapsedMargin collapseWith(HtmlCollapsedMargin other) {
    if (other.isZero) return this;
    if (isZero) return other;
    return HtmlCollapsedMargin._(
      other.positive > positive ? other.positive : positive,
      other.negative < negative ? other.negative : negative,
      _union(_relative, other._relative),
    );
  }

  /// This margin as seen from outside a box it collapses through: its
  /// percentages resolve against the box's content width, which is the
  /// outer containing block's width less [inset] px, or exactly [width] px
  /// when the box has a fixed width.
  @internal
  HtmlCollapsedMargin within({double inset = 0, double? width}) {
    if (_relative.isEmpty || (inset == 0 && width == null)) return this;
    return HtmlCollapsedMargin._(positive, negative, [
      for (final margin in _relative) margin.within(inset: inset, width: width),
    ]);
  }

  static List<_RelativeMargin> _union(
    List<_RelativeMargin> a,
    List<_RelativeMargin> b,
  ) {
    if (b.isEmpty) return a;
    if (a.isEmpty) return b;
    return [
      ...a,
      for (final margin in b)
        if (!a.contains(margin)) margin,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlCollapsedMargin &&
      other.positive == positive &&
      other.negative == negative &&
      listEquals(other._relative, _relative);

  @override
  int get hashCode =>
      Object.hash(positive, negative, Object.hashAll(_relative));

  @override
  String toString() => _relative.isEmpty
      ? 'HtmlCollapsedMargin($positive, $negative)'
      : 'HtmlCollapsedMargin($positive, $negative, $_relative)';
}

/// A margin that depends on the width of its containing block.
@immutable
class _RelativeMargin {
  const _RelativeMargin(
    this.length,
    this.fontSize,
    this.rootFontSize, {
    required this.inset,
    required this.base,
  });

  final CssLength length;
  final double fontSize;
  final double rootFontSize;

  /// How much narrower than the width it is resolved at its containing
  /// block is.
  final double inset;

  /// The containing block's fixed width, if it has one.
  final double? base;

  double resolve(double width) {
    final containing = base ?? math.max(0.0, width - inset);
    final value = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      percentBase: containing,
      fallback: 0,
    );
    return value != null && value.isFinite ? value : 0;
  }

  _RelativeMargin within({required double inset, required double? width}) {
    if (base != null) return this;
    if (width != null) {
      return _RelativeMargin(
        length,
        fontSize,
        rootFontSize,
        inset: 0,
        base: math.max(0.0, width - this.inset),
      );
    }
    return _RelativeMargin(
      length,
      fontSize,
      rootFontSize,
      inset: this.inset + inset,
      base: null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _RelativeMargin &&
      other.length == length &&
      other.fontSize == fontSize &&
      other.rootFontSize == rootFontSize &&
      other.inset == inset &&
      other.base == base;

  @override
  int get hashCode => Object.hash(length, fontSize, rootFontSize, inset, base);

  @override
  String toString() => '$length';
}

/// The vertical margins a block reports to the block flow that places it
/// (see [BlockResult.collapsible]).
@immutable
class HtmlBlockMargins {
  /// The [top] and [bottom] margins of a block with content (or a border,
  /// padding or height) between them.
  const HtmlBlockMargins({
    this.top = HtmlCollapsedMargin.zero,
    this.bottom = HtmlCollapsedMargin.zero,
  }) : collapsesThrough = false;

  /// The margins of an empty block whose top and bottom margins adjoin (no
  /// content, border, padding or height between them, like `<p></p>`): they
  /// are one [margin] that collapses with the margins before and after the
  /// block.
  const HtmlBlockMargins.collapsedThrough(HtmlCollapsedMargin margin)
    : top = margin,
      bottom = margin,
      collapsesThrough = true;

  /// No margins.
  static const none = HtmlBlockMargins();

  /// The margin above the block's border box.
  final HtmlCollapsedMargin top;

  /// The margin below the block's border box.
  final HtmlCollapsedMargin bottom;

  /// Whether the block is empty and its margins collapse through it: [top]
  /// and [bottom] are then the same margin, not two.
  final bool collapsesThrough;

  /// Whether the block reports no margin.
  bool get isZero => top.isZero && bottom.isZero;

  @override
  bool operator ==(Object other) =>
      other is HtmlBlockMargins &&
      other.top == top &&
      other.bottom == bottom &&
      other.collapsesThrough == collapsesThrough;

  @override
  int get hashCode => Object.hash(top, bottom, collapsesThrough);

  @override
  String toString() => collapsesThrough
      ? 'HtmlBlockMargins.collapsedThrough($top)'
      : 'HtmlBlockMargins(top: $top, bottom: $bottom)';
}

/// An auto-sized CSS float sharing a row with the adjacent inline content.
class FloatResult extends HtmlBuildResult {
  const FloatResult(this.widget, this.side);
  final Widget widget;
  final String side;
}

/// A percent-width inline-block column (the MJML `mj-column-per-N` pattern).
/// The flow step lays a consecutive run of these out side by side in a [Row]
/// (flex = [percent]) when they fit, or stacks them when they don't (e.g. each
/// is 100% wide on a narrow layout).
class ColumnResult extends HtmlBuildResult {
  const ColumnResult(
    this.widget,
    this.percent, {
    this.float,
    this.floatWidth,
    this.exactFloat = false,
    this.clear,
    this.verticalAlign,
    this.percentIsEstimate = false,
  });
  final Widget widget;
  final double percent;

  /// Whether [percent] only estimates the share of the line a float takes
  /// (a float table without a width): as a float it is shrink-to-fit.
  final bool percentIsEstimate;

  /// The CSS `vertical-align` of an inline-block column: `middle` and
  /// `bottom` place it in the row of columns it shares (`top`, `baseline`
  /// and the rest at the row's top).
  final String? verticalAlign;

  /// For a legacy `align` float table: the px width it asks for, if known.
  final double? floatWidth;

  /// Whether [floatWidth] is the exact width of a CSS float (`float:left;
  /// width:120px`) rather than an estimate (a legacy `align` table): the
  /// float keeps it whatever the line, and content flows beside it as long
  /// as there is room.
  final bool exactFloat;

  /// The CSS `clear` of a float: `left`, `right` or `both`, or null.
  final String? clear;

  /// Side requested by CSS `float` for legacy email-layout columns.
  ///
  /// Keeping this metadata lets the flow step put unused row width between
  /// left- and right-floated groups instead of after all columns.
  final String? float;
}

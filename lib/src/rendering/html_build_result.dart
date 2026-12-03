import 'package:flutter/widgets.dart';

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
  const BlockResult(this.widget, {this.clears = false})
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

  static Widget _withMargins(Widget box, HtmlBlockMargins margins) {
    final top = margins.top.size > 0 ? margins.top.size : 0.0;
    final bottom = margins.collapsesThrough || margins.bottom.size <= 0
        ? 0.0
        : margins.bottom.size;
    if (top == 0 && bottom == 0) return box;
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: box,
    );
  }
}

/// One vertical margin after margin collapsing (CSS 2.1 §8.3.1): the largest
/// positive and the most negative of the margins that collapsed into it.
///
/// Its [size] is their sum, so `margin-bottom:20px` collapsing with
/// `margin-top:-5px` leaves 15px.
@immutable
class HtmlCollapsedMargin {
  /// A single margin of [size] logical pixels; negative sizes pull the
  /// boxes on either side closer together.
  const HtmlCollapsedMargin(double size)
    : positive = size > 0 ? size : 0.0,
      negative = size < 0 ? size : 0.0;

  const HtmlCollapsedMargin._(this.positive, this.negative);

  /// No margin.
  static const zero = HtmlCollapsedMargin._(0, 0);

  /// The largest positive margin that collapsed into this one (0 if none).
  final double positive;

  /// The most negative margin that collapsed into this one (0 if none).
  final double negative;

  /// The space the margin occupies: [positive] plus [negative].
  double get size => positive + negative;

  /// Whether no non-zero margin collapsed into this one.
  bool get isZero => positive == 0 && negative == 0;

  /// The margin this one and [other] collapse into.
  HtmlCollapsedMargin collapseWith(HtmlCollapsedMargin other) {
    if (other.isZero) return this;
    if (isZero) return other;
    return HtmlCollapsedMargin._(
      other.positive > positive ? other.positive : positive,
      other.negative < negative ? other.negative : negative,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlCollapsedMargin &&
      other.positive == positive &&
      other.negative == negative;

  @override
  int get hashCode => Object.hash(positive, negative);

  @override
  String toString() => 'HtmlCollapsedMargin($positive, $negative)';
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
  const ColumnResult(this.widget, this.percent, {this.float, this.floatWidth});
  final Widget widget;
  final double percent;

  /// For a legacy `align` float table: the px width it asks for, if known.
  final double? floatWidth;

  /// Side requested by CSS `float` for legacy email-layout columns.
  ///
  /// Keeping this metadata lets the flow step put unused row width between
  /// left- and right-floated groups instead of after all columns.
  final String? float;
}

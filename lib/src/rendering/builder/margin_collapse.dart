/// Vertical margin collapsing (CSS 2.1 §8.3.1) in one pass over built
/// results.
///
/// Nothing is collapsed ahead of the build. Every block reports its own
/// collapsible margins on its [BlockResult] (see
/// [BlockResult.collapsible]); the block flow that places a run of results
/// collapses them with a [MarginRun] as it goes:
/// - adjoining margins of siblings collapse into one;
/// - the margins before the first line box or block border of a run, and
///   after the last, are the run's leading and trailing margins. A block
///   whose box lets margins through ([passesTopMargin],
///   [passesBottomMargin]) adds them to its own margins and reports the
///   result upwards, so a margin travels up through any number of wrappers
///   in that single pass;
/// - an empty block ([canCollapseThrough]) is one margin that joins the
///   margins on both sides of it;
/// - positive and negative margins combine as the largest positive plus
///   the most negative ([HtmlCollapsedMargin.collapseWith]).
///
/// Margins never collapse across a line box, a block that reports none (a
/// plain [BlockResult]) or a box that separates them with a border or
/// padding, nor out of a box that establishes a new formatting context
/// (floats, inline-blocks, table cells, flex items, flex and table
/// containers, `overflow:hidden`) or out of the body, whose background a
/// browser paints behind them.
library;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';

/// The margin [length] of a box with [style]: `auto` counts as zero, and a
/// percentage (alone or in a math function) resolves against the
/// containing block's width during layout.
HtmlCollapsedMargin marginOf(
  CssLength? length,
  HtmlStyle style,
  double rootFontSize,
) {
  if (length == null) return HtmlCollapsedMargin.zero;
  if (length.hasPercentage) {
    if (length.unit == CssLengthUnit.percent && length.value == 0) {
      return HtmlCollapsedMargin.zero;
    }
    return HtmlCollapsedMargin.relative(
      length,
      fontSize: style.resolvedFontSize,
      rootFontSize: rootFontSize,
    );
  }
  final px = length.resolve(
    fontSize: style.resolvedFontSize,
    rootFontSize: rootFontSize,
    fallback: 0,
  );
  return px == null || px == 0 || !px.isFinite
      ? HtmlCollapsedMargin.zero
      : HtmlCollapsedMargin(px);
}

/// The vertical margins of a box with [style] that has content (or a
/// separating edge) between them.
HtmlBlockMargins ownMarginsOf(HtmlStyle style, double rootFontSize) =>
    HtmlBlockMargins(
      top: marginOf(style.margin?.top, style, rootFontSize),
      bottom: marginOf(style.margin?.bottom, style, rootFontSize),
    );

/// [margin], a margin of the first or last child of a box with [style]
/// that collapses through the box's top or bottom edge, as a margin of the
/// box's own containing block: its percentages resolve against the box's
/// content width (its fixed `width`, or its containing block's width less
/// its horizontal margins, borders and padding).
HtmlCollapsedMargin throughBox(
  HtmlCollapsedMargin margin,
  HtmlStyle style,
  double rootFontSize,
) {
  if (!margin.dependsOnWidth) return margin;
  final fontSize = style.resolvedFontSize;
  double px(CssLength? length) {
    if (length == null || length.isAuto || length.hasPercentage) return 0;
    final value = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    return value != null && value.isFinite ? value : 0;
  }

  final padding = px(style.padding?.left) + px(style.padding?.right);
  final borders = _border(style.borders?.left) + _border(style.borders?.right);
  final width = style.width;
  if (width != null &&
      !width.isAuto &&
      !width.hasPercentage &&
      style.display != CssDisplay.tableCell) {
    final declared = px(width);
    return margin.within(
      width: style.boxSizing == CssBoxSizing.borderBox
          ? declared - padding - borders
          : declared,
    );
  }
  return margin.within(
    inset: px(style.margin?.left) + px(style.margin?.right) + padding + borders,
  );
}

/// Whether the content of a box with [style] shares its block formatting
/// context, so that the margins of its first and last children can adjoin
/// its own: a non-floated block, list item, or an inline box split by the
/// blocks inside it, with visible overflow.
bool sharesFormattingContext(HtmlStyle style) {
  final display = style.display ?? CssDisplay.inline;
  return (display == CssDisplay.block ||
          display == CssDisplay.listItem ||
          display == CssDisplay.inline) &&
      style.float == null &&
      style.overflowHidden != true;
}

double _length(CssLength? length) =>
    length == null || length.isAuto ? 0 : length.value;

double _border(CssBorderSide? side) =>
    side == null || !side.width.isFinite || side.width <= 0 || side.style.isNone
    ? 0
    : side.width;

/// Whether the top margin of the first child of a box with [style] adjoins
/// the box's own top margin: no top border or padding between them.
bool passesTopMargin(HtmlStyle style) =>
    sharesFormattingContext(style) &&
    _length(style.padding?.top) == 0 &&
    _border(style.borders?.top) == 0;

/// Whether the bottom margin of the last child of a box with [style] adjoins
/// the box's own bottom margin: no bottom border or padding, an auto height
/// and no minimum height.
bool passesBottomMargin(HtmlStyle style) =>
    sharesFormattingContext(style) &&
    _length(style.padding?.bottom) == 0 &&
    _border(style.borders?.bottom) == 0 &&
    (style.height == null || style.height!.isAuto) &&
    _length(style.minHeight) <= 0;

/// Whether an empty box with [style] lets its top margin adjoin its bottom
/// margin (CSS 2.1 §8.3.1: no border, padding or line box between them, a
/// zero or auto height and no minimum height), so all its margins collapse
/// into one.
bool canCollapseThrough(HtmlStyle style) =>
    passesTopMargin(style) &&
    _length(style.padding?.bottom) == 0 &&
    _border(style.borders?.bottom) == 0 &&
    _length(style.height) == 0 &&
    _length(style.minHeight) <= 0;

/// The margin state of one run of results being placed top to bottom.
///
/// The run calls [place] before each line box or block border box and
/// [after] behind it with the margin below it; an empty block goes through
/// [through]. Each call is O(1); nothing is looked up again later.
class MarginRun {
  HtmlCollapsedMargin _pending = HtmlCollapsedMargin.zero;
  HtmlCollapsedMargin _leading = HtmlCollapsedMargin.zero;
  bool _started = false;

  /// Collapses [top] (the top margin of the box about to be placed, zero
  /// for a line box) with the margins pending above it and returns the
  /// margin to leave before the box (negative: the box overlaps the one
  /// above it). Before the run's first box the margin becomes the run's
  /// [leading] margin instead, and the space is zero.
  HtmlCollapsedMargin place([
    HtmlCollapsedMargin top = HtmlCollapsedMargin.zero,
  ]) {
    final margin = _pending.collapseWith(top);
    _pending = HtmlCollapsedMargin.zero;
    if (!_started) {
      _started = true;
      _leading = margin;
      return HtmlCollapsedMargin.zero;
    }
    // A negative collapsed margin overlaps the boxes: the flow draws the
    // next box that much higher.
    return margin;
  }

  /// Records [bottom], the bottom margin of the box just placed.
  void after([HtmlCollapsedMargin bottom = HtmlCollapsedMargin.zero]) =>
      _pending = bottom;

  /// Starts the run before its first box: the margins pending so far are
  /// its [leading] margin, and the next box's top margin stays inside the
  /// run (a block with clearance after a float: its margin does not
  /// collapse with its parent's, CSS 2.1 §8.3.1).
  void start() {
    if (_started) return;
    _started = true;
    _leading = _pending;
    _pending = HtmlCollapsedMargin.zero;
  }

  /// An empty block whose margins collapse through it into [margin].
  void through(HtmlCollapsedMargin margin) =>
      _pending = _pending.collapseWith(margin);

  /// Whether no box has been placed: the run's margins all collapse into
  /// one ([leading] and [trailing] are then the same margin).
  bool get isEmpty => !_started;

  /// The margin collapsed so far below the last box placed (or, before
  /// the first, above the run).
  HtmlCollapsedMargin get pending => _pending;

  /// The margin above the run's first box.
  HtmlCollapsedMargin get leading => _started ? _leading : _pending;

  /// The margin below the run's last box.
  HtmlCollapsedMargin get trailing => _pending;
}

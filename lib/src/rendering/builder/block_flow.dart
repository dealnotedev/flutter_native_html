import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/block_column.dart';
import '../layout/float_flow.dart';
import 'build_session.dart';
import 'float_layout.dart';
import 'inline_flow.dart';
import 'margin_collapse.dart';
import 'paragraph_builder.dart';
import 'predicates.dart';

/// Block boxes and the vertical flow of a block's content: runs of inline
/// results become paragraphs, block results stack with their margins
/// collapsed ([MarginRun]), and columns and floats share rows
/// ([FlowFloats]).
class BlockFlow {
  BlockFlow(this.session);

  final BuildSession session;

  static const _headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

  /// A `display:block` element without a handler.
  List<HtmlBuildResult> buildBlockElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final results = session.walk.buildBoxChildren(
      element,
      ctx,
      boxed: !isBareBox(ctx.style),
    );
    // A bare wrapper around one narrow floated table (Constant Contact's
    // `<div><table align="left">image</table></div>` before the text
    // block) passes the float on, so the next block wraps beside it.
    final clear = session.resolver
        .computedDeclarationsFor(element)['clear']
        ?.trim()
        .toLowerCase();
    final clears = clear == 'both' || clear == 'left' || clear == 'right';
    final content = results
        .where((r) => r is! InlineResult || !r.isWhitespaceOnly)
        .toList();
    // A clearing wrapper must stay a block: it starts below the floats
    // before it, so its own float cannot join their row.
    if (!clears &&
        content.length == 1 &&
        content.single is ColumnResult &&
        session.floats.isFloatable(content.single as ColumnResult) &&
        isBareBox(ctx.style)) {
      return content;
    }
    return [
      flowBlock(
        element,
        ctx.style,
        results,
        clears: clears,
        formattingRoot: ctx.formattingRoot,
      ),
    ];
  }

  /// Flows an element's children into a block widget and applies its box
  /// decoration, margins included.
  Widget buildBlock(dom.Element element, HtmlRenderContext ctx) =>
      buildBlockResult(element, ctx).widget;

  /// [element]'s children flowed into its box, as a block whose vertical
  /// margins collapse with the margins around it.
  BlockResult buildBlockResult(dom.Element element, HtmlRenderContext ctx) {
    final results = session.walk.buildBoxChildren(
      element,
      ctx,
      boxed: !isBareBox(ctx.style),
    );
    return flowBlock(
      element,
      ctx.style,
      results,
      formattingRoot: ctx.formattingRoot,
    );
  }

  /// The box of [element] (computed [style]) around its already built
  /// [results], as a block that reports its collapsible margins.
  ///
  /// When [style]'s box shares its formatting context with the content
  /// ([passesTopMargin], [passesBottomMargin]), the margins of the first and
  /// last children leave the box and collapse with its own; an empty box
  /// ([canCollapseThrough]) is one margin. A [formattingRoot] (the body, a
  /// flex item) keeps its content's margins inside whatever its style.
  /// [ownMargins] is false for an inline element split around blocks:
  /// vertical margins do not apply to it. [wrap] wraps the box (a link
  /// target) inside the margins; [wrapContent] wraps the content inside the
  /// box (a list item's marker beside it).
  BlockResult flowBlock(
    dom.Element? element,
    HtmlStyle style,
    List<HtmlBuildResult> results, {
    bool ownMargins = true,
    bool formattingRoot = false,
    bool clears = false,
    Widget Function(Widget box)? wrap,
    Widget Function(Widget content)? wrapContent,
  }) {
    final flowed = flowContent(results, style);
    final run = flowed.margins;
    final own = ownMargins
        ? ownMarginsOf(style, session.rootStyle.resolvedFontSize)
        : HtmlBlockMargins.none;
    final shares = !formattingRoot && !establishesFormattingContext(element);
    final edges = _overflowClipShares(element, style);
    final rootFontSize = session.rootStyle.resolvedFontSize;
    // A child's margin that leaves through the box: its percentages
    // resolve against the box's content width.
    HtmlCollapsedMargin out(HtmlCollapsedMargin margin) =>
        throughBox(margin, style, rootFontSize);
    Widget content;
    final HtmlBlockMargins margins;
    if (shares &&
        run.isEmpty &&
        wrapContent == null &&
        canCollapseThrough(edges)) {
      content = flowed.widget(top: false, bottom: false);
      margins = HtmlBlockMargins.collapsedThrough(
        own.top.collapseWith(own.bottom).collapseWith(out(run.leading)),
      );
    } else {
      final passTop = shares && passesTopMargin(edges);
      // An empty run is one margin: it leaves through the top if it can.
      final passBottom =
          shares && passesBottomMargin(edges) && !(run.isEmpty && passTop);
      // Inside a box of fixed height the last margin changes nothing.
      final height = style.height;
      final fixedHeight =
          height != null &&
          !height.isAuto &&
          height.unit != CssLengthUnit.percent;
      content = flowed.widget(
        top: !passTop,
        bottom: !passBottom && !fixedHeight,
      );
      margins = HtmlBlockMargins(
        top: passTop ? own.top.collapseWith(out(run.leading)) : own.top,
        bottom: passBottom
            ? own.bottom.collapseWith(out(run.trailing))
            : own.bottom,
      );
    }
    if (wrapContent != null) content = wrapContent(content);
    var box = session.boxes.decorate(content, style, verticalMargins: false);
    final tag = (element?.localName ?? '').toLowerCase();
    if (_headings.contains(tag)) box = Semantics(header: true, child: box);
    if (wrap != null) box = wrap(box);
    if (!formattingRoot &&
        ownMargins &&
        (!shares || edges.overflowHidden == true)) {
      // A box with its own formatting context does not overlap floats.
      box = avoidingFloats(box, style, rootFontSize);
    } else if (_startsWithAvoider(flowed.children) case final inner?
        when _sideless(style)) {
      // A wrapper whose content starts with such a box moves with it.
      box = FloatAvoider(
        width: inner.width,
        fraction: inner.fraction,
        child: box,
      );
    }
    return BlockResult.collapsible(box, margins: margins, clears: clears);
  }

  /// The [FloatAvoider] the flowed [children] start with, if any.
  static FloatAvoider? _startsWithAvoider(List<Widget> children) {
    for (final child in children) {
      if (child is SizedBox && child.child == null) continue;
      if (child is CssMarginGap) continue;
      return child is FloatAvoider ? child : null;
    }
    return null;
  }

  /// Whether a box with [style] is as wide as its containing block and
  /// its content: no horizontal margins, borders or padding, and an auto
  /// or `100%` width.
  static bool _sideless(HtmlStyle style) {
    bool zero(CssLength? length) =>
        length == null || length.isAuto || length.value == 0;
    bool noBorder(CssBorderSide? side) =>
        side == null || side.width <= 0 || side.style.isNone;
    final width = style.width;
    return (width == null ||
            width.isAuto ||
            (width.unit == CssLengthUnit.percent && width.value == 100)) &&
        zero(style.margin?.left) &&
        zero(style.margin?.right) &&
        zero(style.padding?.left) &&
        zero(style.padding?.right) &&
        noBorder(style.borders?.left) &&
        noBorder(style.borders?.right);
  }

  /// [style] for margin collapsing: `overflow: clip` clips like
  /// `hidden` but, unlike it, does not start a formatting context (CSS
  /// Overflow 3), so margins collapse through the box.
  HtmlStyle _overflowClipShares(dom.Element? element, HtmlStyle style) {
    if (element == null || style.overflowHidden != true) return style;
    final declarations = session.owner.computedDeclarationsFor(element);
    bool clipOrVisible(String property) {
      final value = declarations[property]?.trim().toLowerCase();
      return value == 'clip' || value == 'visible' || value == null;
    }

    if (!clipOrVisible('overflow-x') || !clipOrVisible('overflow-y')) {
      return style;
    }
    return style.merge(const HtmlStyle(overflowHidden: false));
  }

  /// Whether [element] establishes a block formatting context of its own
  /// for a reason its [HtmlStyle] does not show (CSS 2.1 §9.4.1, CSS
  /// Display 3, CSS Multi-column, CSS Containment): `display: flow-root`,
  /// `grid` or `inline-grid` (laid out as blocks here), a multi-column
  /// container (`column-count`/`column-width` other than `auto`), or
  /// `contain` with `layout` or `paint`. The margins of its content stay
  /// inside it.
  bool establishesFormattingContext(dom.Element? element) {
    if (element == null) return false;
    final declarations = session.owner.computedDeclarationsFor(element);
    if (declarations.isEmpty) return false;
    final display = declarations['display'];
    switch (display == null ? null : CssValues.displayKeyword(display)) {
      case 'flow-root' ||
          'flow-root list-item' ||
          'grid' ||
          'inline-grid' ||
          'flex' ||
          'inline-flex':
        return true;
    }
    bool notAuto(String property) {
      final value = declarations[property]?.trim().toLowerCase();
      return value != null &&
          value.isNotEmpty &&
          value != 'auto' &&
          value != 'initial' &&
          value != 'unset' &&
          value != 'inherit';
    }

    if (notAuto('column-count') || notAuto('column-width')) return true;
    final columns = declarations['columns']?.trim().toLowerCase();
    if (columns != null && columns != 'auto' && columns != 'auto auto') {
      if (columns.split(RegExp(r'\s+')).any((part) => part != 'auto')) {
        return true;
      }
    }
    final contain = declarations['contain']?.toLowerCase() ?? '';
    return contain.contains('layout') ||
        contain.contains('paint') ||
        contain.contains('strict') ||
        contain.contains('content');
  }

  /// [content] in the box of [style], as a block that reports the box's own
  /// vertical margins instead of drawing them.
  BlockResult decorateBlock(Widget content, HtmlStyle style) =>
      BlockResult.collapsible(
        session.boxes.decorate(content, style, verticalMargins: false),
        margins: ownMarginsOf(style, session.rootStyle.resolvedFontSize),
      );

  /// Lays a result list out vertically: runs of inline spans become rich-text
  /// paragraphs; block results are emitted as siblings.
  /// A single inline run can use [TextWidthBasis.longestLine] to shrink during
  /// paragraph layout without an additional intrinsic-width parent.
  ///
  /// The margins of the first and last blocks stay inside the result.
  Widget flow(
    List<HtmlBuildResult> results,
    HtmlStyle containerStyle, {
    TextWidthBasis textWidthBasis = TextWidthBasis.parent,
  }) => flowContent(
    results,
    containerStyle,
    textWidthBasis: textWidthBasis,
  ).widget(top: true, bottom: true);

  /// Flows [results] top to bottom and collapses the margins between them;
  /// the margins at the run's edges are left to the caller.
  FlowedContent flowContent(
    List<HtmlBuildResult> results,
    HtmlStyle containerStyle, {
    TextWidthBasis textWidthBasis = TextWidthBasis.parent,
  }) {
    final out = FlowFloats(session.floats, containerStyle);
    final paragraphs = ParagraphAssembler(
      session,
      containerStyle,
      textWidthBasis: textWidthBasis,
    );
    final margins = MarginRun();
    final buffer = <InlineResult>[];

    // The collapsed margin before the next widget. A negative one moves
    // the widgets after it up over the one before it, and one with a
    // percentage resolves against the block's width: both are gaps the
    // column resolves during layout.
    void space(HtmlCollapsedMargin gap, {bool toBlock = false}) {
      final Widget spacer;
      if (gap.dependsOnWidth || gap.size < 0) {
        spacer = CssMarginGap(gap);
      } else if (gap.size > 0) {
        spacer = SizedBox(height: gap.size);
      } else {
        return;
      }
      toBlock ? out.addToBlock(spacer) : out.add(spacer);
    }

    // A line box, a float row or a column row: margins do not collapse
    // across it.
    void placeContent() {
      space(margins.place());
      margins.after();
    }

    void placeBlock(
      BlockResult block, {
      bool toBlock = false,
      FloatClear clear = FloatClear.none,
    }) {
      final m = block.margins;
      if (m.collapsesThrough) {
        margins.through(m.top);
      } else {
        space(margins.place(m.top), toBlock: toBlock);
        margins.after(m.bottom);
      }
      final box = clear == FloatClear.none
          ? block.box
          : FloatFlowItem(clear: clear, child: block.box);
      toBlock ? out.addToBlock(box) : out.add(box);
    }

    // The space [collapsed] adds to [placed], a margin already placed.
    void extraSpace(HtmlCollapsedMargin collapsed, HtmlCollapsedMargin placed) {
      if (collapsed.dependsOnWidth || placed.dependsOnWidth) {
        out.add(CssMarginGap(collapsed, less: placed));
        return;
      }
      final extra = collapsed.size - placed.size;
      if (extra > 0) {
        out.add(SizedBox(height: extra));
      } else if (extra < 0) {
        out.add(CssMarginGap(HtmlCollapsedMargin(extra)));
      }
    }

    // White space, or an inline element without content (`<span></span>`).
    bool empty(InlineResult result) =>
        result.isWhitespaceOnly || !hasInlineContent(result.span);

    void flushInline() {
      final paragraph = paragraphs.build(buffer);
      if (paragraph != null) {
        placeContent();
        out.add(out.withFloats(paragraph));
      } else if (out.hasFloats) {
        placeContent();
        out.add(out.withFloats(const SizedBox.shrink()));
      }
      buffer.clear();
    }

    // A float column is out of flow: the margin before it stays pending, so
    // it collapses with the margin of the block after it. Columns placed as
    // a row of their own place it first.
    void flushColumns() {
      if (out.hasColumns) placeContent();
      out.flushColumns();
    }

    for (final result in joinMixedInlineBlocks(results)) {
      switch (result) {
        case InlineResult():
          // Whitespace between columns (source newlines), or an empty
          // inline element, must not break the run.
          if (empty(result) && out.hasColumns && buffer.isEmpty) {
            break;
          }
          final floats = out.pendingFloats();
          if (floats != null && !empty(result)) {
            placeContent();
            out.startFloat(floats);
          }
          flushColumns();
          buffer.add(result);
        case ColumnResult():
          flushInline();
          paragraphs.noteBlock();
          // A CSS float after content beside open floats floats there too.
          if (out.joinsFloat(result)) {
            out.floatInto(result);
            break;
          }
          out.endFloat();
          if (result.float == null) placeContent();
          out.addColumn(result);
        case FloatResult():
          flushColumns();
          out.addFloat(result);
        case BlockResult():
          if (result.clears) {
            flushInline();
            final clear = FloatClear.parse(result.clearSide ?? 'both');
            final pending = out.pendingFloats();
            if (pending != null && !out.hasFloats) {
              placeContent();
              out.startFloat(pending);
            }
            if (out.floatOpen && !out.hasFloats) {
              // Below the floats of the cleared sides, beside the others.
              placeBlock(result, clear: clear);
              break;
            }
            flushColumns();
            out.endFloat();
            placeBlock(result, toBlock: true);
            break;
          }
          final floats = out.pendingFloats();
          if (floats != null && !out.hasFloats && buffer.every(empty)) {
            buffer.clear();
            // The floats start after the margin before them; that margin
            // collapses with this block's top margin, which places the
            // block (beside the floats when there is room).
            final m = result.margins;
            if (!m.collapsesThrough) {
              final started = !margins.isEmpty;
              final before = margins.pending;
              final collapsed = margins.place(m.top);
              if (started) {
                space(before);
                out.startFloat(floats);
                extraSpace(collapsed, before);
              } else {
                out.startFloat(floats);
              }
              out.add(result.box);
              margins.after(m.bottom);
            } else {
              out.startFloat(floats);
              placeBlock(result);
            }
            break;
          }
          flushInline();
          flushColumns();
          paragraphs.noteBlock();
          placeBlock(result);
      }
    }
    flushInline();
    flushColumns();
    out.endFloat();
    return FlowedContent(out.children, margins);
  }
}

/// The widgets of one flowed run of results, top to bottom, and the
/// margins at the run's edges.
class FlowedContent {
  FlowedContent(this.children, this.margins);

  /// The run's widgets, without its leading and trailing margins.
  final List<Widget> children;

  /// The margins of the run; [MarginRun.leading] and [MarginRun.trailing]
  /// are not in [children].
  final MarginRun margins;

  /// The run as one widget. [top] and [bottom] tell whether the leading and
  /// trailing margins are drawn inside it (the box around the run does not
  /// let them through) or reported by the caller. An empty run has a single
  /// margin, drawn only when neither edge lets it through.
  Widget widget({required bool top, required bool bottom}) {
    final HtmlCollapsedMargin before;
    final HtmlCollapsedMargin after;
    if (margins.isEmpty) {
      before = top && bottom ? margins.leading : HtmlCollapsedMargin.zero;
      after = HtmlCollapsedMargin.zero;
    } else {
      before = top ? margins.leading : HtmlCollapsedMargin.zero;
      after = bottom ? margins.trailing : HtmlCollapsedMargin.zero;
    }
    bool resolvedInLayout(HtmlCollapsedMargin margin) =>
        margin.dependsOnWidth || margin.size < 0;
    if (resolvedInLayout(before) ||
        resolvedInLayout(after) ||
        children.any((child) => child is CssMarginGap)) {
      // Negative margins move the content over the box's edges, and
      // percentages resolve against the box's width: a column of gaps.
      final all = [
        if (!before.isZero) CssMarginGap(before),
        ...children,
        if (!after.isZero) CssMarginGap(after),
      ];
      return CssBlockColumn(children: all);
    }
    final Widget content = switch (children.length) {
      0 => const SizedBox.shrink(),
      1 => children.single,
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    };
    if (before.size == 0 && after.size == 0) return content;
    // Padding rather than spacers: like a margin drawn by the child's own
    // box, it never makes a box of fixed height overflow its flex layout.
    return Padding(
      padding: EdgeInsets.only(top: before.size, bottom: after.size),
      child: content,
    );
  }
}

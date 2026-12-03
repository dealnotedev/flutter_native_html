import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/negative_margin.dart';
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
        session.floats.isNarrowFloat(content.single as ColumnResult) &&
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
    Widget content;
    final HtmlBlockMargins margins;
    if (shares &&
        run.isEmpty &&
        wrapContent == null &&
        canCollapseThrough(style)) {
      content = flowed.widget(top: false, bottom: false);
      margins = HtmlBlockMargins.collapsedThrough(
        own.top.collapseWith(own.bottom).collapseWith(run.leading),
      );
    } else {
      final passTop = shares && passesTopMargin(style);
      // An empty run is one margin: it leaves through the top if it can.
      final passBottom =
          shares && passesBottomMargin(style) && !(run.isEmpty && passTop);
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
        top: passTop ? own.top.collapseWith(run.leading) : own.top,
        bottom: passBottom ? own.bottom.collapseWith(run.trailing) : own.bottom,
      );
    }
    if (wrapContent != null) content = wrapContent(content);
    var box = session.boxes.decorate(content, style, verticalMargins: false);
    final tag = (element?.localName ?? '').toLowerCase();
    if (_headings.contains(tag)) box = Semantics(header: true, child: box);
    if (wrap != null) box = wrap(box);
    return BlockResult.collapsible(box, margins: margins, clears: clears);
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
    switch (declarations['display']?.trim().toLowerCase()) {
      case 'flow-root' || 'grid' || 'inline-grid' || 'flex' || 'inline-flex':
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

    // A negative collapsed margin before the next widget, which then moves
    // up over the one before it.
    var overlap = 0.0;
    void space(double gap, {bool toBlock = false}) {
      overlap = gap < 0 ? gap : 0;
      if (gap <= 0) return;
      final spacer = SizedBox(height: gap);
      toBlock ? out.addToBlock(spacer) : out.add(spacer);
    }

    Widget shifted(Widget widget) {
      if (overlap >= 0) return widget;
      final top = overlap;
      overlap = 0;
      return NegativeVerticalMargin(top: top, child: widget);
    }

    // A line box, a float row or a column row: margins do not collapse
    // across it.
    void placeContent() {
      space(margins.place());
      margins.after();
    }

    void placeBlock(BlockResult block, {bool toBlock = false}) {
      final m = block.margins;
      if (m.collapsesThrough) {
        margins.through(m.top);
      } else {
        space(margins.place(m.top), toBlock: toBlock);
        margins.after(m.bottom);
      }
      final box = shifted(block.box);
      toBlock ? out.addToBlock(box) : out.add(box);
    }

    void flushInline() {
      final paragraph = paragraphs.build(buffer);
      if (paragraph != null) {
        placeContent();
        out.add(shifted(out.withFloats(paragraph)));
      } else if (out.hasFloats) {
        placeContent();
        out.add(shifted(out.withFloats(const SizedBox.shrink())));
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
          // Whitespace between columns (source newlines) must not break the run.
          if (result.isWhitespaceOnly && out.hasColumns && buffer.isEmpty) {
            break;
          }
          final float = out.loneFloat();
          if (float != null && !result.isWhitespaceOnly) {
            placeContent();
            out.startFloat(float);
          }
          flushColumns();
          buffer.add(result);
        case ColumnResult():
          flushInline();
          out.endFloat();
          if (result.float == null) placeContent();
          out.addColumn(result);
        case FloatResult():
          flushColumns();
          out.addFloat(result);
        case BlockResult():
          if (result.clears) {
            flushInline();
            flushColumns();
            out.endFloat();
            placeBlock(result, toBlock: true);
            break;
          }
          final float = out.loneFloat();
          if (float != null &&
              !out.hasFloats &&
              buffer.every((r) => r.isWhitespaceOnly)) {
            buffer.clear();
            // The margin before the float collapses with this block's top
            // margin above the float row: the float and the block start
            // together below it, side by side.
            final m = result.margins;
            if (!m.collapsesThrough) {
              space(margins.place(m.top));
              out.startFloat(float);
              out.add(shifted(result.box));
              margins.after(m.bottom);
            } else {
              out.startFloat(float);
              placeBlock(result);
            }
            break;
          }
          flushInline();
          flushColumns();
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
    final double before;
    final double after;
    if (margins.isEmpty) {
      before = top && bottom ? margins.leading.size : 0;
      after = 0;
    } else {
      before = top ? margins.leading.size : 0;
      after = bottom ? margins.trailing.size : 0;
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
    if (before == 0 && after == 0) return content;
    if (before < 0 || after < 0) {
      // A negative margin inside the box moves the content over its edge.
      final shifted = NegativeVerticalMargin(
        top: before < 0 ? before : 0,
        bottom: after < 0 ? after : 0,
        child: content,
      );
      if (before <= 0 && after <= 0) return shifted;
      return Padding(
        padding: EdgeInsets.only(
          top: before > 0 ? before : 0,
          bottom: after > 0 ? after : 0,
        ),
        child: shifted,
      );
    }
    // Padding rather than spacers: like a margin drawn by the child's own
    // box, it never makes a box of fixed height overflow its flex layout.
    return Padding(
      padding: EdgeInsets.only(top: before, bottom: after),
      child: content,
    );
  }
}

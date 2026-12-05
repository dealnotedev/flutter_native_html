import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/block_column.dart';
import '../layout/fieldset_content.dart';
import '../layout/float_flow.dart';
import '../layout/positioned_box.dart' show CssOutlineLayer;
import '../paint/css_border_painter.dart' show cssBorderInsets;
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

  /// A `display:block` element without a handler.
  List<HtmlBuildResult> buildBlockElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    if (element.localName == 'fieldset' && session.canNestBox) {
      final fieldset = _withLegend(element, ctx);
      if (fieldset != null) return [fieldset];
    }
    final results = session.walk.buildBoxChildren(
      element,
      ctx,
      boxed: !isBareBox(ctx.style),
    );
    // A bare wrapper around one narrow floated table (Constant Contact's
    // `<div><table align="left">image</table></div>` before the text
    // block) passes the float on, so the next block wraps beside it.
    final (:clears, :clearSide) = clearanceOf(element, ctx.style);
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
        clearSide: clearSide,
        formattingRoot: ctx.formattingRoot,
      ),
    ];
  }

  BlockResult? _withLegend(dom.Element element, HtmlRenderContext ctx) {
    final inherited = ctx.childInherited;
    dom.Element? legend;
    HtmlStyle? legendStyle;
    for (final child in element.children) {
      if (child.localName != 'legend') continue;
      final style = session.resolver.resolve(child, inherited);
      if (style.display == CssDisplay.none ||
          style.display == CssDisplay.contents) {
        continue;
      }
      legend = child;
      legendStyle = style;
      break;
    }
    if (legend == null || legendStyle == null) return null;
    final legendWidget = flow(
      session.walk.buildNode(legend, inherited, resolvedStyle: legendStyle),
      legendStyle,
    );
    final results = session.walk.buildChildNodes(
      element,
      inherited,
      parentStyle: ctx.style,
      nodes: element.nodes.where((node) => !identical(node, legend)),
    );
    final gap = CssLegendGap();
    final borders = cssBorderInsets(ctx.style.borders);
    final padding =
        ctx.style.padding?.resolve(
          fontSize: ctx.style.resolvedFontSize,
          rootFontSize: session.rootStyle.resolvedFontSize,
        ) ??
        EdgeInsets.zero;
    final (:clears, :clearSide) = clearanceOf(element, ctx.style);
    return flowBlock(
      element,
      ctx.style,
      results,
      clears: clears,
      clearSide: clearSide,
      formattingRoot: ctx.formattingRoot,
      legendGap: gap,
      wrapContent: (body) => CssFieldsetContent(
        gap: gap,
        insets: borders + padding,
        topBorder: borders.top,
        direction: ctx.style.textDirection ?? TextDirection.ltr,
        legend: legendWidget,
        body: body,
      ),
    );
  }

  /// The `clear` of [element] (computed [style]): whether it starts below
  /// the floats before it, and the side of the floats it clears (null for
  /// both). `clear:left`/`right` starts below the floats of that side only.
  ({bool clears, String? clearSide}) clearanceOf(
    dom.Element element,
    HtmlStyle style,
  ) {
    final clear = session.resolver
        .computedDeclarationsFor(element)['clear']
        ?.trim()
        .toLowerCase();
    final clears =
        clear == 'both' ||
        clear == 'left' ||
        clear == 'right' ||
        clear == 'inline-start' ||
        clear == 'inline-end';
    return (clears: clears, clearSide: _clearSide(clear, style));
  }

  /// The physical side a `clear` value clears, or null for both.
  static String? _clearSide(String? clear, HtmlStyle style) {
    final rtl = style.textDirection == TextDirection.rtl;
    return switch (clear) {
      'left' || 'right' => clear,
      'inline-start' => rtl ? 'right' : 'left',
      'inline-end' => rtl ? 'left' : 'right',
      _ => null,
    };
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
  ///
  /// With [keepsEmptyLine] the box has a line of its own even when its
  /// content has none (a list item with an outside marker): the margin of
  /// content that collapses through, such as an empty `<p>`, then leaves
  /// both through the box's top and through its bottom, as Chrome places
  /// it above and below the marker's line.
  BlockResult flowBlock(
    dom.Element? element,
    HtmlStyle style,
    List<HtmlBuildResult> results, {
    bool ownMargins = true,
    bool formattingRoot = false,
    bool clears = false,
    String? clearSide,
    Widget Function(Widget box)? wrap,
    Widget Function(Widget content)? wrapContent,
    CssLegendGap? legendGap,
    bool keepsEmptyLine = false,
  }) {
    final flowed = flowContent(
      results,
      style,
      allowVerticalOverflow: formattingRoot && session.flexItemStyle != null,
    );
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
      // An empty run is one margin: it leaves through the top if it can
      // (and also through the bottom beside a line of the box's own).
      final passBottom =
          shares &&
          passesBottomMargin(edges) &&
          !(run.isEmpty && passTop && !keepsEmptyLine);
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
    var box = session.boxes.decorate(
      content,
      style,
      verticalMargins: false,
      legendGap: legendGap,
    );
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
    return BlockResult.collapsible(
      box,
      margins: margins,
      clears: clears,
      clearSide: clearSide,
    );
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
          'inline-flex' ||
          '-webkit-box' ||
          '-webkit-inline-box':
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
    bool allowVerticalOverflow = false,
  }) {
    // Once a float is built, the flows are float flows: the floats take
    // part in the flow of the blocks after them, up to the nearest
    // formatting root.
    final floats = session.floats..noteFloats(results);
    if (floats.floatMode) {
      return floats.flowContent(
        results,
        containerStyle,
        textWidthBasis: textWidthBasis,
      );
    }
    final out = FlowFloats(containerStyle);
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
    void space(HtmlCollapsedMargin gap) {
      if (gap.dependsOnWidth || gap.size < 0) {
        out.add(CssMarginGap(gap));
      } else if (gap.size > 0) {
        out.add(SizedBox(height: gap.size));
      }
    }

    // A line box or a column row: margins do not collapse across it.
    void placeContent() {
      space(margins.place());
      margins.after();
    }

    void placeBlock(BlockResult block) {
      final m = block.margins;
      if (m.collapsesThrough) {
        margins.through(m.top);
      } else {
        space(margins.place(m.top));
        margins.after(m.bottom);
      }
      out.add(block.box);
    }

    // White space, or an inline element without content (`<span></span>`).
    bool empty(InlineResult result) =>
        result.isWhitespaceOnly || !hasInlineContent(result.span);

    void flushInline() {
      final paragraph = paragraphs.build(buffer);
      if (paragraph != null) {
        placeContent();
        out.add(paragraph);
      }
      buffer.clear();
    }

    // Columns placed as a row of their own place the margin before them.
    void flushColumns() {
      if (out.hasColumns) placeContent();
      out.flushColumns();
    }

    // Without floats (noteFloats would have switched to a float flow),
    // `clear` changes nothing.
    for (final result in joinMixedInlineBlocks(results)) {
      switch (result) {
        case InlineResult():
          // Whitespace between columns (source newlines), or an empty
          // inline element, must not break the run.
          if (empty(result) && out.hasColumns && buffer.isEmpty) {
            break;
          }
          flushColumns();
          buffer.add(result);
        case ColumnResult():
          flushInline();
          paragraphs.noteBlock();
          placeContent();
          out.addColumn(result);
        case FloatResult():
          break;
        case BlockResult():
          flushInline();
          flushColumns();
          paragraphs.noteBlock();
          placeBlock(result);
      }
    }
    flushInline();
    flushColumns();
    return FlowedContent(
      out.children,
      margins,
      allowVerticalOverflow: allowVerticalOverflow,
    );
  }
}

/// The widgets of one flowed run of results, top to bottom, and the
/// margins at the run's edges.
class FlowedContent {
  FlowedContent(
    this.children,
    this.margins, {
    this.allowVerticalOverflow = false,
  });

  final bool allowVerticalOverflow;

  /// The run's widgets, without its leading and trailing margins.
  final List<Widget> children;

  /// The margins of the run; [MarginRun.leading] and [MarginRun.trailing]
  /// are not in [children].
  final MarginRun margins;

  /// The run as one widget. [top] and [bottom] tell whether the leading and
  /// trailing margins are drawn inside it (the box around the run does not
  /// let them through) or reported by the caller. An empty run has a single
  /// margin, drawn only when neither edge lets it through.
  /// Flex items can receive a fixed height while their content extends
  /// beyond it, which the CSS block column handles during layout.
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
        children.any((child) => child is CssMarginGap) ||
        // A box with an outline is painted after the boxes after it, which
        // only the block column does.
        (children.length > 1 &&
            (allowVerticalOverflow || children.any(_drawsOutline)))) {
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

  /// Whether [child] is a block with an outline ([CssOutlineLayer]) under
  /// the wrappers of a block.
  static bool _drawsOutline(Widget child) {
    Widget? node = child;
    for (var depth = 0; node != null && depth < 6; depth++) {
      if (node is CssOutlineLayer) return true;
      node = switch (node) {
        Semantics(:final child) => child,
        FloatAvoider(:final child) => child,
        SingleChildRenderObjectWidget(:final child) => child,
        _ => null,
      };
    }
    return false;
  }
}

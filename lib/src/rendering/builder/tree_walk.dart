import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/css_values.dart' show CssSizingKeyword, CssValues;
import '../../css/html_style.dart';
import '../handlers/list_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/block_column.dart';
import '../layout/block_overflow_scroll.dart';
import '../layout/intrinsic_sizing.dart';
import 'box_decoration.dart';
import 'build_session.dart';
import 'float_layout.dart' show floatFlowOf;
import 'margin_collapse.dart';
import 'predicates.dart';

/// Recursion over the DOM: builds nodes into [HtmlBuildResult]s and
/// dispatches each element to its handler or, without one, to the module of
/// its computed `display`.
class TreeWalk {
  TreeWalk(this.session);

  final BuildSession session;

  /// Builds the full body element into a single block widget.
  Widget buildRoot(dom.Element body) {
    final resolver = session.resolver;
    final parentStyle = resolver.documentParentStyle(body);
    if (parentStyle.display == CssDisplay.none) return const SizedBox.shrink();
    final style = resolver.resolve(body, parentStyle.inheritedOnly());
    if (style.display == CssDisplay.none) return const SizedBox.shrink();
    // Fragment links find their targets in the rendered document.
    session.documentRoot ??= body;
    final ctx = session.contexts.withStyle(body, style);
    // The message is the containing block of the absolutely positioned
    // boxes without a positioned ancestor.
    session.positions.openRoot();
    final results = buildBoxChildren(body, ctx, boxed: !isBareBox(style));
    // The root element, not the body, is the formatting root: the body's
    // margins collapse with its first and last children's (CSS 2.1
    // §8.3.1). A browser paints the body's background over the whole
    // canvas, margins included, so the collapsed margins are drawn inside
    // the body's box, where its background covers them; a margin kept
    // apart by a border or padding stays outside.
    final blocks = session.blocks;
    final flowed = blocks.flowContent(results, style);
    final run = flowed.margins;
    final own = ownMarginsOf(style, session.rootStyle.resolvedFontSize);
    final shares = !blocks.establishesFormattingContext(body);
    final rootFontSize = session.rootStyle.resolvedFontSize;
    HtmlCollapsedMargin out(HtmlCollapsedMargin margin) =>
        throughBox(margin, style, rootFontSize);
    Widget content;
    var insideTop = HtmlCollapsedMargin.zero;
    var insideBottom = HtmlCollapsedMargin.zero;
    var outsideTop = HtmlCollapsedMargin.zero;
    var outsideBottom = HtmlCollapsedMargin.zero;
    if (shares && run.isEmpty && canCollapseThrough(style)) {
      content = flowed.widget(top: false, bottom: false);
      insideTop = own.top
          .collapseWith(own.bottom)
          .collapseWith(out(run.leading));
    } else {
      final passTop = shares && passesTopMargin(style);
      final passBottom =
          shares && passesBottomMargin(style) && !(run.isEmpty && passTop);
      content = flowed.widget(top: !passTop, bottom: !passBottom);
      if (passTop) {
        insideTop = own.top.collapseWith(out(run.leading));
      } else {
        outsideTop = own.top;
      }
      if (passBottom) {
        insideBottom = own.bottom.collapseWith(out(run.trailing));
      } else {
        outsideBottom = own.bottom;
      }
    }
    // Negative margins at the canvas edges take no space. With floats, the
    // root is their formatting root: it ends at the lower of the last
    // margin and the floats.
    HtmlCollapsedMargin canvasEdge(HtmlCollapsedMargin margin) =>
        margin.dependsOnWidth || margin.size >= 0
        ? margin
        : HtmlCollapsedMargin.zero;
    content = session.floats.floatMode
        ? floatFlowOf(
            [content],
            before: canvasEdge(insideTop),
            after: canvasEdge(insideBottom),
          )
        : withVerticalMargins(content, top: insideTop, bottom: insideBottom);
    final box = session.boxes.decorate(content, style, verticalMargins: false);
    final root = session.positions.closeRoot(
      withVerticalMargins(box, top: outsideTop, bottom: outsideBottom),
    );
    session.fragmentTargets?.finish(root);
    return root;
  }

  /// Builds all child nodes of [element] into a flat result list. [inherited]
  /// is the inherited-only style children should start from.
  ///
  /// The user-agent generated content of [element] (the quotation marks of
  /// a `<q>`) is added around them.
  List<HtmlBuildResult> buildChildNodes(
    dom.Element element,
    HtmlStyle inherited, {
    HtmlStyle? parentStyle,
    Iterable<dom.Node>? nodes,
  }) {
    final previousHeight = session.containingBlockHeight;
    final establishesBlock =
        parentStyle != null &&
        parentStyle.display != CssDisplay.inline &&
        parentStyle.display != CssDisplay.contents;
    if (establishesBlock) {
      session.containingBlockHeight = session.boxes.contentHeight(parentStyle);
    }
    final List<HtmlBuildResult> results;
    try {
      results = buildNodes(nodes ?? element.nodes, inherited);
    } finally {
      session.containingBlockHeight = previousHeight;
    }
    final quotes = session.resolver.quotesFor(element, inherited);
    if (quotes == null) return results;
    final style = inherited.toTextStyle();
    return [
      InlineResult(TextSpan(text: quotes.$1, style: style)),
      ...results,
      InlineResult(TextSpan(text: quotes.$2, style: style)),
    ];
  }

  /// Builds [element]'s children, one box level deeper when [boxed] and the
  /// budget allows it.
  List<HtmlBuildResult> buildBoxChildren(
    dom.Element element,
    HtmlRenderContext ctx, {
    required bool boxed,
  }) {
    List<HtmlBuildResult> children() =>
        buildChildNodes(element, ctx.childInherited, parentStyle: ctx.style);
    return boxed && session.canNestBox ? session.nestBox(children) : children();
  }

  /// Builds a run of existing DOM nodes without cloning or reparenting them.
  ///
  /// Consecutive `display:table-cell` elements become one anonymous table
  /// row. Block results report their vertical margins; the block flow that
  /// places them collapses them (`margin_collapse.dart`).
  List<HtmlBuildResult> buildNodes(
    Iterable<dom.Node> nodes,
    HtmlStyle inherited,
  ) {
    final results = <HtmlBuildResult>[];
    final anonymousCells = <dom.Element>[];
    void flushAnonymousCells() {
      if (anonymousCells.isEmpty) return;
      results.add(
        BlockResult(
          session.cssTables.buildAnonymousRow(anonymousCells, inherited),
        ),
      );
      anonymousCells.clear();
    }

    for (final node in session.links.joinWordBreaks(nodes, inherited)) {
      // A folded quoted section: one block for all its nodes.
      final folded = session.quotes?.fold(node, inherited);
      if (folded != null) {
        flushAnonymousCells();
        results.addAll(folded);
        continue;
      }
      if (node is dom.Element) {
        final style = session.resolver.resolve(node, inherited);
        if (style.display == CssDisplay.none) continue;
        if (style.display == CssDisplay.contents) {
          // No box: the children take its place in this run.
          flushAnonymousCells();
          final ctx = session.contexts.withStyle(node, style);
          final built = session.accessibility.needsAnnotation(node, style)
              ? session.accessibility.build(
                  node,
                  ctx,
                  () => buildContents(node, style),
                )
              : buildContents(node, style);
          session.floats.noteFloats(built);
          results.addAll(built);
          continue;
        }
        if (style.display == CssDisplay.tableCell) {
          anonymousCells.add(node);
          continue;
        }
        flushAnonymousCells();
        final built = buildNode(node, inherited, resolvedStyle: style);
        // The content after a float flows around it.
        session.floats.noteFloats(built);
        results.addAll(built);
      } else {
        if (anonymousCells.isNotEmpty &&
            node is dom.Text &&
            isCollapsibleWhitespaceOnly(node.text)) {
          continue;
        }
        flushAnonymousCells();
        results.addAll(buildNode(node, inherited));
      }
    }
    flushAnonymousCells();
    return results;
  }

  /// Builds one node: text through the inline flow, an element through its
  /// handler or its display type. An element built as a [formattingRoot]
  /// (a flex item) keeps its content's margins inside it.
  List<HtmlBuildResult> buildNode(
    dom.Node node,
    HtmlStyle inherited, {
    HtmlStyle? resolvedStyle,
    bool formattingRoot = false,
  }) {
    if (node is dom.Text) {
      final linkify =
          session.config.autoLinkify &&
          !session.facts.insideAnchor(node.parent);
      final fragments = session.fragmentTargets?..enter(node);
      final text = session.inline.buildText(
        node.text,
        inherited,
        node.parent,
        linkify: linkify,
        node: node,
      );
      fragments?.built(node, text);
      return text;
    }
    if (node is dom.Element) {
      final style = resolvedStyle ?? session.resolver.resolve(node, inherited);
      if (style.display == CssDisplay.none) return const [];
      final ctx = session.contexts.withStyle(
        node,
        style,
        formattingRoot: formattingRoot,
      );
      // Fragment targets record what they were rendered as.
      final fragments = session.fragmentTargets?..enter(node);
      final built = session.accessibility.needsAnnotation(node, style)
          ? session.accessibility.build(
              node,
              ctx,
              () => buildElement(node, ctx),
            )
          : buildElement(node, ctx);
      fragments?.built(node, built);
      // HtmlOverflowStrategy.scrollableBlocks: wide blocks scroll alone.
      if (session.scrollableBlocks) {
        return wrapScrollableBlocks(node, ctx, built);
      }
      return built;
    }
    return const [];
  }

  /// Builds [element] through its registered handler, or by its display.
  List<HtmlBuildResult> buildElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final handler = session.registry.handlerFor(element);
    // `width: fit-content | min-content | max-content` sizes a block's
    // box, with the lengths of its other widths: it is built without them.
    final sizes = _intrinsicSizes(element, ctx);
    if (sizes == null && element.localName == 'img') {
      ctx = _stretchedImage(element, ctx);
    } else if (sizes != null) {
      ctx = session.contexts.withStyle(
        element,
        CssIntrinsicSizes.withoutWidths(
          ctx.style,
          table: ctx.style.display == CssDisplay.table,
        ),
        formattingRoot: ctx.formattingRoot,
      );
    }
    // `position:relative`/`absolute` move or take out the element's box.
    final built = withIntrinsicWidths(
      session.positions.build(
        element,
        ctx,
        () => handler != null
            ? handler.build(
                element,
                // A flex or grid item a host handler renders draws its
                // whole box (its container skips the item's box style and
                // margins), so its default rendering is the whole element.
                ctx.forHandler(handler),
              )
            : buildGeneric(element, ctx),
      ),
      ctx.style,
      sizes,
      alignment: BoxDecorator.blockAlignment,
    );
    // `height: stretch` fills the height its containing block offers (a
    // table cell stretched to its row); the style holds it as `auto`.
    return _fillsHeight(element, ctx)
        ? withFillHeight(
            built,
            ctx.style,
            definiteHeight: session.containingBlockHeight,
            rootFontSize: session.rootStyle.resolvedFontSize,
          )
        : built;
  }

  /// Whether the block box of [element] has `height: stretch`
  /// (`-webkit-fill-available`). A flex item's height is the flex
  /// layout's, and an absolutely positioned box sizes itself.
  bool _fillsHeight(dom.Element element, HtmlRenderContext ctx) {
    final style = ctx.style;
    if (style.height?.isAuto == false ||
        identical(session.flexItemStyle, style)) {
      return false;
    }
    final declarations = session.owner.computedDeclarationsFor(element);
    final height = declarations['height'];
    if (height == null ||
        CssValues.sizingKeyword(height) != CssSizingKeyword.stretch) {
      return false;
    }
    final position = declarations['position']?.trim().toLowerCase();
    return position != 'absolute' && position != 'fixed';
  }

  /// [ctx] of the image [element], whose `width: stretch`
  /// (`-webkit-fill-available`) fills its line like `width: 100%` (and a
  /// `max-width: stretch` caps it there); the other keywords are its
  /// intrinsic width, the `auto` the style already holds.
  HtmlRenderContext _stretchedImage(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final keywords = CssIntrinsicSizes.of(
      session.owner.computedDeclarationsFor(element),
    );
    const full = CssLength(100, CssLengthUnit.percent);
    final width = keywords?.width == CssSizingKeyword.stretch;
    final maxWidth = keywords?.maxWidth == CssSizingKeyword.stretch;
    if (!width && !maxWidth) return ctx;
    return session.contexts.withStyle(
      element,
      ctx.style.merge(
        HtmlStyle(width: width ? full : null, maxWidth: maxWidth ? full : null),
      ),
      formattingRoot: ctx.formattingRoot,
    );
  }

  /// The intrinsic sizing keywords (with the lengths of the other widths)
  /// that size the block box of [element] ([withIntrinsicWidths]), or null
  /// when it has none or is not such a box: an inline-level box, a float,
  /// a flex item (its keyword is its flex basis's auto) or an absolutely
  /// positioned box size themselves.
  CssIntrinsicSizes? _intrinsicSizes(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final style = ctx.style;
    if (style.float != null || identical(session.flexItemStyle, style)) {
      return null;
    }
    final display = style.display;
    if (display != CssDisplay.block &&
        display != CssDisplay.flex &&
        display != CssDisplay.listItem &&
        display != CssDisplay.table) {
      return null;
    }
    final declarations = session.owner.computedDeclarationsFor(element);
    final position = declarations['position']?.trim().toLowerCase();
    if (position == 'absolute' || position == 'fixed') return null;
    final sizes = CssIntrinsicSizes.forBox(
      declarations,
      style,
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    // A table's auto width shrinks to fit: `stretch` sizes it too.
    if (sizes == null || (!sizes.sizesBlock && display != CssDisplay.table)) {
      return null;
    }
    return sizes;
  }

  /// [element] (the element of [ctx]) as it renders without the handler
  /// [ctx] was handed to (`HtmlRenderContext.buildDefault`): the next
  /// matching custom handler, else the built-in handler of its tag, else
  /// the rendering of its display. Positioning is not applied again. An
  /// element whose box its parent lays out gets its content.
  List<HtmlBuildResult> buildDefault(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final registry = session.registry;
    final current = ctx.handler;
    final next = current == null
        ? registry.customHandlerFor(element)
        : registry.customHandlerFor(element, after: current);
    if (next != null) return next.build(element, ctx.forHandler(next));
    if (ctx.parentLaysOut) {
      return ctx.forHandler(null).buildChildren(element);
    }
    final builtIn = registry.builtInFor(element.localName ?? '');
    if (builtIn != null && !identical(builtIn, current)) {
      return builtIn.build(element, ctx.forHandler(builtIn));
    }
    return buildGeneric(element, ctx.forHandler(null));
  }

  /// Generic fallback for tags without a dedicated handler: render as inline or
  /// block according to the computed `display`.
  List<HtmlBuildResult> buildGeneric(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    // A floated list item keeps its marker (the list-item case below).
    if (ctx.style.float != null && ctx.style.display != CssDisplay.listItem) {
      return session.floats.buildFloatElement(element, ctx);
    }
    switch (ctx.style.display ?? CssDisplay.inline) {
      case CssDisplay.none:
        return const [];
      case CssDisplay.flex:
        return session.flex.buildFlexElement(element, ctx);
      case CssDisplay.inline:
        return session.inline.buildInlineElement(element, ctx);
      case CssDisplay.inlineBlock:
        if (ctx.style.isFlexContainer) {
          return session.flex.buildInlineFlex(element, ctx);
        }
        return session.inline.buildInlineBlock(element, ctx);
      case CssDisplay.block:
        return session.grids.buildGridElement(element, ctx) ??
            session.blocks.buildBlockElement(element, ctx);
      case CssDisplay.listItem:
        // A list item of any element: a block with a marker.
        return ListHandler.buildListItem(element, ctx);
      case CssDisplay.tableRowGroup:
      case CssDisplay.tableRow:
      case CssDisplay.tableCell:
        return [BlockResult(session.blocks.buildBlock(element, ctx))];
      case CssDisplay.table:
        return [session.cssTables.buildCssTableBlock(element, ctx)];
      case CssDisplay.contents:
        // Reached without a handler, or from a handler (lists, table parts)
        // that leaves the element to its display: no box, so the children
        // take its place. Going back to the handler would recurse.
        return _contentsChildren(element, ctx.style);
    }
  }

  /// The elements that `display: contents` hides, as Chrome does (CSS
  /// Display 3, appendix B): replaced and form elements have no children
  /// to promote.
  static const contentsHides = {
    'img',
    'video',
    'audio',
    'canvas',
    'iframe',
    'object',
    'embed',
    'input',
    'textarea',
    'select',
    'br',
    'wbr',
    'meter',
    'progress',
    'svg',
    'math',
  };

  /// [element] with `display: contents` ([style]): it generates no box, so
  /// its children are built in its place, inheriting from it. Replaced
  /// elements render nothing. A link keeps its link around its children,
  /// as an inline box without decoration; other elements with a handler
  /// are left to their handler (lists and table parts hand an element of
  /// another display back to [buildGeneric], which builds the children).
  List<HtmlBuildResult> buildContents(dom.Element element, HtmlStyle style) {
    final tag = element.localName ?? '';
    if (contentsHides.contains(tag)) return _contentsChildren(element, style);
    final handler = session.registry.handlerFor(element);
    if (handler == null) return _contentsChildren(element, style);
    final ctx = session.contexts.withStyle(
      element,
      tag == 'a' ? withoutBox(style) : style,
    );
    // Without a box, `position` does not apply.
    return handler.build(element, ctx.forHandler(handler));
  }

  /// The children of [element] with `display: contents` ([style]), built
  /// in its place and inheriting from it; nothing for a replaced element.
  List<HtmlBuildResult> _contentsChildren(
    dom.Element element,
    HtmlStyle style,
  ) {
    if (contentsHides.contains(element.localName ?? '')) return const [];
    return buildChildNodes(element, style.inheritedOnly());
  }

  /// [style] as an inline element without a box of its own: no margins,
  /// padding, borders, background, sizes or shadows.
  static HtmlStyle withoutBox(HtmlStyle style) {
    const zero = CssLength.zero;
    const edges = CssEdges(top: zero, right: zero, bottom: zero, left: zero);
    const noSide = CssBorderSide(width: 0, color: Color(0x00000000));
    return style.merge(
      const HtmlStyle(
        display: CssDisplay.inline,
        resets: {'background-color', 'background-image', 'padding'},
        margin: edges,
        borders: CssBorders(
          top: noSide,
          right: noSide,
          bottom: noSide,
          left: noSide,
        ),
        width: CssLength.auto,
        height: CssLength.auto,
        minWidth: CssLength.auto,
        minHeight: CssLength.auto,
        maxWidth: CssLength.auto,
        maxHeight: CssLength.auto,
        boxShadows: [],
      ),
    );
  }

  /// Whether a host handler lists this element name (or `'*'`); it may
  /// still decline elements ([hasCustomHandlerFor]).
  bool hasCustomElementHandler(String tag) =>
      session.registry.hasCustomHandlerForTag(tag);

  /// Whether a host handler renders [element] (its tags and `matches`).
  bool hasCustomHandlerFor(dom.Element element) =>
      session.registry.customHandlerFor(element) != null;

  /// Invokes a host override for a child whose layout is owned by its parent.
  List<HtmlBuildResult>? buildCustomElement(
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final handler = session.registry.customHandlerFor(element);
    return handler?.build(
      element,
      context.forHandler(handler, parentLaysOut: true),
    );
  }
}

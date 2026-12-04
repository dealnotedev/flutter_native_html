import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_flex_values.dart';
import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../handlers/anchor_handler.dart';
import '../html_render_context.dart';
import '../layout/css_flex_box.dart';
import '../layout/float_flow.dart';
import '../layout/intrinsic_sizing.dart' show CssIntrinsicSizes;
import '../layout/layout_nesting.dart';
import '../layout/percent_boxes.dart';
import 'build_session.dart';
import 'margin_collapse.dart';
import 'predicates.dart';
import 'tree_walk.dart';

/// One flex item before it is built: an element, or a run of text (with,
/// in a legacy box, inline elements) that forms an anonymous item.
typedef _ItemSource = ({
  dom.Element? element,
  List<dom.Node> run,
  HtmlStyle style,
  HtmlStyle inherited,
  int order,
  Widget Function(Widget item)? wrap,
});

/// Flex containers: `display: flex`, `inline-flex` and the legacy
/// `-webkit-box` / `-webkit-inline-box` ([CssFlexBox]).
///
/// The container's children become flex items: each element (blockified:
/// an inline or inline-block child becomes a block, an inline-flex one a
/// flex container), each run of text (an anonymous item) and, through a
/// `display: contents` child, that child's children. A legacy box, like
/// Chrome, keeps a run of text and inline elements together as one
/// anonymous item whose lines flow as in a block. Items are placed in
/// `order`, then document order. Each item's widget draws the item's
/// padding, border and background; [CssFlexBox] sizes it, resolves its
/// margins (auto ones included) and places it.
class FlexLayout {
  FlexLayout(this.session);

  final BuildSession session;

  /// A block-level flex container without a handler, as a block whose own
  /// vertical margins collapse with the margins around it.
  List<HtmlBuildResult> buildFlexElement(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    if (!session.canNestBox) {
      // Past the box budget the items stack in normal flow.
      return [
        BlockResult(
          session.blocks.flow(
            session.walk.buildChildNodes(element, ctx.childInherited),
            ctx.style,
          ),
        ),
      ];
    }
    // Past HtmlRenderConfig.maxLayoutNesting a flex container is plain block
    // flow, so hostile nesting stays linear (tables lane).
    if (!canNestLayout(session.owner, session.config.maxLayoutNesting)) {
      return [session.blocks.buildBlockResult(element, ctx)];
    }
    final (:clears, :clearSide) = session.blocks.clearanceOf(
      element,
      ctx.style,
    );
    return [
      BlockResult.collapsible(
        // A flex container does not overlap floats.
        avoidingFloats(
          nestLayout(
            session.owner,
            () => session.boxes.decorate(
              _buildFlexBox(element, ctx),
              ctx.style,
              verticalMargins: false,
            ),
          ),
          ctx.style,
          session.rootStyle.resolvedFontSize,
        ),
        margins: ownMarginsOf(ctx.style, session.rootStyle.resolvedFontSize),
        clears: clears,
        clearSide: clearSide,
      ),
    ];
  }

  /// An inline-level flex container (`inline-flex`, `-webkit-inline-box`)
  /// without a handler: an atomic inline box, sized to its content, whose
  /// baseline is its first item's.
  List<HtmlBuildResult> buildInlineFlex(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    if (!session.canNestBox ||
        !canNestLayout(session.owner, session.config.maxLayoutNesting)) {
      return session.inline.buildInlineBlock(element, ctx);
    }
    final box = nestLayout(
      session.owner,
      () => session.boxes.decorate(
        _buildFlexBox(element, ctx, shrinkWrap: true),
        ctx.style,
        inline: true,
      ),
    );
    return [session.inline.inlineBlockOf(box, element, ctx.style)];
  }

  /// The children of [element], a flex container that an element handler
  /// builds (a link, a list): one block holding them laid out as flex
  /// items, inside the box the handler draws. Null when [element] is not a
  /// flex container or the nesting budgets are spent. With [shrinkWrap]
  /// (by default for an inline-level container) the flex box is as wide as
  /// its content within the offered width, as in a float of auto width.
  List<HtmlBuildResult>? buildFlexChildren(
    dom.Element element,
    HtmlRenderContext ctx, {
    bool? shrinkWrap,
  }) {
    if (!ctx.style.isFlexContainer ||
        !session.canNestBox ||
        !canNestLayout(session.owner, session.config.maxLayoutNesting)) {
      return null;
    }
    return [
      BlockResult(
        nestLayout(
          session.owner,
          () => _buildFlexBox(
            element,
            ctx,
            shrinkWrap:
                shrinkWrap ?? ctx.style.display == CssDisplay.inlineBlock,
          ),
        ),
      ),
    ];
  }

  /// The container's properties from its [style]. A legacy `-webkit-box`
  /// takes them from the `-webkit-box-*` properties.
  CssFlexSpec _specOf(HtmlStyle style, {required bool shrinkWrap}) {
    final flexbox = style.flexbox ?? const CssFlexbox();
    final rootFontSize = session.rootStyle.resolvedFontSize;
    if (flexbox.container == CssFlexContainer.webkitBox) {
      final column = flexbox.boxOrient == CssFlexDirection.column;
      final reverse = flexbox.boxReverse ?? false;
      return CssFlexSpec(
        direction: column
            ? (reverse
                  ? CssFlexDirection.columnReverse
                  : CssFlexDirection.column)
            : (reverse ? CssFlexDirection.rowReverse : CssFlexDirection.row),
        justifyContent:
            flexbox.boxPack ?? const CssBoxAlign(CssBoxAlignKeyword.flexStart),
        alignItems:
            flexbox.boxAlign ?? const CssBoxAlign(CssBoxAlignKeyword.stretch),
        fontSize: style.resolvedFontSize,
        rootFontSize: rootFontSize,
        textDirection: style.textDirection,
        shrinkWrap: shrinkWrap,
        // `-webkit-line-clamp` works in a vertical box only.
        lineClamp: column && (flexbox.lineClamp ?? 0) > 0
            ? flexbox.lineClamp
            : null,
      );
    }
    final column = style.flexDirection == Axis.vertical;
    return CssFlexSpec(
      direction:
          flexbox.direction ??
          (column ? CssFlexDirection.column : CssFlexDirection.row),
      wrap:
          flexbox.wrap ??
          (style.flexWrap == true ? CssFlexWrap.wrap : CssFlexWrap.nowrap),
      justifyContent:
          flexbox.justifyContent ??
          _legacyJustify(style.justifyContent) ??
          CssBoxAlign.normal,
      alignItems:
          flexbox.alignItems ??
          _legacyAlign(style.alignItems) ??
          CssBoxAlign.normal,
      alignContent: flexbox.alignContent ?? CssBoxAlign.normal,
      rowGap: flexbox.rowGap,
      columnGap: flexbox.columnGap,
      fontSize: style.resolvedFontSize,
      rootFontSize: rootFontSize,
      textDirection: style.textDirection,
      shrinkWrap: shrinkWrap,
    );
  }

  static CssBoxAlign? _legacyJustify(
    MainAxisAlignment? value,
  ) => switch (value) {
    null => null,
    MainAxisAlignment.start => const CssBoxAlign(CssBoxAlignKeyword.flexStart),
    MainAxisAlignment.end => const CssBoxAlign(CssBoxAlignKeyword.flexEnd),
    MainAxisAlignment.center => const CssBoxAlign(CssBoxAlignKeyword.center),
    MainAxisAlignment.spaceBetween => const CssBoxAlign(
      CssBoxAlignKeyword.spaceBetween,
    ),
    MainAxisAlignment.spaceAround => const CssBoxAlign(
      CssBoxAlignKeyword.spaceAround,
    ),
    MainAxisAlignment.spaceEvenly => const CssBoxAlign(
      CssBoxAlignKeyword.spaceEvenly,
    ),
  };

  static CssBoxAlign? _legacyAlign(
    CrossAxisAlignment? value,
  ) => switch (value) {
    null => null,
    CrossAxisAlignment.start => const CssBoxAlign(CssBoxAlignKeyword.flexStart),
    CrossAxisAlignment.end => const CssBoxAlign(CssBoxAlignKeyword.flexEnd),
    CrossAxisAlignment.center => const CssBoxAlign(CssBoxAlignKeyword.center),
    CrossAxisAlignment.stretch => const CssBoxAlign(CssBoxAlignKeyword.stretch),
    CrossAxisAlignment.baseline => const CssBoxAlign(
      CssBoxAlignKeyword.baseline,
    ),
  };

  /// The flex items of [element]: its children, with the children of a
  /// `display: contents` child in its place.
  List<_ItemSource> _itemSources(
    dom.Element element,
    HtmlRenderContext ctx, {
    required bool legacy,
  }) {
    final sources = <_ItemSource>[];
    void collect(
      Iterable<dom.Node> nodes,
      HtmlStyle inherited,
      int depth, {
      Widget Function(Widget item)? wrap,
    }) {
      var run = <dom.Node>[];
      void flushRun() {
        if (run.isEmpty) return;
        if (run.any(
          (node) =>
              (node is dom.Element &&
                  !const {'br', 'wbr'}.contains(node.localName)) ||
              (node is dom.Text && !isCollapsibleWhitespaceOnly(node.text)),
        )) {
          sources.add((
            element: null,
            run: run,
            style: inherited,
            inherited: inherited,
            order: legacy ? 1 : 0,
            wrap: wrap,
          ));
        }
        run = [];
      }

      for (final node in nodes) {
        if (node is dom.Text) {
          run.add(node);
          continue;
        }
        // A comment does not end a run of text.
        if (node is! dom.Element) continue;
        final style = session.resolver.resolve(node, inherited);
        if (style.display == CssDisplay.none) continue;
        final tag = node.localName ?? '';
        // A line break is text: it breaks the line of the anonymous item
        // around it (Chrome's LayoutBR), instead of being an item.
        if ((tag == 'br' || tag == 'wbr') &&
            style.display != CssDisplay.contents &&
            style.float == null) {
          run.add(node);
          continue;
        }
        if (legacy &&
            style.float == null &&
            (style.display == null ||
                style.display == CssDisplay.inline ||
                style.display == CssDisplay.inlineBlock)) {
          // In a legacy box, inline content stays in the text's line boxes.
          run.add(node);
          continue;
        }
        if (style.display == CssDisplay.contents && depth < 64) {
          // No box: a replaced element (and a line break) shows nothing,
          // any other element hands its children to the container; a
          // link's children stay its tap targets.
          if (TreeWalk.contentsHides.contains(tag)) continue;
          // Only text and inline elements: they join the text around them
          // in one anonymous item (built in place, a link keeps its link).
          if (_inlineOnly(node, style, depth)) {
            run.add(node);
            continue;
          }
          flushRun();
          final link = tag == 'a'
              ? AnchorHandler.linkBoxOf(
                  node,
                  style,
                  ctx.config,
                  scope: session.linkScope,
                  text: () => session.linkTextOf(node, style),
                )
              : null;
          collect(
            node.nodes,
            style.inheritedOnly(),
            depth + 1,
            wrap: link == null
                ? wrap
                : wrap == null
                ? link
                : (item) => wrap(link(item)),
          );
          continue;
        }
        flushRun();
        final flexbox = style.flexbox;
        sources.add((
          element: node,
          run: const [],
          style: style,
          inherited: inherited,
          order: legacy ? flexbox?.boxOrdinalGroup ?? 1 : flexbox?.order ?? 0,
          wrap: wrap,
        ));
      }
      flushRun();
    }

    collect(element.nodes, ctx.childInherited, 0);
    // `order` first, document order among equals (a stable sort).
    if (sources.any((source) => source.order != sources.first.order)) {
      final indexed = [for (var i = 0; i < sources.length; i++) i];
      indexed.sort((a, b) {
        final byOrder = sources[a].order.compareTo(sources[b].order);
        return byOrder != 0 ? byOrder : a.compareTo(b);
      });
      return [for (final i in indexed) sources[i]];
    }
    return sources;
  }

  /// Whether the children of [element] (with [style]) are only text and
  /// inline-level elements, which a `display:contents` element leaves in
  /// the surrounding run of text.
  bool _inlineOnly(dom.Element element, HtmlStyle style, int depth) {
    if (depth > 16) return false;
    final inherited = style.inheritedOnly();
    for (final child in element.nodes) {
      if (child is! dom.Element) continue;
      final childStyle = session.resolver.resolve(child, inherited);
      switch (childStyle.display) {
        case CssDisplay.none:
          continue;
        case null || CssDisplay.inline:
          if (childStyle.float != null) return false;
          continue;
        case CssDisplay.contents:
          if (!_inlineOnly(child, childStyle, depth + 1)) return false;
          continue;
        default:
          return false;
      }
    }
    return true;
  }

  /// The style an item's widget is built with: blockified, without the
  /// margins, sizes and float that [CssFlexBox] applies.
  HtmlStyle _itemWidgetStyle(dom.Element element, HtmlStyle style) {
    final tag = element.localName ?? '';
    const zero = CssLength.zero;
    return style.merge(
      HtmlStyle(
        // An image fills the width the container gives it.
        width: tag == 'img'
            ? const CssLength(100, CssLengthUnit.percent)
            : CssLength.auto,
        minWidth: CssLength.auto,
        maxWidth: CssLength.auto,
        height: CssLength.auto,
        minHeight: CssLength.auto,
        maxHeight: CssLength.auto,
        margin: const CssEdges(
          top: zero,
          right: zero,
          bottom: zero,
          left: zero,
        ),
        display: switch (style.display) {
          // A flex item is block-level: an inline-flex item is a flex
          // container, other inline-level items are blocks.
          null || CssDisplay.inline || CssDisplay.inlineBlock =>
            style.isFlexContainer ? CssDisplay.flex : CssDisplay.block,
          _ => null,
        },
        resets: const {'float'},
      ),
    );
  }

  /// Lays [element]'s children out as flex items: the content box of the
  /// container, without its own decoration. With [shrinkWrap] the
  /// container is as wide as its content (an inline-level one).
  Widget _buildFlexBox(
    dom.Element element,
    HtmlRenderContext ctx, {
    bool shrinkWrap = false,
  }) {
    final style = ctx.style;
    final flexbox = style.flexbox ?? const CssFlexbox();
    final legacy = flexbox.container == CssFlexContainer.webkitBox;
    final spec = _specOf(style, shrinkWrap: shrinkWrap);
    final sources = _itemSources(element, ctx, legacy: legacy);
    final children = <Widget>[];
    final specs = <CssFlexItemSpec>[];
    // The items are one box level deeper than the flex container.
    session.nestBox(() {
      for (final source in sources) {
        final node = source.element;
        if (node == null) {
          // An anonymous item: a run of text (and inline elements).
          final results = session.walk.buildNodes(source.run, source.inherited);
          if (results.isEmpty) continue;
          // The text of a line-clamped box ends in an ellipsis.
          final clamp = spec.lineClamp;
          final item = session.blocks.flow(
            results,
            clamp == null
                ? source.inherited
                : source.inherited.merge(
                    HtmlStyle(flexbox: CssFlexbox(lineClamp: clamp)),
                  ),
          );
          children.add(source.wrap?.call(item) ?? item);
          specs.add(CssFlexItemSpec(style: source.inherited));
          continue;
        }
        final itemStyle = source.style;
        final custom = session.walk.hasCustomHandlerFor(node);
        // A host handler draws the whole element itself.
        final usedStyle = custom
            ? itemStyle
            : _itemWidgetStyle(node, itemStyle);
        // A flex item is a formatting context of its own: the margins of
        // its content stay inside it. Its percentage padding refers to the
        // container ([CssContainingBlock]).
        final outerItem = session.flexItemStyle;
        final outerClamp = session.lineClamp;
        session.flexItemStyle = usedStyle;
        // The text of a block item of a line-clamped box is clamped too.
        session.lineClamp = custom ? null : spec.lineClamp;
        final List<HtmlBuildResult> results;
        try {
          results = session.walk.buildNode(
            node,
            source.inherited,
            resolvedStyle: usedStyle,
            formattingRoot: true,
          );
        } finally {
          session.flexItemStyle = outerItem;
          session.lineClamp = outerClamp;
        }
        if (results.isEmpty) continue;
        final item = session.blocks.flow(results, usedStyle);
        children.add(source.wrap?.call(item) ?? item);
        final itemFlexbox = itemStyle.flexbox;
        specs.add(
          CssFlexItemSpec(
            // A host handler's widget has its margins already.
            style: custom
                ? itemStyle.merge(
                    const HtmlStyle(
                      margin: CssEdges(
                        top: CssLength.zero,
                        right: CssLength.zero,
                        bottom: CssLength.zero,
                        left: CssLength.zero,
                      ),
                    ),
                  )
                : itemStyle,
            // In a legacy box, `-webkit-box-flex` both grows and shrinks.
            grow: legacy ? itemFlexbox?.boxFlex ?? 0 : itemStyle.flexGrow ?? 0,
            shrink: legacy
                ? itemFlexbox?.boxFlex ?? 0
                : itemStyle.flexShrink ?? 1,
            basis: legacy ? null : itemStyle.flexBasis,
            alignSelf: legacy
                ? CssBoxAlign.auto
                : itemFlexbox?.alignSelf ?? CssBoxAlign.auto,
            // `width: max-content` and the other keywords, which the
            // item's style holds as `auto`.
            sizes: custom
                ? null
                : CssIntrinsicSizes.of(
                    session.resolver.computedDeclarationsFor(node),
                  ),
          ),
        );
      }
    });
    // The items' percentage margins and padding refer to the container's
    // content box.
    return CssContainingBlock(
      shrinkWrap: shrinkWrap,
      child: CssFlexBox(spec: spec, items: specs, children: children),
    );
  }
}

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/css_flex_row.dart';
import '../layout/float_flow.dart';
import '../layout/layout_nesting.dart';
import '../layout/percent_boxes.dart';
import 'build_session.dart';
import 'margin_collapse.dart';
import 'predicates.dart';

/// `display:flex` containers.
class FlexLayout {
  FlexLayout(this.session);

  final BuildSession session;

  /// A `display:flex` element without a handler, as a block whose own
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
    return [
      BlockResult.collapsible(
        // A flex container does not overlap floats.
        avoidingFloats(
          nestLayout(session.owner, () => _buildFlexLayout(element, ctx)),
          ctx.style,
          session.rootStyle.resolvedFontSize,
        ),
        margins: ownMarginsOf(ctx.style, session.rootStyle.resolvedFontSize),
      ),
    ];
  }

  /// Lays [element]'s children out as flex items, in its box without its
  /// vertical margins.
  Widget _buildFlexLayout(dom.Element element, HtmlRenderContext ctx) {
    final column = ctx.style.flexDirection == Axis.vertical;
    final wraps = !column && ctx.style.flexWrap == true;
    final main = ctx.style.justifyContent ?? MainAxisAlignment.start;
    final cross = ctx.style.alignItems ?? CrossAxisAlignment.stretch;
    final items = <({dom.Node node, HtmlStyle style})>[];
    for (final node in element.nodes) {
      if (node is dom.Comment ||
          node is dom.Text && isCollapsibleWhitespaceOnly(node.text)) {
        continue;
      }
      final style = node is dom.Element
          ? session.resolver.resolve(node, ctx.childInherited)
          : ctx.childInherited;
      if (style.display != CssDisplay.none) {
        items.add((node: node, style: style));
      }
    }

    final needsCssSizing =
        !column &&
        items.any((item) {
          final style = item.style;
          return style.flexBasis != null ||
              style.flexGrow != null ||
              style.flexShrink != null ||
              // A fixed width is a flex basis that shrinks (flex-shrink:1)
              // down to min-content; a plain Row would overflow instead.
              (style.width != null && !style.width!.isAuto && !wraps) ||
              style.width?.unit == CssLengthUnit.percent ||
              style.minWidth?.unit == CssLengthUnit.percent ||
              style.maxWidth?.unit == CssLengthUnit.percent;
        });
    final children = <Widget>[];
    final itemStyles = <HtmlStyle>[];
    // The items are one box level deeper than the flex container.
    session.nestBox(() {
      for (final (:node, :style) in items) {
        // A flex item's used width comes from the row. Render its decoration
        // and descendants inside that width without applying its size hints
        // twice.
        final usedStyle =
            needsCssSizing &&
                node is dom.Element &&
                !session.walk.hasCustomElementHandler(node.localName ?? '')
            ? style.merge(
                HtmlStyle(
                  width: node.localName == 'img'
                      ? const CssLength(100, CssLengthUnit.percent)
                      : CssLength.auto,
                  minWidth: CssLength.auto,
                  maxWidth: CssLength.auto,
                  display: switch (style.display) {
                    null ||
                    CssDisplay.inline ||
                    CssDisplay.inlineBlock => CssDisplay.block,
                    _ => null,
                  },
                  resets: const {'float'},
                ),
              )
            : style;
        // A flex item is a formatting context of its own: the margins of
        // its content stay inside it.
        final outerItem = session.flexItemStyle;
        session.flexItemStyle = usedStyle;
        final List<HtmlBuildResult> results;
        try {
          results = session.walk.buildNode(
            node,
            ctx.childInherited,
            resolvedStyle: usedStyle,
            formattingRoot: true,
          );
        } finally {
          session.flexItemStyle = outerItem;
        }
        if (results.isEmpty) continue;
        final content = session.blocks.flow(results, usedStyle);
        if (needsCssSizing) {
          itemStyles.add(style);
          children.add(content);
          continue;
        }
        if (column) {
          children.add(
            cross == CrossAxisAlignment.stretch
                ? content
                : IntrinsicWidth(child: content),
          );
          continue;
        }
        final item = IntrinsicWidth(child: content);
        final width = style.width;
        final fixed =
            width != null &&
            !width.isAuto &&
            width.unit != CssLengthUnit.percent;
        children.add(
          wraps || fixed ? item : Flexible(fit: FlexFit.loose, child: item),
        );
      }
    });
    // The items' percentage margins and padding refer to the container's
    // content box.
    Widget decorate(Widget content, HtmlStyle style) => session.boxes.decorate(
      CssContainingBlock(child: content),
      style,
      verticalMargins: false,
    );
    if (needsCssSizing) {
      return decorate(
        CssFlexRow(
          itemStyles: itemStyles,
          rootFontSize: session.rootStyle.resolvedFontSize,
          wraps: wraps,
          mainAxisAlignment: main,
          crossAxisAlignment: cross,
          textDirection: ctx.style.textDirection,
          children: children,
        ),
        ctx.style,
      );
    }
    if (column) {
      return decorate(
        Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: main,
          crossAxisAlignment: cross == CrossAxisAlignment.baseline
              ? CrossAxisAlignment.start
              : cross,
          textDirection: ctx.style.textDirection,
          children: children,
        ),
        ctx.style,
      );
    }
    if (wraps) {
      return decorate(
        Wrap(
          alignment: switch (main) {
            MainAxisAlignment.start => WrapAlignment.start,
            MainAxisAlignment.end => WrapAlignment.end,
            MainAxisAlignment.center => WrapAlignment.center,
            MainAxisAlignment.spaceBetween => WrapAlignment.spaceBetween,
            MainAxisAlignment.spaceAround => WrapAlignment.spaceAround,
            MainAxisAlignment.spaceEvenly => WrapAlignment.spaceEvenly,
          },
          crossAxisAlignment: switch (cross) {
            CrossAxisAlignment.center => WrapCrossAlignment.center,
            CrossAxisAlignment.end => WrapCrossAlignment.end,
            _ => WrapCrossAlignment.start,
          },
          textDirection: ctx.style.textDirection,
          children: children,
        ),
        ctx.style,
      );
    }
    Widget row = Row(
      mainAxisAlignment: main,
      crossAxisAlignment: cross,
      textBaseline: cross == CrossAxisAlignment.baseline
          ? TextBaseline.alphabetic
          : null,
      textDirection: ctx.style.textDirection,
      children: children,
    );
    if (cross == CrossAxisAlignment.stretch) row = IntrinsicHeight(child: row);
    return decorate(row, ctx.style);
  }
}

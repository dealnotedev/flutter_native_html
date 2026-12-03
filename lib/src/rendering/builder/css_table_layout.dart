import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/equal_height_row.dart';
import '../layout/layout_nesting.dart';
import 'build_session.dart';
import 'margin_collapse.dart';

/// CSS tables built from `display:table` / `table-cell` (not `<table>`):
/// a `display:table` element, and the anonymous row a run of
/// `display:table-cell` siblings forms (CSS 2.1 §17.2.1).
class CssTableLayout {
  CssTableLayout(this.session);

  final BuildSession session;

  /// The anonymous table row around a run of `display:table-cell` siblings
  /// whose parent's children inherit [inherited].
  Widget buildAnonymousRow(List<dom.Element> cells, HtmlStyle inherited) {
    final parent = cells.first.parent!;
    return buildAnonymousCssTable(
      parent,
      session.contexts.create(
        parent,
        style: inherited,
        childInherited: inherited,
      ),
      cellElements: cells,
      decorateTable: false,
    );
  }

  /// A `display:table` element as a block whose own vertical margins
  /// collapse with the margins around it. The table's content keeps its
  /// margins inside: a table is a new formatting context.
  BlockResult buildCssTableBlock(dom.Element element, HtmlRenderContext ctx) {
    final style = ctx.style;
    final margins = ownMarginsOf(style, session.rootStyle.resolvedFontSize);
    if (margins.isZero) {
      return BlockResult(buildAnonymousCssTable(element, ctx));
    }
    final inner = session.contexts.create(
      element,
      style: style.merge(_noVerticalMargins),
      childInherited: ctx.childInherited,
    );
    return BlockResult.collapsible(
      buildAnonymousCssTable(element, inner),
      margins: margins,
    );
  }

  static const _noVerticalMargins = HtmlStyle(
    margin: CssEdges(top: CssLength.zero, bottom: CssLength.zero),
  );

  /// CSS email builders often use `display:table` on a `<div>` with
  /// `display:table-cell` children (or rely on anonymous-cell generation).
  /// Browsers lay those cells in one row and distribute their widths; treating
  /// the container as a normal block would stack them vertically. We mirror the
  /// table column model: a percentage cell flexes by its weight, a fixed cell
  /// takes its px, and an auto cell sizes to content — so e.g. five `width:20%`
  /// social icons spread across a `width:100%` footer instead of clumping left.
  Widget buildAnonymousCssTable(
    dom.Element element,
    HtmlRenderContext ctx, {
    Iterable<dom.Element>? cellElements,
    bool decorateTable = true,
  }) {
    if (!session.canNestBox) {
      // Past the box budget the cells stack in normal flow. Each cell is
      // built directly, not through [TreeWalk.buildNodes], which would
      // collect the cells into this anonymous table again.
      return session.blocks.flow(
        cellElements == null
            ? session.walk.buildChildNodes(element, ctx.childInherited)
            : [
                for (final cell in cellElements)
                  ...session.walk.buildNode(cell, ctx.childInherited),
              ],
        ctx.style,
      );
    }
    // Past HtmlRenderConfig.maxLayoutNesting the cells stack as plain blocks
    // instead of forming a row, so hostile nesting stays linear (tables lane).
    if (!canNestLayout(session.owner, session.config.maxLayoutNesting)) {
      if (cellElements == null) return session.blocks.buildBlock(element, ctx);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final cell in cellElements)
            session.blocks.buildBlock(
              cell,
              session.contexts.contextFor(cell, ctx.childInherited),
            ),
        ],
      );
    }
    return nestLayout(
      session.owner,
      () => _buildCssTableLayout(
        element,
        ctx,
        cellElements: cellElements,
        decorateTable: decorateTable,
      ),
    );
  }

  Widget _buildCssTableLayout(
    dom.Element element,
    HtmlRenderContext ctx, {
    Iterable<dom.Element>? cellElements,
    bool decorateTable = true,
  }) {
    final contexts = session.contexts;
    if (cellElements == null) {
      final childDisplays = [
        for (final child in element.children)
          contexts.contextFor(child, ctx.childInherited).style.display,
      ].where((display) => display != CssDisplay.none).toList();
      if (!childDisplays.contains(CssDisplay.tableCell)) {
        // CSS wraps the non-cell children of a table box in one anonymous row
        // and cell, so they stack in normal flow — e.g. Campaign Monitor's
        // `<center class="wrapper" style="display:table;width:100%">` around
        // block tables. Only an auto-width table of inline content keeps the
        // shrink-to-fit row below (a centred `display:table` button).
        final width = ctx.style.width;
        final explicitWidth = width != null && !width.isAuto;
        final blockChildren =
            childDisplays.isNotEmpty &&
            childDisplays.every(
              (display) =>
                  display != CssDisplay.inline &&
                  display != CssDisplay.inlineBlock,
            );
        if (explicitWidth || blockChildren) {
          return session.blocks.buildBlock(element, ctx);
        }
      }
    }
    final rootFontSize = session.rootStyle.resolvedFontSize;
    final cells = <({Widget child, double? percent, double? fixedPx})>[];
    var anyFlex = false;
    var allMiddle = true;

    // The cells are one box level deeper than the row.
    session.nestBox(() {
      for (final node in cellElements ?? element.nodes) {
        // Whitespace/comments between cells carry no column.
        if (node is! dom.Element) continue;
        final cellCtx = contexts.contextFor(node, ctx.childInherited);
        final style = cellCtx.style;
        if (style.display == CssDisplay.none) continue;
        allMiddle = allMiddle && style.verticalAlign == 'middle';
        final results = session.walk.buildElement(node, cellCtx);
        if (results.isEmpty) continue;
        final cell = session.blocks.flow(results, style);

        final w = style.width;
        if (w != null &&
            !w.isAuto &&
            w.unit == CssLengthUnit.percent &&
            w.value > 0) {
          anyFlex = true;
          cells.add((child: cell, percent: w.value, fixedPx: null));
        } else if (w != null && !w.isAuto && w.unit != CssLengthUnit.percent) {
          final px = w.resolve(
            fontSize: style.resolvedFontSize,
            rootFontSize: rootFontSize,
          );
          cells.add((
            child: px != null && px > 0
                ? SizedBox(width: px, child: cell)
                : cell,
            percent: null,
            fixedPx: px != null && px > 0 ? px : null,
          ));
        } else {
          cells.add((child: cell, percent: null, fixedPx: null));
        }
      }
    });
    if (cells.isEmpty) {
      return session.boxes.decorate(const SizedBox.shrink(), ctx.style);
    }

    // A flex row fills and distributes; a content-sized row follows the box's
    // own alignment (centre only when it's actually centred — a plain
    // `display:table` left-packs its cells, like CSS).
    final align = (element.attributes['align'] ?? '').toLowerCase();
    final autoCentered =
        align == 'center' ||
        align == 'middle' ||
        ((ctx.style.margin?.left?.isAuto ?? false) &&
            (ctx.style.margin?.right?.isAuto ?? false));
    final textAlign = ctx.style.effectiveTextAlign;
    final MainAxisAlignment mainAxisAlignment;
    if (autoCentered || textAlign == TextAlign.center) {
      mainAxisAlignment = MainAxisAlignment.center;
    } else if (align == 'right' ||
        textAlign == TextAlign.right ||
        textAlign == TextAlign.end) {
      mainAxisAlignment = MainAxisAlignment.end;
    } else {
      mainAxisAlignment = MainAxisAlignment.start;
    }

    Widget row;
    final allFixed = cells.every((cell) => cell.fixedPx != null);
    final anyFixed = cells.any((cell) => cell.fixedPx != null);
    if (anyFlex || (anyFixed && !allFixed)) {
      // Percentage rows, and fixed cells beside auto ones, share the line
      // like a CSS table row: a fixed cell narrows toward its min-content
      // width instead of overflowing (tables lane).
      row = EqualHeightRow(
        mainAxisAlignment: mainAxisAlignment,
        textDirection: ctx.style.textDirection,
        widthPercents: [for (final cell in cells) cell.percent],
        fixedWidths: [for (final cell in cells) cell.fixedPx],
        crossAxisAlignment: anyFlex
            ? CrossAxisAlignment.stretch
            : allMiddle
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          for (final cell in cells)
            cell.fixedPx != null && cell.child is SizedBox
                ? (cell.child as SizedBox).child!
                : cell.child,
        ],
      );
    } else {
      row = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: mainAxisAlignment,
        crossAxisAlignment: allMiddle
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        textDirection: ctx.style.textDirection,
        children: [
          for (final cell in cells)
            // An auto-width cell is shrink-to-fit: its max-content width,
            // capped by the line. A bare Row child would get an unbounded
            // width, which a stretched block column inside cannot take.
            if (allFixed || cell.fixedPx != null)
              cell.child
            else
              Flexible(
                fit: FlexFit.loose,
                child: IntrinsicWidth(child: cell.child),
              ),
        ],
      );
      if (allFixed) {
        // Desktop email columns can add up to the container's border-box
        // width, leaving a slightly smaller content box. Match fixed HTML
        // table rows: fit the columns without overflowing the border.
        final rightAligned = mainAxisAlignment == MainAxisAlignment.end
            ? ctx.style.textDirection != TextDirection.rtl
            : ctx.style.textDirection == TextDirection.rtl;
        row = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: mainAxisAlignment == MainAxisAlignment.center
              ? Alignment.topCenter
              : rightAligned
              ? Alignment.topRight
              : Alignment.topLeft,
          child: row,
        );
      }
    }
    return decorateTable ? session.boxes.decorate(row, ctx.style) : row;
  }
}

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/aria.dart';
import '../../accessibility/document_order.dart';
import '../../config/html_render_config.dart';
import '../../css/bidi_direction.dart';
import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../../parsing/html_table_attributes.dart';
import '../css_border_radius.dart';
import '../fragment_targets.dart';
import '../handlers/handler_utils.dart';
import '../html_build_result.dart';
import '../html_link_info.dart';
import '../html_render_context.dart';
import '../layout/css_table/collapsed_borders.dart';
import '../layout/css_table/column_widths.dart';
import '../layout/css_table/render_css_table.dart';
import '../layout/inline_selection.dart' show HtmlSelectionStructure;
import '../layout/css_table/row_heights.dart';
import '../layout/css_table/table_captions.dart';
import '../layout/float_flow.dart';
import '../layout/css_table/table_grid.dart';
import '../layout/css_table/table_kind.dart';
import '../layout/layout_nesting.dart';
import '../link_gestures.dart';
import 'build_session.dart';
import 'margin_collapse.dart';
import 'subtree_facts.dart';

/// What [CssTableLayout.buildTableGrid] built.
class CssTableGridResult {
  /// Creates a result.
  CssTableGridResult({required this.widget, required this.collapsed});

  /// The captions and the grid.
  final Widget widget;

  /// Whether the grid draws the table's borders itself (collapsing border
  /// model), so the table's box must not draw them again.
  final bool collapsed;
}

/// CSS tables: `<table>` elements, `display:table` boxes and the anonymous
/// tables runs of `display:table-cell` boxes form (CSS 2.1 §17.2.1), all
/// laid out by one engine ([CssTable]).
///
/// The table's children are sorted into the table model by their computed
/// `display`: row groups (the first header group first and the first footer
/// group last), rows, and cells, with anonymous rows and cells around
/// anything else (so cells a responsive stylesheet turns into blocks or
/// inline-blocks stack or wrap inside one anonymous cell, as in browsers).
class CssTableLayout {
  CssTableLayout(this.session);

  final BuildSession session;

  static const _tablePartTags = {
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'td',
    'th',
    'caption',
    'colgroup',
    'col',
  };

  double get _rootFontSize => session.rootStyle.resolvedFontSize;

  /// Images up to this size (icons, avatars, bullets) keep their width in a
  /// table like in a browser; larger ones shrink before the table overflows
  /// a narrow view.
  static const double _iconSize = 64;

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
    final margins = ownMarginsOf(style, _rootFontSize);
    if (margins.isZero) {
      return BlockResult(
        avoidingFloats(
          buildAnonymousCssTable(element, ctx),
          style,
          _rootFontSize,
        ),
      );
    }
    final inner = session.contexts.create(
      element,
      style: style.merge(_noVerticalMargins),
      childInherited: ctx.childInherited,
    );
    return BlockResult.collapsible(
      avoidingFloats(
        buildAnonymousCssTable(element, inner),
        style,
        _rootFontSize,
      ),
      margins: margins,
    );
  }

  static const _noVerticalMargins = HtmlStyle(
    margin: CssEdges(top: CssLength.zero, bottom: CssLength.zero),
  );

  /// A `display:table` box (or, with [cellElements], the anonymous table
  /// around those cells), laid out like a `<table>`. Without
  /// [decorateTable] the box's own decoration is left out (an anonymous
  /// table has none).
  Widget buildAnonymousCssTable(
    dom.Element element,
    HtmlRenderContext ctx, {
    Iterable<dom.Element>? cellElements,
    bool decorateTable = true,
  }) {
    if (!session.canNestBox ||
        !canNestLayout(session.owner, session.config.maxLayoutNesting)) {
      // Past the box or layout budget the cells stack in normal flow, so
      // hostile nesting stays linear. Each cell is built directly, not
      // through [TreeWalk.buildNodes], which would collect the cells into
      // this anonymous table again.
      if (cellElements == null) return session.blocks.buildBlock(element, ctx);
      return session.blocks.flow([
        for (final cell in cellElements)
          BlockResult(
            session.blocks.buildBlock(
              cell,
              session.contexts.contextFor(cell, ctx.childInherited),
            ),
          ),
      ], ctx.style);
    }
    return nestLayout(
      session.owner,
      () => session.nestBox(() {
        final grid = buildTableGrid(
          element,
          ctx,
          html: false,
          cellRun: cellElements?.toList(),
        );
        if (!decorateTable) return alignTable(grid.widget, ctx, element);
        final box = tableBoxStyle(
          ctx.style,
          includeBorders: !grid.collapsed,
          html: false,
        );
        return alignTable(
          session.boxes.decorate(grid.widget, box),
          ctx,
          element,
        );
      }),
    );
  }

  /// Positions a table box that is narrower than its container: by its
  /// auto margins or `align` attribute, else at the start of its
  /// container's line.
  Widget alignTable(Widget table, HtmlRenderContext ctx, dom.Element element) {
    final style = ctx.style;
    final align = (element.attributes['align'] ?? '').toLowerCase();
    final AlignmentGeometry alignment = align == 'center' || align == 'middle'
        ? Alignment.topCenter
        : align == 'right'
        ? Alignment.topRight
        : align == 'left'
        ? Alignment.topLeft
        : autoMarginAlignment(style) ??
              (containerDirectionOf(element, style) == TextDirection.rtl
                  ? Alignment.topRight
                  : Alignment.topLeft);
    // As wide as the container in block flow; as wide as the table when
    // offered a loose width (inside a shrink-to-fit inline-block).
    return Align(
      alignment: alignment,
      widthFactor: 1,
      heightFactor: 1,
      child: table,
    );
  }

  /// Where a block-level table with an `auto` horizontal margin sits in
  /// its container (CSS 2.1 §10.3.3): centred between two auto margins,
  /// pushed to the right by an auto left margin and to the left by an auto
  /// right margin. Null without an auto margin.
  static Alignment? autoMarginAlignment(HtmlStyle style) {
    final left = style.margin?.left?.isAuto ?? false;
    final right = style.margin?.right?.isAuto ?? false;
    if (left && right) return Alignment.topCenter;
    if (left) return Alignment.topRight;
    if (right) return Alignment.topLeft;
    return null;
  }

  /// The direction of the block that contains [element], whose own computed
  /// [style] may set a different one (`<table dir="rtl">` in a left-to-right
  /// message still starts at the left of its container's line).
  TextDirection containerDirectionOf(dom.Element element, HtmlStyle style) {
    final own = style.textDirection ?? TextDirection.ltr;
    if (!_setsDirection(element)) return own;
    for (var node = element.parent; node != null; node = node.parent) {
      if (!_setsDirection(node)) continue;
      switch (session.owner.authoredValueFor(node, 'direction')) {
        case 'rtl':
          return TextDirection.rtl;
        case 'ltr':
          return TextDirection.ltr;
      }
      final dir = BidiDirection.of(node, node.localName ?? '');
      if (dir != null) return dir;
    }
    return session.rootStyle.textDirection ?? TextDirection.ltr;
  }

  bool _setsDirection(dom.Element element) =>
      element.attributes.containsKey('dir') ||
      element.localName == 'bdi' ||
      session.owner.authoredValueFor(element, 'direction') != null;

  /// The table's own box (margins, padding, background, borders, radius)
  /// without the sizes the table engine applies itself. An HTML table
  /// ([html]) draws a 1px solid border as a hairline.
  HtmlStyle tableBoxStyle(
    HtmlStyle style, {
    required bool includeBorders,
    bool html = true,
  }) => HtmlStyle(
    margin: style.margin,
    padding: style.padding,
    backgroundColor: style.backgroundColor,
    backgroundImage: style.backgroundImage,
    backgroundPositionX: style.backgroundPositionX,
    backgroundPositionY: style.backgroundPositionY,
    backgroundSize: style.backgroundSize,
    backgroundPosition: style.backgroundPosition,
    backgroundRepeat: style.backgroundRepeat,
    backgroundLayers: style.backgroundLayers,
    boxShadows: style.boxShadows,
    outline: style.outline,
    borderRadius: style.borderRadius,
    borderRadiusPercent: style.borderRadiusPercent,
    borderRadiusGeometry: style.borderRadiusGeometry,
    overflowHidden: style.overflowHidden,
    visibilityHidden: style.visibilityHidden,
    opacity: style.opacity,
    borders: !includeBorders
        ? null
        : html
        ? _thinTableBorders(style)
        : style.borders,
    // The table engine applies a px `max-width` itself (see [_sizing]).
    maxWidth: style.maxWidth?.isCalc ?? false ? style.maxWidth : null,
    textAlign: style.textAlign,
  );

  /// A one-CSS-pixel email rule otherwise looks heavy on high-density
  /// Flutter displays. A native zero-width BorderSide is a one-device-pixel
  /// hairline; [CssBorderSide.hairline] distinguishes it from authored
  /// `border:0`.
  CssBorders? _thinTableBorders(HtmlStyle style) {
    final borders = style.borders;
    final radius = cssBorderRadius(style);
    // Flutter's rounded per-side border painting needs a nonzero width.
    if (borders == null || (radius != null && radius != BorderRadius.zero)) {
      return borders;
    }
    CssBorderSide? thin(CssBorderSide? side) {
      if (side == null || side.width <= 0 || side.width > 1) return side;
      if (side.style != CssBorderStyle.solid) return side;
      return CssBorderSide(
        width: 0,
        color: side.color,
        style: side.style,
        hairline: true,
      );
    }

    return CssBorders(
      top: thin(borders.top),
      right: thin(borders.right),
      bottom: thin(borders.bottom),
      left: thin(borders.left),
    );
  }

  // --- The table model ---

  /// Builds the captions and grid of [table] (a `<table>` when [html], else
  /// a `display:table` box, or with [cellRun] the anonymous table around
  /// those cells). [ctx] is the table's context.
  ///
  /// In an HTML table, text and non-table elements directly inside the
  /// table, its row groups or rows are left out: the caller shows them
  /// before the table, as an HTML parser foster-parents them. A
  /// [shrinkToFit] table (inline-level or floated) always measures its
  /// cells to size itself.
  CssTableGridResult buildTableGrid(
    dom.Element table,
    HtmlRenderContext ctx, {
    required bool html,
    List<dom.Element>? cellRun,
    CssTableWidth? width,
    double? percentHeightPx,
    bool shrinkToFit = false,
  }) {
    final model = _TableModel(html: html);
    if (cellRun != null) {
      final row = _TableRow(ctx, group: null, kind: _GroupKind.body);
      for (final cell in cellRun) {
        row.cells.add(_TableCell.element(cell, _context(cell, ctx)));
      }
      model.bodies.add(row);
    } else {
      _collectTable(table, ctx, model);
    }
    final rows = [...model.headers, ...model.bodies, ...model.footers];
    dom.Element? tableNamingCaption;
    final captionsTop = <(dom.Element, Widget)>[];
    final captionsBottom = <(dom.Element, Widget)>[];
    for (final caption in model.captions) {
      final captionCtx = _context(caption, ctx);
      final side = _captionSide(caption);
      final built = session.blocks.flow(
        session.walk.buildCustomElement(caption, captionCtx) ??
            [
              BlockResult(
                session.boxes.decorate(
                  session.blocks.flow(
                    session.walk.buildChildNodes(
                      caption,
                      captionCtx.childInherited,
                    ),
                    captionCtx.style,
                  ),
                  captionCtx.style,
                ),
              ),
            ],
        captionCtx.style,
      );
      (side == 'bottom' ? captionsBottom : captionsTop).add((caption, built));
    }
    Widget captionWidget((dom.Element, Widget) caption) =>
        identical(caption.$1, tableNamingCaption)
        ? ExcludeSemantics(child: caption.$2)
        : caption.$2;
    Widget withCaptions(Widget grid) =>
        captionsTop.isEmpty && captionsBottom.isEmpty
        ? grid
        : CssTableWithCaptions(
            top: captionsTop.length,
            children: [
              ...captionsTop.map(captionWidget),
              grid,
              ...captionsBottom.map(captionWidget),
            ],
          );
    if (rows.isEmpty) {
      return CssTableGridResult(
        widget: withCaptions(const SizedBox.shrink()),
        collapsed: false,
      );
    }
    if (rows.every((row) => row.cells.isEmpty)) {
      // Rows without any cell: no columns, so no spacing either; the
      // table is as tall as their heights (Chrome).
      var height = 0.0;
      for (final row in rows) {
        height += _rowHeight(row).fixed ?? 0;
      }
      return CssTableGridResult(
        widget: withCaptions(SizedBox(height: height)),
        collapsed: false,
      );
    }
    // Row groups bound row spans.
    for (var end = rows.length; end > 0;) {
      final group = rows[end - 1].group;
      var start = end - 1;
      while (start > 0 && identical(rows[start - 1].group, group)) {
        start--;
      }
      for (var i = start; i < end; i++) {
        rows[i].groupEnd = end;
      }
      end = start;
    }
    final placement = placeCssTableCells([
      for (final row in rows)
        (
          groupEnd: row.groupEnd,
          cells: [
            for (final cell in row.cells)
              (
                rows: cell.rowSpan,
                columns: cell.spansAllColumns ? 1 : cell.columnSpan,
              ),
          ],
        ),
    ]);
    if (placement == null) {
      // A grid beyond the layout budget: the rows stack.
      return CssTableGridResult(
        widget: withCaptions(_stackRows(rows, ctx)),
        collapsed: false,
      );
    }
    final columns = math.max(1, placement.columns);
    final style = ctx.style;
    final direction =
        style.textDirection ??
        Directionality.maybeOf(session.buildContext) ??
        TextDirection.ltr;
    final rtl = direction == TextDirection.rtl;
    final rules = html
        ? (table.attributes['rules'] ?? '').trim().toLowerCase()
        : '';
    final collapse = style.borderCollapse == true || rules.isNotEmpty;
    final spacing = collapse ? (h: 0.0, v: 0.0) : _spacing(style);
    final cellPadding = html
        ? parseHtmlCellPadding(table.attributes['cellpadding'])
        : 0.0;
    final legacyBorder = html
        ? (double.tryParse(table.attributes['border']?.trim() ?? '') ?? 0) > 0
        : false;
    final legacyBorderColor =
        style.borders?.top?.color ?? const Color(0xff808080);

    // Slots, in row order.
    final slots = <_PlacedCell>[];
    var index = 0;
    for (var r = 0; r < rows.length; r++) {
      for (final cell in rows[r].cells) {
        final slot = placement.cells[index++];
        slots.add(
          _PlacedCell(
            cell,
            rows[r],
            row: slot.row,
            column: cell.spansAllColumns ? 0 : slot.column,
            rowSpan: slot.rows,
            columnSpan: cell.spansAllColumns ? columns : slot.columns,
          ),
        );
      }
    }

    CssCollapsedBorderGrid? borderGrid;
    if (collapse) {
      borderGrid = _collapsedBorders(
        table,
        ctx,
        model,
        rows,
        slots,
        columns,
        rtl: rtl,
        rules: rules,
        legacyBorder: legacyBorder,
        legacyBorderColor: legacyBorderColor,
      );
    }

    final cellStyles = <dom.Element, HtmlStyle>{
      for (final placed in slots)
        if (placed.cell.element != null)
          placed.cell.element!: placed.cell.ctx.style,
    };
    final dataTable =
        html &&
        isHtmlDataTable(
          table,
          containsTable: (cell) => session.facts
              .of(
                cell,
                cellStyles[cell] ??
                    session.resolver.resolve(cell, ctx.childInherited),
              )
              .hasTable,
        );
    final ariaName = dataTable
        ? HtmlAria.of(table).name(session.documentOrder(table))
        : null;
    tableNamingCaption = dataTable && ariaName == null
        ? model.captions
              .where((caption) => caption.text.trim().isNotEmpty)
              .firstOrNull
        : null;
    final semanticsLabel =
        ariaName ??
        tableNamingCaption?.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final sizing = _sizing(
      ctx,
      html: html,
      width: width,
      percentHeightPx: percentHeightPx,
    );
    final children = <Widget>[
      for (final placed in slots)
        _cellWidget(
          placed,
          // Under fit-to-width a fixed-width column reports its width as
          // its minimum, so the whole message scales to the designed width;
          // the text of a percentage-width table still reflows.
          fixedIsMinimum: (facts) =>
              session.config.fitToWidth &&
              (sizing.width.percent == null || !facts.hasVisibleText),
          columns: columns,
          rtl: rtl,
          cellPadding: cellPadding,
          defaultBorder: !collapse && legacyBorder
              ? CssBorders(
                  top: CssBorderSide(width: 1, color: legacyBorderColor),
                  right: CssBorderSide(width: 1, color: legacyBorderColor),
                  bottom: CssBorderSide(width: 1, color: legacyBorderColor),
                  left: CssBorderSide(width: 1, color: legacyBorderColor),
                )
              : null,
          borderGrid: borderGrid,
          columnStyles: model.columnStyles,
          dataTable: dataTable,
        ),
    ];

    final grid = CssTable(
      rowCount: rows.length,
      columnCount: columns,
      columnHints: [
        for (var c = 0; c < columns; c++)
          c < model.columnHints.length
              ? model.columnHints[c]
              : CssTableColumnHint.auto,
      ],
      rowHeights: [for (final row in rows) _rowHeight(row)],
      width: sizing.width,
      percentBasisExtra: sizing.percentBasisExtra,
      percentInset: sizing.percentInset,
      minWidth: sizing.minWidth,
      minWidthPercent: sizing.minWidthPercent,
      maxWidth: sizing.maxWidth,
      height: sizing.height,
      heightPercent: sizing.heightPercent,
      horizontalSpacing: spacing.h,
      verticalSpacing: spacing.v,
      fixedLayout: style.tableLayoutFixed == true && !sizing.width.isAuto,
      textDirection: direction,
      collapsedBorders: borderGrid,
      semantics: dataTable ? CssTableSemantics.data : CssTableSemantics.layout,
      semanticsLabel: semanticsLabel,
      semanticsHint: table.attributes['summary']?.trim(),
      // An HTML table whose cells a stylesheet all turned into blocks or
      // inline-blocks is one column of anonymous cells: it fills its width
      // (where the inline-blocks wrap) without asking their content for
      // intrinsic sizes, as responsive templates expect. An auto-width one
      // with block-level cells shrinks to its content like any table (a
      // button cell made `display:table` or `block` by a mobile rule).
      measureCells:
          !html ||
          shrinkToFit ||
          columns > 1 ||
          (sizing.width.isAuto && rows.any((row) => row.blockCells)) ||
          slots.any((placed) => placed.cell.element != null),
      // A view that scales messages to fit has already chosen the widest
      // width it lays out at; what still does not fit narrows.
      squeezeToFit: session.config.fitToWidth,
      children: children,
    );
    return CssTableGridResult(widget: withCaptions(grid), collapsed: collapse);
  }

  static bool _isColumnHeader(dom.Element cell, _TableRow row) {
    if (cell.localName != 'th') return false;
    final scope = cell.attributes['scope']?.trim().toLowerCase();
    if (scope == 'row' || scope == 'rowgroup') return false;
    return scope == 'col' ||
        scope == 'colgroup' ||
        row.kind == _GroupKind.header ||
        row.onlyHeaderCells;
  }

  HtmlRenderContext _context(dom.Element element, HtmlRenderContext parent) =>
      session.contexts.contextFor(element, parent.childInherited);

  void _collectTable(
    dom.Element table,
    HtmlRenderContext ctx,
    _TableModel model,
  ) {
    var columnIndex = 0;
    void addColumn(dom.Element col, HtmlRenderContext colCtx, int span) {
      final width = colCtx.style.width;
      CssTableColumnHint hint = CssTableColumnHint.auto;
      if (width != null && !width.isAuto) {
        if (width.unit == CssLengthUnit.percent) {
          hint = CssTableColumnHint(percent: width.value);
        } else {
          final px = width.resolve(
            fontSize: colCtx.style.resolvedFontSize,
            rootFontSize: _rootFontSize,
          );
          if (px != null && px >= 0) hint = CssTableColumnHint(fixed: px);
        }
      }
      for (var i = 0; i < span && columnIndex < cssTableMaxColumns; i++) {
        model.columnHints.add(hint);
        model.columnStyles.add(colCtx.style);
        columnIndex++;
      }
    }

    int spanOf(dom.Element element) =>
        (int.tryParse(element.attributes['span'] ?? '') ?? 1).clamp(1, 1000);

    final pending = <dom.Node>[];
    void flush(HtmlRenderContext parent, _GroupKind kind, Object? group) {
      while (pending.isNotEmpty &&
          pending.last is dom.Text &&
          pending.last.text!.trim().isEmpty) {
        pending.removeLast();
      }
      if (pending.isEmpty) return;
      final row = _TableRow(parent, group: group, kind: kind);
      _collectCells(pending, parent, row, html: false);
      if (row.cells.isNotEmpty) model.add(row);
      pending.clear();
    }

    void visit(
      dom.Element parent,
      HtmlRenderContext parentCtx, {
      required bool tableLevel,
      _GroupKind kind = _GroupKind.body,
      HtmlRenderContext? group,
    }) {
      final groupKey = group ?? model;
      for (final node in parent.nodes) {
        if (node is dom.Text) {
          if (node.text.trim().isEmpty) {
            if (pending.isNotEmpty) pending.add(node);
          } else if (!model.html) {
            pending.add(node);
          }
          continue;
        }
        if (node is! dom.Element) continue;
        final tag = (node.localName ?? '').toLowerCase();
        if (tag == 'script' || tag == 'style' || tag == 'template') continue;
        final nodeCtx = _context(node, parentCtx);
        final display = nodeCtx.style.display;
        if (display == CssDisplay.none) continue;
        if (tableLevel && tag == 'caption') {
          flush(parentCtx, kind, groupKey);
          model.captions.add(node);
          continue;
        }
        if (tableLevel && tag == 'colgroup') {
          flush(parentCtx, kind, groupKey);
          final cols = [
            for (final col in node.children)
              if (col.localName == 'col') col,
          ];
          if (cols.isEmpty) {
            addColumn(node, nodeCtx, spanOf(node));
          } else {
            for (final col in cols) {
              addColumn(col, _context(col, nodeCtx), spanOf(col));
            }
          }
          continue;
        }
        if (tableLevel && tag == 'col') {
          flush(parentCtx, kind, groupKey);
          addColumn(node, nodeCtx, spanOf(node));
          continue;
        }
        if (tableLevel && display == CssDisplay.tableRowGroup) {
          flush(parentCtx, kind, groupKey);
          final keyword = session.owner.displayKeywordFor(node);
          final groupKind = tag == 'thead' || keyword == 'table-header-group'
              ? _GroupKind.header
              : tag == 'tfoot' || keyword == 'table-footer-group'
              ? _GroupKind.footer
              : _GroupKind.body;
          visit(
            node,
            nodeCtx,
            tableLevel: false,
            kind: model.claim(groupKind),
            group: nodeCtx,
          );
          continue;
        }
        if (display == CssDisplay.tableRow) {
          flush(parentCtx, kind, groupKey);
          final row = _TableRow(
            nodeCtx,
            group: groupKey,
            kind: kind,
            element: node,
          );
          final override = session.walk.buildCustomElement(node, nodeCtx);
          if (override != null) {
            row.cells.add(
              _TableCell.override(
                session.blocks.flow(override, nodeCtx.style),
                nodeCtx,
              ),
            );
          } else {
            _collectCells(node.nodes, nodeCtx, row, html: model.html);
          }
          // A row without cells is still a row (Chrome): it takes its
          // height and the spacing between rows, as the empty
          // `<tr style="height:28px">` spacer rows of templates do.
          model.add(row);
          continue;
        }
        // Content that is not part of the table structure: in an HTML
        // table the caller fosters it before the table.
        if (model.html && !_tablePartTags.contains(tag)) continue;
        pending.add(node);
      }
      flush(parentCtx, kind, groupKey);
    }

    visit(table, ctx, tableLevel: true);
  }

  /// Sorts the children of a row into cells, wrapping runs of anything
  /// else in anonymous cells.
  void _collectCells(
    List<dom.Node> nodes,
    HtmlRenderContext rowCtx,
    _TableRow row, {
    required bool html,
  }) {
    final anonymous = <dom.Node>[];
    void flush() {
      while (anonymous.isNotEmpty &&
          anonymous.last is dom.Text &&
          anonymous.last.text!.trim().isEmpty) {
        anonymous.removeLast();
      }
      if (anonymous.isEmpty) return;
      row.cells.add(_TableCell.anonymous([...anonymous], rowCtx));
      anonymous.clear();
    }

    for (final node in nodes) {
      if (node is dom.Text) {
        if (node.text.trim().isEmpty) {
          if (anonymous.isNotEmpty) anonymous.add(node);
        } else if (!html) {
          anonymous.add(node);
        }
        continue;
      }
      if (node is! dom.Element) continue;
      final tag = (node.localName ?? '').toLowerCase();
      if (tag == 'script' || tag == 'style' || tag == 'template') continue;
      final cellCtx = _context(node, rowCtx);
      final display = cellCtx.style.display;
      if (display == CssDisplay.none) continue;
      if (display == CssDisplay.tableCell) {
        flush();
        row.cells.add(_TableCell.element(node, cellCtx));
        continue;
      }
      if (html && tag != 'td' && tag != 'th') continue;
      if (display != CssDisplay.inline && display != CssDisplay.inlineBlock) {
        row.blockCells = true;
      }
      anonymous.add(node);
    }
    flush();
  }

  Widget _stackRows(List<_TableRow> rows, HtmlRenderContext ctx) =>
      session.blocks.flow([
        for (final row in rows)
          for (final cell in row.cells)
            BlockResult(_cellContentOf(cell, cell.ctx)),
      ], ctx.style);

  // --- Sizes ---

  ({double h, double v}) _spacing(HtmlStyle style) {
    final h = style.borderSpacingH;
    if (h != null) {
      return (h: math.max(0, h), v: math.max(0, style.borderSpacingV ?? h));
    }
    final fallback = session.config.defaultTableCellSpacing;
    return (h: fallback, v: fallback);
  }

  double? _px(CssLength? length, HtmlStyle style) {
    if (length == null ||
        length.isAuto ||
        length.unit == CssLengthUnit.percent) {
      return null;
    }
    final px = length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: _rootFontSize,
    );
    return px != null && px.isFinite ? px : null;
  }

  ({
    CssTableWidth width,
    double percentBasisExtra,
    double percentInset,
    double? minWidth,
    double? minWidthPercent,
    double? maxWidth,
    double? height,
    double? heightPercent,
  })
  _sizing(
    HtmlRenderContext ctx, {
    required bool html,
    CssTableWidth? width,
    double? percentHeightPx,
  }) {
    final style = ctx.style;
    // `<table>` boxes size their border box (browsers' UA style); other
    // boxes follow `box-sizing`.
    final borderBox = html || style.boxSizing == CssBoxSizing.borderBox;
    final padding = style.padding?.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: _rootFontSize,
    );
    double side(CssBorderSide? border) =>
        border == null ||
            border.style.isNone ||
            !border.width.isFinite ||
            border.width <= 0
        ? 0
        : border.width;
    // The borders the table's box draws (a hairline takes no space).
    final borders = html ? _thinTableBorders(style) : style.borders;
    final horizontalInset =
        math.max(0.0, padding?.horizontal ?? 0) +
        side(borders?.left) +
        side(borders?.right);
    final verticalInset =
        math.max(0.0, padding?.vertical ?? 0) +
        side(borders?.top) +
        side(borders?.bottom);
    final margin = style.margin?.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: _rootFontSize,
    );
    final margins =
        (style.margin?.left?.isAuto ?? false
            ? 0
            : math.max(0.0, margin?.left ?? 0)) +
        (style.margin?.right?.isAuto ?? false
            ? 0
            : math.max(0.0, margin?.right ?? 0));
    final inset = borderBox ? horizontalInset : 0.0;
    var tableWidth = width ?? CssTableWidth.auto;
    final w = style.width;
    if (width == null && w != null && !w.isAuto) {
      if (w.unit == CssLengthUnit.percent) {
        if (w.value > 0) tableWidth = CssTableWidth.percent(w.value);
      } else if (w.hasPercentage) {
        // A math function with a percentage (`calc(100% - 20px)`): its
        // percentage of the containing block plus its fixed part.
        final linear = w.expression?.linear;
        if (linear != null && linear.fraction > 0) {
          tableWidth = CssTableWidth.percent(
            linear.fraction * 100,
            offset: linear.offset,
          );
        }
      } else {
        final px = _px(w, style);
        if (px != null) {
          tableWidth = CssTableWidth.fixed(math.max(0, px - inset));
        }
      }
    }
    if (tableWidth.fixed != null) {
      session.noteFixedWidth(tableWidth.fixed! + inset);
    }
    double? grid(double? px) => px == null ? null : math.max(0.0, px - inset);
    final height = percentHeightPx ?? _px(style.height, style);
    final h = style.height;
    return (
      width: tableWidth,
      percentBasisExtra: margins + horizontalInset,
      percentInset: inset,
      minWidth: grid(_px(style.minWidth, style)),
      minWidthPercent: style.minWidth?.unit == CssLengthUnit.percent
          ? style.minWidth!.value
          : null,
      // A px `max-width` caps the grid; the table box itself stays as wide
      // as the table (a box with only `max-width` would fill its container).
      maxWidth: grid(_px(style.maxWidth, style)),
      height: height == null
          ? null
          : math.max(0.0, height - (borderBox ? verticalInset : 0)),
      heightPercent:
          percentHeightPx == null &&
              h != null &&
              h.unit == CssLengthUnit.percent &&
              h.value > 0
          ? h.value
          : null,
    );
  }

  /// The `caption-side` of [caption]: its own author value, else the
  /// `align` attribute (`caption[align=bottom i] { caption-side: bottom }`
  /// in the HTML user-agent styles), else the value it inherits from its
  /// table and the table's ancestors; `top` when none is set.
  String _captionSide(dom.Element caption) {
    String? keyword(String? value) =>
        value == 'top' || value == 'bottom' ? value : null;
    final own = session.owner.authoredValueFor(caption, 'caption-side');
    if (own != null && own != 'inherit' && own != 'unset') {
      return keyword(own) ?? 'top';
    }
    if (own == null) {
      final align = keyword(caption.attributes['align']?.trim().toLowerCase());
      if (align != null) return align;
    }
    for (var node = caption.parent; node != null; node = node.parent) {
      final value = session.owner.authoredValueFor(node, 'caption-side');
      if (value == null || value == 'inherit' || value == 'unset') continue;
      return keyword(value) ?? 'top';
    }
    return 'top';
  }

  /// A row's height: its own `height`, and a percentage height of one of
  /// its cells, which makes the row a percentage row in browsers (an empty
  /// `<td height="100%">` spacer row takes the table's spare height).
  CssTableRowHeight _rowHeight(_TableRow row) {
    double? fixed;
    double? percent;
    final height = row.element == null ? null : row.ctx.style.height;
    if (height != null && !height.isAuto) {
      if (height.unit == CssLengthUnit.percent) {
        percent = height.value;
      } else {
        fixed = _px(height, row.ctx.style);
      }
    }
    var constrained = false;
    for (final cell in row.cells) {
      if (cell.element == null || cell.rowSpan != 1) continue;
      final cellHeight = cell.ctx.style.height;
      if (cellHeight == null || cellHeight.isAuto) continue;
      if (cellHeight.unit == CssLengthUnit.percent) {
        if (cellHeight.value > (percent ?? 0)) percent = cellHeight.value;
      } else if ((_px(cellHeight, cell.ctx.style) ?? 0) > 0) {
        constrained = true;
      }
    }
    if (fixed == null && percent == null && !constrained) {
      return CssTableRowHeight.auto;
    }
    return CssTableRowHeight(
      fixed: fixed,
      percent: percent,
      constrained: constrained,
    );
  }

  // --- Cells ---

  Widget _cellWidget(
    _PlacedCell placed, {
    required bool Function(ElementFacts facts) fixedIsMinimum,
    required int columns,
    required bool rtl,
    required double cellPadding,
    required CssBorders? defaultBorder,
    required CssCollapsedBorderGrid? borderGrid,
    required List<HtmlStyle> columnStyles,
    required bool dataTable,
  }) {
    final cell = placed.cell;
    final row = placed.tableRow;
    final element = cell.element;
    var ctx = cell.ctx;
    final style = ctx.style;
    Color? background(HtmlStyle? style) =>
        style == null || style.visibilityHidden == true
        ? null
        : style.backgroundColor;
    final fallbackBackground =
        background(row.element == null ? null : row.ctx.style) ??
        background(
          row.group is HtmlRenderContext
              ? (row.group! as HtmlRenderContext).style
              : null,
        ) ??
        (placed.column < columnStyles.length
            ? background(columnStyles[placed.column])
            : null);
    final visualColumn = rtl
        ? columns - placed.column - placed.columnSpan
        : placed.column;
    final insets = borderGrid?.cellInsets(
      placed.row,
      visualColumn,
      placed.rowSpan,
      placed.columnSpan,
    );
    final collapsedInsets = insets == null
        ? EdgeInsets.zero
        : EdgeInsets.fromLTRB(
            insets.left,
            insets.top,
            insets.right,
            insets.bottom,
          );

    if (element == null) {
      // An anonymous cell (or a row a host handler built): no box of its
      // own; the row's background still shows behind it.
      final content = cell.override ?? _anonymousContent(cell);
      Widget box = CssTableCellContent(
        verticalAlign: CssTableVerticalAlign.baseline,
        child: content,
      );
      if (fallbackBackground != null) {
        box = ColoredBox(color: fallbackBackground, child: box);
      }
      if (collapsedInsets != EdgeInsets.zero) {
        box = Padding(padding: collapsedInsets, child: box);
      }
      return CssTableCell(
        row: placed.row,
        column: placed.column,
        rowSpan: placed.rowSpan,
        columnSpan: placed.columnSpan,
        verticalAlign: CssTableVerticalAlign.baseline,
        child: HtmlSelectionStructure(child: box),
      );
    }

    // `<td nowrap>` keeps its text on one line, whatever the cell's width
    // (Chrome, in standards and quirks mode alike); author CSS
    // `white-space` overrides the presentational hint.
    if (element.attributes.containsKey('nowrap') &&
        session.owner.authoredValueFor(element, 'white-space') == null) {
      ctx = session.contexts.withStyle(
        element,
        style.merge(const HtmlStyle(whiteSpace: CssWhiteSpace.nowrap)),
      );
    }
    // `td, th { vertical-align: inherit }` and `tr, tbody, thead, tfoot {
    // vertical-align: middle }` (HTML's UA styles): a cell takes `valign`
    // from its row, then its row group. Other table-cell boxes start from
    // the initial `baseline`.
    final htmlCell = element.localName == 'td' || element.localName == 'th';
    final verticalAlign = CssTableVerticalAlign.parse(
      htmlCell
          ? style.verticalAlign ??
                (row.element == null ? null : row.ctx.style.verticalAlign) ??
                (row.group is HtmlRenderContext
                    ? (row.group! as HtmlRenderContext).style.verticalAlign
                    : null)
          : style.verticalAlign,
      fallback: htmlCell
          ? CssTableVerticalAlign.middle
          : CssTableVerticalAlign.baseline,
    );
    Widget content = CssTableCellContent(
      verticalAlign: verticalAlign,
      child: _cellContentOf(cell, ctx),
    );
    final boxSizing = style.boxSizing == CssBoxSizing.borderBox;
    final padding = style.padding == null
        ? EdgeInsets.all(cellPadding)
        : style.padding!.resolve(
            fontSize: style.resolvedFontSize,
            rootFontSize: _rootFontSize,
          );
    final borders = borderGrid != null
        ? null
        : (style.borders ?? defaultBorder);
    double side(CssBorderSide? border) =>
        border == null ||
            border.style.isNone ||
            !border.width.isFinite ||
            border.width <= 0
        ? 0
        : border.width;
    final horizontalExtra =
        math.max(0.0, padding.horizontal) +
        side(borders?.left) +
        side(borders?.right) +
        collapsedInsets.horizontal;
    final verticalExtra =
        math.max(0.0, padding.vertical) +
        side(borders?.top) +
        side(borders?.bottom);
    final declaredHeight = _px(style.height, style);
    if (declaredHeight != null) {
      final minHeight = boxSizing
          ? math.max(0.0, declaredHeight - verticalExtra)
          : declaredHeight;
      if (minHeight > 0) {
        content = ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: content,
        );
      }
    }
    Widget decorated = session.boxes.decorate(
      content,
      HtmlStyle(
        padding: style.padding ?? _edges(EdgeInsets.all(cellPadding)),
        backgroundColor: style.backgroundColor ?? fallbackBackground,
        backgroundImage: style.backgroundImage,
        backgroundPositionX: style.backgroundPositionX,
        backgroundPositionY: style.backgroundPositionY,
        backgroundSize: style.backgroundSize,
        backgroundPosition: style.backgroundPosition,
        backgroundRepeat: style.backgroundRepeat,
        backgroundLayers: style.backgroundLayers,
        boxShadows: style.boxShadows,
        outline: style.outline,
        borders: borders,
        borderRadius: style.borderRadius,
        borderRadiusPercent: style.borderRadiusPercent,
        borderRadiusGeometry: style.borderRadiusGeometry,
        overflowHidden: style.overflowHidden,
        visibilityHidden: style.visibilityHidden,
        opacity: style.opacity,
      ),
    );
    if (collapsedInsets != EdgeInsets.zero) {
      decorated = Padding(padding: collapsedInsets, child: decorated);
    }
    decorated = wrapCellLink(decorated, element, ctx);
    final header = _isColumnHeader(element, placed.tableRow);
    final facts = session.facts.of(element, style);
    if (dataTable ||
        facts.hasVisibleText ||
        facts.hasImage ||
        facts.hasLink ||
        facts.hasFormControl) {
      // Each cell is one container in reading order, so its paragraphs stay
      // separate nodes instead of merging into one, and the cells of a
      // layout table are read column by column, not line by line.
      decorated = Semantics(
        container: true,
        explicitChildNodes: true,
        role: dataTable
            ? (header ? SemanticsRole.columnHeader : SemanticsRole.cell)
            : null,
        child: decorated,
      );
      if (dataTable) {
        decorated = Semantics(
          tagForChildren: HtmlTableCellSemanticsTag(placed.row, placed.column),
          child: decorated,
        );
      }
    }
    final images = _imageSizing(element, ctx);
    // A px `min-width` is the cell's least border-box width, like the
    // widest unbreakable content (Chrome). An authored minimum also wins
    // when the two width bounds conflict.
    final minWidthPx = _px(style.minWidth, style);
    final authoredMax = _px(style.maxWidth, style);
    final maxWidthPx = authoredMax == null
        ? null
        : math.max(authoredMax, minWidthPx ?? 0);
    final minWidth = math.max(
      images.hard > 0 ? images.hard + horizontalExtra : 0.0,
      minWidthPx == null || minWidthPx <= 0
          ? 0.0
          : boxSizing
          ? minWidthPx + collapsedInsets.horizontal
          : minWidthPx + horizontalExtra,
    );
    final width = style.width;
    double? fixedWidth;
    double? percentWidth;
    if (width != null && !width.isAuto) {
      if (width.unit == CssLengthUnit.percent) {
        if (width.value > 0) percentWidth = width.value;
      } else {
        final px = _px(width, style);
        if (px != null) {
          fixedWidth = math.max(
            0.0,
            boxSizing ? px + collapsedInsets.horizontal : px + horizontalExtra,
          );
        }
      }
    }
    return CssTableCell(
      row: placed.row,
      column: placed.column,
      rowSpan: placed.rowSpan,
      columnSpan: placed.columnSpan,
      fixedWidth: fixedWidth,
      percentWidth: percentWidth,
      minWidth: minWidth > 0 ? minWidth : null,
      softMinWidth: images.soft > 0 ? images.soft + horizontalExtra : null,
      maxWidth: maxWidthPx == null
          ? null
          : boxSizing
          ? maxWidthPx + collapsedInsets.horizontal
          : maxWidthPx + horizontalExtra,
      fillsColumn: images.fills,
      fixedIsMinimum: fixedIsMinimum(facts),
      verticalAlign: verticalAlign,
      header: header,
      contentBottomInset:
          math.max(0.0, padding.bottom) +
          side(borders?.bottom) +
          collapsedInsets.bottom,
      // A copy of the table keeps each cell's text together, as a browser
      // copies it in document order, instead of interleaving the lines of
      // the cells side by side.
      child: HtmlSelectionStructure(child: decorated),
    );
  }

  /// What the images of a cell need from its column, beyond what their
  /// render boxes report (an image box reports no minimum width so a
  /// responsive image can shrink): the widest image with a fixed px size and
  /// no percentage width or `max-width` (browsers never shrink those below
  /// their size) as a [hard] minimum when it is icon-sized and a [soft] one
  /// (given up before the table overflows) when larger, and whether an image
  /// is sized as a percentage of the cell (it asks for all the width it can
  /// get, like a large image would).
  ///
  /// Nested tables are not entered: they report their own sizes. Each
  /// element is visited for its nearest cell only, so nested tables stay
  /// linear.
  ({double hard, double soft, bool fills}) _imageSizing(
    dom.Element cell,
    HtmlRenderContext cellCtx,
  ) {
    final facts = session.facts;
    if (!facts.of(cell, cellCtx.style).hasImage) {
      return (hard: 0, soft: 0, fills: false);
    }
    var hard = 0.0;
    var soft = 0.0;
    var fills = false;
    final stack = <(dom.Element, HtmlStyle)>[(cell, cellCtx.childInherited)];
    while (stack.isNotEmpty) {
      final (parent, inherited) = stack.removeLast();
      for (final child in parent.children) {
        final style = session.resolver.resolve(child, inherited);
        if (style.display == CssDisplay.none) continue;
        final tag = (child.localName ?? '').toLowerCase();
        if (tag == 'img') {
          final width = style.width;
          final maxWidth = style.maxWidth;
          if (width?.unit == CssLengthUnit.percent) {
            if (width!.value > 0) fills = true;
            continue;
          }
          if (maxWidth?.unit == CssLengthUnit.percent) continue;
          var px =
              _px(width, style) ??
              double.tryParse(child.attributes['width']?.trim() ?? '') ??
              _px(maxWidth, style);
          if (px == null || px <= 0) continue;
          final cap = _px(maxWidth, style);
          if (cap != null && cap < px) px = cap;
          final margin = style.margin?.resolve(
            fontSize: style.resolvedFontSize,
            rootFontSize: _rootFontSize,
          );
          px +=
              math.max(0.0, margin?.left ?? 0) +
              math.max(0.0, margin?.right ?? 0);
          if (px <= _iconSize) {
            if (px > hard) hard = px;
          } else if (px > soft) {
            soft = px;
          }
          continue;
        }
        if (tag == 'table' || style.display == CssDisplay.table) continue;
        if (!facts.of(child, style).hasImage) continue;
        stack.add((child, style.inheritedOnly()));
      }
    }
    return (hard: hard, soft: soft, fills: fills);
  }

  static CssEdges _edges(EdgeInsets insets) => CssEdges(
    top: CssLength(insets.top, CssLengthUnit.px),
    right: CssLength(insets.right, CssLengthUnit.px),
    bottom: CssLength(insets.bottom, CssLengthUnit.px),
    left: CssLength(insets.left, CssLengthUnit.px),
  );

  Widget _anonymousContent(_TableCell cell) {
    final inherited = cell.ctx.childInherited;
    List<HtmlBuildResult> build() =>
        session.walk.buildNodes(cell.nodes, inherited);
    final results = session.canNestBox ? session.nestBox(build) : build();
    return session.blocks.flow(results, inherited);
  }

  Widget _cellContentOf(_TableCell cell, HtmlRenderContext ctx) {
    final element = cell.element;
    if (element == null) return cell.override ?? _anonymousContent(cell);
    // A cell is one box level deeper than its table.
    return session.canNestBox
        ? session.nestBox(() => cellContent(element, ctx))
        : cellContent(element, ctx);
  }

  /// A cell's content: a host handler's override, or its children flowed
  /// as blocks. With [shrinkWrap] the content is as wide as its widest line
  /// (an inline-block cell).
  Widget cellContent(
    dom.Element cell,
    HtmlRenderContext cellCtx, {
    bool shrinkWrap = false,
  }) {
    final custom = session.walk.buildCustomElement(cell, cellCtx);
    if (custom != null) {
      final content = session.blocks.flow(custom, cellCtx.style);
      return shrinkWrap ? IntrinsicWidth(child: content) : content;
    }
    if (cellCtx.style.overflowHidden == true &&
        cellCtx.style.textOverflow == 'ellipsis') {
      final meaningful = cell.nodes
          .where(
            (n) =>
                n is! dom.Comment && !(n is dom.Text && n.text.trim().isEmpty),
          )
          .toList();
      if (meaningful.length == 1 && meaningful.single is dom.Element) {
        final child = meaningful.single as dom.Element;
        final childCtx = session.contexts.contextFor(
          child,
          cellCtx.childInherited,
        );
        if (child.localName == 'span' &&
            !session.walk.hasCustomHandlerFor(child) &&
            childCtx.style.display == CssDisplay.inline &&
            childCtx.style.preventsWrapping) {
          // Keep the inline text in this paragraph so ellipsis can remove
          // glyphs, rather than treating the entire nowrap span as one
          // atomic widget.
          final content = session.blocks.flow(
            session.walk.buildChildNodes(child, childCtx.childInherited),
            childCtx.style.merge(
              const HtmlStyle(overflowHidden: true, textOverflow: 'ellipsis'),
            ),
          );
          return shrinkWrap ? IntrinsicWidth(child: content) : content;
        }
      }
    }
    final results = session.walk.buildChildNodes(
      cell,
      cellCtx.childInherited,
      parentStyle: cellCtx.style,
    );
    final inline = shrinkWrap && results.every((r) => r is InlineResult);
    final content = session.blocks.flow(
      results,
      cellCtx.style,
      textWidthBasis: inline
          ? TextWidthBasis.longestLine
          : TextWidthBasis.parent,
    );
    if (!shrinkWrap || inline) return content;
    return IntrinsicWidth(child: content);
  }

  /// With `HtmlLinkHitArea.buttonCells`, makes a cell tappable across its
  /// whole padded area when its sole content is a single `<a href>` link:
  /// an email "button" or social icon, where the visual box (the cell's
  /// background, padding and radius) is what the user aims at, but the link
  /// itself only wraps a small label. This is not browser behaviour (Chrome
  /// hits the cell in its padding), so the default
  /// `HtmlLinkHitArea.borderBox` leaves cells alone.
  Widget wrapCellLink(Widget child, dom.Element cell, HtmlRenderContext ctx) {
    if (ctx.config.linkHitArea != HtmlLinkHitArea.buttonCells ||
        !HtmlLinkTarget.hasHandlers(ctx.config) ||
        ctx.style.visibilityHidden == true ||
        ctx.style.pointerEventsNone == true) {
      return child;
    }
    final facts = session.facts.of(cell, ctx.style);
    // A cell holding a table is a layout container, not a button; skipping
    // it keeps this scan from walking nested tables at every level.
    if (!facts.hasLink || facts.hasTable) return child;
    final links = [
      for (final a in cell.getElementsByTagName('a'))
        if ((a.attributes['href'] ?? '').trim().isNotEmpty) a,
    ];
    if (links.length != 1) return child;
    final link = links.first;
    for (
      dom.Element? node = link;
      node != null && node != cell;
      node = node.parent
    ) {
      final style = session.owner.contextForDescendant(node, ctx).style;
      if (style.display == CssDisplay.none ||
          style.visibilityHidden == true ||
          style.pointerEventsNone == true) {
        return child;
      }
    }
    // All of the cell's text must live inside that link (an image-only icon
    // has none; a text button's label matches); otherwise the cell mixes
    // the link with other content and the whole box shouldn't navigate.
    if (cell.text.trim() != link.text.trim()) return child;
    final target = _cellLinkTarget(
      ctx.config,
      session.linkScope,
      link.attributes['href']!,
      link.text,
      attributesOf(link),
      session.documentOrder(link).position(link),
      HtmlAria.of(link).name(session.documentOrder(link)),
    );
    if (target == null) return child;
    return HtmlLinkBox(
      target: target,
      behavior: HitTestBehavior.opaque,
      child: child,
    );
  }

  /// The target of a button cell's link. Static, so the description
  /// closure captures only the link's own data.
  static HtmlLinkTarget? _cellLinkTarget(
    HtmlRenderConfig config,
    HtmlLinkScope scope,
    String href,
    String text,
    Map<String, String> attributes,
    HtmlDocumentPosition? order,
    String? ariaName,
  ) {
    final info = scope.describe(href, text: text, attributes: attributes);
    return HtmlLinkTarget.maybeCreate(
      config,
      () => info,
      order: order,
      semantics: htmlLinkName(info, ariaName: ariaName),
    );
  }

  // --- Collapsed borders ---

  CssCollapsedBorderGrid _collapsedBorders(
    dom.Element table,
    HtmlRenderContext ctx,
    _TableModel model,
    List<_TableRow> rows,
    List<_PlacedCell> slots,
    int columns, {
    required bool rtl,
    required String rules,
    required bool legacyBorder,
    required Color legacyBorderColor,
  }) {
    CssCollapsedBorder? border(CssBorderSide? side) {
      if (side == null) return null;
      return CssCollapsedBorder(
        width: side.width.isFinite ? side.width : 0,
        color: side.color,
        style: side.style == CssBorderStyle.doubleLine
            ? 'double'
            : side.style.name,
      );
    }

    CssCollapsedSides sides(CssBorders? borders) => borders == null
        ? CssCollapsedSides.none
        : CssCollapsedSides(
            top: border(borders.top),
            right: border(borders.right),
            bottom: border(borders.bottom),
            left: border(borders.left),
          );
    final rule = CssCollapsedBorder(width: 1, color: legacyBorderColor);
    CssCollapsedSides ruleSides() => switch (rules) {
      'all' => CssCollapsedSides(
        top: rule,
        right: rule,
        bottom: rule,
        left: rule,
      ),
      'rows' => CssCollapsedSides(top: rule, bottom: rule),
      'cols' => CssCollapsedSides(left: rule, right: rule),
      _ =>
        legacyBorder && rules.isEmpty
            ? CssCollapsedSides(
                top: rule,
                right: rule,
                bottom: rule,
                left: rule,
              )
            : CssCollapsedSides.none,
    };
    final defaultCell = ruleSides();
    final cells = <CssCollapsedCell>[
      for (final placed in slots)
        (
          row: placed.row,
          column: rtl
              ? columns - placed.column - placed.columnSpan
              : placed.column,
          rows: placed.rowSpan,
          columns: placed.columnSpan,
          sides: placed.cell.element == null
              ? CssCollapsedSides.none
              : placed.cell.ctx.style.borders != null
              ? sides(placed.cell.ctx.style.borders)
              : defaultCell,
        ),
    ];
    final groups = <CssCollapsedBand>[];
    for (var start = 0; start < rows.length;) {
      var end = start + 1;
      while (end < rows.length &&
          identical(rows[end].group, rows[start].group)) {
        end++;
      }
      final group = rows[start].group;
      var groupSides = group is HtmlRenderContext
          ? sides(group.style.borders)
          : CssCollapsedSides.none;
      if (rules == 'groups') {
        groupSides = CssCollapsedSides(
          top: groupSides.top ?? rule,
          bottom: groupSides.bottom ?? rule,
          left: groupSides.left,
          right: groupSides.right,
        );
      }
      groups.add((start: start, end: end, sides: groupSides));
      start = end;
    }
    var tableSides = sides(ctx.style.borders);
    final frame = model.html
        ? (table.attributes['frame'] ?? '').trim().toLowerCase()
        : '';
    if (frame.isNotEmpty) {
      final top = tableSides.top, right = tableSides.right;
      final bottom = tableSides.bottom, left = tableSides.left;
      const hidden = CssCollapsedBorder(
        width: 0,
        color: Color(0x00000000),
        style: 'hidden',
      );
      bool keeps(String side) => switch (frame) {
        'void' => false,
        'above' => side == 'top',
        'below' => side == 'bottom',
        'hsides' => side == 'top' || side == 'bottom',
        'lhs' => side == 'left',
        'rhs' => side == 'right',
        'vsides' => side == 'left' || side == 'right',
        _ => true,
      };
      tableSides = CssCollapsedSides(
        top: keeps('top') ? top : hidden,
        right: keeps('right') ? right : hidden,
        bottom: keeps('bottom') ? bottom : hidden,
        left: keeps('left') ? left : hidden,
      );
    }
    final columnSides = [
      for (var v = 0; v < columns; v++)
        () {
          final logical = rtl ? columns - 1 - v : v;
          return logical < model.columnStyles.length
              ? sides(model.columnStyles[logical].borders)
              : null;
        }(),
    ];
    return resolveCssCollapsedBorders(
      rows: rows.length,
      columns: columns,
      cells: cells,
      rowBorders: [
        for (final row in rows)
          row.element == null ? null : sides(row.ctx.style.borders),
      ],
      columnBorders: columnSides,
      rowGroups: groups,
      table: tableSides,
      rtl: rtl,
    );
  }
}

enum _GroupKind { header, body, footer }

class _TableModel {
  _TableModel({required this.html});

  final bool html;
  final captions = <dom.Element>[];
  final columnHints = <CssTableColumnHint>[];
  final columnStyles = <HtmlStyle>[];
  final headers = <_TableRow>[];
  final bodies = <_TableRow>[];
  final footers = <_TableRow>[];
  bool _headerClaimed = false;
  bool _footerClaimed = false;

  /// The first header group renders first and the first footer group last;
  /// later ones are ordinary row groups.
  _GroupKind claim(_GroupKind kind) {
    switch (kind) {
      case _GroupKind.header:
        if (_headerClaimed) return _GroupKind.body;
        _headerClaimed = true;
      case _GroupKind.footer:
        if (_footerClaimed) return _GroupKind.body;
        _footerClaimed = true;
      case _GroupKind.body:
        break;
    }
    return kind;
  }

  void add(_TableRow row) => switch (row.kind) {
    _GroupKind.header => headers.add(row),
    _GroupKind.footer => footers.add(row),
    _GroupKind.body => bodies.add(row),
  };
}

class _TableRow {
  _TableRow(this.ctx, {required this.group, required this.kind, this.element});

  /// The row's context; for an anonymous row, its parent's.
  final HtmlRenderContext ctx;

  /// The row element; null for an anonymous row.
  final dom.Element? element;

  /// What identifies the row's group: the row group's context, or the
  /// table model for rows directly in the table.
  final Object? group;

  final _GroupKind kind;
  final cells = <_TableCell>[];
  late final bool onlyHeaderCells = cells.every(
    (entry) => entry.element?.localName == 'th',
  );
  int groupEnd = 0;

  /// Whether an anonymous cell of the row holds a cell a stylesheet made a
  /// block-level box (`display:block`, `table`, `flex`).
  bool blockCells = false;
}

class _TableCell {
  _TableCell.element(dom.Element this.element, this.ctx)
    : nodes = const [],
      override = null;

  _TableCell.anonymous(this.nodes, this.ctx) : element = null, override = null;

  _TableCell.override(Widget this.override, this.ctx)
    : element = null,
      nodes = const [];

  final dom.Element? element;
  final List<dom.Node> nodes;
  final Widget? override;
  final HtmlRenderContext ctx;

  bool get spansAllColumns => override != null;

  late final int columnSpan = element == null
      ? 1
      : (int.tryParse(element!.attributes['colspan']?.trim() ?? '') ?? 1).clamp(
          1,
          cssTableMaxColumns,
        );

  late final int rowSpan = element == null
      ? 1
      : (int.tryParse(element!.attributes['rowspan']?.trim() ?? '') ?? 1).clamp(
          0,
          65534,
        );
}

class _PlacedCell {
  _PlacedCell(
    this.cell,
    this.tableRow, {
    required this.row,
    required this.column,
    required this.rowSpan,
    required this.columnSpan,
  });

  final _TableCell cell;
  final _TableRow tableRow;
  final int row;
  final int column;
  final int rowSpan;
  final int columnSpan;
}

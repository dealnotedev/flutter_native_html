import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../../parsing/html_table_attributes.dart';
import '../builder/css_table_layout.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/css_table/column_widths.dart';
import '../layout/dry_baseline.dart';
import '../layout/float_flow.dart';
import '../layout/layout_nesting.dart';
import '../layout/vertical_align_box.dart';

/// Renders tables.
///
/// `<table>` elements are laid out by the CSS table engine
/// ([CssTableLayout], `RenderCssTable`): column widths by the CSS 2.1
/// automatic table layout algorithm (or `table-layout:fixed`), rows by their
/// tallest cells, `rowspan`/`colspan`, `border-spacing`, collapsed borders,
/// `vertical-align`, right-to-left columns, `<thead>` first and `<tfoot>`
/// last, and captions. Row groups, rows and cells are classified by their
/// computed `display`, so cells a responsive stylesheet turns into blocks or
/// inline-blocks stack or wrap in an anonymous cell, as in browsers.
///
/// Tables also take part in email layout idioms around the grid:
/// `align="left|right"` (and CSS `float`) tables flow as floats, inline
/// tables flow in their line, and content a table cannot place in its grid
/// is shown before it.
class TableHandler extends HtmlElementHandler {
  const TableHandler();

  @override
  Set<String> get tags => const {
    'table',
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

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final tag = (element.localName ?? '').toLowerCase();
    final builder = context.builder;
    // Past the layout or box nesting budget a table is plain block flow:
    // its rows and cells stack, and every node in it (stray text included)
    // renders, at linear cost.
    final nestingAvailable =
        canNestLayout(builder, context.config.maxLayoutNesting) &&
        builder.canNestBox;
    switch (tag) {
      case 'table':
        if (!nestingAvailable) return [_buildFlattened(element, context, tag)];
        // The table box is one box level; its cells are one more.
        return nestLayout(
          builder,
          () => builder.nestBox(() => _buildTableElement(element, context)),
        );
      case 'tr':
        if (context.style.display != CssDisplay.tableRow) {
          return _tables(context).session.walk.buildGeneric(element, context);
        }
        if (!nestingAvailable) return [_buildFlattened(element, context, tag)];
        // A row outside a table forms an anonymous table of one row.
        return [
          BlockResult(
            _tables(context).buildAnonymousCssTable(element, context),
          ),
        ];
      case 'td' || 'th':
        return _buildLooseCell(element, context, nestingAvailable);
      case 'caption':
        return [
          BlockResult(
            context.decorate(context.flow(context.buildChildren(element))),
          ),
        ];
      case 'colgroup' || 'col':
        return const [];
      default:
        // thead/tbody/tfoot outside a table: their rows render in turn.
        if (context.style.display != CssDisplay.tableRowGroup) {
          return _tables(context).session.walk.buildGeneric(element, context);
        }
        return context.buildChildren(element);
    }
  }

  static CssTableLayout _tables(HtmlRenderContext context) =>
      context.builder.session.cssTables;

  /// A cell built outside a table grid: a cell a stylesheet made a block or
  /// inline-block (inside an anonymous table cell), or a cell built on its
  /// own. It keeps its table's `cellpadding`.
  List<HtmlBuildResult> _buildLooseCell(
    dom.Element element,
    HtmlRenderContext context,
    bool nestingAvailable,
  ) {
    final style = context.style;
    final padded = style.padding == null
        ? context.builder.session.contexts.withStyle(
            element,
            style.merge(
              HtmlStyle(padding: _edges(_cellPaddingFor(_tableOf(element)))),
            ),
          )
        : context;
    final tables = _tables(context);
    switch (style.display) {
      case CssDisplay.inlineBlock:
        return tables.session.inline.buildInlineBlock(element, padded);
      case CssDisplay.inline:
        return tables.session.inline.buildInlineElement(element, context);
      case CssDisplay.block || CssDisplay.listItem || CssDisplay.flex:
        return tables.session.walk.buildGeneric(element, padded);
      default:
        if (!nestingAvailable) return [_buildFlattened(element, context, 'td')];
        return [
          BlockResult(
            tables.wrapCellLink(
              context.builder.decorate(
                tables.cellContent(element, padded),
                padded.style,
              ),
              element,
              padded,
            ),
          ),
        ];
    }
  }

  static dom.Element? _tableOf(dom.Element element) {
    var table = element.parent;
    while (table != null && table.localName != 'table') {
      table = table.parent;
    }
    return table;
  }

  /// Renders a table element without table layout: a table or row becomes a
  /// block of its children, a cell a block with the cell's box (padding,
  /// background, borders) but without its column width.
  BlockResult _buildFlattened(
    dom.Element element,
    HtmlRenderContext context,
    String tag,
  ) {
    final style = context.style;
    if (tag == 'td' || tag == 'th') {
      return BlockResult(
        context.builder.decorate(
          context.flow(context.buildChildren(element)),
          HtmlStyle(
            padding:
                style.padding ?? _edges(_cellPaddingFor(_tableOf(element))),
            backgroundColor: style.visibilityHidden == true
                ? null
                : style.backgroundColor,
            borders: style.borders,
          ),
        ),
      );
    }
    final content = context.builder.flow(context.buildChildren(element), style);
    final box = tag == 'table'
        ? _tables(context)
              .tableBoxStyle(style, includeBorders: true)
              // Without the table engine the box caps the width itself.
              .merge(HtmlStyle(maxWidth: style.maxWidth))
        : HtmlStyle(
            backgroundColor: style.visibilityHidden == true
                ? null
                : style.backgroundColor,
          );
    return BlockResult(context.builder.decorate(content, box));
  }

  List<HtmlBuildResult> _buildTableElement(
    dom.Element element,
    HtmlRenderContext tableContext,
  ) {
    final context = _withFrame(element, tableContext);
    final style = context.style;
    // An inline-level table (`display:inline-table`/`inline-block`) flows
    // in line with its siblings, e.g. a row of social-icon tables. A
    // `width:100%` inline-block table is meant to fill its container (a
    // full-width divider rule), so it stays block-level.
    final w = style.width;
    final fillsWidth =
        w != null && w.unit == CssLengthUnit.percent && w.value >= 100;
    final align = (element.attributes['align'] ?? '').toLowerCase();
    final legacyAlignSide = align == 'left' || align == 'right' ? align : null;
    final legacyPercentColumn =
        w != null &&
        w.unit == CssLengthUnit.percent &&
        w.value > 0 &&
        w.value < 100 &&
        legacyAlignSide != null;
    // Responsive email CSS commonly leaves float:left/right in place but
    // switches `.es-left/.es-right` to width:100%!important. The table then
    // is no longer a column: it renders as a block so consecutive tables
    // stack.
    final cssFloating = style.float != null && !fillsWidth;
    // `<table align="left|right">` floats (HTML rendering rules), unless a
    // responsive override made it full width.
    final legacyAlignFloating = legacyAlignSide != null && !fillsWidth;
    final floatSide = cssFloating
        ? style.float
        : legacyAlignFloating
        ? legacyAlignSide
        : null;
    final inline =
        !fillsWidth &&
        (style.display == CssDisplay.inlineBlock ||
            style.display == CssDisplay.inline);
    // Content a table cannot place in its grid (text or elements that are
    // direct children of the table, a row group or a row, which parser
    // depth hoisting can create) is shown before the table, as an HTML
    // parser foster-parents it, instead of being dropped.
    final stray = _strayNodes(element, context);
    final fostered = stray.isEmpty
        ? const <HtmlBuildResult>[]
        : context.builder.buildNodes(stray, context.childInherited);
    final tables = _tables(context);
    final grid = tables.buildTableGrid(
      element,
      context,
      html: true,
      // A percentage column float already allots the table its share.
      width: legacyPercentColumn ? const CssTableWidth.percent(100) : null,
      shrinkToFit: inline || floatSide != null,
      percentHeightPx: _structuralPercentHeight(element, context),
    );
    final box = tables.tableBoxStyle(style, includeBorders: !grid.collapsed);
    if (floatSide != null) {
      return [
        ...fostered,
        ColumnResult(
          // The float row gives the table a column; a narrower table sits
          // at the column's side of its float.
          FillWidth(
            child: Align(
              alignment: floatSide == 'right'
                  ? Alignment.topRight
                  : Alignment.topLeft,
              heightFactor: 1,
              child: context.builder.decorate(grid.widget, box),
            ),
          ),
          legacyPercentColumn ? w.value : _floatColumnPercent(element, context),
          float: floatSide,
          floatWidth: legacyPercentColumn
              ? null
              : _floatPreferredWidth(element, context),
          // Without a width of its own the float takes its content's width
          // (shrink-to-fit); the percentage only places it in a row.
          percentIsEstimate:
              !legacyPercentColumn &&
              (w == null || w.unit != CssLengthUnit.percent),
        ),
      ];
    }
    if (inline) {
      return [
        ...fostered,
        InlineResult(
          WidgetSpan(
            alignment: style.resolvedFontSize <= 0
                ? PlaceholderAlignment.bottom
                : PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: CssInlineBaseline(
              child: context.builder.decorate(grid.widget, box),
            ),
          ),
        ),
      ];
    }
    // A table in normal block flow reports its vertical margins for the
    // block flow to collapse instead of drawing them.
    final collapsible = context.decorateBlock(grid.widget, box: box);
    // A table does not overlap floats: beside one only when it fits.
    final positioned = avoidingFloats(
      _position(collapsible.box, element, context),
      style,
      context.config.baseFontSize,
    );
    return [
      ...fostered,
      BlockResult.collapsible(positioned, margins: collapsible.margins),
    ];
  }

  /// The table's context with the sides its `frame` attribute leaves out
  /// removed from its border (`frame="hsides"` keeps the top and bottom,
  /// `"void"` none; HTML rendering rules).
  static HtmlRenderContext _withFrame(
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final frame = (element.attributes['frame'] ?? '').trim().toLowerCase();
    final borders = context.style.borders;
    if (frame.isEmpty || borders == null) return context;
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
    const none = CssBorderSide(
      width: 0,
      color: Color(0x00000000),
      style: CssBorderStyle.none,
    );
    return context.builder.session.contexts.create(
      element,
      style: context.style.merge(
        HtmlStyle(
          borders: CssBorders(
            top: keeps('top') ? borders.top : none,
            right: keeps('right') ? borders.right : none,
            bottom: keeps('bottom') ? borders.bottom : none,
            left: keeps('left') ? borders.left : none,
          ),
        ),
      ),
      childInherited: context.childInherited,
    );
  }

  /// Places a table that is narrower than its container, as browsers do:
  /// by its `align="center"` or auto margins, else by the HTML `align` of its
  /// parent cell or block (`<td align="center">`, `<div align="right">`:
  /// `text-align:-webkit-center` in browsers, which also moves block
  /// children), else at the start of the line in the table's direction. CSS
  /// `text-align` aligns the table's inline content, not the table.
  Widget _position(
    Widget table,
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final style = context.style;
    final parent = element.parent;
    final parentAlign = _containerAlign(parent, context);
    final tableAlign = (element.attributes['align'] ?? '').toLowerCase();
    bool isCenter(String align) => align == 'center' || align == 'middle';
    final blockAlign = style.blockAlign;
    final tables = _tables(context);
    // Auto margins place the table whatever its container's alignment
    // (Chrome applies `-webkit-center` and friends only to a child without
    // auto margins).
    final autoMargins = CssTableLayout.autoMarginAlignment(style);
    final AlignmentGeometry alignment;
    if (tableAlign == 'right') {
      alignment = Alignment.topRight;
    } else if (tableAlign == 'left') {
      alignment = Alignment.topLeft;
    } else if (isCenter(tableAlign)) {
      alignment = Alignment.topCenter;
    } else if (autoMargins != null) {
      alignment = autoMargins;
    } else if (isCenter(parentAlign) || blockAlign == TextAlign.center) {
      alignment = Alignment.topCenter;
    } else if (parentAlign == 'right' || blockAlign == TextAlign.right) {
      alignment = Alignment.topRight;
    } else if (parentAlign == 'left' || blockAlign == TextAlign.left) {
      alignment = Alignment.topLeft;
    } else if (_insideCenter(element)) {
      alignment = Alignment.topCenter;
    } else {
      // The start of the line in its container's direction.
      alignment =
          tables.containerDirectionOf(element, style) == TextDirection.rtl
          ? Alignment.topRight
          : Alignment.topLeft;
    }
    // In block flow the box is as wide as its container and positions the
    // table in it. Offered a loose width (inside an auto-width inline-block,
    // which shrinks to fit its content) it is as wide as the table.
    return Align(
      alignment: alignment,
      widthFactor: 1,
      heightFactor: 1,
      child: table,
    );
  }

  /// Whether the nearest block-level ancestor that aligns its content is a
  /// `<center>` (`text-align:-webkit-center`), looking no further than the
  /// enclosing table cell.
  /// The legacy `align` that positions a table in [parent]: the
  /// parent's own `align`, or for a cell without one (and without an
  /// author `text-align`), its row's or row group's: Chrome maps `align`
  /// on `tr`, `tbody`, `thead` and `tfoot` to `text-align:
  /// -webkit-center` (and `-webkit-left`/`-webkit-right`), which the cells
  /// inherit and which places their child tables.
  ///
  /// The alignment inherits like `text-align`: through block wrappers
  /// without an `align` or author `text-align` of their own (`<td
  /// align="center"><div><table width="300">` centres the table).
  static String _containerAlign(
    dom.Element? parent,
    HtmlRenderContext context,
  ) {
    for (var node = parent; node != null; node = node.parent) {
      final own = node.attributes['align'];
      if (own != null) return own.trim().toLowerCase();
      final tag = (node.localName ?? '').toLowerCase();
      if (const {'table', 'center', 'body', 'html'}.contains(tag)) return '';
      if (context.builder.computedDeclarationsFor(node)['text-align'] != null) {
        return '';
      }
      if (tag == 'td' || tag == 'th') return _rowAlign(node, context);
    }
    return '';
  }

  /// The `align` of the row or row group of [cell], a cell without an
  /// `align` or author `text-align` of its own.
  static String _rowAlign(dom.Element cell, HtmlRenderContext context) {
    for (var node = cell.parent; node != null; node = node.parent) {
      final name = (node.localName ?? '').toLowerCase();
      if (name == 'table') break;
      if (name != 'tr' &&
          name != 'tbody' &&
          name != 'thead' &&
          name != 'tfoot') {
        continue;
      }
      if (context.builder.computedDeclarationsFor(node)['text-align'] != null) {
        return '';
      }
      final align = node.attributes['align'];
      if (align != null) return align.trim().toLowerCase();
    }
    return '';
  }

  static bool _insideCenter(dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      final tag = node.localName;
      if (tag == 'center') return true;
      if (tag == 'td' || tag == 'th' || tag == 'table' || tag == 'body') {
        return false;
      }
      if (node.attributes.containsKey('align')) return false;
    }
    return false;
  }

  /// The px width a floated table asks for: its own width, else its first
  /// row's cells (a fixed width, or the sized images of an image-only cell).
  /// Null when a cell's width depends on text. Intrinsic measurement cannot
  /// stand in for this: the float row needs it before layout.
  double? _floatPreferredWidth(dom.Element table, HtmlRenderContext context) {
    double? absolute(CssLength? length, HtmlStyle style) {
      if (length == null ||
          length.isAuto ||
          length.unit == CssLengthUnit.percent) {
        return null;
      }
      return length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: context.config.baseFontSize,
      );
    }

    final own = absolute(context.style.width, context.style);
    if (own != null) return own > 0 ? own : null;
    final row = _firstRow(table, context);
    if (row == null) return null;
    var total = 0.0;
    for (final cell in _cellsOf(row.element, row.ctx)) {
      final cellStyle = cell.ctx.style;
      final extra = _horizontalBoxExtra(cellStyle, table, context);
      final fixed = absolute(cellStyle.width, cellStyle);
      if (fixed != null) {
        total += fixed + extra;
        continue;
      }
      final facts = context.builder.session.facts.of(cell.element, cellStyle);
      if (facts.hasVisibleText) return null;
      final images = cell.element.querySelectorAll('img');
      // A row of inline icons is as wide as its line, not its widest image.
      if (images.length > 1) return null;
      var widest = 0.0;
      for (final image in images) {
        final imageStyle = context.builder
            .contextForDescendant(image, cell.ctx)
            .style;
        final px =
            absolute(imageStyle.width, imageStyle) ??
            double.tryParse(image.attributes['width'] ?? '');
        if (px != null && px > widest) widest = px;
      }
      total += widest + extra;
    }
    return total > 0 ? total : null;
  }

  /// Width share for a floated email-layout table. Templates often pair
  /// unequal columns (e.g. 390px + 190px), so forcing every float to 50%
  /// makes the wider child overflow its half. Resolve the table's own width,
  /// or its first row's fixed cell widths, against the nearest ancestor
  /// with a definite width. Consecutive ColumnResults use these values as
  /// flex weights, preserving the authored ratio.
  double _floatColumnPercent(dom.Element table, HtmlRenderContext context) {
    double? absolute(CssLength? length, HtmlStyle style) {
      if (length == null ||
          length.isAuto ||
          length.unit == CssLengthUnit.percent) {
        return null;
      }
      return length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: context.config.baseFontSize,
      );
    }

    var own = absolute(context.style.width, context.style);
    if (own == null) {
      final row = _firstRow(table, context);
      if (row != null) {
        var total = 0.0;
        var foundFixedCell = false;
        for (final cell in _cellsOf(row.element, row.ctx)) {
          final width = absolute(cell.ctx.style.width, cell.ctx.style);
          if (width != null) {
            total += width;
            foundFixedCell = true;
          }
        }
        if (foundFixedCell) own = total;
      }
    }
    if (own == null || own <= 0) return 50;

    double? basis;
    var innerInset = 0.0;
    for (final ancestorStyle in _ancestorStyles(table, context)) {
      final declared = absolute(ancestorStyle.width, ancestorStyle);
      if (declared != null) {
        basis = declared - innerInset;
        break;
      }
      final padding = ancestorStyle.padding;
      if (padding != null) {
        for (final edge in [padding.left, padding.right]) {
          final px = absolute(edge, ancestorStyle);
          if (px != null) innerInset += px;
        }
      }
    }
    basis ??= context.builder.availableWidth.isFinite
        ? context.builder.availableWidth
        : null;
    return basis == null || basis <= 0 ? 50 : own / basis * 100;
  }

  /// The computed styles of [element]'s ancestors, nearest first, each
  /// resolved with its own parent's inherited style (so `em` lengths use
  /// the right font size).
  List<HtmlStyle> _ancestorStyles(
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final chain = <dom.Element>[];
    for (var node = element.parent; node != null; node = node.parent) {
      chain.add(node);
    }
    if (chain.isEmpty) return const [];
    final session = context.builder.session;
    final resolver = session.resolver;
    var inherited = resolver.documentParentStyle(chain.last).inheritedOnly();
    final styles = <HtmlStyle>[];
    for (final ancestor in chain.reversed) {
      final style = resolver.resolve(ancestor, inherited);
      styles.add(style);
      inherited = style.inheritedOnly();
    }
    return styles.reversed.toList();
  }

  /// A table's `height` as a percentage of a definite ancestor height, for
  /// the one shape where browsers and mail clients agree on the basis: an
  /// empty one-cell table painted as a coloured bar or spacer. Other
  /// percentage heights resolve against the cell they are stretched to.
  double? _structuralPercentHeight(
    dom.Element table,
    HtmlRenderContext context,
  ) {
    final height = context.style.height;
    if (height == null || height.unit != CssLengthUnit.percent) return null;
    final row = _firstRow(table, context);
    if (row == null) return null;
    final cells = _cellsOf(row.element, row.ctx);
    if (cells.length != 1) return null;
    final cell = cells.single;
    final facts = context.builder.session.facts.of(
      cell.element,
      cell.ctx.style,
    );
    final rows = [
      for (final group in [table, ...table.children])
        for (final tr in group.children)
          if (tr.localName == 'tr') tr,
    ];
    if (rows.length != 1 ||
        cell.ctx.style.backgroundColor == null ||
        facts.hasVisibleText ||
        cell.element.children.isNotEmpty) {
      return null;
    }
    for (final style in _ancestorStyles(table, context)) {
      final ancestorHeight = style.height;
      if (ancestorHeight != null &&
          !ancestorHeight.isAuto &&
          ancestorHeight.unit != CssLengthUnit.percent) {
        final px = ancestorHeight.resolve(
          fontSize: style.resolvedFontSize,
          rootFontSize: context.config.baseFontSize,
        );
        return px == null ? null : px * height.value / 100;
      }
    }
    return null;
  }

  ({dom.Element element, HtmlRenderContext ctx})? _firstRow(
    dom.Element table,
    HtmlRenderContext context,
  ) {
    final contexts = context.builder.session.contexts;
    for (final child in table.children) {
      final childCtx = contexts.contextFor(child, context.childInherited);
      if (childCtx.style.display == CssDisplay.none) continue;
      if (child.localName == 'tr') return (element: child, ctx: childCtx);
      if (const {'thead', 'tbody', 'tfoot'}.contains(child.localName)) {
        for (final tr in child.children) {
          if (tr.localName != 'tr') continue;
          final rowCtx = contexts.contextFor(tr, childCtx.childInherited);
          if (rowCtx.style.display == CssDisplay.none) continue;
          return (element: tr, ctx: rowCtx);
        }
      }
    }
    return null;
  }

  List<({dom.Element element, HtmlRenderContext ctx})> _cellsOf(
    dom.Element tr,
    HtmlRenderContext rowCtx,
  ) {
    final contexts = rowCtx.builder.session.contexts;
    return [
      for (final node in tr.children)
        if (node.localName == 'td' || node.localName == 'th')
          (
            element: node,
            ctx: contexts.contextFor(node, rowCtx.childInherited),
          ),
    ].where((cell) => cell.ctx.style.display != CssDisplay.none).toList();
  }

  /// What a cell adds around its content-box `width`: its padding (or,
  /// without CSS padding, the table's `cellpadding`, 1px by default) and
  /// its side borders.
  double _horizontalBoxExtra(
    HtmlStyle style,
    dom.Element table,
    HtmlRenderContext context,
  ) {
    if (style.boxSizing == CssBoxSizing.borderBox) return 0;
    double border(CssBorderSide? side) =>
        side == null ||
            !side.width.isFinite ||
            side.width <= 0 ||
            side.style.isNone
        ? 0
        : side.width;
    final borders = border(style.borders?.left) + border(style.borders?.right);
    final padding = style.padding;
    if (padding == null) {
      return _cellPaddingFor(table).horizontal + borders;
    }
    double resolve(CssLength? l) =>
        l?.resolve(
          fontSize: style.resolvedFontSize,
          rootFontSize: context.config.baseFontSize,
        ) ??
        0;
    return resolve(padding.left) + resolve(padding.right) + borders;
  }

  /// Text and elements directly inside [table], its row groups or its rows
  /// that are not part of the table structure. An HTML parser never leaves
  /// such content there, but a DOM edited afterwards can (for example the
  /// parser's depth limit hoists deeply nested content up as siblings).
  /// Whitespace, empty elements and hidden row groups/rows are skipped.
  List<dom.Node> _strayNodes(dom.Element table, HtmlRenderContext context) {
    final session = context.builder.session;
    final stray = <dom.Node>[];
    void visit(
      dom.Element parent,
      HtmlRenderContext parentCtx, {
      required bool row,
    }) {
      for (final node in parent.nodes) {
        if (node is dom.Text) {
          if (node.text.trim().isNotEmpty) stray.add(node);
          continue;
        }
        if (node is! dom.Element) continue;
        final tag = (node.localName ?? '').toLowerCase();
        if (tag == 'td' || tag == 'th') continue;
        if (!row &&
            (tag == 'tr' ||
                tag == 'thead' ||
                tag == 'tbody' ||
                tag == 'tfoot')) {
          final ctx = session.contexts.contextFor(
            node,
            parentCtx.childInherited,
          );
          if (ctx.style.display != CssDisplay.none) {
            visit(node, ctx, row: tag == 'tr');
          }
          continue;
        }
        if (!row && (tag == 'caption' || tag == 'colgroup' || tag == 'col')) {
          continue;
        }
        if (tag == 'script' || tag == 'style' || tag == 'template') continue;
        final ctx = session.contexts.contextFor(node, parentCtx.childInherited);
        final facts = session.facts.of(node, ctx.style);
        if (tag == 'img' || facts.hasVisibleText || facts.hasImage) {
          stray.add(node);
        }
      }
    }

    visit(table, context, row: false);
    return stray;
  }

  // Browsers default `td, th { padding: 1px }` when `cellpadding` is absent.
  static EdgeInsets _cellPaddingFor(dom.Element? table) =>
      EdgeInsets.all(parseHtmlCellPadding(table?.attributes['cellpadding']));

  static CssEdges _edges(EdgeInsets insets) => CssEdges(
    top: CssLength(insets.top, CssLengthUnit.px),
    right: CssLength(insets.right, CssLengthUnit.px),
    bottom: CssLength(insets.bottom, CssLengthUnit.px),
    left: CssLength(insets.left, CssLengthUnit.px),
  );
}

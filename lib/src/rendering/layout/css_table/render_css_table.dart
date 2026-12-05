import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../dry_baseline.dart';
import '../positioned_box.dart'
    show cssHitPositionedOutside, cssPaintLayerOf, cssPaintOrder;
import '../vertical_align_box.dart';
import 'collapsed_borders.dart';
import 'column_widths.dart';
import 'row_heights.dart';

/// How a table cell's content sits in the cell when the row is taller than
/// the content (CSS `vertical-align` on a table cell).
enum CssTableVerticalAlign {
  /// At the top of the cell.
  top,

  /// Centred (the default for table cells).
  middle,

  /// At the bottom of the cell.
  bottom,

  /// With its first baseline on the row's baseline, shared by every
  /// baseline-aligned cell of the row.
  baseline;

  /// The alignment for a CSS `vertical-align` (or HTML `valign`) value:
  /// `top`, `middle`, `bottom`; `baseline` and every other value
  /// (`sub`, `text-top`, lengths, ...) align on the baseline, as CSS 2.1
  /// specifies for table cells. Null keeps [fallback].
  static CssTableVerticalAlign parse(
    String? value, {
    CssTableVerticalAlign fallback = CssTableVerticalAlign.middle,
  }) => switch (value?.trim().toLowerCase()) {
    null || '' => fallback,
    'top' => top,
    'middle' || 'center' => middle,
    'bottom' => bottom,
    _ => baseline,
  };
}

/// How a [CssTable] presents itself to accessibility services.
class HtmlTableCellSemanticsTag extends SemanticsTag {
  HtmlTableCellSemanticsTag(this.row, this.column)
    : super('email table cell $row,$column');

  final int row;
  final int column;
}

enum CssTableSemantics {
  /// A layout table: no table structure; each cell's content keeps its own
  /// nodes in reading order.
  layout,

  /// A data table: table, row and cell (or column header) roles.
  data,
}

/// The parent data of a [CssTable] cell; see [CssTableCell].
class CssTableCellParentData extends ContainerBoxParentData<RenderBox> {
  /// The cell's first row.
  int row = 0;

  /// The cell's first (logical) column.
  int column = 0;

  /// How many rows the cell spans.
  int rowSpan = 1;

  /// How many columns the cell spans.
  int columnSpan = 1;

  /// The cell's specified border-box width in px.
  double? fixedWidth;

  /// The cell's specified width as a percentage of the table.
  double? percentWidth;

  /// The least border-box width the cell's content needs beyond what it
  /// reports itself: icon-sized images, which never shrink (their render
  /// boxes report no minimum so larger images can).
  double? minWidth;

  /// The border-box width the cell keeps while its table fits its
  /// container, beyond what its content reports: the width of larger
  /// fixed-size images, which give it up (shrinking) before the table
  /// overflows. See [CssTableCellWidth.softMinContent].
  double? softMinWidth;

  /// The cell's `max-width` in px (border-box), capping its min-content and
  /// max-content widths (the `text-overflow:ellipsis` cell idiom).
  double? maxWidth;

  /// Whether the cell's content asks for all the width it can get (an image
  /// sized as a percentage of the cell), like an image wider than any
  /// table.
  bool fillsColumn = false;

  /// Whether the cell's specified width counts as its minimum in the
  /// min-content width the table reports (a view that scales the whole
  /// message to fit measures the designed width this way); laid out, the
  /// cell may still narrow.
  bool fixedIsMinimum = false;

  /// How the cell's content is aligned vertically.
  CssTableVerticalAlign verticalAlign = CssTableVerticalAlign.middle;

  /// Whether the cell is a header cell (`<th>`) of a data table.
  bool header = false;

  /// How far the table moved a baseline-aligned cell's content down so its
  /// baseline meets the row's.
  double baselineShift = 0;

  /// The cell's bottom padding and border: a baseline-aligned cell without
  /// a line box has its baseline at the bottom of its content box, this far
  /// above its bottom edge (used by dry layout, which cannot see where the
  /// content ends).
  double contentBottomInset = 0;

  RenderCssTableCellContent? _content;

  @override
  String toString() =>
      '${super.toString()}; row=$row; column=$column'
      '${rowSpan > 1 ? '; rowSpan=$rowSpan' : ''}'
      '${columnSpan > 1 ? '; columnSpan=$columnSpan' : ''}'
      '; ${verticalAlign.name}';
}

/// Places a child of a [CssTable] in the grid and gives the table its
/// width hints.
class CssTableCell extends ParentDataWidget<CssTableCellParentData> {
  /// Creates a cell at [row] and [column] spanning [rowSpan] x
  /// [columnSpan].
  const CssTableCell({
    super.key,
    required this.row,
    required this.column,
    this.rowSpan = 1,
    this.columnSpan = 1,
    this.fixedWidth,
    this.percentWidth,
    this.minWidth,
    this.softMinWidth,
    this.maxWidth,
    this.fillsColumn = false,
    this.fixedIsMinimum = false,
    this.verticalAlign = CssTableVerticalAlign.middle,
    this.header = false,
    this.contentBottomInset = 0,
    required super.child,
  });

  /// The cell's first row.
  final int row;

  /// The cell's first logical column (columns run right to left in a
  /// right-to-left table).
  final int column;

  /// How many rows the cell spans.
  final int rowSpan;

  /// How many columns the cell spans.
  final int columnSpan;

  /// The cell's specified width in px, padding and borders included.
  final double? fixedWidth;

  /// The cell's specified width as a percentage of the table.
  final double? percentWidth;

  /// See [CssTableCellParentData.minWidth].
  final double? minWidth;

  /// See [CssTableCellParentData.softMinWidth].
  final double? softMinWidth;

  /// See [CssTableCellParentData.maxWidth].
  final double? maxWidth;

  /// See [CssTableCellParentData.fillsColumn].
  final bool fillsColumn;

  /// See [CssTableCellParentData.fixedIsMinimum].
  final bool fixedIsMinimum;

  /// How the cell's content is aligned vertically. The content must be
  /// wrapped in a [CssTableCellContent] with the same alignment.
  final CssTableVerticalAlign verticalAlign;

  /// Whether the cell is a column header (`<th>`) of a data table.
  final bool header;

  /// See [CssTableCellParentData.contentBottomInset].
  final double contentBottomInset;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as CssTableCellParentData;
    if (data.row == row &&
        data.column == column &&
        data.rowSpan == rowSpan &&
        data.columnSpan == columnSpan &&
        data.fixedWidth == fixedWidth &&
        data.percentWidth == percentWidth &&
        data.minWidth == minWidth &&
        data.softMinWidth == softMinWidth &&
        data.maxWidth == maxWidth &&
        data.fillsColumn == fillsColumn &&
        data.fixedIsMinimum == fixedIsMinimum &&
        data.verticalAlign == verticalAlign &&
        data.header == header &&
        data.contentBottomInset == contentBottomInset) {
      return;
    }
    data
      ..row = row
      ..column = column
      ..rowSpan = rowSpan
      ..columnSpan = columnSpan
      ..fixedWidth = fixedWidth
      ..percentWidth = percentWidth
      ..minWidth = minWidth
      ..softMinWidth = softMinWidth
      ..maxWidth = maxWidth
      ..fillsColumn = fillsColumn
      ..fixedIsMinimum = fixedIsMinimum
      ..verticalAlign = verticalAlign
      ..header = header
      ..contentBottomInset = contentBottomInset;
    final parent = renderObject.parent;
    if (parent is RenderObject) parent.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => CssTable;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('row', row))
      ..add(IntProperty('column', column))
      ..add(IntProperty('rowSpan', rowSpan, defaultValue: 1))
      ..add(IntProperty('columnSpan', columnSpan, defaultValue: 1))
      ..add(DoubleProperty('fixedWidth', fixedWidth, defaultValue: null))
      ..add(DoubleProperty('percentWidth', percentWidth, defaultValue: null))
      ..add(DoubleProperty('minWidth', minWidth, defaultValue: null))
      ..add(DoubleProperty('softMinWidth', softMinWidth, defaultValue: null))
      ..add(DoubleProperty('maxWidth', maxWidth, defaultValue: null))
      ..add(FlagProperty('fillsColumn', value: fillsColumn, ifTrue: 'fills'))
      ..add(EnumProperty('verticalAlign', verticalAlign))
      ..add(FlagProperty('header', value: header, ifTrue: 'header'));
  }
}

/// A CSS table grid: columns sized by the CSS 2.1 automatic (or fixed)
/// table layout algorithm, rows by their tallest cells, cells spanning rows
/// and columns, border spacing, collapsed borders and table semantics.
///
/// Every child must be a [CssTableCell]. The table's own box (padding,
/// borders, background, margins) is drawn around this widget; [width],
/// [minWidth], [maxWidth] and [height] are therefore the grid's, without
/// the table's padding and borders.
class CssTable extends MultiChildRenderObjectWidget {
  /// Creates a table of [rowCount] rows and [columnCount] columns.
  const CssTable({
    super.key,
    required this.rowCount,
    required this.columnCount,
    this.columnHints = const [],
    this.rowHeights = const [],
    this.width = CssTableWidth.auto,
    this.percentBasisExtra = 0,
    this.percentInset = 0,
    this.minWidth,
    this.minWidthPercent,
    this.maxWidth,
    this.height,
    this.heightPercent,
    this.horizontalSpacing = 0,
    this.verticalSpacing = 0,
    this.fixedLayout = false,
    this.textDirection = TextDirection.ltr,
    this.collapsedBorders,
    this.semantics = CssTableSemantics.layout,
    this.semanticsLabel,
    this.semanticsHint,
    this.measureCells = true,
    this.squeezeToFit = false,
    super.children,
  });

  /// The number of rows.
  final int rowCount;

  /// The number of columns.
  final int columnCount;

  /// The widths `<col>` elements ask for, by logical column.
  final List<CssTableColumnHint> columnHints;

  /// The heights rows ask for, by row.
  final List<CssTableRowHeight> rowHeights;

  /// The table's specified width. A table is never made wider than the
  /// width it is offered because of it (as if it had `max-width:100%`), but
  /// it is never narrower than its content's min-content width either.
  final CssTableWidth width;

  /// What a percentage [width] resolves against beyond the offered width:
  /// the table's horizontal margins, padding and borders.
  final double percentBasisExtra;

  /// What the table's padding and borders take from a percentage [width].
  final double percentInset;

  /// The grid's `min-width`, if any.
  final double? minWidth;

  /// The grid's `min-width` as a percentage of its containing block, if
  /// any (resolved like a percentage [width]).
  final double? minWidthPercent;

  /// The grid's `max-width`, if any.
  final double? maxWidth;

  /// The grid's specified height, distributed to the rows when they are
  /// shorter.
  final double? height;

  /// The grid's height as a percentage of the height it is offered, when
  /// that is bounded (a table filling a table cell it is stretched to);
  /// ignored otherwise.
  final double? heightPercent;

  /// The horizontal border spacing, also between the outer cells and the
  /// grid edge.
  final double horizontalSpacing;

  /// The vertical border spacing.
  final double verticalSpacing;

  /// Whether `table-layout:fixed` applies (only with a [width]).
  final bool fixedLayout;

  /// The direction columns run in.
  final TextDirection textDirection;

  /// The borders of a `border-collapse:collapse` table, drawn on the grid
  /// lines. Cells must leave half of each border's width as padding.
  final CssCollapsedBorderGrid? collapsedBorders;

  /// How the table presents itself to accessibility services.
  final CssTableSemantics semantics;
  final String? semanticsLabel;
  final String? semanticsHint;

  /// Whether a one-column table measures its cells' intrinsic widths to
  /// size itself. Without, the column fills the width the table is offered
  /// (an anonymous table around a run of inline content, which may hold
  /// widgets that cannot report intrinsic sizes), and the table reports
  /// that it wants all the width it can get as its max-content width. It
  /// still measures its cells for its min-content width.
  final bool measureCells;

  /// Whether columns narrow below their min-content widths (breaking words)
  /// when the table cannot fit otherwise, instead of overflowing. A table
  /// whose own width is wider than its container always does.
  final bool squeezeToFit;

  @override
  RenderCssTable createRenderObject(BuildContext context) => RenderCssTable(
    rowCount: rowCount,
    columnCount: columnCount,
    columnHints: columnHints,
    rowHeights: rowHeights,
    width: width,
    percentBasisExtra: percentBasisExtra,
    percentInset: percentInset,
    minWidth: minWidth,
    minWidthPercent: minWidthPercent,
    maxWidth: maxWidth,
    height: height,
    heightPercent: heightPercent,
    horizontalSpacing: horizontalSpacing,
    verticalSpacing: verticalSpacing,
    fixedLayout: fixedLayout,
    textDirection: textDirection,
    collapsedBorders: collapsedBorders,
    semantics: semantics,
    semanticsLabel: semanticsLabel,
    semanticsHint: semanticsHint,
    measureCells: measureCells,
    squeezeToFit: squeezeToFit,
  );

  @override
  void updateRenderObject(BuildContext context, RenderCssTable renderObject) {
    renderObject
      ..rowCount = rowCount
      ..columnCount = columnCount
      ..columnHints = columnHints
      ..rowHeights = rowHeights
      ..width = width
      ..percentBasisExtra = percentBasisExtra
      ..percentInset = percentInset
      ..minWidth = minWidth
      ..minWidthPercent = minWidthPercent
      ..maxWidth = maxWidth
      ..height = height
      ..heightPercent = heightPercent
      ..horizontalSpacing = horizontalSpacing
      ..verticalSpacing = verticalSpacing
      ..fixedLayout = fixedLayout
      ..textDirection = textDirection
      ..collapsedBorders = collapsedBorders
      ..semantics = semantics
      ..semanticsLabel = semanticsLabel
      ..semanticsHint = semanticsHint
      ..measureCells = measureCells
      ..squeezeToFit = squeezeToFit;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('rowCount', rowCount))
      ..add(IntProperty('columnCount', columnCount))
      ..add(DiagnosticsProperty<CssTableWidth>('width', width))
      ..add(DoubleProperty('height', height, defaultValue: null))
      ..add(DoubleProperty('horizontalSpacing', horizontalSpacing))
      ..add(DoubleProperty('verticalSpacing', verticalSpacing))
      ..add(FlagProperty('fixedLayout', value: fixedLayout, ifTrue: 'fixed'))
      ..add(EnumProperty('textDirection', textDirection))
      ..add(EnumProperty('semantics', semantics));
  }
}

/// The render object behind [CssTable].
class RenderCssTable extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, CssTableCellParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, CssTableCellParentData> {
  /// Creates the render object; see [CssTable] for the arguments.
  RenderCssTable({
    required this._rowCount,
    required this._columnCount,
    this._columnHints = const [],
    this._rowHeights = const [],
    this._width = CssTableWidth.auto,
    this._percentBasisExtra = 0,
    this._percentInset = 0,
    this._minWidth,
    this._minWidthPercent,
    this._maxWidth,
    this._height,
    this._heightPercent,
    this._horizontalSpacing = 0,
    this._verticalSpacing = 0,
    this._fixedLayout = false,
    this._textDirection = TextDirection.ltr,
    this._collapsedBorders,
    this._semantics = CssTableSemantics.layout,
    this._semanticsLabel,
    this._semanticsHint,
    this._measureCells = true,
    this._squeezeToFit = false,
  });

  int _rowCount;

  /// See [CssTable.rowCount].
  int get rowCount => _rowCount;
  set rowCount(int value) {
    if (value == _rowCount) return;
    _rowCount = value;
    markNeedsLayout();
  }

  int _columnCount;

  /// See [CssTable.columnCount].
  int get columnCount => _columnCount;
  set columnCount(int value) {
    if (value == _columnCount) return;
    _columnCount = value;
    markNeedsLayout();
  }

  List<CssTableColumnHint> _columnHints;

  /// See [CssTable.columnHints].
  List<CssTableColumnHint> get columnHints => _columnHints;
  set columnHints(List<CssTableColumnHint> value) {
    if (listEquals(value, _columnHints)) return;
    _columnHints = value;
    markNeedsLayout();
  }

  List<CssTableRowHeight> _rowHeights;

  /// See [CssTable.rowHeights].
  List<CssTableRowHeight> get rowHeights => _rowHeights;
  set rowHeights(List<CssTableRowHeight> value) {
    if (listEquals(value, _rowHeights)) return;
    _rowHeights = value;
    markNeedsLayout();
  }

  CssTableWidth _width;

  /// See [CssTable.width].
  CssTableWidth get width => _width;
  set width(CssTableWidth value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  double _percentBasisExtra;

  /// See [CssTable.percentBasisExtra].
  double get percentBasisExtra => _percentBasisExtra;
  set percentBasisExtra(double value) {
    if (value == _percentBasisExtra) return;
    _percentBasisExtra = value;
    markNeedsLayout();
  }

  double _percentInset;

  /// See [CssTable.percentInset].
  double get percentInset => _percentInset;
  set percentInset(double value) {
    if (value == _percentInset) return;
    _percentInset = value;
    markNeedsLayout();
  }

  double? _minWidth;

  /// See [CssTable.minWidth].
  double? get minWidth => _minWidth;
  set minWidth(double? value) {
    if (value == _minWidth) return;
    _minWidth = value;
    markNeedsLayout();
  }

  double? _minWidthPercent;

  /// See [CssTable.minWidthPercent].
  double? get minWidthPercent => _minWidthPercent;
  set minWidthPercent(double? value) {
    if (value == _minWidthPercent) return;
    _minWidthPercent = value;
    markNeedsLayout();
  }

  /// The grid's minimum width when [available] px are offered.
  double _resolvedMinWidth(double available) {
    var minimum = _minWidth ?? 0;
    final percent = _minWidthPercent;
    if (percent != null && available.isFinite) {
      minimum = math.max(
        minimum,
        (available + _percentBasisExtra) * percent / 100 - _percentInset,
      );
    }
    return minimum;
  }

  double? _maxWidth;

  /// See [CssTable.maxWidth].
  double? get maxWidth => _maxWidth;
  set maxWidth(double? value) {
    if (value == _maxWidth) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  double? _height;

  /// See [CssTable.height].
  double? get height => _height;
  set height(double? value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  double? _heightPercent;

  /// See [CssTable.heightPercent].
  double? get heightPercent => _heightPercent;
  set heightPercent(double? value) {
    if (value == _heightPercent) return;
    _heightPercent = value;
    markNeedsLayout();
  }

  /// The height the rows must fill under [constraints].
  double? _tableHeight(BoxConstraints constraints) {
    final percent = _heightPercent;
    if (percent == null || !constraints.hasBoundedHeight) return _height;
    final resolved = math.max(
      0.0,
      constraints.maxHeight * percent / 100 - _borderInsets.vertical,
    );
    return math.max(_height ?? 0, resolved);
  }

  double _horizontalSpacing;

  /// See [CssTable.horizontalSpacing].
  double get horizontalSpacing => _horizontalSpacing;
  set horizontalSpacing(double value) {
    if (value == _horizontalSpacing) return;
    _horizontalSpacing = value;
    markNeedsLayout();
  }

  double _verticalSpacing;

  /// See [CssTable.verticalSpacing].
  double get verticalSpacing => _verticalSpacing;
  set verticalSpacing(double value) {
    if (value == _verticalSpacing) return;
    _verticalSpacing = value;
    markNeedsLayout();
  }

  bool _fixedLayout;

  /// See [CssTable.fixedLayout].
  bool get fixedLayout => _fixedLayout;
  set fixedLayout(bool value) {
    if (value == _fixedLayout) return;
    _fixedLayout = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;

  /// See [CssTable.textDirection].
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  CssCollapsedBorderGrid? _collapsedBorders;

  /// See [CssTable.collapsedBorders].
  CssCollapsedBorderGrid? get collapsedBorders => _collapsedBorders;
  set collapsedBorders(CssCollapsedBorderGrid? value) {
    if (value == _collapsedBorders) return;
    _collapsedBorders = value;
    markNeedsLayout();
  }

  String? _semanticsLabel;
  set semanticsLabel(String? value) {
    if (value == _semanticsLabel) return;
    _semanticsLabel = value;
    markNeedsSemanticsUpdate();
  }

  String? _semanticsHint;
  set semanticsHint(String? value) {
    if (value == _semanticsHint) return;
    _semanticsHint = value;
    markNeedsSemanticsUpdate();
  }

  CssTableSemantics _semantics;

  /// See [CssTable.semantics].
  CssTableSemantics get semantics => _semantics;
  set semantics(CssTableSemantics value) {
    if (value == _semantics) return;
    _semantics = value;
    markNeedsSemanticsUpdate();
  }

  bool _measureCells;

  /// See [CssTable.measureCells].
  bool get measureCells => _measureCells;
  set measureCells(bool value) {
    if (value == _measureCells) return;
    _measureCells = value;
    markNeedsLayout();
  }

  bool _squeezeToFit;

  /// See [CssTable.squeezeToFit].
  bool get squeezeToFit => _squeezeToFit;
  set squeezeToFit(bool value) {
    if (value == _squeezeToFit) return;
    _squeezeToFit = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! CssTableCellParentData) {
      child.parentData = CssTableCellParentData();
    }
  }

  bool get _rtl => _textDirection == TextDirection.rtl;

  /// The space collapsed borders take around the grid.
  EdgeInsets get _borderInsets {
    final grid = _collapsedBorders;
    if (grid == null ||
        grid.rows != _rowCount ||
        grid.columns != _columnCount) {
      return EdgeInsets.zero;
    }
    return EdgeInsets.fromLTRB(
      grid.leftInset,
      grid.topInset,
      grid.rightInset,
      grid.bottomInset,
    );
  }

  bool get _isEmpty =>
      _rowCount <= 0 || _columnCount <= 0 || firstChild == null;

  CssTableCellParentData _data(RenderBox child) =>
      child.parentData! as CssTableCellParentData;

  bool _inGrid(CssTableCellParentData data) =>
      data.row >= 0 &&
      data.row < _rowCount &&
      data.column >= 0 &&
      data.column < _columnCount;

  int _columnSpan(CssTableCellParentData data) =>
      math.max(1, math.min(data.columnSpan, _columnCount - data.column));

  int _rowSpan(CssTableCellParentData data) =>
      math.max(1, math.min(data.rowSpan, _rowCount - data.row));

  // --- Columns ---

  /// The columns' measures. With [reporting] (the min-content width the
  /// table reports to its parent) a cell whose fixed width is its minimum
  /// counts that width; laying the table out, it may still narrow.
  List<CssTableColumnMeasure> _measureColumns({bool reporting = false}) =>
      cssDryMemo(
        this,
        #measureColumns,
        reporting,
        () => _measureColumnsUncached(reporting: reporting),
      );

  List<CssTableColumnMeasure> _measureColumnsUncached({
    bool reporting = false,
  }) {
    final cells = <CssTableCellWidth>[];
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) continue;
      var min = math.max(
        child.getMinIntrinsicWidth(double.infinity),
        data.minWidth ?? 0,
      );
      var soft = data.softMinWidth ?? 0;
      var max = data.fillsColumn
          ? cssTableMaxContentCap
          : math.max(
              math.max(min, soft),
              child.getMaxIntrinsicWidth(double.infinity),
            );
      var fixed = data.fixedWidth;
      if (reporting && fixed != null && data.fixedIsMinimum) {
        min = math.max(min, fixed);
      }
      final cap = data.maxWidth;
      if (cap != null) {
        min = math.min(min, cap);
        soft = math.min(soft, cap);
        max = math.max(min, math.min(max, cap));
        if (fixed != null) fixed = math.min(fixed, cap);
      }
      cells.add(
        CssTableCellWidth(
          column: data.column,
          span: _columnSpan(data),
          minContent: min,
          softMinContent: soft,
          maxContent: max,
          fixed: fixed,
          percent: data.percentWidth,
        ),
      );
    }
    final columns = measureCssTableColumns(
      columnCount: _columnCount,
      hints: _columnHints,
      cells: cells,
      spacing: _horizontalSpacing,
    );
    return columns;
  }

  /// Per column, the width `table-layout:fixed` takes from `<col>` and the
  /// first row.
  List<CssTableColumnHint> _fixedColumnHints() {
    final fixed = List<double?>.filled(_columnCount, null);
    final percent = List<double?>.filled(_columnCount, null);
    for (var i = 0; i < _columnCount && i < _columnHints.length; i++) {
      fixed[i] = _columnHints[i].fixed;
      percent[i] = _columnHints[i].percent;
    }
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (data.row != 0 || !_inGrid(data)) continue;
      final span = _columnSpan(data);
      for (var c = data.column; c < data.column + span; c++) {
        if (fixed[c] != null || percent[c] != null) continue;
        if (data.fixedWidth != null) {
          fixed[c] =
              (data.fixedWidth! - _horizontalSpacing * (span - 1)) / span;
        } else if ((data.percentWidth ?? 0) > 0) {
          percent[c] = data.percentWidth! / span;
        }
      }
    }
    return [
      for (var c = 0; c < _columnCount; c++)
        CssTableColumnHint(fixed: fixed[c], percent: percent[c]),
    ];
  }

  ({double width, List<double> columns, double spacing}) _layoutColumns(
    double offeredWidth,
    double forcedMinWidth,
  ) {
    final insets = _borderInsets;
    final available = offeredWidth.isFinite
        ? math.max(0.0, offeredWidth - insets.horizontal)
        : double.infinity;
    final forcedMin = math.max(0.0, forcedMinWidth - insets.horizontal);
    var width = _width;
    if (width.percent != null && !available.isFinite) {
      width = CssTableWidth.auto;
    }
    if (_fixedLayout && !width.isAuto) {
      final hints = _fixedColumnHints();
      final outer = _horizontalSpacing * (_columnCount + 1);
      var fixedSum = outer;
      for (final hint in hints) {
        fixedSum += hint.fixed ?? 0;
      }
      var used =
          width.fixed ??
          width.resolvePercent(
            available + _percentBasisExtra,
            inset: _percentInset,
          )!;
      if (_maxWidth != null && used > _maxWidth!) used = _maxWidth!;
      used = math.max(used, math.max(fixedSum, _resolvedMinWidth(available)));
      if (available.isFinite && used > available) {
        used = math.max(available, outer);
      }
      used = math.max(used, forcedMin);
      return (
        width: used,
        columns: distributeFixedCssTableWidth(hints, math.max(0, used - outer)),
        spacing: _horizontalSpacing,
      );
    }
    final tooWide =
        width.fixed != null && available.isFinite && width.fixed! > available;
    if (tooWide) {
      // A table is not made wider than its container by its own width.
      width = CssTableWidth.fixed(available);
    }
    if (!_measureCells && _columnCount == 1 && available.isFinite) {
      final outer = _horizontalSpacing * 2;
      var used =
          width.fixed ??
          width.resolvePercent(
            available + _percentBasisExtra,
            inset: _percentInset,
          ) ??
          available;
      used = math.max(
        math.max(used, outer),
        math.max(forcedMin, _resolvedMinWidth(available)),
      );
      return (
        width: used,
        columns: [used - outer],
        spacing: _horizontalSpacing,
      );
    }
    final layout = layoutCssTableColumns(
      columns: _measureColumns(),
      available: available,
      width: width,
      percentBasis: available.isFinite ? available + _percentBasisExtra : null,
      inset: _percentInset,
      minWidth: math.max(forcedMin, _resolvedMinWidth(available)),
      maxWidth: _maxWidth,
      spacing: _horizontalSpacing,
      squeeze: tooWide || _squeezeToFit,
    );
    return (
      width: layout.width,
      columns: layout.columns,
      spacing: layout.spacing,
    );
  }

  double _spanWidth(
    CssTableCellParentData data,
    List<double> columns,
    double spacing,
  ) {
    final span = _columnSpan(data);
    var width = spacing * (span - 1);
    for (var c = data.column; c < data.column + span; c++) {
      width += columns[c];
    }
    return width;
  }

  // --- Intrinsics ---

  @override
  double computeMinIntrinsicWidth(double height) {
    if (_isEmpty) return 0;
    final insets = _borderInsets.horizontal;
    if (_fixedLayout && !_width.isAuto) {
      var sum = _horizontalSpacing * (_columnCount + 1);
      for (final hint in _fixedColumnHints()) {
        sum += hint.fixed ?? 0;
      }
      return sum + insets;
    }
    return cssTableMinContent(
          _measureColumns(reporting: true),
          spacing: _horizontalSpacing,
        ) +
        insets;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    if (_isEmpty) return 0;
    final insets = _borderInsets.horizontal;
    if (!_measureCells && _columnCount == 1 && _width.fixed == null) {
      // The table fills whatever width it is offered (see [measureCells]).
      return cssTableMaxContentCap;
    }
    final columns = _measureColumns();
    final min = cssTableMinContent(columns, spacing: _horizontalSpacing);
    var width = _width.fixed != null
        ? math.max(_width.fixed!, min)
        : cssTableMaxContent(columns, spacing: _horizontalSpacing);
    if (_maxWidth != null) width = math.max(min, math.min(width, _maxWidth!));
    if (_minWidth != null) width = math.max(width, _minWidth!);
    return width + insets;
  }

  double _intrinsicHeight(double width, {required bool minimum}) {
    if (_isEmpty) return 0;
    final grid = _layoutColumns(width, 0);
    final cells = <CssTableCellHeight>[];
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) continue;
      final spanWidth = _spanWidth(data, grid.columns, grid.spacing);
      cells.add(
        CssTableCellHeight(
          row: data.row,
          rowSpan: _rowSpan(data),
          height: minimum
              ? child.getMinIntrinsicHeight(spanWidth)
              : child.getMaxIntrinsicHeight(spanWidth),
        ),
      );
    }
    final rows = computeCssTableRowHeights(
      rowCount: _rowCount,
      rows: _rowHeights,
      cells: cells,
      spacing: _verticalSpacing,
      tableHeight: _height,
    );
    return rows.gridHeight(_verticalSpacing) + _borderInsets.vertical;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, minimum: true);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, minimum: false);

  // --- Dry layout ---

  ({
    double width,
    List<double> columns,
    double spacing,
    CssTableRowLayout rows,
    Map<RenderBox, double> baselines,
  })
  _dryGrid(BoxConstraints constraints) => cssDryMemo(
    this,
    #dryGrid,
    constraints,
    () => _dryGridUncached(constraints),
  );

  ({
    double width,
    List<double> columns,
    double spacing,
    CssTableRowLayout rows,
    Map<RenderBox, double> baselines,
  })
  _dryGridUncached(BoxConstraints constraints) {
    final tableHeight = _tableHeight(constraints);
    final grid = _layoutColumns(constraints.maxWidth, constraints.minWidth);
    final cells = <CssTableCellHeight>[];
    final baselines = <RenderBox, double>{};
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) continue;
      final cellConstraints = BoxConstraints.tightFor(
        width: _spanWidth(data, grid.columns, grid.spacing),
      );
      final size = child.getDryLayout(cellConstraints);
      double? baseline;
      if (data.verticalAlign == CssTableVerticalAlign.baseline) {
        baseline =
            cssDryBaselineOf(child, cellConstraints, TextBaseline.alphabetic) ??
            math.max(0.0, size.height - data.contentBottomInset);
        baselines[child] = baseline;
      }
      cells.add(
        CssTableCellHeight(
          row: data.row,
          rowSpan: _rowSpan(data),
          height: size.height,
          baseline: data.rowSpan <= 1 ? baseline : null,
        ),
      );
    }
    final rows = computeCssTableRowHeights(
      rowCount: _rowCount,
      rows: _rowHeights,
      cells: cells,
      spacing: _verticalSpacing,
      tableHeight: tableHeight,
    );
    return (
      width: grid.width,
      columns: grid.columns,
      spacing: grid.spacing,
      rows: rows,
      baselines: baselines,
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    if (_isEmpty) return constraints.smallest;
    final grid = _dryGrid(constraints);
    final insets = _borderInsets;
    return constraints.constrain(
      Size(
        grid.width + insets.horizontal,
        grid.rows.gridHeight(_verticalSpacing) + insets.vertical,
      ),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    if (_isEmpty) return null;
    final grid = _dryGrid(constraints);
    final top = _borderInsets.top + _verticalSpacing;
    final rowBaseline = grid.rows.baselines.isEmpty
        ? null
        : grid.rows.baselines.first;
    if (rowBaseline != null) return top + rowBaseline;
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) continue;
      final result = cssDryBaselineOf(
        child,
        stretchedCellConstraints(
          _spanWidth(data, grid.columns, grid.spacing),
          _spanHeight(data, grid.rows.heights),
        ),
        baseline,
      );
      if (result != null) return result + _rowTop(data.row, grid.rows.heights);
    }
    return null;
  }

  // --- Layout ---

  double _spanHeight(CssTableCellParentData data, List<double> rows) {
    final span = _rowSpan(data);
    var height = _verticalSpacing * (span - 1);
    for (var r = data.row; r < data.row + span; r++) {
      height += rows[r];
    }
    return height;
  }

  double _rowTop(int row, List<double> rows) {
    var top = _borderInsets.top + _verticalSpacing;
    for (var r = 0; r < row; r++) {
      top += rows[r] + _verticalSpacing;
    }
    return top;
  }

  List<double> _columnLefts = const [];
  List<double> _columnWidths = const [];
  List<double> _rowTops = const [];
  List<double> _rowHeightsLaidOut = const [];
  double? _baseline;

  /// The width of each logical column after the last layout.
  @visibleForTesting
  List<double> get debugColumnWidths => List.unmodifiable(_columnWidths);

  /// The height of each row after the last layout.
  @visibleForTesting
  List<double> get debugRowHeights => List.unmodifiable(_rowHeightsLaidOut);

  @override
  void performLayout() {
    _paintOrderKnown = false;
    final constraints = this.constraints;
    if (_isEmpty) {
      for (
        var child = firstChild;
        child != null;
        child = _data(child).nextSibling
      ) {
        child.layout(BoxConstraints.tight(Size.zero));
      }
      _columnLefts = _columnWidths = _rowTops = _rowHeightsLaidOut = const [];
      _baseline = null;
      size = constraints.smallest;
      return;
    }
    final insets = _borderInsets;
    final grid = _layoutColumns(constraints.maxWidth, constraints.minWidth);
    final columns = grid.columns;
    // Measure every cell at its width with an unbounded height.
    final cells = <CssTableCellHeight>[];
    final cellBaselines = <RenderBox, double>{};
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) {
        child.layout(BoxConstraints.tight(Size.zero));
        continue;
      }
      child.layout(
        BoxConstraints.tightFor(width: _spanWidth(data, columns, grid.spacing)),
        parentUsesSize: true,
      );
      double? baseline;
      if (data.verticalAlign == CssTableVerticalAlign.baseline) {
        baseline =
            child.getDistanceToBaseline(
              TextBaseline.alphabetic,
              onlyReal: true,
            ) ??
            _contentBottom(child, data);
        cellBaselines[child] = baseline;
      }
      cells.add(
        CssTableCellHeight(
          row: data.row,
          rowSpan: _rowSpan(data),
          height: child.size.height,
          baseline: _rowSpan(data) <= 1 ? baseline : null,
        ),
      );
    }
    final rows = computeCssTableRowHeights(
      rowCount: _rowCount,
      rows: _rowHeights,
      cells: cells,
      spacing: _verticalSpacing,
      tableHeight: _tableHeight(constraints),
    );
    final heights = rows.heights;
    // Baseline-aligned content moves down to its row's baseline.
    invokeLayoutCallback<BoxConstraints>((_) {
      for (
        var child = firstChild;
        child != null;
        child = _data(child).nextSibling
      ) {
        final data = _data(child);
        final rowBaseline = _inGrid(data) && data.row < rows.baselines.length
            ? rows.baselines[data.row]
            : null;
        final cellBaseline = cellBaselines[child];
        final shift = rowBaseline != null && cellBaseline != null
            ? math.max(0.0, rowBaseline - cellBaseline)
            : 0.0;
        if ((shift - data.baselineShift).abs() > 1e-9) {
          data.baselineShift = shift;
          data._content?.markNeedsLayout();
        }
      }
    });
    final lefts = List<double>.filled(_columnCount, 0);
    var x = grid.spacing;
    for (var c = 0; c < _columnCount; c++) {
      lefts[c] = x;
      x += columns[c] + grid.spacing;
    }
    final tops = [for (var r = 0; r < _rowCount; r++) _rowTop(r, heights)];
    final gridWidth = grid.width;
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) continue;
      final spanWidth = _spanWidth(data, columns, grid.spacing);
      // The cell stretches over its rows. The constraints are not tight, so
      // a cell whose content changes size later (an image decoding after
      // the first frame) still makes this table lay out again.
      child.layout(
        stretchedCellConstraints(spanWidth, _spanHeight(data, heights)),
        parentUsesSize: true,
      );
      final left = lefts[data.column];
      data.offset = Offset(
        insets.left + (_rtl ? gridWidth - left - spanWidth : left),
        tops[data.row],
      );
    }
    _columnWidths = columns;
    _columnLefts = [
      for (var c = 0; c < _columnCount; c++)
        insets.left + (_rtl ? gridWidth - lefts[c] - columns[c] : lefts[c]),
    ];
    _rowTops = tops;
    _rowHeightsLaidOut = heights;
    _baseline = _firstBaseline(rows);
    size = constraints.constrain(
      Size(
        gridWidth + insets.horizontal,
        rows.gridHeight(_verticalSpacing) + insets.vertical,
      ),
    );
  }

  /// The bottom of a cell's content box: the baseline of a cell without
  /// any line of text.
  double _contentBottom(RenderBox cell, CssTableCellParentData data) {
    final content = data._content;
    if (content == null || !content.hasSize || !content.attached) {
      return cell.size.height;
    }
    try {
      // The content's height as it recorded it: the table is not the
      // content's parent, so it may not read its size (debug builds assert).
      return MatrixUtils.transformPoint(
        content.getTransformTo(cell),
        Offset(0, content._laidOutHeight),
      ).dy;
    } on Object {
      return cell.size.height;
    }
  }

  double? _firstBaseline(CssTableRowLayout rows) {
    final rowBaseline = rows.baselines.isEmpty ? null : rows.baselines.first;
    if (rowBaseline != null && _rowTops.isNotEmpty) {
      return _rowTops.first + rowBaseline;
    }
    for (
      var child = firstChild;
      child != null;
      child = _data(child).nextSibling
    ) {
      final data = _data(child);
      if (!_inGrid(data)) continue;
      final result = child.getDistanceToBaseline(
        TextBaseline.alphabetic,
        onlyReal: true,
      );
      if (result != null) return result + data.offset.dy;
    }
    return null;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _baseline;

  // --- Painting and hit testing ---

  // The cells in CSS painting order when some hold a positioned box, which
  // paints (and is hit) over the cells after it; null for document order.
  List<RenderBox>? _paintOrder;
  bool _paintOrderKnown = false;

  List<RenderBox>? get _cellPaintOrder {
    if (!_paintOrderKnown) {
      _paintOrderKnown = true;
      final cells = <RenderBox>[];
      for (var child = firstChild; child != null; child = childAfter(child)) {
        cells.add(child);
      }
      _paintOrder = cssPaintOrder(cells, (_) => false);
    }
    return _paintOrder;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final order = _cellPaintOrder;
    if (order == null) {
      defaultPaint(context, offset);
    } else {
      for (final child in order) {
        final data = child.parentData! as BoxParentData;
        context.paintChild(child, data.offset + offset);
      }
    }
    final grid = _collapsedBorders;
    if (grid != null &&
        grid.rows == _rowCount &&
        grid.columns == _columnCount &&
        _rowTops.length == _rowCount &&
        _columnLefts.length == _columnCount) {
      _paintCollapsedBorders(context.canvas, offset, grid);
    }
  }

  void _paintCollapsedBorders(
    Canvas canvas,
    Offset offset,
    CssCollapsedBorderGrid grid,
  ) {
    // Visual column v holds logical column (rtl ? n-1-v : v).
    double visualLeft(int v) => _columnLefts[_rtl ? _columnCount - 1 - v : v];
    double visualRight(int v) {
      final c = _rtl ? _columnCount - 1 - v : v;
      return _columnLefts[c] + _columnWidths[c];
    }

    double rowBoundary(int r) =>
        r >= _rowCount ? _rowTops.last + _rowHeightsLaidOut.last : _rowTops[r];
    double columnBoundary(int v) =>
        v >= _columnCount ? visualRight(_columnCount - 1) : visualLeft(v);
    for (var r = 0; r <= _rowCount; r++) {
      for (var v = 0; v < _columnCount; v++) {
        final border = grid.horizontal(r, v);
        if (border == null || !border.isVisible) continue;
        // Reach into the corners the vertical borders meet.
        final startExtent =
            math.max(
              r > 0 ? grid.vertical(r - 1, v)?.width ?? 0 : 0,
              r < _rowCount ? grid.vertical(r, v)?.width ?? 0 : 0,
            ) /
            2;
        final endExtent =
            math.max(
              r > 0 ? grid.vertical(r - 1, v + 1)?.width ?? 0 : 0,
              r < _rowCount ? grid.vertical(r, v + 1)?.width ?? 0 : 0,
            ) /
            2;
        final y = rowBoundary(r);
        _paintEdge(
          canvas,
          offset,
          border,
          Rect.fromLTRB(
            visualLeft(v) - startExtent,
            y - border.width / 2,
            visualRight(v) + endExtent,
            y + border.width / 2,
          ),
          horizontal: true,
        );
      }
    }
    for (var r = 0; r < _rowCount; r++) {
      for (var v = 0; v <= _columnCount; v++) {
        final border = grid.vertical(r, v);
        if (border == null || !border.isVisible) continue;
        final x = columnBoundary(v);
        _paintEdge(
          canvas,
          offset,
          border,
          Rect.fromLTRB(
            x - border.width / 2,
            _rowTops[r],
            x + border.width / 2,
            _rowTops[r] + _rowHeightsLaidOut[r],
          ),
          horizontal: false,
        );
      }
    }
  }

  void _paintEdge(
    Canvas canvas,
    Offset offset,
    CssCollapsedBorder border,
    Rect rect, {
    required bool horizontal,
  }) {
    final paint = Paint()..color = border.color;
    final area = rect.shift(offset);
    switch (border.style) {
      case 'double' || 'doubleLine' when border.width >= 3:
        final third = border.width / 3;
        if (horizontal) {
          canvas
            ..drawRect(
              Rect.fromLTWH(area.left, area.top, area.width, third),
              paint,
            )
            ..drawRect(
              Rect.fromLTWH(area.left, area.bottom - third, area.width, third),
              paint,
            );
        } else {
          canvas
            ..drawRect(
              Rect.fromLTWH(area.left, area.top, third, area.height),
              paint,
            )
            ..drawRect(
              Rect.fromLTWH(area.right - third, area.top, third, area.height),
              paint,
            );
        }
      case 'dashed' || 'dotted':
        final dash = border.style == 'dotted'
            ? border.width
            : math.max(3.0, border.width * 3);
        final length = horizontal ? area.width : area.height;
        for (var start = 0.0; start < length; start += dash * 2) {
          final end = math.min(length, start + dash);
          canvas.drawRect(
            horizontal
                ? Rect.fromLTRB(
                    area.left + start,
                    area.top,
                    area.left + end,
                    area.bottom,
                  )
                : Rect.fromLTRB(
                    area.left,
                    area.top + start,
                    area.right,
                    area.top + end,
                  ),
            paint,
          );
        }
      default:
        canvas.drawRect(area, paint);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final order = _cellPaintOrder;
    if (order == null) {
      return defaultHitTestChildren(result, position: position);
    }
    for (final child in order.reversed) {
      final data = child.parentData! as BoxParentData;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed) ||
            // A positioned box drawn outside its cell.
            (cssPaintLayerOf(child) != null &&
                !child.size.contains(transformed) &&
                cssHitPositionedOutside(child, result, transformed)),
      );
      if (hit) return true;
    }
    return false;
  }

  // --- Semantics ---

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (_semantics != CssTableSemantics.data) return;
    config
      ..role = SemanticsRole.table
      ..label = _semanticsLabel ?? ''
      ..hint = _semanticsHint ?? ''
      ..textDirection = _textDirection
      ..isSemanticBoundary = true
      ..explicitChildNodes = true;
  }

  final Map<int, SemanticsNode> _rowNodes = {};
  final Map<(int, int), SemanticsNode> _cellNodes = {};

  @override
  void clearSemantics() {
    super.clearSemantics();
    _rowNodes.clear();
    _cellNodes.clear();
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    if (_semantics != CssTableSemantics.data ||
        _rowTops.length != _rowCount ||
        _rowCount == 0) {
      super.assembleSemanticsNode(node, config, children);
      return;
    }
    // Group the cells' nodes by the row their top edge falls in. The cells
    // keep the table-relative geometry the semantics compiler gave them:
    // the row nodes share the table's coordinate system (no transform, a
    // rect at the row's place), so a node reused by a later update needs no
    // correction.
    final byRow = <int, List<SemanticsNode>>{};
    for (final child in children) {
      final tag = child.tags
          ?.whereType<HtmlTableCellSemanticsTag>()
          .firstOrNull;
      if (tag != null) {
        (byRow[tag.row] ??= []).add(child);
        continue;
      }
      final rect = _rectOf(child);
      var row = 0;
      for (var r = 0; r < _rowCount; r++) {
        if (rect.top + precisionErrorTolerance >= _rowTops[r]) row = r;
      }
      (byRow[row] ??= []).add(child);
    }
    final rowNodes = <SemanticsNode>[];
    for (var r = 0; r < _rowCount; r++) {
      final cells = byRow[r];
      if (cells == null || cells.isEmpty) continue;
      var bounds = Rect.fromLTWH(
        0,
        _rowTops[r],
        size.width,
        _rowHeightsLaidOut[r],
      );
      if (bounds.isEmpty) {
        // A row containing only spanning cells can have zero layout
        // height. Preserve those cells' visible area in the semantics row.
        Rect? visibleCells;
        for (final cell in cells) {
          if (cell.isInvisible) continue;
          final rect = _rectOf(cell);
          if (rect.isEmpty) continue;
          visibleCells = visibleCells?.expandToInclude(rect) ?? rect;
        }
        if (visibleCells == null) continue;
        bounds = visibleCells;
      }
      cells.sort((a, b) {
        final order = _rectOf(a).left.compareTo(_rectOf(b).left);
        return _rtl ? -order : order;
      });
      final rowNode = _rowNodes[r] ??= SemanticsNode();
      final cellNodes = <SemanticsNode>[];
      for (var i = 0; i < cells.length; i++) {
        var cell = cells[i];
        final role = cell.getSemanticsData().role;
        if (role != SemanticsRole.cell && role != SemanticsRole.columnHeader) {
          final wrapper = _cellNodes[(r, i)] ??= SemanticsNode();
          wrapper
            ..transform = null
            ..rect = _rectOf(cell)
            ..updateWith(
              config: SemanticsConfiguration()..role = SemanticsRole.cell,
              childrenInInversePaintOrder: [cell],
            );
          cell = wrapper;
        }
        cell.indexInParent =
            cells[i].tags
                ?.whereType<HtmlTableCellSemanticsTag>()
                .firstOrNull
                ?.column ??
            i;
        cellNodes.add(cell);
      }
      rowNode
        ..transform = null
        ..rect = bounds
        ..updateWith(
          config: SemanticsConfiguration()
            ..indexInParent = r
            ..role = SemanticsRole.row,
          childrenInInversePaintOrder: cellNodes.reversed.toList(),
        );
      rowNodes.add(rowNode);
    }
    node.updateWith(
      config: config,
      childrenInInversePaintOrder: rowNodes.reversed.toList(),
    );
  }

  static Rect _rectOf(SemanticsNode node) => node.transform == null
      ? node.rect
      : MatrixUtils.transformRect(node.transform!, node.rect);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty('rowCount', _rowCount))
      ..add(IntProperty('columnCount', _columnCount))
      ..add(DiagnosticsProperty<CssTableWidth>('width', _width))
      ..add(DoubleProperty('height', _height, defaultValue: null))
      ..add(DoubleProperty('horizontalSpacing', _horizontalSpacing))
      ..add(DoubleProperty('verticalSpacing', _verticalSpacing))
      ..add(FlagProperty('fixedLayout', value: _fixedLayout, ifTrue: 'fixed'))
      ..add(EnumProperty('textDirection', _textDirection))
      ..add(EnumProperty('semantics', _semantics))
      ..add(
        IterableProperty<double>(
          'columnWidths',
          _columnWidths,
          ifEmpty: 'not laid out',
        ),
      )
      ..add(
        IterableProperty<double>(
          'rowHeights',
          _rowHeightsLaidOut,
          ifEmpty: 'not laid out',
        ),
      );
  }
}

/// The content of a [CssTable] cell, placed inside the cell's padding and
/// borders by its `vertical-align`.
///
/// The cell itself (and its background) stretches over the whole row; this
/// box positions the content inside it, and a baseline-aligned cell takes
/// the shift its table computes for it.
///
/// A table measures each cell with an unbounded height and then stretches
/// it to the row. If both layouts reached the content, a nested table inside
/// would repeat the doubling at each level (2^depth layouts). This box
/// therefore remembers the size its content measured with an unbounded
/// height: measured again with the same constraints while nothing inside
/// changed, it reports that size without laying the content out, and the
/// stretch that follows gives the content the same bounded constraints as
/// before, so the content is not laid out at all.
class CssTableCellContent extends SingleChildRenderObjectWidget {
  /// Creates the content box of a cell aligned by [verticalAlign].
  const CssTableCellContent({
    super.key,
    this.verticalAlign = CssTableVerticalAlign.middle,
    super.child,
  });

  /// How the content sits in the cell when the row is taller than it.
  final CssTableVerticalAlign verticalAlign;

  @override
  RenderCssTableCellContent createRenderObject(BuildContext context) =>
      RenderCssTableCellContent(verticalAlign: verticalAlign);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssTableCellContent renderObject,
  ) {
    renderObject.verticalAlign = verticalAlign;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(EnumProperty('verticalAlign', verticalAlign));
  }
}

/// The render object behind [CssTableCellContent].
class RenderCssTableCellContent extends RenderShiftedBox {
  /// Creates the render object; see [CssTableCellContent].
  RenderCssTableCellContent({
    this._verticalAlign = CssTableVerticalAlign.middle,
    RenderBox? child,
  }) : super(child);

  CssTableVerticalAlign _verticalAlign;

  /// See [CssTableCellContent.verticalAlign].
  CssTableVerticalAlign get verticalAlign => _verticalAlign;
  set verticalAlign(CssTableVerticalAlign value) {
    if (value == _verticalAlign) return;
    _verticalAlign = value;
    markNeedsLayout();
  }

  /// How many ancestors are searched for the table cell this content
  /// belongs to (the cell's box decoration sits in between).
  static const int _maxCellDistance = 32;

  bool _mayHaveChanged = true;
  BoxConstraints? _measuredConstraints;
  Size? _measuredChildSize;

  @override
  void markNeedsLayout() {
    _mayHaveChanged = true;
    super.markNeedsLayout();
  }

  /// The height of this box's last layout; see [RenderCssTable._contentBottom].
  double _laidOutHeight = 0;

  CssTableCellParentData? _cell() {
    RenderObject? node = this;
    for (var i = 0; node != null && i < _maxCellDistance; i++) {
      final data = node.parentData;
      if (data is CssTableCellParentData) return data;
      node = node.parent;
    }
    return null;
  }

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    final loose = constraints.loosen();
    return constraints.hasBoundedWidth
        ? loose.tighten(width: constraints.maxWidth)
        : loose;
  }

  Size _sizeFor(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : childSize.width,
          childSize.height,
        ),
      );

  double _dy(Size size, Size childSize, double shift) {
    final space = math.max(0.0, size.height - childSize.height);
    return switch (_verticalAlign) {
      CssTableVerticalAlign.top => 0,
      CssTableVerticalAlign.middle => space / 2,
      CssTableVerticalAlign.bottom => space,
      CssTableVerticalAlign.baseline => math.min(shift, space),
    };
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _sizeFor(constraints, _childDryLayout(child, constraints));
  }

  Size _childDryLayout(RenderBox child, BoxConstraints constraints) {
    final childConstraints = _childConstraints(constraints);
    return cssDryMemo(
      this,
      #childDryLayout,
      childConstraints,
      () => child.getDryLayout(childConstraints),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    final childConstraints = _childConstraints(constraints);
    final result = cssDryBaselineOf(child, childConstraints, baseline);
    if (result == null) return null;
    final childSize = _childDryLayout(child, constraints);
    final shift = constraints.hasBoundedHeight
        ? _cell()?.baselineShift ?? 0
        : 0.0;
    return result + _dy(_sizeFor(constraints, childSize), childSize, shift);
  }

  @override
  void performLayout() {
    final cell = _cell();
    cell?._content = this;
    final child = this.child;
    final reuse = !_mayHaveChanged;
    _mayHaveChanged = false;
    if (child == null) {
      size = constraints.smallest;
      _laidOutHeight = size.height;
      return;
    }
    final childConstraints = _childConstraints(constraints);
    final Size childSize;
    if (constraints.hasBoundedHeight) {
      child.layout(childConstraints, parentUsesSize: true);
      childSize = child.size;
    } else if (reuse &&
        childConstraints == _measuredConstraints &&
        _measuredChildSize != null &&
        // A tightly constrained child is a relayout boundary whose changes
        // never reach this box, so its old measurement cannot be trusted.
        !child.constraints.isTight) {
      // The table measuring this cell again. Nothing inside changed since it
      // was measured with these constraints; the stretch that follows gives
      // the content its current constraints back.
      childSize = _measuredChildSize!;
    } else {
      child.layout(childConstraints, parentUsesSize: true);
      childSize = child.size;
      _measuredConstraints = childConstraints;
      _measuredChildSize = childSize;
    }
    size = _sizeFor(constraints, childSize);
    _laidOutHeight = size.height;
    // A measurement with an unbounded height ignores the baseline shift, so
    // the table reads the content's own baseline.
    final shift = constraints.hasBoundedHeight ? cell?.baselineShift ?? 0 : 0.0;
    (child.parentData! as BoxParentData).offset = Offset(
      0,
      _dy(size, child.size, shift),
    );
  }

  @override
  void detach() {
    super.detach();
    _mayHaveChanged = true;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(EnumProperty('verticalAlign', _verticalAlign));
  }
}

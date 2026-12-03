/// The collapsing border model of CSS tables (CSS 2.1 §17.6.2): which
/// border is drawn on each edge of the grid when cells, rows, row groups,
/// columns and the table all ask for one.
library;

import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

/// Which kind of table box a border comes from. Later values win ties of
/// width and style.
enum CssBorderOrigin {
  /// The table itself.
  table,

  /// A `<colgroup>`.
  columnGroup,

  /// A `<col>`.
  column,

  /// A row group (`<thead>`, `<tbody>`, `<tfoot>`).
  rowGroup,

  /// A row.
  row,

  /// A cell.
  cell,
}

/// One border taking part in border-collapse conflict resolution.
@immutable
class CssCollapsedBorder {
  /// Creates a border [width] px wide in [color] with the CSS [style]
  /// keyword (`solid`, `double`, `hidden`, ...).
  const CssCollapsedBorder({
    required this.width,
    required this.color,
    this.style = 'solid',
    this.origin = CssBorderOrigin.cell,
  });

  /// The border width in px.
  final double width;

  /// The border colour.
  final Color color;

  /// The CSS `border-style` keyword (lower case; `double` may also be
  /// spelled `doubleLine`).
  final String style;

  /// Which kind of box the border belongs to.
  final CssBorderOrigin origin;

  /// Whether the style is `hidden`, which suppresses every border on the
  /// edge.
  bool get isHidden => style == 'hidden';

  /// Whether the border is drawn: neither `none` nor `hidden`, and wider
  /// than zero.
  bool get isVisible => !isHidden && style != 'none' && width > 0;

  /// This border coming from [origin] instead.
  CssCollapsedBorder withOrigin(CssBorderOrigin origin) => CssCollapsedBorder(
    width: width,
    color: color,
    style: style,
    origin: origin,
  );

  /// The rank of [style] among border styles: `double` beats `solid`,
  /// `dashed`, `dotted`, `ridge`, `outset`, `groove` and `inset`, in that
  /// order. `none` ranks lowest.
  static int styleRank(String style) => switch (style) {
    'double' || 'doubleLine' => 8,
    'solid' => 7,
    'dashed' => 6,
    'dotted' => 5,
    'ridge' => 4,
    'outset' => 3,
    'groove' => 2,
    'inset' => 1,
    _ => 0,
  };

  @override
  bool operator ==(Object other) =>
      other is CssCollapsedBorder &&
      other.width == width &&
      other.color == color &&
      other.style == style &&
      other.origin == origin;

  @override
  int get hashCode => Object.hash(width, color, style, origin);

  @override
  String toString() =>
      'CssCollapsedBorder($width $style ${color.toARGB32().toRadixString(16)}'
      ', ${origin.name})';
}

/// Picks the border drawn where [candidates] meet, by the CSS 2.1 rules:
///
/// 1. A `hidden` border wins over everything: no border is drawn.
/// 2. Otherwise the widest visible border wins (`none` and zero-width
///    borders lose to any visible one).
/// 3. Among equally wide borders the style decides (see
///    [CssCollapsedBorder.styleRank]).
/// 4. Then the origin: cell, row, row group, column, column group, table.
/// 5. Then position: the candidate listed first (the one further left, or
///    right in a right-to-left table, and further up) wins.
///
/// Returns null when no visible border remains.
CssCollapsedBorder? resolveCssCollapsedBorder(
  Iterable<CssCollapsedBorder?> candidates,
) {
  CssCollapsedBorder? winner;
  for (final candidate in candidates) {
    if (candidate == null) continue;
    if (candidate.isHidden) return null;
    if (!candidate.isVisible) continue;
    if (winner == null || _beats(candidate, winner)) winner = candidate;
  }
  return winner;
}

bool _beats(CssCollapsedBorder a, CssCollapsedBorder b) {
  if (a.width != b.width) return a.width > b.width;
  final rankA = CssCollapsedBorder.styleRank(a.style);
  final rankB = CssCollapsedBorder.styleRank(b.style);
  if (rankA != rankB) return rankA > rankB;
  return a.origin.index > b.origin.index;
}

/// The four physical sides of a box's border in the collapsing model.
@immutable
class CssCollapsedSides {
  /// Creates the sides; a missing side has no border.
  const CssCollapsedSides({this.top, this.right, this.bottom, this.left});

  /// No border on any side.
  static const none = CssCollapsedSides();

  /// The top border.
  final CssCollapsedBorder? top;

  /// The right border.
  final CssCollapsedBorder? right;

  /// The bottom border.
  final CssCollapsedBorder? bottom;

  /// The left border.
  final CssCollapsedBorder? left;

  /// These sides coming from [origin].
  CssCollapsedSides withOrigin(CssBorderOrigin origin) => CssCollapsedSides(
    top: top?.withOrigin(origin),
    right: right?.withOrigin(origin),
    bottom: bottom?.withOrigin(origin),
    left: left?.withOrigin(origin),
  );
}

/// A cell placed in the grid with its own border sides.
typedef CssCollapsedCell = ({
  int row,
  int column,
  int rows,
  int columns,
  CssCollapsedSides sides,
});

/// A band of rows or columns (a row group or column group) and its border.
typedef CssCollapsedBand = ({int start, int end, CssCollapsedSides sides});

/// The border drawn on every edge of a grid with [rows] rows and [columns]
/// columns (in visual order, left to right).
@immutable
class CssCollapsedBorderGrid {
  /// Creates a grid from the resolved edges; see
  /// [resolveCssCollapsedBorders].
  const CssCollapsedBorderGrid({
    required this.rows,
    required this.columns,
    required this._horizontal,
    required this._vertical,
  });

  /// The number of rows.
  final int rows;

  /// The number of columns.
  final int columns;

  final List<CssCollapsedBorder?> _horizontal;
  final List<CssCollapsedBorder?> _vertical;

  /// The border on the horizontal edge above row [row] (the bottom edge of
  /// the grid for [row] == [rows]) in visual column [column].
  CssCollapsedBorder? horizontal(int row, int column) =>
      _horizontal[row * columns + column];

  /// The border on the vertical edge left of visual column [column] (the
  /// right edge of the grid for [column] == [columns]) in row [row].
  CssCollapsedBorder? vertical(int row, int column) =>
      _vertical[row * (columns + 1) + column];

  double _width(CssCollapsedBorder? border) => border?.width ?? 0;

  /// Half of the widest border on the top edge of the grid.
  double get topInset {
    var widest = 0.0;
    for (var c = 0; c < columns; c++) {
      widest = math.max(widest, _width(horizontal(0, c)));
    }
    return widest / 2;
  }

  /// Half of the widest border on the bottom edge of the grid.
  double get bottomInset {
    var widest = 0.0;
    for (var c = 0; c < columns; c++) {
      widest = math.max(widest, _width(horizontal(rows, c)));
    }
    return widest / 2;
  }

  /// Half of the widest border on the left edge of the grid.
  double get leftInset {
    var widest = 0.0;
    for (var r = 0; r < rows; r++) {
      widest = math.max(widest, _width(vertical(r, 0)));
    }
    return widest / 2;
  }

  /// Half of the widest border on the right edge of the grid.
  double get rightInset {
    var widest = 0.0;
    for (var r = 0; r < rows; r++) {
      widest = math.max(widest, _width(vertical(r, columns)));
    }
    return widest / 2;
  }

  /// Half the widths of the widest borders along each side of a cell at
  /// [row], [column] (visual) spanning [rowSpan] x [columnSpan]: the space
  /// the cell gives up to the borders drawn on its edges.
  ({double top, double right, double bottom, double left}) cellInsets(
    int row,
    int column,
    int rowSpan,
    int columnSpan,
  ) {
    var top = 0.0, bottom = 0.0, left = 0.0, right = 0.0;
    for (var c = column; c < column + columnSpan && c < columns; c++) {
      top = math.max(top, _width(horizontal(row, c)));
      bottom = math.max(
        bottom,
        _width(horizontal(math.min(rows, row + rowSpan), c)),
      );
    }
    for (var r = row; r < row + rowSpan && r < rows; r++) {
      left = math.max(left, _width(vertical(r, column)));
      right = math.max(
        right,
        _width(vertical(r, math.min(columns, column + columnSpan))),
      );
    }
    return (top: top / 2, right: right / 2, bottom: bottom / 2, left: left / 2);
  }

  @override
  bool operator ==(Object other) =>
      other is CssCollapsedBorderGrid &&
      other.rows == rows &&
      other.columns == columns &&
      listEquals(other._horizontal, _horizontal) &&
      listEquals(other._vertical, _vertical);

  @override
  int get hashCode => Object.hash(
    rows,
    columns,
    Object.hashAll(_horizontal),
    Object.hashAll(_vertical),
  );
}

/// Resolves the border of every grid edge of a collapsing-border table.
///
/// [cells] are placed in visual columns (left to right). [rowBorders] and
/// [columnBorders] give each row's and column's sides; [rowGroups] and
/// [columnGroups] the bands of rows and columns with borders of their own;
/// [table] the table's sides. A row's (or row group's) left and right sides
/// only count at the table's left and right edges, and a column's top and
/// bottom only at the top and bottom, as in CSS. An edge inside a spanning
/// cell has no border. With [rtl], the cell further right wins a tie.
CssCollapsedBorderGrid resolveCssCollapsedBorders({
  required int rows,
  required int columns,
  required List<CssCollapsedCell> cells,
  List<CssCollapsedSides?> rowBorders = const [],
  List<CssCollapsedSides?> columnBorders = const [],
  List<CssCollapsedBand> rowGroups = const [],
  List<CssCollapsedBand> columnGroups = const [],
  CssCollapsedSides table = CssCollapsedSides.none,
  bool rtl = false,
}) {
  final owner = List<int>.filled(rows * columns, -1);
  for (var i = 0; i < cells.length; i++) {
    final cell = cells[i];
    for (var r = cell.row; r < cell.row + cell.rows && r < rows; r++) {
      for (
        var c = cell.column;
        c < cell.column + cell.columns && c < columns;
        c++
      ) {
        if (r >= 0 && c >= 0) owner[r * columns + c] = i;
      }
    }
  }
  int at(int r, int c) =>
      r < 0 || r >= rows || c < 0 || c >= columns ? -1 : owner[r * columns + c];
  CssCollapsedSides? rowSides(int r) => r >= 0 && r < rowBorders.length
      ? rowBorders[r]?.withOrigin(CssBorderOrigin.row)
      : null;
  CssCollapsedSides? columnSides(int c) => c >= 0 && c < columnBorders.length
      ? columnBorders[c]?.withOrigin(CssBorderOrigin.column)
      : null;
  final tableSides = table.withOrigin(CssBorderOrigin.table);

  final horizontal = List<CssCollapsedBorder?>.filled(
    (rows + 1) * columns,
    null,
  );
  for (var r = 0; r <= rows; r++) {
    for (var c = 0; c < columns; c++) {
      final above = at(r - 1, c);
      final below = at(r, c);
      if (above >= 0 && above == below) continue;
      final candidates = <CssCollapsedBorder?>[
        if (above >= 0)
          cells[above].sides.withOrigin(CssBorderOrigin.cell).bottom,
        if (below >= 0) cells[below].sides.withOrigin(CssBorderOrigin.cell).top,
        rowSides(r - 1)?.bottom,
        rowSides(r)?.top,
        for (final group in rowGroups)
          if (group.end == r)
            group.sides.withOrigin(CssBorderOrigin.rowGroup).bottom,
        for (final group in rowGroups)
          if (group.start == r)
            group.sides.withOrigin(CssBorderOrigin.rowGroup).top,
        if (r == 0) ...[
          columnSides(c)?.top,
          for (final group in columnGroups)
            if (c >= group.start && c < group.end)
              group.sides.withOrigin(CssBorderOrigin.columnGroup).top,
          tableSides.top,
        ],
        if (r == rows) ...[
          columnSides(c)?.bottom,
          for (final group in columnGroups)
            if (c >= group.start && c < group.end)
              group.sides.withOrigin(CssBorderOrigin.columnGroup).bottom,
          tableSides.bottom,
        ],
      ];
      horizontal[r * columns + c] = resolveCssCollapsedBorder(candidates);
    }
  }

  final vertical = List<CssCollapsedBorder?>.filled(rows * (columns + 1), null);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c <= columns; c++) {
      final left = at(r, c - 1);
      final right = at(r, c);
      if (left >= 0 && left == right) continue;
      final leftSide = left >= 0
          ? cells[left].sides.withOrigin(CssBorderOrigin.cell).right
          : null;
      final rightSide = right >= 0
          ? cells[right].sides.withOrigin(CssBorderOrigin.cell).left
          : null;
      final candidates = <CssCollapsedBorder?>[
        if (rtl) ...[rightSide, leftSide] else ...[leftSide, rightSide],
        if (c == 0) rowSides(r)?.left,
        if (c == columns) rowSides(r)?.right,
        for (final group in rowGroups)
          if (r >= group.start && r < group.end) ...[
            if (c == 0) group.sides.withOrigin(CssBorderOrigin.rowGroup).left,
            if (c == columns)
              group.sides.withOrigin(CssBorderOrigin.rowGroup).right,
          ],
        columnSides(c - 1)?.right,
        columnSides(c)?.left,
        for (final group in columnGroups)
          if (group.end == c)
            group.sides.withOrigin(CssBorderOrigin.columnGroup).right,
        for (final group in columnGroups)
          if (group.start == c)
            group.sides.withOrigin(CssBorderOrigin.columnGroup).left,
        if (c == 0) tableSides.left,
        if (c == columns) tableSides.right,
      ];
      vertical[r * (columns + 1) + c] = resolveCssCollapsedBorder(candidates);
    }
  }
  return CssCollapsedBorderGrid(
    rows: rows,
    columns: columns,
    horizontal: horizontal,
    vertical: vertical,
  );
}

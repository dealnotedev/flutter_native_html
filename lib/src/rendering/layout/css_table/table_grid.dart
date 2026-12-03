/// Placing table cells in the slots of a table grid (the HTML table
/// processing model, as used by CSS tables).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// A cell's place in a table grid: its first row and column, and how many
/// rows and columns it covers.
typedef CssTableSlot = ({int row, int column, int rows, int columns});

/// One row of cells to place: the index one past the last row of the row's
/// group (a `rowspan="0"` cell spans to there, and no cell spans past it),
/// and each cell's `rowspan`/`colspan`.
typedef CssTableRowSpans = ({
  int groupEnd,
  List<({int rows, int columns})> cells,
});

/// The result of [placeCssTableCells].
@immutable
class CssTableGrid {
  /// Creates a placement result.
  const CssTableGrid({required this.columns, required this.cells});

  /// The number of columns of the grid.
  final int columns;

  /// Each cell's slot, in the order the cells were given (row by row).
  final List<CssTableSlot> cells;
}

/// The most columns a table may have; a wider table is truncated at this
/// many columns (browsers use 1000 for `colspan` and similar limits).
const int cssTableMaxColumns = 1000;

/// The most grid slots (rows x columns) a table may cover before
/// [placeCssTableCells] gives up on it.
const int cssTableMaxSlots = 1000000;

/// Places the cells of [rows] in a grid: each cell takes the first column
/// whose slot is not covered by a cell spanning down from an earlier row,
/// and covers
/// `colspan` columns and `rowspan` rows (`rowspan="0"` and spans past the
/// row group end at the group end).
///
/// Returns null when the grid would exceed [cssTableMaxColumns] columns or
/// [cssTableMaxSlots] slots, so hostile markup cannot allocate an enormous
/// grid.
CssTableGrid? placeCssTableCells(List<CssTableRowSpans> rows) {
  final occupiedUntil = <int>[];
  final cells = <CssTableSlot>[];
  var slots = 0;
  for (var row = 0; row < rows.length; row++) {
    var column = 0;
    final current = rows[row];
    final remaining = math.max(1, current.groupEnd - row);
    for (final span in current.cells) {
      final height = span.rows <= 0
          ? remaining
          : math.min(span.rows, remaining);
      final width = math.max(1, span.columns);
      // As in the HTML table model, a cell starts at the first column whose
      // slot in this row is free. A wider cell may then overlap a cell
      // spanning down from an earlier row (a table model error browsers
      // render by drawing both, the later one on top).
      while (column < occupiedUntil.length && occupiedUntil[column] > row) {
        column++;
      }
      slots += height * width;
      if (column + width > cssTableMaxColumns || slots > cssTableMaxSlots) {
        return null;
      }
      while (occupiedUntil.length < column + width) {
        occupiedUntil.add(0);
      }
      for (var k = column; k < column + width; k++) {
        occupiedUntil[k] = math.max(occupiedUntil[k], row + height);
      }
      cells.add((row: row, column: column, rows: height, columns: width));
      column += width;
    }
  }
  return CssTableGrid(columns: occupiedUntil.length, cells: cells);
}

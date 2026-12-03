/// Row heights of a CSS table (CSS 2.1 §17.5.3), as pure functions.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// The height a row (`<tr height>`, CSS `height`) asks for.
@immutable
class CssTableRowHeight {
  /// Creates a row height: a minimum in px, a percentage of the table's
  /// height, or neither.
  const CssTableRowHeight({this.fixed, this.percent, this.constrained = false});

  /// A row without a specified height.
  static const auto = CssTableRowHeight();

  /// The row's minimum height in px.
  final double? fixed;

  /// The row's height as a percentage of the table's height. It only
  /// applies when the table has a definite height.
  final double? percent;

  /// Whether one of the row's cells has a specified height in px (a
  /// `<td height>` or CSS `height`), which makes the row constrained like a
  /// [fixed] row height does: extra height goes to unconstrained rows
  /// first.
  final bool constrained;

  /// Whether the row has a specified px height, its own or a cell's.
  bool get isConstrained =>
      constrained || (fixed != null && fixed!.isFinite && fixed! > 0);

  @override
  bool operator ==(Object other) =>
      other is CssTableRowHeight &&
      other.fixed == fixed &&
      other.percent == percent &&
      other.constrained == constrained;

  @override
  int get hashCode => Object.hash(fixed, percent, constrained);
}

/// A laid-out cell's contribution to the heights of the rows it spans.
@immutable
class CssTableCellHeight {
  /// Creates a contribution of a cell [height] px tall starting at [row]
  /// and spanning [rowSpan] rows.
  const CssTableCellHeight({
    required this.row,
    this.rowSpan = 1,
    required this.height,
    this.baseline,
  });

  /// The first row the cell occupies.
  final int row;

  /// How many rows the cell spans.
  final int rowSpan;

  /// The cell's border-box height.
  final double height;

  /// For a `vertical-align:baseline` cell, the distance from the cell's top
  /// to its baseline; null for top/middle/bottom cells.
  final double? baseline;
}

/// The result of [computeCssTableRowHeights].
@immutable
class CssTableRowLayout {
  /// Creates a result.
  const CssTableRowLayout({required this.heights, required this.baselines});

  /// Each row's height.
  final List<double> heights;

  /// Each row's baseline (distance from the row's top) when the row has
  /// baseline-aligned cells; null otherwise.
  final List<double?> baselines;

  /// The height of all rows and the vertical [spacing] between and around
  /// them.
  double gridHeight(double spacing) =>
      heights.fold<double>(0, (sum, height) => sum + height) +
      (heights.isEmpty ? 0 : spacing * (heights.length + 1));
}

/// Computes the height of each of [rowCount] rows.
///
/// A row is as tall as its tallest single-row cell, its [rows] minimum, and
/// the space its baseline-aligned cells need once their baselines line up.
/// A cell spanning several rows that is taller than those rows (and the
/// [spacing] between them) makes them taller.
///
/// A [tableHeight] (the grid height the table's `height` asks for,
/// spacing included) that exceeds the rows gives the extra to the rows:
/// first to rows with a percentage height up to that percentage of the
/// table height, then to the other rows.
///
/// Extra height goes, as in Chrome, to the unconstrained rows (rows without
/// a specified px height, see [CssTableRowHeight.isConstrained]) while there
/// are any, so a row with a specified height keeps it: rows with content in
/// proportion to their heights, or equally when they are all empty. Only
/// when every row is constrained do the constrained rows grow.
CssTableRowLayout computeCssTableRowHeights({
  required int rowCount,
  List<CssTableRowHeight> rows = const [],
  required List<CssTableCellHeight> cells,
  double spacing = 0,
  double? tableHeight,
}) {
  final heights = List<double>.filled(rowCount, 0);
  final ascents = List<double?>.filled(rowCount, null);
  final descents = List<double>.filled(rowCount, 0);
  for (var r = 0; r < rowCount && r < rows.length; r++) {
    final fixed = rows[r].fixed;
    if (fixed != null && fixed.isFinite && fixed > 0) heights[r] = fixed;
  }
  final spanning = <CssTableCellHeight>[];
  for (final cell in cells) {
    if (cell.row < 0 || cell.row >= rowCount) continue;
    final height = cell.height.isFinite ? math.max(0.0, cell.height) : 0.0;
    final baseline = cell.baseline;
    if (baseline != null && cell.rowSpan <= 1) {
      ascents[cell.row] = math.max(ascents[cell.row] ?? 0, baseline);
      descents[cell.row] = math.max(descents[cell.row], height - baseline);
    }
    if (cell.rowSpan > 1 && cell.row + 1 < rowCount) {
      spanning.add(cell);
    } else {
      heights[cell.row] = math.max(heights[cell.row], height);
    }
  }
  for (var r = 0; r < rowCount; r++) {
    final ascent = ascents[r];
    if (ascent != null) {
      heights[r] = math.max(heights[r], ascent + descents[r]);
    }
  }
  // Shorter spans first, like the column widths.
  mergeSort(spanning, compare: (a, b) => a.rowSpan.compareTo(b.rowSpan));
  for (final cell in spanning) {
    final end = math.min(rowCount, cell.row + cell.rowSpan);
    var current = spacing * (end - cell.row - 1);
    for (var r = cell.row; r < end; r++) {
      current += heights[r];
    }
    final missing = cell.height - current;
    if (missing <= 0) continue;
    _distribute(heights, rows, [
      for (var r = cell.row; r < end; r++) r,
    ], missing);
  }
  final target = tableHeight;
  if (target != null && target.isFinite && rowCount > 0) {
    final grid =
        heights.fold<double>(0, (sum, height) => sum + height) +
        spacing * (rowCount + 1);
    var extra = target - grid;
    // Less than a thousandth of a pixel is rounding (a stretched table cell
    // offers its height plus a hair, see stretchedCellConstraints). Growing
    // the rows by it would re-stretch every nested table below.
    if (extra > 1e-3) {
      final rowsArea = target - spacing * (rowCount + 1);
      final percentRows = <int>[];
      final wanted = <double>[];
      for (var r = 0; r < rowCount && r < rows.length; r++) {
        final percent = rows[r].percent;
        if (percent == null || percent <= 0) continue;
        final want = rowsArea * percent / 100 - heights[r];
        if (want <= 0) continue;
        percentRows.add(r);
        wanted.add(want);
      }
      final totalWanted = wanted.fold<double>(0, (sum, want) => sum + want);
      if (totalWanted > 0) {
        final scale = math.min(1.0, extra / totalWanted);
        for (var i = 0; i < percentRows.length; i++) {
          heights[percentRows[i]] += wanted[i] * scale;
        }
        extra -= totalWanted * scale;
      }
      if (extra > 1e-9) {
        bool isPercent(int r) => r < rows.length && (rows[r].percent ?? 0) > 0;
        final others = [
          for (var r = 0; r < rowCount; r++)
            if (!isPercent(r)) r,
        ];
        _distribute(
          heights,
          rows,
          others.isEmpty ? [for (var r = 0; r < rowCount; r++) r] : others,
          extra,
        );
      }
    }
  }
  return CssTableRowLayout(heights: heights, baselines: ascents);
}

/// Adds [extra] to the rows at [indexes], to their unconstrained rows when
/// there are any (see [computeCssTableRowHeights]).
void _distribute(
  List<double> heights,
  List<CssTableRowHeight> rows,
  List<int> indexes,
  double extra,
) {
  final unconstrained = [
    for (final r in indexes)
      if (r >= rows.length || !rows[r].isConstrained) r,
  ];
  _grow(heights, unconstrained.isEmpty ? indexes : unconstrained, extra);
}

/// Adds [extra] to the rows at [indexes]: in proportion to their heights
/// when any is non-empty, else equally.
void _grow(List<double> heights, List<int> indexes, double extra) {
  if (indexes.isEmpty) return;
  var total = 0.0;
  for (final r in indexes) {
    total += heights[r];
  }
  for (final r in indexes) {
    heights[r] += total > 0
        ? extra * heights[r] / total
        : extra / indexes.length;
  }
}

/// The CSS 2.1 table column-width algorithm (§17.5.2), as browsers implement
/// it (Chromium's TablesNG and the CSS Tables 3 draft), as pure functions.
///
/// Every width here is a border-box width in logical pixels: a cell's
/// min-content and max-content widths include its padding and borders, and
/// a cell's specified `width` has its padding and borders added (unless it
/// uses `box-sizing:border-box`). Border spacing is passed separately.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// The largest width a table's max-content width is reported as when
/// percentage columns ask for more than the whole table (a `width="100%"`
/// cell beside another column). Browsers use the same cap; such a table
/// fills whatever width it is offered.
const double cssTableMaxContentCap = 1000000;

/// The width a `<col>` or `<colgroup>` element asks for.
@immutable
class CssTableColumnHint {
  /// Creates a hint: a fixed border-box width in px, a percentage, or none.
  const CssTableColumnHint({this.fixed, this.percent});

  /// The fixed width in px, if the column has one.
  final double? fixed;

  /// The percentage of the table width (0-100), if the column has one.
  final double? percent;

  /// A column without a width.
  static const auto = CssTableColumnHint();

  @override
  bool operator ==(Object other) =>
      other is CssTableColumnHint &&
      other.fixed == fixed &&
      other.percent == percent;

  @override
  int get hashCode => Object.hash(fixed, percent);

  @override
  String toString() =>
      'CssTableColumnHint(${fixed != null ? '${fixed}px' : ''}'
      '${percent != null ? '$percent%' : ''})';
}

/// What one cell contributes to the widths of the columns it spans.
@immutable
class CssTableCellWidth {
  /// Creates a contribution of a cell starting at [column] and spanning
  /// [span] columns.
  const CssTableCellWidth({
    required this.column,
    this.span = 1,
    this.minContent = 0,
    this.softMinContent = 0,
    this.maxContent = 0,
    this.fixed,
    this.percent,
  });

  /// The first column the cell occupies.
  final int column;

  /// How many columns the cell spans (at least 1).
  final int span;

  /// The cell's min-content width (its widest unbreakable content plus its
  /// padding and borders).
  final double minContent;

  /// A minimum width the cell keeps while its table fits its container, but
  /// gives up before the table overflows: the width of fixed-size images,
  /// which a mail view shrinks to fit (like `max-width:100%`) rather than
  /// letting them push the message off screen.
  final double softMinContent;

  /// The cell's max-content width (its content without any line breaks,
  /// plus its padding and borders).
  final double maxContent;

  /// The cell's specified width in px (border-box), if it has one.
  final double? fixed;

  /// The cell's specified percentage width (0-100), if it has one.
  final double? percent;

  @override
  String toString() =>
      'CssTableCellWidth(col $column x$span, min $minContent, '
      'max $maxContent${fixed != null ? ', ${fixed}px' : ''}'
      '${percent != null ? ', $percent%' : ''})';
}

/// The measured min/max widths of one column, after all its cells.
class CssTableColumnMeasure {
  /// Creates a measure; usually computed by [measureCssTableColumns].
  CssTableColumnMeasure({
    this.min = 0,
    this.softMin = 0,
    this.max = 0,
    this.percent,
    this.constrained = false,
  });

  /// The column's min-content width: it is never laid out narrower unless
  /// the table cannot fit at all.
  double min;

  /// The width the column keeps while the table fits (see
  /// [CssTableCellWidth.softMinContent]); at least [min] in effect.
  double softMin;

  /// The column's minimum while the table fits: the larger of [min] and
  /// [softMin].
  double get fittingMin => math.max(min, softMin);

  /// The column's max-content width: what the column asks for.
  double max;

  /// The column's percentage of the table, if any of its cells (or its
  /// `<col>`) asks for one.
  double? percent;

  /// Whether a cell (or `<col>`) gave the column a fixed width.
  bool constrained;

  /// Whether the column is sized as a percentage of the table.
  bool get isPercent => (percent ?? 0) > 0;

  /// Whether the column is neither a percentage nor a fixed column.
  bool get isAuto => !isPercent && !constrained;

  @override
  String toString() =>
      'CssTableColumnMeasure(min $min, max $max'
      '${isPercent ? ', $percent%' : ''}${constrained ? ', fixed' : ''})';
}

/// Measures every column of an automatic-layout table from its cells and
/// `<col>` hints.
///
/// Single-column cells are applied first. Spanning cells are then applied
/// in order of increasing span: a spanning cell's percentage goes to the
/// spanned columns that have none, in proportion to their max-content
/// width, and its min-content and max-content widths are distributed over
/// the spanned columns with [distributeCssTableWidth] (the same rules a
/// table uses for its own width), raising a column only where the cell
/// needs more than the column already has. [spacing] is the horizontal
/// border spacing, which a spanning cell also covers between its columns.
List<CssTableColumnMeasure> measureCssTableColumns({
  required int columnCount,
  List<CssTableColumnHint> hints = const [],
  required List<CssTableCellWidth> cells,
  double spacing = 0,
}) {
  final columns = [
    for (var i = 0; i < columnCount; i++) CssTableColumnMeasure(),
  ];
  for (var i = 0; i < columnCount && i < hints.length; i++) {
    final hint = hints[i];
    final column = columns[i];
    if ((hint.percent ?? 0) > 0) {
      column.percent = hint.percent;
    } else if (hint.fixed != null && hint.fixed! >= 0) {
      column
        ..max = math.max(column.max, hint.fixed!)
        ..constrained = true;
    }
  }
  final spanning = <CssTableCellWidth>[];
  for (final cell in cells) {
    if (cell.column < 0 || cell.column >= columnCount) continue;
    if (cell.span > 1 && cell.column + 1 < columnCount) {
      spanning.add(cell);
      continue;
    }
    final column = columns[cell.column];
    final min = _finite(cell.minContent);
    final soft = _finite(cell.softMinContent);
    final max = math.max(
      math.max(min, soft),
      _finite(cell.fixed ?? cell.maxContent),
    );
    column
      ..min = math.max(column.min, min)
      ..softMin = math.max(column.softMin, soft)
      ..max = math.max(column.max, max);
    if (cell.fixed != null) column.constrained = true;
    final percent = cell.percent ?? 0;
    if (percent > 0) column.percent = math.max(column.percent ?? 0, percent);
  }
  for (final column in columns) {
    column.max = math.max(column.max, column.fittingMin);
  }
  // Narrower spans first, so a wider span sees the columns its narrower
  // neighbours already widened (a stable sort keeps source order).
  mergeSort(spanning, compare: (a, b) => a.span.compareTo(b.span));
  for (final cell in spanning) {
    final end = math.min(columnCount, cell.column + cell.span);
    final span = columns.sublist(cell.column, end);
    final inner = spacing * (span.length - 1);
    _distributeSpanPercent(span, cell.percent ?? 0);
    final cellMin = _finite(cell.minContent) - inner;
    final cellMax =
        math.max(
          _finite(cell.minContent),
          _finite(cell.fixed ?? cell.maxContent),
        ) -
        inner;
    final mins = distributeCssTableWidth(span, cellMin, percentBase: cellMin);
    for (var i = 0; i < span.length; i++) {
      span[i].min = math.max(span[i].min, mins[i]);
    }
    // Only a spanning cell with a width of its own widens fixed columns
    // beyond their widths by its max-content width; an auto-width cell's
    // max-content goes to the auto columns, else the cell wraps (Chrome).
    final maxes = distributeCssTableWidth(
      span,
      cellMax,
      percentBase: cellMax,
      growConstrained: cell.fixed != null,
    );
    for (var i = 0; i < span.length; i++) {
      span[i].max = math.max(span[i].max, math.max(maxes[i], span[i].min));
    }
  }
  // Percentages beyond 100% in total are cut back in column order: a column
  // gets what the columns before it left, and one that gets nothing is
  // sized like an auto column (Chrome, CSS Tables 3).
  var remaining = 100.0;
  for (final column in columns) {
    final percent = column.percent;
    if (percent == null || percent <= 0) continue;
    final clamped = math.min(percent, remaining);
    column.percent = clamped > 0 ? clamped : null;
    remaining = math.max(0.0, remaining - clamped);
  }
  return columns;
}

double _finite(double value) => value.isFinite && value > 0 ? value : 0;

void _distributeSpanPercent(List<CssTableColumnMeasure> span, double percent) {
  if (percent <= 0) return;
  var existing = 0.0;
  for (final column in span) {
    existing += column.percent ?? 0;
  }
  final remaining = percent - existing;
  if (remaining <= 0) return;
  final open = [
    for (final column in span)
      if (!column.isPercent) column,
  ];
  if (open.isEmpty) return;
  final totalMax = open.fold<double>(0, (sum, column) => sum + column.max);
  for (final column in open) {
    final share = totalMax > 0
        ? remaining * column.max / totalMax
        : remaining / open.length;
    column.percent = share;
  }
}

/// Distributes [target] px over [columns] the way browsers distribute a
/// table's width (and a spanning cell's width) over its columns.
///
/// Four "guesses" bound the result: every column at its min-content width;
/// percentage columns at their percentage of [percentBase]; fixed columns
/// at their specified width as well; and every column at its max-content
/// width. A target between two guesses interpolates between them, growing
/// first the percentage columns, then the fixed ones, then the auto ones,
/// each in proportion to how much it can still grow. Width beyond the
/// max-content guess goes to the auto columns in proportion to their
/// max-content widths (equally when those are all zero), else to the fixed
/// columns, else to the percentage columns by their percentages. A target
/// below the min-content guess leaves every column at its minimum (the
/// table is then wider than the target). Without [growConstrained], width
/// beyond the max-content guess never goes to the fixed columns (it is
/// dropped when there are only fixed columns): how a spanning cell without
/// a width of its own distributes its max-content width.
List<double> distributeCssTableWidth(
  List<CssTableColumnMeasure> columns,
  double target, {
  double? percentBase,
  bool growConstrained = true,
}) {
  final count = columns.length;
  if (count == 0) return const [];
  final base = percentBase ?? target;
  final mins = [for (final column in columns) column.min];
  final percentSizes = [
    for (final column in columns)
      column.isPercent
          ? math.max(column.min, base * column.percent! / 100)
          : column.min,
  ];
  final specified = [
    for (var i = 0; i < count; i++)
      columns[i].isPercent
          ? percentSizes[i]
          : columns[i].constrained
          ? math.max(columns[i].min, columns[i].max)
          : columns[i].min,
  ];
  final maxes = [
    for (var i = 0; i < count; i++)
      columns[i].isPercent
          ? percentSizes[i]
          : math.max(columns[i].min, columns[i].max),
  ];
  double sum(List<double> values) =>
      values.fold<double>(0, (total, value) => total + value);
  final minSum = sum(mins);
  if (!target.isFinite || target <= minSum) return mins;
  final percentSum = sum(percentSizes);
  final specifiedSum = sum(specified);
  final maxSum = sum(maxes);

  List<double> interpolate(List<double> from, List<double> to, double extra) {
    final growth = [for (var i = 0; i < count; i++) to[i] - from[i]];
    final total = sum(growth);
    if (total <= 0) return from;
    return [
      for (var i = 0; i < count; i++) from[i] + extra * growth[i] / total,
    ];
  }

  if (target <= percentSum) {
    return interpolate(mins, percentSizes, target - minSum);
  }
  if (target <= specifiedSum) {
    return interpolate(percentSizes, specified, target - percentSum);
  }
  if (target <= maxSum) {
    return interpolate(specified, maxes, target - specifiedSum);
  }
  final excess = target - maxSum;
  final result = [...maxes];
  void give(List<int> indexes, double Function(int index) weight) {
    var total = 0.0;
    for (final i in indexes) {
      total += weight(i);
    }
    for (final i in indexes) {
      result[i] += total > 0
          ? excess * weight(i) / total
          : excess / indexes.length;
    }
  }

  final auto = [
    for (var i = 0; i < count; i++)
      if (columns[i].isAuto) i,
  ];
  final fixed = [
    for (var i = 0; i < count; i++)
      if (!columns[i].isPercent && columns[i].constrained) i,
  ];
  final percent = [
    for (var i = 0; i < count; i++)
      if (columns[i].isPercent) i,
  ];
  if (auto.isNotEmpty) {
    give(auto, (i) => maxes[i]);
  } else if (fixed.isNotEmpty && !growConstrained) {
    // The spanning cell wraps instead.
  } else if (fixed.isNotEmpty) {
    give(fixed, (i) => maxes[i]);
  } else if (percent.isNotEmpty) {
    give(percent, (i) => columns[i].percent!);
  } else {
    give([for (var i = 0; i < count; i++) i], (_) => 1);
  }
  return result;
}

/// The min-content width of a table grid with [columns] and horizontal
/// border [spacing] (spacing included on both outer edges). With [soft],
/// the columns' soft minimums count too (the narrowest the grid keeps while
/// it fits).
double cssTableMinContent(
  List<CssTableColumnMeasure> columns, {
  double spacing = 0,
  bool soft = false,
}) {
  if (columns.isEmpty) return 0;
  return columns.fold<double>(
        0,
        (sum, column) => sum + (soft ? column.fittingMin : column.min),
      ) +
      spacing * (columns.length + 1);
}

/// The max-content width of a table grid with [columns] and horizontal
/// border [spacing].
///
/// Percentage columns raise it the way browsers do: a 25% column whose
/// content needs 100px asks for a 400px table, and the other columns ask
/// for the table their max-content widths need beside the percentages. A
/// percentage total of 100% beside other content asks for
/// [cssTableMaxContentCap] (the table fills its container). With
/// [percentages] false the percentages are ignored (a table laid out
/// without a width bound, where a percentage behaves as `auto`).
double cssTableMaxContent(
  List<CssTableColumnMeasure> columns, {
  double spacing = 0,
  bool percentages = true,
}) {
  if (columns.isEmpty) return 0;
  var sumMax = 0.0;
  for (final column in columns) {
    sumMax += math.max(column.min, column.max);
  }
  var width = sumMax;
  if (percentages) {
    var remaining = 100.0;
    var nonPercentMax = 0.0;
    var percentNeed = 0.0;
    for (final column in columns) {
      if (column.isPercent) {
        final percent = math.min(column.percent!, remaining);
        if (percent > 0) {
          percentNeed = math.max(percentNeed, column.max * 100 / percent);
        }
        remaining -= percent;
      } else {
        nonPercentMax += math.max(column.min, column.max);
      }
    }
    if (nonPercentMax > 0) {
      percentNeed = math.max(
        percentNeed,
        remaining <= 0.0001
            ? cssTableMaxContentCap
            : nonPercentMax * 100 / remaining,
      );
    }
    width = math.max(width, math.min(percentNeed, cssTableMaxContentCap));
  }
  return width + spacing * (columns.length + 1);
}

/// The width a table asks for: its specified width, a percentage of its
/// containing block, or neither (`auto`).
@immutable
class CssTableWidth {
  const CssTableWidth._(this.fixed, this.percent, [this.offset = 0]);

  /// A table without a specified width (shrink-to-fit).
  static const auto = CssTableWidth._(null, null);

  /// A table [px] wide (its grid: the table's padding and borders are not
  /// included).
  const CssTableWidth.fixed(double px) : this._(px, null);

  /// A table [percent]% of its containing block wide, plus [offset] px (the
  /// fixed part of a math function such as `calc(100% - 20px)`).
  const CssTableWidth.percent(double percent, {double offset = 0})
    : this._(null, percent, offset);

  /// The fixed width, if any.
  final double? fixed;

  /// The percentage, if any.
  final double? percent;

  /// The px added to the resolved [percent]; 0 for a plain percentage.
  final double offset;

  /// Whether the width is `auto`.
  bool get isAuto => fixed == null && percent == null;

  /// The width a [percent] width resolves to against [basis] (the
  /// containing block), less [inset]; never below zero. Null for a fixed
  /// or `auto` width.
  double? resolvePercent(double basis, {double inset = 0}) {
    final percent = this.percent;
    if (percent == null) return null;
    return math.max(0.0, basis * percent / 100 + offset - inset);
  }

  @override
  bool operator ==(Object other) =>
      other is CssTableWidth &&
      other.fixed == fixed &&
      other.percent == percent &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(fixed, percent, offset);

  @override
  String toString() => fixed != null
      ? 'CssTableWidth(${fixed}px)'
      : percent != null
      ? offset == 0
            ? 'CssTableWidth($percent%)'
            : 'CssTableWidth($percent% + ${offset}px)'
      : 'CssTableWidth.auto';
}

/// The result of [layoutCssTableColumns].
@immutable
class CssTableColumnLayout {
  /// Creates a layout result.
  const CssTableColumnLayout({
    required this.width,
    required this.columns,
    required this.minContent,
    required this.spacing,
  });

  /// The grid width, spacing included.
  final double width;

  /// Each column's width.
  final List<double> columns;

  /// The grid's min-content width (with the spacing asked for).
  final double minContent;

  /// The horizontal border spacing used: the spacing asked for, or less
  /// when the table had to give it up to fit its container.
  final double spacing;
}

/// Lays out the columns of a table grid offered [available] px (its
/// containing block's width minus the table's own margins, padding and
/// borders; infinite when unbounded).
///
/// [width] is the table's specified width. [percentBasis] is the width a
/// percentage table width resolves against (the containing block; it
/// defaults to [available]), and [inset] is what the table's padding and
/// borders take from a percentage width. [minWidth] and [maxWidth] clamp
/// the width like `min-width`/`max-width` (in grid px). An `auto` table is
/// as wide as its max-content width, but no wider than [available] and no
/// narrower than its min-content width; a table with a width is that wide,
/// but never narrower than its min-content width.
///
/// With [fixedLayout] (`table-layout:fixed` on a table with a width), the
/// columns come from [hints] and the [firstRow] cells only, and content
/// does not change them.
///
/// When even the minimum widths do not fit [available], the border spacing
/// shrinks (down to nothing) first, then the columns' soft minimums
/// (fixed-size images shrink), and then the grid overflows its container
/// with every column at its min-content width, so a long word is not broken
/// (as in browsers). With [squeeze] (a table whose author width is wider
/// than its container) the columns instead narrow below their min-content
/// widths, in proportion to them, so the table fits.
CssTableColumnLayout layoutCssTableColumns({
  required List<CssTableColumnMeasure> columns,
  required double available,
  CssTableWidth width = CssTableWidth.auto,
  double? percentBasis,
  double inset = 0,
  double? minWidth,
  double? maxWidth,
  double spacing = 0,
  bool squeeze = false,
}) {
  final count = columns.length;
  if (count == 0) {
    return CssTableColumnLayout(
      width: 0,
      columns: const [],
      minContent: 0,
      spacing: spacing,
    );
  }
  final bounded = available.isFinite;
  final minContent = cssTableMinContent(columns, spacing: spacing, soft: true);
  double? specified = width.fixed;
  if (width.percent != null) {
    final basis = percentBasis ?? available;
    if (basis.isFinite) {
      specified = width.resolvePercent(basis, inset: inset);
    }
  }
  double used;
  if (specified != null) {
    used = specified;
  } else {
    final maxContent = cssTableMaxContent(
      columns,
      spacing: spacing,
      percentages: bounded,
    );
    used = bounded ? math.min(maxContent, available) : maxContent;
  }
  if (maxWidth != null && maxWidth.isFinite && used > maxWidth) {
    used = maxWidth;
  }
  if (minWidth != null && minWidth.isFinite && used < minWidth) {
    used = minWidth;
  }
  if (used < minContent) used = minContent;
  final outerSpacing = spacing * (count + 1);
  if (bounded && used > available && minContent > available) {
    // Too narrow even for the minimum widths: give up spacing first, then
    // the soft minimums (shrinking fixed-size images), and only then
    // overflow with every column at its min-content width.
    final hardSum = columns.fold<double>(0, (sum, column) => sum + column.min);
    final softExtra = minContent - outerSpacing - hardSum;
    final fittedSpacing = math.max(
      0.0,
      (available - hardSum - softExtra) / (count + 1),
    );
    final usedSpacing = math.min(spacing, fittedSpacing);
    final room = available - usedSpacing * (count + 1) - hardSum;
    final factor = softExtra > 0 ? (room / softExtra).clamp(0.0, 1.0) : 0.0;
    final mins = [
      for (final column in columns)
        column.min + (column.fittingMin - column.min) * factor,
    ];
    final sum = mins.fold<double>(0, (total, min) => total + min);
    final fitted = available - usedSpacing * (count + 1);
    if (squeeze && sum > fitted && sum > 0) {
      // A table designed wider than its container (a fixed-width desktop
      // layout on a phone) narrows every column in proportion to its
      // minimum, breaking words, instead of running off screen.
      final scale = math.max(0.0, fitted) / sum;
      return CssTableColumnLayout(
        width: available,
        columns: [for (final min in mins) min * scale],
        minContent: minContent,
        spacing: usedSpacing,
      );
    }
    return CssTableColumnLayout(
      width: math.max(available, sum + usedSpacing * (count + 1)),
      columns: mins,
      minContent: minContent,
      spacing: usedSpacing,
    );
  }
  final target = math.max(0.0, used - outerSpacing);
  return CssTableColumnLayout(
    width: used,
    columns: distributeCssTableWidth([
      for (final column in columns)
        CssTableColumnMeasure(
          min: column.fittingMin,
          max: math.max(column.max, column.fittingMin),
          percent: column.percent,
          constrained: column.constrained,
        ),
    ], target),
    minContent: minContent,
    spacing: spacing,
  );
}

/// The column widths of a `table-layout:fixed` table [target] px wide (its
/// grid without border spacing).
///
/// [columns] holds, per column, the fixed px width or percentage that its
/// `<col>` or first-row cell asks for (a spanning first-row cell's fixed
/// width is shared equally by its columns before this is called). Fixed
/// columns take their width, percentage columns their share of [target]
/// (shrunk to fit beside the fixed ones), and the auto columns share the
/// rest equally. Width left over without auto columns goes to the fixed
/// columns in proportion to their widths, else to the percentage columns.
List<double> distributeFixedCssTableWidth(
  List<CssTableColumnHint> columns,
  double target,
) {
  final count = columns.length;
  if (count == 0) return const [];
  final result = List<double>.filled(count, 0);
  var fixedSum = 0.0;
  final percentIndexes = <int>[];
  final autoIndexes = <int>[];
  for (var i = 0; i < count; i++) {
    final hint = columns[i];
    if ((hint.percent ?? 0) > 0) {
      percentIndexes.add(i);
    } else if (hint.fixed != null) {
      result[i] = math.max(0, hint.fixed!);
      fixedSum += result[i];
    } else {
      autoIndexes.add(i);
    }
  }
  var remaining = math.max(0.0, target - fixedSum);
  var percentSum = 0.0;
  for (final i in percentIndexes) {
    result[i] = target * columns[i].percent! / 100;
    percentSum += result[i];
  }
  if (percentSum > remaining && percentSum > 0) {
    final scale = remaining / percentSum;
    for (final i in percentIndexes) {
      result[i] *= scale;
    }
    percentSum = remaining;
  }
  remaining -= percentSum;
  if (remaining <= 0) return result;
  if (autoIndexes.isNotEmpty) {
    for (final i in autoIndexes) {
      result[i] = remaining / autoIndexes.length;
    }
  } else if (fixedSum > 0) {
    for (var i = 0; i < count; i++) {
      if (!percentIndexes.contains(i)) {
        result[i] += remaining * result[i] / fixedSum;
      }
    }
  } else if (percentSum > 0) {
    final total = percentSum;
    for (final i in percentIndexes) {
      result[i] += remaining * result[i] / total;
    }
  } else {
    for (var i = 0; i < count; i++) {
      result[i] += remaining / count;
    }
  }
  return result;
}

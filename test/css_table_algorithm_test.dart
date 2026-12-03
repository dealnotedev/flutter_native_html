// Pure-function tests of the CSS table engine: column widths (CSS 2.1
// §17.5.2.2 as Chrome's TablesNG implements it), grid placement, row heights
// and collapsed-border conflict resolution.
//
// Widths are border-box widths. Where a comment gives "Chrome", it is the
// column width Chrome computes for the equivalent markup (cell padding 0,
// border-spacing 0 unless stated).

import 'dart:ui' show Color;

import 'package:flutter_native_html/src/rendering/layout/css_table/collapsed_borders.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/column_widths.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/row_heights.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/table_grid.dart';
import 'package:flutter_test/flutter_test.dart';

List<CssTableColumnMeasure> _columns(
  List<({double min, double max})> cells, {
  List<double?> fixed = const [],
  List<double?> percent = const [],
}) => measureCssTableColumns(
  columnCount: cells.length,
  cells: [
    for (var i = 0; i < cells.length; i++)
      CssTableCellWidth(
        column: i,
        minContent: cells[i].min,
        maxContent: cells[i].max,
        fixed: i < fixed.length ? fixed[i] : null,
        percent: i < percent.length ? percent[i] : null,
      ),
  ],
);

Matcher _widths(List<double> expected) => pairwise(
  expected,
  (double actual, double wanted) => (actual - wanted).abs() < 0.05,
);

Matcher pairwise<T>(List<T> expected, bool Function(T, T) equal) =>
    predicate<List<T>>(
      (actual) =>
          actual.length == expected.length &&
          [
            for (var i = 0; i < actual.length; i++)
              equal(actual[i], expected[i]),
          ].every((ok) => ok),
      'widths $expected',
    );

void main() {
  group('column widths', () {
    // Qty | Description | Price: min 30/100/50, max 40/400/80.
    final invoice = [
      (min: 30.0, max: 40.0),
      (min: 100.0, max: 400.0),
      (min: 50.0, max: 80.0),
    ];

    test('an auto table that fits is as wide as its max-content', () {
      // Chrome: <table> in a 600px body: 40 | 400 | 80, table 520px.
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 600,
      );
      expect(layout.width, 520);
      expect(layout.columns, _widths([40, 400, 80]));
    });

    test('extra width goes to auto columns in proportion to max-content', () {
      // Chrome: <table width="600">: 46.15 | 461.54 | 92.31 (not 200 x 3).
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 800,
        width: const CssTableWidth.fixed(600),
      );
      expect(layout.width, 600);
      expect(layout.columns, _widths([46.15, 461.54, 92.31]));
    });

    test('a percentage table width resolves against its container', () {
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 600,
        width: const CssTableWidth.percent(100),
      );
      expect(layout.width, 600);
      expect(layout.columns, _widths([46.15, 461.54, 92.31]));
    });

    test('a narrow container grows columns from min-content by their '
        'max - min', () {
      // Chrome, 300px container: 33.53 | 205.88 | 60.59.
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 300,
      );
      expect(layout.width, 300);
      expect(layout.columns, _widths([33.53, 205.88, 60.59]));
    });

    test('a table never gets narrower than its min-content width', () {
      // Chrome: <table width="100"> with min-content 180 is 180px wide.
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 600,
        width: const CssTableWidth.fixed(100),
      );
      expect(layout.width, 180);
      expect(layout.columns, _widths([30, 100, 50]));
    });

    test('a container narrower than min-content overflows at min-content', () {
      // Chrome: the table overflows a 90px body at its 180px min-content
      // width rather than breaking words.
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 90,
      );
      expect(layout.width, 180);
      expect(layout.columns, _widths([30, 100, 50]));
      expect(layout.minContent, 180);
    });

    test('border spacing gives way before the columns overflow', () {
      // 180px of columns and 4 x 10px of spacing in 200px: the spacing
      // shrinks to 5px so the content still fits.
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 200,
        spacing: 10,
      );
      expect(layout.width, 200);
      expect(layout.spacing, 5);
      expect(layout.columns, _widths([30, 100, 50]));
    });

    test('cell spacing is added around and between the columns', () {
      // Chrome, cellspacing="2": 40 | 400 | 80 in a 528px table; widths do
      // not jump because of the spacing.
      final layout = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 600,
        spacing: 2,
      );
      expect(layout.width, 528);
      expect(layout.columns, _widths([40, 400, 80]));
    });

    test('percentage, fixed and auto columns share a fixed table', () {
      // Chrome, <table width="600">: <td width="20%"> | <td width="100"> |
      // <td>: 120 | 100 | 380.
      final layout = layoutCssTableColumns(
        columns: _columns(
          [(min: 10, max: 50), (min: 20, max: 20), (min: 50, max: 300)],
          fixed: [null, 100],
          percent: [20],
        ),
        available: 800,
        width: const CssTableWidth.fixed(600),
      );
      expect(layout.columns, _widths([120, 100, 380]));
    });

    test('a 100% cell beside an auto cell fills the table and squeezes the '
        'other cell to its min-content', () {
      // Chrome: <table><tr><td width="100%">a</td><td>long text</td> in a
      // 600px body: the table is 600px and the auto cell is min-content.
      final columns = _columns(
        [(min: 10, max: 50), (min: 20, max: 100)],
        percent: [100],
      );
      expect(cssTableMaxContent(columns), cssTableMaxContentCap);
      final layout = layoutCssTableColumns(columns: columns, available: 600);
      expect(layout.width, 600);
      expect(layout.columns, _widths([580, 20]));
    });

    test('a lone percentage cell does not stretch an auto table', () {
      // Chrome: <table><tr><td width="100%">hi</td></tr></table> is as wide
      // as "hi".
      final layout = layoutCssTableColumns(
        columns: _columns([(min: 10, max: 50)], percent: [100]),
        available: 600,
      );
      expect(layout.width, 50);
    });

    test('a percentage column asks for a table wide enough for it', () {
      // 25% of the table must hold 100px of content: 400px table.
      final columns = _columns(
        [(min: 10, max: 100), (min: 10, max: 100)],
        percent: [25],
      );
      expect(cssTableMaxContent(columns), 400);
    });

    test('equal percentage columns split the table', () {
      final layout = layoutCssTableColumns(
        columns: _columns(
          [(min: 10, max: 30), (min: 10, max: 300)],
          percent: [50, 50],
        ),
        available: 600,
        width: const CssTableWidth.percent(100),
      );
      expect(layout.columns, _widths([300, 300]));
    });

    test('a fixed-width column takes its width before auto columns grow', () {
      // Chrome, 400px table: <td width="100">x</td><td>text</td> -> the
      // auto column absorbs the rest (100 | 300).
      final layout = layoutCssTableColumns(
        columns: _columns(
          [(min: 10, max: 10), (min: 40, max: 120)],
          fixed: [100],
        ),
        available: 800,
        width: const CssTableWidth.fixed(400),
      );
      expect(layout.columns, _widths([100, 300]));
    });

    test('an empty auto column absorbs extra width before fixed columns', () {
      final layout = layoutCssTableColumns(
        columns: _columns(
          [(min: 0, max: 0), (min: 10, max: 10)],
          fixed: [null, 200],
        ),
        available: 800,
        width: const CssTableWidth.fixed(600),
      );
      expect(layout.columns, _widths([400, 200]));
    });

    test('max-width and min-width clamp an auto table', () {
      final capped = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 600,
        maxWidth: 300,
      );
      expect(capped.width, 300);
      final widened = layoutCssTableColumns(
        columns: _columns(invoice),
        available: 800,
        minWidth: 600,
      );
      expect(widened.width, 600);
    });

    test('an unbounded container treats percentages as auto', () {
      final layout = layoutCssTableColumns(
        columns: _columns(
          [(min: 10, max: 50), (min: 20, max: 100)],
          percent: [100],
        ),
        available: double.infinity,
        width: const CssTableWidth.percent(100),
      );
      expect(layout.width, 150);
    });
  });

  group('spanning cells', () {
    test('a colspan cell distributes its excess by max-content', () {
      // Columns max 50 and 100 under a colspan=2 cell asking for 300:
      // 100 | 200 (Chrome distributes the excess in proportion to max).
      final columns = measureCssTableColumns(
        columnCount: 2,
        cells: const [
          CssTableCellWidth(
            column: 0,
            span: 2,
            minContent: 60,
            maxContent: 300,
          ),
          CssTableCellWidth(column: 0, minContent: 20, maxContent: 50),
          CssTableCellWidth(column: 1, minContent: 40, maxContent: 100),
        ],
      );
      expect([for (final c in columns) c.max], _widths([100, 200]));
      expect([for (final c in columns) c.min], _widths([20, 40]));
    });

    test('a short colspan header leaves the column widths alone', () {
      // Widths change continuously: one colspan row that fits changes
      // nothing (it used to switch 56/426/112 to 198 x 3).
      final plain = measureCssTableColumns(
        columnCount: 3,
        cells: const [
          CssTableCellWidth(column: 0, minContent: 30, maxContent: 40),
          CssTableCellWidth(column: 1, minContent: 100, maxContent: 400),
          CssTableCellWidth(column: 2, minContent: 50, maxContent: 80),
        ],
      );
      final spanned = measureCssTableColumns(
        columnCount: 3,
        cells: const [
          CssTableCellWidth(column: 0, span: 3, minContent: 60, maxContent: 90),
          CssTableCellWidth(column: 0, minContent: 30, maxContent: 40),
          CssTableCellWidth(column: 1, minContent: 100, maxContent: 400),
          CssTableCellWidth(column: 2, minContent: 50, maxContent: 80),
        ],
      );
      final a = layoutCssTableColumns(columns: plain, available: 600);
      final b = layoutCssTableColumns(columns: spanned, available: 600);
      expect(b.columns, _widths(a.columns));
    });

    test('a colspan min-content grows the spanned columns by max - min', () {
      final columns = measureCssTableColumns(
        columnCount: 2,
        cells: const [
          CssTableCellWidth(column: 0, minContent: 50, maxContent: 100),
          CssTableCellWidth(column: 1, minContent: 50, maxContent: 300),
          CssTableCellWidth(
            column: 0,
            span: 2,
            minContent: 300,
            maxContent: 300,
          ),
        ],
      );
      expect([for (final c in columns) c.min], _widths([83.33, 216.67]));
    });

    test('the spacing between spanned columns counts toward the span', () {
      final columns = measureCssTableColumns(
        columnCount: 2,
        spacing: 10,
        cells: const [
          CssTableCellWidth(column: 0, minContent: 0, maxContent: 50),
          CssTableCellWidth(column: 1, minContent: 0, maxContent: 50),
          CssTableCellWidth(column: 0, span: 2, minContent: 0, maxContent: 110),
        ],
      );
      expect([for (final c in columns) c.max], _widths([50, 50]));
    });

    test('a spanning percentage goes to the spanned columns without one', () {
      final columns = measureCssTableColumns(
        columnCount: 2,
        cells: const [
          CssTableCellWidth(
            column: 0,
            minContent: 0,
            maxContent: 100,
            percent: 20,
          ),
          CssTableCellWidth(column: 1, minContent: 0, maxContent: 100),
          CssTableCellWidth(
            column: 0,
            span: 2,
            minContent: 0,
            maxContent: 10,
            percent: 60,
          ),
        ],
      );
      expect(columns[1].percent, closeTo(40, 0.01));
    });
  });

  group('table-layout:fixed', () {
    test('fixed, percentage and auto columns', () {
      // Chrome, <table style="table-layout:fixed;width:600px"> with first
      // row widths 100px | 20% | auto | auto: 100 | 120 | 190 | 190.
      final widths = distributeFixedCssTableWidth(const [
        CssTableColumnHint(fixed: 100),
        CssTableColumnHint(percent: 20),
        CssTableColumnHint.auto,
        CssTableColumnHint.auto,
      ], 600);
      expect(widths, _widths([100, 120, 190, 190]));
    });

    test('without auto columns the fixed columns grow by their widths', () {
      final widths = distributeFixedCssTableWidth(const [
        CssTableColumnHint(fixed: 100),
        CssTableColumnHint(fixed: 300),
      ], 600);
      expect(widths, _widths([150, 450]));
    });

    test('percentages shrink to fit beside fixed columns', () {
      final widths = distributeFixedCssTableWidth(const [
        CssTableColumnHint(fixed: 400),
        CssTableColumnHint(percent: 50),
      ], 600);
      expect(widths, _widths([400, 200]));
    });
  });

  group('grid placement', () {
    test('rowspans push later cells to the next free column', () {
      final grid = placeCssTableCells([
        (groupEnd: 2, cells: [(rows: 2, columns: 1), (rows: 1, columns: 1)]),
        (groupEnd: 2, cells: [(rows: 1, columns: 1)]),
      ])!;
      expect(grid.columns, 2);
      expect(grid.cells[2], (row: 1, column: 1, rows: 1, columns: 1));
    });

    test('rowspan=0 and long spans stop at the row group end', () {
      final grid = placeCssTableCells([
        (groupEnd: 2, cells: [(rows: 0, columns: 1)]),
        (groupEnd: 2, cells: [(rows: 1, columns: 1)]),
        (groupEnd: 3, cells: [(rows: 9, columns: 1)]),
      ])!;
      expect(grid.cells[0].rows, 2);
      expect(grid.cells[2], (row: 2, column: 0, rows: 1, columns: 1));
    });

    test('a hostile colspan exceeds the grid budget', () {
      expect(
        placeCssTableCells([
          (groupEnd: 1, cells: [(rows: 1, columns: cssTableMaxColumns + 1)]),
        ]),
        isNull,
      );
    });
  });

  group('row heights', () {
    test('a row is as tall as its tallest cell or its specified height', () {
      final rows = computeCssTableRowHeights(
        rowCount: 2,
        rows: const [CssTableRowHeight(fixed: 50)],
        cells: const [
          CssTableCellHeight(row: 0, height: 20),
          CssTableCellHeight(row: 1, height: 30),
          CssTableCellHeight(row: 1, height: 10),
        ],
      );
      expect(rows.heights, [50, 30]);
    });

    test('baseline cells line up their baselines', () {
      // A 40px cell with its baseline at 30 and a 25px cell with its
      // baseline at 10: the baselines meet 30px down, the short cell moves
      // 20px down and the row is 30 + max(10, 15) = 45px high.
      final rows = computeCssTableRowHeights(
        rowCount: 1,
        cells: const [
          CssTableCellHeight(row: 0, height: 40, baseline: 30),
          CssTableCellHeight(row: 0, height: 25, baseline: 10),
        ],
      );
      expect(rows.baselines.single, 30);
      expect(rows.heights.single, 45);
    });

    test('a tall rowspan cell grows the rows it spans', () {
      final rows = computeCssTableRowHeights(
        rowCount: 2,
        spacing: 2,
        cells: const [
          CssTableCellHeight(row: 0, height: 20),
          CssTableCellHeight(row: 1, height: 60),
          CssTableCellHeight(row: 0, rowSpan: 2, height: 162),
        ],
      );
      // 80px of rows + 2px spacing need 80px more, split 20:60.
      expect(rows.heights, _widths([40, 120]));
    });

    test('extra table height goes to percentage rows first', () {
      // A single-column table 300px tall with an empty height="100%"
      // spacer row between two 50px rows: the spacer takes the rest.
      final rows = computeCssTableRowHeights(
        rowCount: 3,
        rows: const [
          CssTableRowHeight.auto,
          CssTableRowHeight(percent: 100),
          CssTableRowHeight.auto,
        ],
        cells: const [
          CssTableCellHeight(row: 0, height: 50),
          CssTableCellHeight(row: 1, height: 0),
          CssTableCellHeight(row: 2, height: 50),
        ],
        tableHeight: 300,
      );
      expect(rows.heights, _widths([50, 200, 50]));
    });

    test('extra table height grows the rows with content proportionally', () {
      final rows = computeCssTableRowHeights(
        rowCount: 2,
        cells: const [
          CssTableCellHeight(row: 0, height: 10),
          CssTableCellHeight(row: 1, height: 30),
        ],
        tableHeight: 80,
      );
      expect(rows.heights, _widths([20, 60]));
    });
  });

  group('collapsed borders', () {
    const red = Color(0xffff0000);
    const blue = Color(0xff0000ff);
    CssCollapsedBorder border(
      double width, {
      String style = 'solid',
      Color color = red,
      CssBorderOrigin origin = CssBorderOrigin.cell,
    }) => CssCollapsedBorder(
      width: width,
      color: color,
      style: style,
      origin: origin,
    );

    test('hidden suppresses every border on the edge', () {
      expect(
        resolveCssCollapsedBorder([border(10), border(1, style: 'hidden')]),
        isNull,
      );
    });

    test('the wider border wins', () {
      expect(
        resolveCssCollapsedBorder([border(1), border(3, color: blue)])?.color,
        blue,
      );
    });

    test('style precedence breaks width ties', () {
      const order = [
        'double',
        'solid',
        'dashed',
        'dotted',
        'ridge',
        'outset',
        'groove',
        'inset',
      ];
      for (var i = 0; i < order.length - 1; i++) {
        final winner = resolveCssCollapsedBorder([
          border(3, style: order[i + 1]),
          border(3, style: order[i], color: blue),
        ]);
        expect(
          winner?.style,
          order[i],
          reason: '${order[i]} > ${order[i + 1]}',
        );
      }
      expect(
        resolveCssCollapsedBorder([border(3, style: 'none'), border(1)])?.width,
        1,
      );
    });

    test('a cell beats its row, row group, column and table on ties', () {
      const origins = CssBorderOrigin.values;
      for (var i = 1; i < origins.length; i++) {
        final winner = resolveCssCollapsedBorder([
          border(2, origin: origins[i - 1]),
          border(2, origin: origins[i], color: blue),
        ]);
        expect(winner?.origin, origins[i]);
      }
    });

    test('adjacent cells share one border instead of doubling it', () {
      const cell = CssCollapsedSides(
        top: CssCollapsedBorder(width: 10, color: red),
        right: CssCollapsedBorder(width: 10, color: red),
        bottom: CssCollapsedBorder(width: 10, color: red),
        left: CssCollapsedBorder(width: 10, color: red),
      );
      final grid = resolveCssCollapsedBorders(
        rows: 1,
        columns: 2,
        cells: const [
          (row: 0, column: 0, rows: 1, columns: 1, sides: cell),
          (row: 0, column: 1, rows: 1, columns: 1, sides: cell),
        ],
      );
      // One 10px border between the cells: each gives up 5px.
      expect(grid.vertical(0, 1)?.width, 10);
      expect(grid.cellInsets(0, 0, 1, 1).right, 5);
      expect(grid.cellInsets(0, 1, 1, 1).left, 5);
    });

    test('on equal borders the left cell wins (the right one in rtl)', () {
      const left = CssCollapsedSides(
        right: CssCollapsedBorder(width: 2, color: red),
      );
      const right = CssCollapsedSides(
        left: CssCollapsedBorder(width: 2, color: blue),
      );
      List<CssCollapsedCell> cells() => const [
        (row: 0, column: 0, rows: 1, columns: 1, sides: left),
        (row: 0, column: 1, rows: 1, columns: 1, sides: right),
      ];
      expect(
        resolveCssCollapsedBorders(
          rows: 1,
          columns: 2,
          cells: cells(),
        ).vertical(0, 1)?.color,
        red,
      );
      expect(
        resolveCssCollapsedBorders(
          rows: 1,
          columns: 2,
          cells: cells(),
          rtl: true,
        ).vertical(0, 1)?.color,
        blue,
      );
    });

    test('row borders reach the row edges, not between its cells', () {
      final grid = resolveCssCollapsedBorders(
        rows: 2,
        columns: 2,
        cells: const [
          (
            row: 0,
            column: 0,
            rows: 1,
            columns: 1,
            sides: CssCollapsedSides.none,
          ),
          (
            row: 0,
            column: 1,
            rows: 1,
            columns: 1,
            sides: CssCollapsedSides.none,
          ),
          (
            row: 1,
            column: 0,
            rows: 1,
            columns: 1,
            sides: CssCollapsedSides.none,
          ),
          (
            row: 1,
            column: 1,
            rows: 1,
            columns: 1,
            sides: CssCollapsedSides.none,
          ),
        ],
        rowBorders: const [
          CssCollapsedSides(
            bottom: CssCollapsedBorder(width: 1, color: red),
            left: CssCollapsedBorder(width: 1, color: red),
          ),
        ],
      );
      expect(grid.horizontal(1, 0)?.origin, CssBorderOrigin.row);
      expect(grid.horizontal(1, 1)?.origin, CssBorderOrigin.row);
      expect(grid.vertical(0, 0)?.origin, CssBorderOrigin.row);
      expect(grid.vertical(0, 1), isNull);
    });

    test('no border inside a spanning cell', () {
      const all = CssCollapsedSides(
        top: CssCollapsedBorder(width: 1, color: red),
        right: CssCollapsedBorder(width: 1, color: red),
        bottom: CssCollapsedBorder(width: 1, color: red),
        left: CssCollapsedBorder(width: 1, color: red),
      );
      final grid = resolveCssCollapsedBorders(
        rows: 2,
        columns: 2,
        cells: const [
          (row: 0, column: 0, rows: 2, columns: 1, sides: all),
          (row: 0, column: 1, rows: 1, columns: 1, sides: all),
          (row: 1, column: 1, rows: 1, columns: 1, sides: all),
        ],
      );
      expect(grid.horizontal(1, 0), isNull);
      expect(grid.horizontal(1, 1)?.width, 1);
    });
  });
}

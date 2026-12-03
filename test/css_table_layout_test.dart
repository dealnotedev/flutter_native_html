// Geometry of the CSS table engine in rendered messages, against the values
// Chrome computes for the same markup. The test font draws every glyph one
// em wide (14px at the default size), so text widths are exact: a word of n
// letters is 14n px wide. A line of 14px text is 14px high (line-height
// normal: the test font's ascent plus descent is one em, as for Ahem in
// Chrome).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderDecoratedBox;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 600,
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    ),
  ),
);

Rect _rect(WidgetTester tester, String text) =>
    tester.getRect(find.text(text, findRichText: true));

List<double> _columns(WidgetTester tester, {int index = 0}) => tester
    .renderObjectList<RenderCssTable>(find.byType(CssTable))
    .elementAt(index)
    .debugColumnWidths;

Matcher _widths(List<double> expected) => predicate<List<double>>(
  (actual) =>
      actual.length == expected.length &&
      [
        for (var i = 0; i < actual.length; i++)
          (actual[i] - expected[i]).abs() < 0.1,
      ].every((ok) => ok),
  'column widths $expected',
);

const _invoice =
    '<tr><td>Qty</td><td>Description of the item</td><td>Price</td></tr>';

void main() {
  group('column widths', () {
    testWidgets('auto columns share spare width by max-content', (
      tester,
    ) async {
      // Max-content 42 | 322 | 70 (3, 23 and 5 letters). Chrome, 600px:
      // the spare 166px goes 42:322:70, i.e. 58.1 | 445.2 | 96.8 (they
      // used to get 200px each, wrapping the description).
      await _pump(
        tester,
        '<table width="600" cellpadding="0" cellspacing="0">$_invoice</table>',
      );
      expect(_columns(tester), _widths([58.06, 445.16, 96.77]));
      expect(_rect(tester, 'Description of the item').height, 14);
    });

    testWidgets('an auto table is as wide as its content', (tester) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0">$_invoice</table>',
      );
      expect(_columns(tester), _widths([42, 322, 70]));
      expect(tester.getSize(find.byType(CssTable)).width, 434);
    });

    testWidgets('cell spacing does not change the column widths', (
      tester,
    ) async {
      // Chrome, cellspacing="2": the same 42 | 322 | 70 columns with 2px
      // around and between them (a 442px table).
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="2">$_invoice</table>',
      );
      expect(_columns(tester), _widths([42, 322, 70]));
      expect(tester.getSize(find.byType(CssTable)).width, 442);
      expect(_rect(tester, 'Price').left, 2 + 42 + 2 + 322 + 2);
    });

    testWidgets('a colspan header leaves fitting columns alone', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0">'
        '<tr><td colspan="3">Invoice</td></tr>$_invoice</table>',
      );
      expect(_columns(tester), _widths([42, 322, 70]));
    });

    testWidgets('a wide colspan header widens its columns by max-content', (
      tester,
    ) async {
      // 30 letters = 420px over 42 + 70: the 308px excess goes 42:70.
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0">'
        '<tr><td colspan="2">A very long heading over the two</td></tr>'
        '<tr><td>Qty</td><td>Price</td></tr></table>',
      );
      final columns = _columns(tester);
      expect(columns[0] + columns[1], closeTo(32 * 14, 0.1));
      expect(columns[0] / columns[1], closeTo(42 / 70, 0.001));
    });

    testWidgets('percentage, fixed and auto columns share a table', (
      tester,
    ) async {
      // Chrome, 600px: 20% = 120 | 100 | the auto column takes the rest.
      await _pump(
        tester,
        '<table width="600" cellpadding="0" cellspacing="0"><tr>'
        '<td width="20%">A</td><td width="100">B</td><td>C</td></tr></table>',
      );
      expect(_columns(tester), _widths([120, 100, 380]));
    });

    testWidgets('a percentage cell beside an auto cell fills the table', (
      tester,
    ) async {
      // Chrome: the table is as wide as its container and the auto cell
      // shrinks to its min-content width (its longest word, "after").
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td width="100%">Main</td><td>Text after</td></tr></table>',
      );
      expect(tester.getSize(find.byType(CssTable)).width, 600);
      expect(_columns(tester), _widths([530, 70]));
    });

    testWidgets('table-layout:fixed takes widths from the first row', (
      tester,
    ) async {
      // Chrome: 100 | 150 | 150 whatever the content of later rows.
      await _pump(
        tester,
        '<table style="table-layout:fixed;width:400px" cellpadding="0" '
        'cellspacing="0"><tr><td style="width:100px">A</td><td>B</td>'
        '<td>C</td></tr><tr><td>1</td><td>A much longer second row</td>'
        '<td>3</td></tr></table>',
      );
      expect(_columns(tester), _widths([100, 150, 150]));
    });

    testWidgets('a long word overflows instead of breaking', (tester) async {
      // Chrome lays the table out at its min-content width.
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td>Supercalifragilistic</td></tr></table>',
        width: 200,
      );
      expect(_rect(tester, 'Supercalifragilistic').width, 280);
      expect(_rect(tester, 'Supercalifragilistic').height, 14);
    });
  });

  group('rows', () {
    testWidgets('a table height is shared by its rows', (tester) async {
      // Chrome: two 14px rows in a 100px table become 50px each.
      await _pump(
        tester,
        '<table height="100" cellpadding="0" cellspacing="0">'
        '<tr><td>A</td></tr><tr><td>B</td></tr></table>',
      );
      expect(tester.getSize(find.byType(CssTable)).height, 100);
      // Cells centre their content: B's 50px row starts at 50.
      expect(_rect(tester, 'B').top, closeTo(50 + 18, 0.1));
    });

    testWidgets('a row height is a minimum for the row', (tester) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr height="40">'
        '<td valign="top">A</td></tr><tr><td>B</td></tr></table>',
      );
      expect(_rect(tester, 'B').top, 40);
    });

    testWidgets('cells inherit valign from their row and row group', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0">'
        '<tbody valign="bottom"><tr height="40"><td>Group</td></tr></tbody>'
        '<tbody><tr valign="top" height="40"><td>Row</td>'
        '<td valign="middle">Own</td></tr></tbody></table>',
      );
      expect(_rect(tester, 'Group').top, 40 - 14);
      expect(_rect(tester, 'Row').top, 40);
      expect(_rect(tester, 'Own').top, 40 + 13);
    });

    testWidgets('baseline cells line up their first baselines', (tester) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td valign="baseline" style="font-size:28px">Big</td>'
        '<td valign="baseline">small</td></tr></table>',
      );
      double baseline(String text) {
        final finder = find.text(text, findRichText: true);
        final widget = tester.widget<RichText>(finder);
        final painter = TextPainter(
          text: widget.text,
          textDirection: TextDirection.ltr,
          strutStyle: widget.strutStyle,
          textHeightBehavior: widget.textHeightBehavior,
          textScaler: widget.textScaler,
        )..layout();
        addTearDown(painter.dispose);
        return tester.getTopLeft(finder).dy +
            painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      }

      expect(baseline('small'), closeTo(baseline('Big'), 0.01));
      expect(_rect(tester, 'small').top, greaterThan(_rect(tester, 'Big').top));
    });

    testWidgets('a rowspan cell taller than its rows grows them', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td rowspan="2"><div style="height:100px;width:10px"></div></td>'
        '<td>A</td></tr><tr><td>B</td></tr><tr><td>After</td></tr></table>',
      );
      // Two 19px rows grow to 50px each (in proportion to their heights).
      expect(_rect(tester, 'After').top, 100);
    });
  });

  group('borders', () {
    testWidgets('border="1" outlines every cell, spanning ones too', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table border="1"><tr><td rowspan="2">A</td><td>B</td></tr>'
        '<tr><td>C</td></tr></table>',
      );
      final outlined = tester
          .renderObjectList<RenderDecoratedBox>(find.byType(DecoratedBox))
          .where((box) {
            final decoration = box.decoration;
            return decoration is BoxDecoration &&
                decoration.border?.top.width == 1;
          });
      expect(outlined, hasLength(3));
    });

    testWidgets('collapsed borders are shared, not doubled', (tester) async {
      Future<double> gap(String collapse) async {
        await _pump(
          tester,
          '<table cellpadding="0" cellspacing="0" '
          'style="border-collapse:$collapse"><tr>'
          '<td style="border:10px solid #f00">A</td>'
          '<td style="border:10px solid #f00">B</td></tr></table>',
        );
        return _rect(tester, 'B').left - _rect(tester, 'A').right;
      }

      // Chrome: 20px of borders between the texts when separate, one
      // 10px border when collapsed.
      expect(await gap('separate'), 20);
      expect(await gap('collapse'), 10);
    });

    testWidgets('the wider collapsed border wins', (tester) async {
      await _pump(
        tester,
        '<table style="border-collapse:collapse" cellpadding="0"><tr>'
        '<td style="border-right:2px solid #000">A</td>'
        '<td style="border-left:6px dashed #f00">B</td></tr></table>',
      );
      final grid = tester.widget<CssTable>(find.byType(CssTable));
      final edge = grid.collapsedBorders!.vertical(0, 1)!;
      expect(edge.width, 6);
      expect(edge.style, 'dashed');
    });

    testWidgets('rules="rows" draws lines between rows only', (tester) async {
      await _pump(
        tester,
        '<table rules="rows"><tr><td>A</td><td>B</td></tr>'
        '<tr><td>C</td><td>D</td></tr></table>',
      );
      final grid = tester
          .widget<CssTable>(find.byType(CssTable))
          .collapsedBorders!;
      expect(grid.horizontal(1, 0)?.width, 1);
      expect(grid.vertical(0, 1), isNull);
    });

    testWidgets('frame="hsides" keeps only the top and bottom border', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table border="2" frame="hsides" rules="none"><tr><td>A</td></tr>'
        '</table>',
      );
      final grid = tester
          .widget<CssTable>(find.byType(CssTable))
          .collapsedBorders!;
      expect(grid.horizontal(0, 0)?.width, 2);
      expect(grid.horizontal(1, 0)?.width, 2);
      expect(grid.vertical(0, 0), isNull);
      expect(grid.vertical(0, 1), isNull);
    });
  });

  testWidgets('frame="void" draws no table border in the separate model', (
    tester,
  ) async {
    await _pump(
      tester,
      '<table border="3" frame="void" cellspacing="0" cellpadding="0">'
      '<tr><td>A</td></tr></table>',
    );
    final widest = tester
        .renderObjectList<RenderDecoratedBox>(find.byType(DecoratedBox))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.border?.top.width ?? 0)
        .fold<double>(0, (max, width) => width > max ? width : max);
    // Only the cells' 1px outline remains.
    expect(widest, 1);
    expect(_rect(tester, 'A').left, 1);
  });

  group('direction and order', () {
    testWidgets('a right-to-left table runs its columns from the right', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table dir="rtl" cellpadding="0" cellspacing="0">'
        '<tr><td>One</td><td>Two</td></tr></table>',
      );
      expect(_rect(tester, 'One').left, greaterThan(_rect(tester, 'Two').left));
    });

    testWidgets('a narrow table sits at the start of a right-to-left line', (
      tester,
    ) async {
      // Chrome: width="100" inside dir="rtl" ends at the right edge.
      await _pump(
        tester,
        '<div dir="rtl"><table width="100" cellpadding="0" cellspacing="0">'
        '<tr><td>Cell</td></tr></table></div>',
      );
      expect(tester.getRect(find.byType(CssTable)).right, 600);
    });

    testWidgets('taps reach the cell under them in a right-to-left table', (
      tester,
    ) async {
      final taps = <String>[];
      await _pump(
        tester,
        '<table dir="rtl"><tr>'
        '<td><a href="https://example.com/one">One</a></td>'
        '<td><a href="https://example.com/two">Two</a></td></tr></table>',
        config: HtmlRenderConfig(
          enableTextSelection: false,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      await tester.tap(find.text('Two', findRichText: true));
      await tester.tap(find.text('One', findRichText: true));
      expect(taps, ['https://example.com/two', 'https://example.com/one']);
    });

    testWidgets('the header group renders first and the footer last', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table><tfoot><tr><td>Foot</td></tr></tfoot>'
        '<tbody><tr><td>Body</td></tr></tbody>'
        '<thead><tr><td>Head</td></tr></thead></table>',
      );
      expect(_rect(tester, 'Head').top, lessThan(_rect(tester, 'Body').top));
      expect(_rect(tester, 'Body').top, lessThan(_rect(tester, 'Foot').top));
    });

    testWidgets('caption-side:bottom puts the caption below the grid', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table><caption style="caption-side:bottom">Caption</caption>'
        '<tr><td>Cell</td></tr></table>'
        '<table><caption>Top</caption><tr><td>Grid</td></tr></table>',
      );
      expect(
        _rect(tester, 'Caption').top,
        greaterThanOrEqualTo(_rect(tester, 'Cell').bottom),
      );
      expect(
        _rect(tester, 'Top').bottom,
        lessThanOrEqualTo(_rect(tester, 'Grid').top),
      );
    });
  });

  group('display:table', () {
    testWidgets('table-row boxes share one column grid', (tester) async {
      // Chrome: the first column is as wide as "Longest first" (182px) in
      // both rows.
      await _pump(
        tester,
        '<div style="display:table">'
        '<div style="display:table-row">'
        '<div style="display:table-cell">A</div>'
        '<div style="display:table-cell">Longer text</div></div>'
        '<div style="display:table-row">'
        '<div style="display:table-cell">Longest first</div>'
        '<div style="display:table-cell">B</div></div></div>',
      );
      expect(_rect(tester, 'Longer text').left, 13 * 14);
      expect(_rect(tester, 'B').left, 13 * 14);
    });

    testWidgets('a table-header-group box renders first', (tester) async {
      await _pump(
        tester,
        '<div style="display:table">'
        '<div style="display:table-row"><div style="display:table-cell">'
        'Body</div></div>'
        '<div style="display:table-header-group"><div style="display:table-row">'
        '<div style="display:table-cell">Head</div></div></div></div>',
      );
      expect(_rect(tester, 'Head').top, lessThan(_rect(tester, 'Body').top));
    });

    testWidgets('percentage table-cell widths share the table', (tester) async {
      await _pump(
        tester,
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:25%">A</div>'
        '<div style="display:table-cell;width:75%">B</div></div>',
      );
      expect(_columns(tester), _widths([150, 450]));
    });
  });

  group('nowrap', () {
    testWidgets('a nowrap cell keeps its text on one line', (tester) async {
      await _pump(
        tester,
        '<table width="150" cellpadding="0" cellspacing="0"><tr>'
        '<td nowrap>one two three</td><td>x</td></tr></table>',
      );
      expect(_rect(tester, 'one two three').height, 14);
      expect(_rect(tester, 'one two three').width, 13 * 14);
    });

    testWidgets('nowrap is ignored on a cell with a fixed width', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr>'
        '<td nowrap width="60">one two three</td><td>x</td></tr></table>',
      );
      expect(_rect(tester, 'one two three').height, greaterThan(14));
    });

    testWidgets('a white-space:nowrap cell asks for its max-content width', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table width="100" cellpadding="0" cellspacing="0"><tr>'
        '<td style="white-space:nowrap">one two</td><td>x</td></tr></table>',
      );
      expect(_columns(tester)[0], 7 * 14);
    });
  });

  group('math functions', () {
    testWidgets('a calc() table width is a percentage plus a length', (
      tester,
    ) async {
      // Chrome: calc(100% - 20px) of a 600px container is 580px.
      await _pump(
        tester,
        '<table style="width:calc(100% - 20px)" cellpadding="0" '
        'cellspacing="0"><tr><td>A</td></tr></table>',
      );
      expect(tester.getSize(find.byType(CssTable)).width, 580);
    });

    testWidgets('a calc() width sizes a table of several columns', (
      tester,
    ) async {
      // calc(50% + 100px) of 600px is 400px, shared by max-content 1:1.
      await _pump(
        tester,
        '<table style="width:calc(50% + 100px)" cellpadding="0" '
        'cellspacing="0"><tr><td>AB</td><td>CD</td></tr></table>',
      );
      expect(tester.getSize(find.byType(CssTable)).width, 400);
      expect(_columns(tester), _widths([200, 200]));
    });
  });
}

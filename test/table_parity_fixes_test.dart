// Table layout cases where the CSS table engine used to differ from Chrome:
// row height distribution, direction, spanning and percentage columns,
// captions, nowrap, baseline alignment, rebuilt tables and semantics. The
// test font draws every glyph one em wide (14px at the default size); a line
// of 14px text is 14px high.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/row_heights.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, {double width = 600}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: HtmlEmailView(
            html: html,
            config: const HtmlRenderConfig(enableTextSelection: false),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _pump(WidgetTester tester, String html, {double width = 600}) =>
    tester.pumpWidget(_host(html, width: width));

Rect _rect(WidgetTester tester, String text) =>
    tester.getRect(find.text(text, findRichText: true));

/// The global box of the glyphs of [text] (not of the whole paragraph).
Rect _glyphs(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.textContaining(text, findRichText: true).first,
  );
  final start = paragraph.text.toPlainText().indexOf(text);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + text.length),
      )
      .first
      .toRect();
  return paragraph.localToGlobal(box.topLeft) & box.size;
}

RenderCssTable _table(WidgetTester tester, {int index = 0}) => tester
    .renderObjectList<RenderCssTable>(find.byType(CssTable))
    .elementAt(index);

Matcher _list(List<double> expected) => predicate<List<double>>(
  (actual) =>
      actual.length == expected.length &&
      [
        for (var i = 0; i < actual.length; i++)
          (actual[i] - expected[i]).abs() < 0.1,
      ].every((ok) => ok),
  '$expected',
);

const _flat = 'cellpadding="0" cellspacing="0"';

void main() {
  group('row heights', () {
    testWidgets('a table height goes to the rows without a height', (
      tester,
    ) async {
      // Chrome: 50 | 150 (the row with a height keeps it).
      await _pump(
        tester,
        '<table height="200" $_flat><tr height="50"><td>A</td></tr>'
        '<tr><td>B</td></tr></table>',
      );
      expect(_table(tester).debugRowHeights, _list([50, 150]));
    });

    testWidgets('cells with a height keep their rows at that height', (
      tester,
    ) async {
      // Chrome: 50 | 130 | 20 and 50 | 100 | 50.
      await _pump(
        tester,
        '<table height="200" $_flat><tr><td height="50">A</td></tr>'
        '<tr><td>B</td></tr><tr><td height="20">C</td></tr></table>'
        '<table height="200" $_flat><tr><td>D</td></tr>'
        '<tr><td height="100">E</td></tr><tr><td>F</td></tr></table>',
      );
      expect(_table(tester).debugRowHeights, _list([50, 130, 20]));
      expect(_table(tester, index: 1).debugRowHeights, _list([50, 100, 50]));
    });

    testWidgets('a tall rowspan cell grows the rows without a height', (
      tester,
    ) async {
      // Chrome: 30 | 70, and 30 | 100 | 20.
      await _pump(
        tester,
        '<table $_flat><tr height="30"><td rowspan="2">'
        '<div style="height:100px;width:10px"></div></td><td>A</td></tr>'
        '<tr><td>B</td></tr></table>'
        '<table $_flat><tr height="30"><td rowspan="3">'
        '<div style="height:150px;width:10px"></div></td><td>C</td></tr>'
        '<tr><td>D</td></tr><tr height="20"><td>E</td></tr></table>',
      );
      expect(_table(tester).debugRowHeights, _list([30, 70]));
      expect(_table(tester, index: 1).debugRowHeights, _list([30, 100, 20]));
    });

    test('constrained rows grow only when every row is constrained', () {
      final layout = computeCssTableRowHeights(
        rowCount: 2,
        rows: const [
          CssTableRowHeight(fixed: 50),
          CssTableRowHeight(constrained: true),
        ],
        cells: const [
          CssTableCellHeight(row: 0, height: 14),
          CssTableCellHeight(row: 1, height: 50),
        ],
        tableHeight: 200,
      );
      expect(layout.heights, _list([100, 100]));
    });
  });

  group('placement', () {
    testWidgets('a right-to-left table starts at its container\'s start', (
      tester,
    ) async {
      // Chrome: the table at 0..300, One at 200..300, Two at 0..200.
      await _pump(
        tester,
        '<table dir="rtl" width="300" $_flat><tr><td width="100">One</td>'
        '<td>Two</td></tr></table>'
        '<table dir="rtl" width="300" style="border-collapse:collapse" '
        '$_flat><tr><td>Three</td></tr></table>',
      );
      final first = tester.getRect(find.byType(CssTable).first);
      expect(first.left, 0);
      expect(first.width, 300);
      expect(_rect(tester, 'One').right, 300);
      expect(_rect(tester, 'Two').right, lessThanOrEqualTo(200));
      expect(tester.getRect(find.byType(CssTable).last).left, 0);
    });

    testWidgets('a lone auto left margin pushes a table to the right', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table width="500" $_flat><tr><td>'
        '<table style="margin-left:auto" $_flat><tr><td>Right</td></tr>'
        '</table></td></tr></table>'
        '<div style="display:table;margin-left:auto"><div '
        'style="display:table-cell">Pushed</div></div>',
      );
      expect(_rect(tester, 'Right').right, 500);
      expect(_rect(tester, 'Pushed').right, 600);
    });

    testWidgets('a px max-width caps a percentage-width table', (tester) async {
      // Chrome, 390px: 90% = 351px, centred at 19.5.
      await _pump(
        tester,
        '<table style="width:90%;margin:0 auto;max-width:700px" $_flat>'
        '<tr><td>Cell</td></tr></table>'
        '<table style="width:100%;max-width:200px" $_flat>'
        '<tr><td>Capped</td></tr></table>',
        width: 390,
      );
      final first = tester.getRect(find.byType(CssTable).first);
      expect(first.left, closeTo(19.5, 0.01));
      expect(first.width, closeTo(351, 0.01));
      expect(tester.getRect(find.byType(CssTable).last).width, 200);
    });
  });

  group('columns', () {
    testWidgets('an auto-width colspan cell wraps over fixed columns', (
      tester,
    ) async {
      // Chrome: 50 | 80 and the heading wraps.
      await _pump(
        tester,
        '<table $_flat><tr><td width="50">A</td><td width="80">B</td></tr>'
        '<tr><td colspan="2">A very long heading over the two</td></tr>'
        '</table>',
      );
      expect(_table(tester).debugColumnWidths, _list([50, 80]));
      expect(
        _rect(tester, 'A very long heading over the two').height,
        greaterThan(14),
      );
    });

    testWidgets('percentages beyond 100% are cut back in column order', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table width="600" $_flat><tr><td width="70%">A</td>'
        '<td width="70%">B</td><td>C</td></tr></table>'
        '<table width="600" $_flat><tr><td width="100%">Main</td>'
        '<td width="100%">Side text</td></tr></table>'
        '<table width="600" $_flat><tr><td width="40%">D</td>'
        '<td width="40%">E</td><td width="40%">F</td></tr></table>',
      );
      expect(_table(tester).debugColumnWidths, _list([410.05, 175.94, 14]));
      expect(_table(tester, index: 1).debugColumnWidths, _list([544, 56]));
      expect(
        _table(tester, index: 2).debugColumnWidths,
        _list([240, 240, 120]),
      );
    });

    testWidgets('a cell min-width is its least width', (tester) async {
      // Chrome: 200 | 154, the table 354px wide.
      await _pump(
        tester,
        '<table width="300" $_flat><tr><td style="min-width:200px">A</td>'
        '<td>Description</td></tr></table>',
      );
      expect(_table(tester).debugColumnWidths, _list([200, 154]));
      expect(_rect(tester, 'Description').left, 200);
    });

    testWidgets('a table cell min-width wins over a smaller max-width', (
      tester,
    ) async {
      // Chrome gives both columns 350px at a 390px viewport. The second
      // cell's minimum includes its horizontal padding.
      await _pump(
        tester,
        '<table $_flat><tr><td style="min-width:350px;max-width:70vw">'
        'Bundle overview here</td></tr></table>'
        '<table $_flat><tr><td style="min-width:350px;max-width:70vw;'
        'box-sizing:border-box;padding:0 14px">Shipping overview</td>'
        '</tr></table>',
        width: 390,
      );
      expect(_table(tester).debugColumnWidths, _list([350]));
      expect(_table(tester, index: 1).debugColumnWidths, _list([350]));
      expect(_rect(tester, 'Bundle overview here').height, 14);
    });

    testWidgets('a rebuilt table drops its old min-width percentage', (
      tester,
    ) async {
      String html(int percent) =>
          '<table style="min-width:$percent%" $_flat><tr><td>A</td></tr>'
          '</table>';
      await _pump(tester, html(50));
      expect(tester.getSize(find.byType(CssTable)).width, 300);
      await _pump(tester, html(100));
      expect(tester.getSize(find.byType(CssTable)).width, 600);
    });
  });

  group('captions', () {
    testWidgets('caption align="bottom" and an inherited caption-side', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table><caption align="bottom">CapA</caption><tr><td>CellA</td>'
        '</tr></table>'
        '<table style="caption-side:bottom"><caption>CapB</caption>'
        '<tr><td>CellB</td></tr></table>'
        '<table><caption align="bottom" style="caption-side:top">CapC'
        '</caption><tr><td>CellC</td></tr></table>',
      );
      expect(
        _rect(tester, 'CapA').top,
        greaterThanOrEqualTo(_rect(tester, 'CellA').bottom),
      );
      expect(
        _rect(tester, 'CapB').top,
        greaterThanOrEqualTo(_rect(tester, 'CellB').bottom),
      );
      expect(
        _rect(tester, 'CapC').bottom,
        lessThanOrEqualTo(_rect(tester, 'CellC').top),
      );
    });

    testWidgets('a long caption wraps over a narrow auto-width table', (
      tester,
    ) async {
      // Chrome: the table is as wide as "caption" (98px), the cell fills
      // it from x=0.
      await _pump(
        tester,
        '<table $_flat><caption>A much longer caption than the table'
        '</caption><tr><td>Cell</td></tr></table>',
      );
      expect(tester.getRect(find.byType(CssTable)).left, 0);
      expect(tester.getRect(find.byType(CssTable)).width, 98);
      expect(_rect(tester, 'Cell').left, 0);
      expect(
        _rect(tester, 'A much longer caption than the table').width,
        lessThanOrEqualTo(98),
      );
    });

    testWidgets('caption text is centred over the table', (tester) async {
      // Chrome's `caption { text-align: -webkit-center }`: "CapA" (56px)
      // is centred in the 300px table, also when the table is centred, and
      // `align=right` only sets the caption side (Chrome ignores `right`).
      await _pump(
        tester,
        '<table width="300" $_flat><caption>CapA</caption><tr><td>x</td>'
        '</tr></table>'
        '<table width="300" align="center" $_flat><caption>CapB</caption>'
        '<tr><td>y</td></tr></table>'
        '<table width="300" $_flat><caption align="right">CapC</caption>'
        '<tr><td>z</td></tr></table>',
      );
      expect(_glyphs(tester, 'CapA').left, (300 - 56) / 2);
      expect(_glyphs(tester, 'CapB').left, 150 + (300 - 56) / 2);
      expect(_glyphs(tester, 'CapC').left, (300 - 56) / 2);
    });
  });

  group('row alignment', () {
    for (final (name, table, left) in [
      ('a fixed-width table', '<table width="200" $_flat>', 200.0),
      ('an auto-width table', '<table $_flat>', (600 - 56) / 2),
      (
        'a table with a max-width',
        '<table style="max-width:516px;min-width:220px;padding-bottom:20px" '
            '$_flat>',
        (600 - 220) / 2,
      ),
    ]) {
      testWidgets('<tr align=center> centres $name in its cells', (
        tester,
      ) async {
        // Chrome: the row's align is -webkit-center, which the cell
        // inherits and which centres the table in it.
        await _pump(
          tester,
          '<table width="100%" $_flat><tr align="center"><td>$table<tr>'
          '<td>Cell</td></tr></table></td></tr></table>',
        );
        expect(_rect(tester, 'Cell').left, left);
      });
    }

    for (final display in ['table', 'block']) {
      testWidgets('an auto-width table around a display:$display cell '
          'shrinks to it', (tester) async {
        // Chrome: the anonymous cell, and so the table, is as wide as the
        // button (2 * 14 + 2 * 16 + 2), its text at 1 + 16 (the mobile
        // button pattern in a shrink-to-fit link).
        await _pump(
          tester,
          '<div style="width:300px"><a style="display:inline-block">'
          '<table><tr><td style="display:$display;padding:7px 16px;'
          'border:1px solid;text-align:center">OK</td></tr></table></a>'
          '</div>',
        );
        expect(_glyphs(tester, 'OK').left, 17);
      });
    }

    testWidgets('an author text-align on the cell wins over the row', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table width="100%" $_flat><tr align="center">'
        '<td style="text-align:left"><table width="200" $_flat><tr>'
        '<td>Cell</td></tr></table></td></tr></table>',
      );
      expect(_rect(tester, 'Cell').left, 0);
    });
  });

  group('cells', () {
    testWidgets('nowrap applies to a cell with a fixed width', (tester) async {
      // Chrome: the cell is 182px wide, its text on one 14px line.
      await _pump(
        tester,
        '<table width="150" $_flat><tr><td nowrap width="60">one two three'
        '</td><td>x</td></tr></table>'
        '<table width="150" $_flat><tr><td nowrap style="width:60px">'
        'four five six</td><td>y</td></tr></table>',
      );
      expect(_rect(tester, 'one two three').height, 14);
      expect(_rect(tester, 'four five six').height, 14);
      expect(_table(tester).debugColumnWidths.first, 13 * 14);
    });

    testWidgets('a baseline cell without text has its baseline at its '
        'content bottom', (tester) async {
      // Chrome: the row is 70px tall, the second cell's content at y=30.
      await _pump(
        tester,
        '<table $_flat><tr><td valign="baseline" '
        'style="padding-bottom:20px"><div style="height:40px;width:10px">'
        '</div></td><td valign="baseline" style="padding-bottom:30px">'
        '<div id="b" style="height:10px;width:10px;background:#00f"></div>'
        '</td></tr></table>',
      );
      expect(_table(tester).debugRowHeights, _list([70]));
      // Dry layout agrees.
      expect(
        _table(tester).getDryLayout(const BoxConstraints(maxWidth: 600)).height,
        70,
      );
      final blue = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xff0000ff),
      );
      expect(tester.getRect(blue).top, 30);
    });

    testWidgets('cells without a baseline do not break dry layout', (
      tester,
    ) async {
      // An inline-block table of linked-image cells (a row of social icons)
      // and an inline-block holding an empty table cell: the paragraph
      // around them asks the tables for their dry baselines.
      await _pump(
        tester,
        '<p>Follow <table style="display:inline-block" $_flat><tr>'
        '<td><a href="https://example.com/a"><img width="20" height="20" '
        'src="https://example.com/a.png" alt=""></a></td>'
        '<td><a href="https://example.com/b"><img width="20" height="20" '
        'src="https://example.com/b.png" alt=""></a></td></tr></table> us'
        '</p>'
        '<div style="display:table-cell"><b style="display:inline-block">'
        '<div style="border-top:1px solid red;display:table-cell"></div>\n'
        '</b><hr></div>'
        '<table><tr><td><b style="display:inline-block"><span '
        'style="display:table-cell;border-top:1px solid red"></span>\n</b>'
        '<hr></td></tr></table>'
        // A row of social icons: an inline-block table of padded cells
        // holding only linked block images, inside a centred cell.
        '<table><tr><td align="center"><table style="display:inline-block" '
        '$_flat role="presentation"><tr><td style="padding:0 5px">'
        '<a href="https://example.com/a"><img width="32" height="32" '
        'src="https://example.com/a.png" alt="A" style="display:block"></a>'
        '</td><td style="padding:0 5px"><a href="https://example.com/b">'
        '<img width="32" height="32" src="https://example.com/b.png" alt="B" '
        'style="display:block"></a></td></tr></table></td></tr></table>',
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Follow', findRichText: true), findsNothing);
      expect(find.textContaining('Follow', findRichText: true), findsWidgets);
    });
  });

  testWidgets('data-table semantics survive a relayout', (tester) async {
    final semantics = tester.ensureSemantics();
    const html =
        '<table cellspacing="0" cellpadding="0"><tr><th>Name</th><th>Qty</th>'
        '</tr><tr><td>Apple</td><td>3</td></tr><tr><td>Pear</td><td>5</td>'
        '</tr></table>';
    List<String> reading() => [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.label.isNotEmpty) node.label,
    ];
    Map<String, double> tops() => {
      for (final label in ['Name', 'Qty', 'Apple', '3', 'Pear', '5'])
        label: _globalTop(find.semantics.byLabel(label).evaluate().single),
    };
    await _pump(tester, html);
    const order = ['Name', 'Qty', 'Apple', '3', 'Pear', '5'];
    expect(reading(), order);
    final before = tops();
    expect(before['Apple']! - before['Name']!, 14);
    expect(before['Pear']! - before['Name']!, 28);
    await _pump(tester, html, width: 500);
    expect(reading(), order);
    expect(tops(), before);
    _table(tester).markNeedsSemanticsUpdate();
    await tester.pump();
    expect(reading(), order);
    expect(tops(), before);
    semantics.dispose();
  });
}

/// The top of [node]'s rect in its table's coordinates.
double _globalTop(SemanticsNode node) {
  var rect = node.rect;
  for (
    SemanticsNode? current = node;
    current != null && current.getSemanticsData().role != SemanticsRole.table;
    current = current.parent
  ) {
    final transform = current.transform;
    if (transform != null) rect = MatrixUtils.transformRect(transform, rect);
  }
  return rect.top;
}

// The legacy `align` of a row, row group or cell positions the block
// tables in the cell the way Chrome's `text-align:-webkit-center` does: it
// inherits through block wrappers that do not align their content
// themselves. Measured in a 1280px-wide Chrome window, tables without cell
// spacing or padding.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 1280,
              child: HtmlEmailView(
                html:
                    '<div style="font-size:16px;line-height:20px">$html</div>',
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

double _left(WidgetTester tester, String text) =>
    tester.getTopLeft(find.textContaining(text, findRichText: true).first).dx -
    tester.getTopLeft(find.byType(HtmlEmailView)).dx;

const _table =
    '<table width=300 cellspacing=0 cellpadding=0><tr><td>Alpha</td></tr>'
    '</table>';

void main() {
  for (final (name, html) in [
    (
      'a row',
      '<table width=100% cellspacing=0 cellpadding=0><tr align=center><td>'
          '<div>$_table</div></td></tr></table>',
    ),
    (
      'a row group',
      '<table width=100% cellspacing=0 cellpadding=0><tbody align=center>'
          '<tr><td><div><div>$_table</div></div></td></tr></tbody></table>',
    ),
    (
      'a cell',
      '<table width=100% cellspacing=0 cellpadding=0><tr><td align=center>'
          '<div>$_table</div></td></tr></table>',
    ),
  ]) {
    testWidgets('align=center on $name centres a table in a wrapper', (
      tester,
    ) async {
      // Chrome: the 300px table at (1280 - 300) / 2.
      await _pump(tester, html);
      expect(_left(tester, 'Alpha'), 490);
    });
  }

  testWidgets('a wrapper with its own text-align stops it', (tester) async {
    // Chrome: `text-align:left` on the div replaces the inherited
    // -webkit-center, which alone moves blocks: the table at 0.
    await _pump(
      tester,
      '<table width=100% cellspacing=0 cellpadding=0><tr align=center><td>'
      '<div style="text-align:left">$_table</div></td></tr></table>',
    );
    expect(_left(tester, 'Alpha'), 0);
  });

  testWidgets('a wrapper with its own align wins', (tester) async {
    // Chrome: `align=right` on the div: the table at 1280 - 300.
    await _pump(
      tester,
      '<table width=100% cellspacing=0 cellpadding=0><tr align=center><td>'
      '<div align=right>$_table</div></td></tr></table>',
    );
    expect(_left(tester, 'Alpha'), 980);
  });
}

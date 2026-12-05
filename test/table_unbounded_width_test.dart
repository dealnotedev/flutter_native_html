// Tables laid out without a width bound (a horizontal scroll host). They used
// to wrap their content in SizedBox(width: double.infinity), which throws
// "BoxConstraints forces an infinite width" when the width is unbounded.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

Widget _horizontal(String html) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: HtmlEmailView(
          html: html,
          config: const HtmlRenderConfig(enableTextSelection: false),
        ),
      ),
    ),
  ),
);

const _cases = <String, String>{
  'fixed-width table':
      '<table width="600"><tr><td>One</td><td>Two</td></tr></table>',
  'full-width table':
      '<table width="100%"><tr><td width="30%">One</td><td>Two</td></tr></table>',
  'half-width table':
      '<table style="width:50%" align="center"><tr><td>One</td></tr></table>',
  'centered shrink-to-fit table':
      '<table align="center"><tr><td>One</td><td>Two</td></tr></table>',
  'single nested table wrapper':
      '<table width="100%"><tr><td><table width="100%"><tr><td>One</td>'
      '<td>Two</td></tr></table></td></tr></table>',
  'spanning table':
      '<table width="100%"><tr><td rowspan="2">One</td><td>Two</td></tr>'
      '<tr><td>Three</td></tr></table>',
  'colspan table':
      '<table width="100%"><tr><td colspan="2">One</td></tr>'
      '<tr><td>Two</td><td>Three</td></tr></table>',
  'cellspacing table':
      '<table width="100%" cellspacing="4"><tr><td>One</td><td>Two</td></tr>'
      '</table>',
  'fixed cellspacing row':
      '<table cellspacing="4"><tr><td width="200">One</td>'
      '<td width="300">Two</td></tr></table>',
  'stacked responsive cells':
      '<table width="100%"><tr><td style="display:block;width:100%">One</td>'
      '<td style="display:block;width:100%">Two</td></tr></table>',
  'inline-block cells':
      '<table width="100%"><tr><td style="display:inline-block;width:50%">One'
      '</td><td style="display:inline-block;width:50%">Two</td></tr></table>',
  'display:table row':
      '<div style="display:table;width:100%">'
      '<div style="display:table-cell;width:40%">One</div>'
      '<div style="display:table-cell">Two</div></div>',
  'flex row':
      '<div style="display:flex"><div style="flex:1">One</div>'
      '<div style="width:30%">Two</div></div>',
};

void main() {
  for (final MapEntry(key: name, value: html) in _cases.entries) {
    testWidgets('$name lays out without a width bound', (tester) async {
      await tester.pumpWidget(_horizontal(html));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('One', findRichText: true), findsWidgets);
      final view = tester.getSize(find.byType(HtmlEmailView));
      expect(view.width, greaterThan(0));
      expect(view.width.isFinite, isTrue);
    });
  }

  testWidgets('a fixed-width table keeps its width without a width bound', (
    tester,
  ) async {
    await tester.pumpWidget(_horizontal(_cases['fixed-width table']!));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CssTable)).width, closeTo(600, 2));
  });
}

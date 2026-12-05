// Table cells count toward HtmlRenderConfig.maxBoxNesting as well as
// maxLayoutNesting: every cell is one box level deeper than its table, so
// tables nested inside deeply nested boxes render flat once the box budget
// is used up, instead of building ever deeper widget stacks.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: HtmlEmailView(html: html, config: config),
      ),
    ),
  ),
);

String _tables(int depth, String inner) {
  var html = inner;
  for (var i = 0; i < depth; i++) {
    html =
        '<table cellpadding="2" style="border:1px solid #ccc"><tr>'
        '<td>T$i</td><td style="padding:2px">$html</td></tr></table>';
  }
  return html;
}

void main() {
  testWidgets('a hundred tables inside two hundred boxes render quickly', (
    tester,
  ) async {
    final html =
        '${'<div style="padding:1px;border:1px solid #eee">' * 200}'
        '${_tables(100, 'Leaf')}'
        '${'</div>' * 200}';
    final stopwatch = Stopwatch()..start();
    await tester.pumpWidget(
      _host(html, const HtmlRenderConfig(enableTextSelection: false)),
    );
    stopwatch.stop();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
    expect(find.textContaining('T99', findRichText: true), findsOneWidget);
    // The boxes used up the budget: the tables render as plain flow.
    expect(find.byType(CssTable), findsNothing);
    expect(stopwatch.elapsed, lessThan(perfBudget(const Duration(seconds: 3))));
  }, tags: [perfTag]);

  testWidgets('cells use up the box budget of nested tables', (tester) async {
    // Each table level costs its table box and its cells' box: with a
    // budget of 12 boxes and no layout limit, far fewer than 12 tables
    // keep their grid.
    await tester.pumpWidget(
      _host(
        _tables(12, 'Leaf'),
        const HtmlRenderConfig(
          enableTextSelection: false,
          maxBoxNesting: 12,
          maxLayoutNesting: 100,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final grids = find.byType(CssTable).evaluate().length;
    expect(grids, greaterThan(0));
    expect(grids, lessThanOrEqualTo(6));
    expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
  });
}

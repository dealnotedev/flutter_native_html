// What screen readers get from tables: a layout table (the usual mail
// scaffolding) adds no table structure and keeps every paragraph of a cell
// a node of its own, in reading order; a data table exposes table, row and
// cell (or column header) roles.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SizedBox(
        width: 600,
        child: HtmlEmailView(
          html: html,
          config: const HtmlRenderConfig(enableTextSelection: false),
        ),
      ),
    ),
  ),
);

/// The labels a screen reader reads, in traversal order.
List<String> _reading(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty) node.label,
];

List<SemanticsNode> _withRole(SemanticsRole role) => find.semantics
    .byPredicate((node) => node.getSemanticsData().role == role)
    .evaluate()
    .toList();

void main() {
  testWidgets('paragraphs in a layout table cell stay separate nodes', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<table><tr><td><h2>Order shipped</h2><p>First paragraph</p>'
        '<p>Second paragraph</p></td>'
        '<td><p>Side note</p></td></tr></table>',
      ),
    );
    final reading = _reading(tester);
    // Cell by cell, in source order; the heading does not swallow the
    // paragraphs after it.
    expect(reading, [
      'Order shipped',
      'First paragraph',
      'Second paragraph',
      'Side note',
    ]);
    final heading = find.semantics.byLabel('Order shipped').evaluate().single;
    expect(heading.getSemanticsData().flagsCollection.isHeader, isTrue);
    final body = find.semantics.byLabel('First paragraph').evaluate().single;
    expect(body.getSemanticsData().flagsCollection.isHeader, isFalse);
    semantics.dispose();
  });

  testWidgets('a two-column layout table reads column by column', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<table width="100%"><tr>'
        '<td><p>Left one</p><p>Left two</p><p>Left three</p></td>'
        '<td><p>Right one</p><p>Right two</p></td></tr></table>',
      ),
    );
    expect(_reading(tester), [
      'Left one',
      'Left two',
      'Left three',
      'Right one',
      'Right two',
    ]);
    semantics.dispose();
  });

  testWidgets('layout tables expose no table structure', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final html in [
      // Plain mail scaffolding.
      '<table width="600"><tr><td>Logo</td><td>Menu</td></tr></table>',
      // role=presentation wins over header cells.
      '<table role="presentation"><tr><th>Name</th><th>Qty</th></tr>'
          '<tr><td>Apple</td><td>3</td></tr></table>',
      // A table holding a table is a layout table.
      '<table><tr><th>Name</th><td><table><tr><td>Inner</td></tr></table>'
          '</td></tr></table>',
      // Header cells alone (Foundation's th.columns grids).
      '<table><tr><th class="columns">One</th><th>Two</th></tr></table>',
      // One column.
      '<table><tr><th>Title</th></tr><tr><td>Body</td></tr></table>',
    ]) {
      await tester.pumpWidget(_host(html));
      expect(_withRole(SemanticsRole.table), isEmpty, reason: html);
      expect(_withRole(SemanticsRole.cell), isEmpty, reason: html);
    }
    semantics.dispose();
  });

  testWidgets('a data table exposes rows, cells and column headers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        '<table><thead><tr><th>Name</th><th>Qty</th></tr></thead>'
        '<tbody><tr><td>Apple</td><td>3</td></tr>'
        '<tr><td>Pear</td><td>5</td></tr></tbody></table>',
      ),
    );
    expect(_withRole(SemanticsRole.table), hasLength(1));
    final rows = _withRole(SemanticsRole.row);
    expect(rows, hasLength(3));
    expect(_withRole(SemanticsRole.columnHeader), hasLength(2));
    expect(_withRole(SemanticsRole.cell), hasLength(4));
    final table = _withRole(SemanticsRole.table).single;
    final children = <SemanticsNode>[];
    table.visitChildren((child) {
      children.add(child);
      return true;
    });
    expect(
      children.map((child) => child.getSemanticsData().role),
      everyElement(SemanticsRole.row),
    );
    expect(_reading(tester), ['Name', 'Qty', 'Apple', '3', 'Pear', '5']);
    semantics.dispose();
  });
}

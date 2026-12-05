import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

Widget _host(String html) => MaterialApp(
  home: Scaffold(body: HtmlEmailView(html: html)),
);

void main() {
  testWidgets('native and inline ARIA headings report their levels', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          '<h1>Report</h1><span role="heading" aria-level="3">Details</span>'
          '<h2 role="presentation">Ordinary</h2>',
        ),
      );
      expect(nodeLabelled('Report').getSemanticsData().headingLevel, 1);
      expect(nodeLabelled('Details').getSemanticsData().headingLevel, 3);
      expect(nodeLabelled('Ordinary').getSemanticsData().headingLevel, 0);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('column names and captions appear in data table semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          '<table summary="Summary"><caption>Numbers</caption>'
          '<thead><tr><th colspan="2">Forecast</th><th>Actual</th></tr></thead>'
          '<tbody><tr><th scope="row">Monday</th><td>7</td><td>8</td></tr></tbody></table>',
        ),
      );
      final table = withRole(SemanticsRole.table).single.getSemanticsData();
      expect(table.label, 'Numbers');
      expect(table.hint, 'Summary');
      final columns = withRole(SemanticsRole.columnHeader);
      expect(columns, hasLength(2));
      expect(columns.map((node) => node.indexInParent), containsAll([0, 2]));
      expect(withRole(SemanticsRole.cell), hasLength(3));
    } finally {
      handle.dispose();
    }
  });

  testWidgets('blocked images expose a distinct name, tooltip and hint', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          '<img src="https://example.test/map" alt="Store" title="Hours" '
          'aria-label="Map" width="200" height="80">',
        ),
      );
      final info = nodeLabelled('Map').getSemanticsData();
      expect(info.flagsCollection.isImage, isTrue);
      expect(info.tooltip, 'Hours');
      expect(info.hint, 'Image blocked');
    } finally {
      handle.dispose();
    }
  });
}

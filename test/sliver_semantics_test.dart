import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

void main() {
  testWidgets('sliver keeps heading, image and named heading semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailScrollView(
              html:
                  '<h1>Report</h1><p><span role="heading" aria-level="3">Details</span></p>'
                  '<p aria-hidden="true">Hidden detail</p>'
                  '<p><img src="https://example.test/map" width="60" height="40" '
                  'alt="Map"></p><p>End</p>',
            ),
          ),
        ),
      );
      expect(nodeLabelled('Report').getSemanticsData().headingLevel, 1);
      expect(nodeLabelled('Details').getSemanticsData().headingLevel, 3);
      expect(nodeLabelled('Map').getSemanticsData().hint, 'Image blocked');
      expect(find.bySemanticsLabel('Hidden detail'), findsNothing);
    } finally {
      handle.dispose();
    }
  });
}

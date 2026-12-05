import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

void main() {
  testWidgets('an RTL layout table is read in its own direction', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<table dir="rtl" width="100%"><tr>'
                  '<td>First cell</td><td>Second cell</td></tr></table>',
            ),
          ),
        ),
      );
      expect(
        readingOrder(
          tester,
        ).map((node) => node.label).where((label) => label.endsWith('cell')),
        ['First cell', 'Second cell'],
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('the app direction does not change a left-to-right message', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: HtmlEmailView(
                html:
                    '<table width="100%"><tr>'
                    '<td>First cell</td><td>Second cell</td></tr></table>',
              ),
            ),
          ),
        ),
      );
      expect(
        readingOrder(
          tester,
        ).map((node) => node.label).where((label) => label.endsWith('cell')),
        ['First cell', 'Second cell'],
      );
    } finally {
      handle.dispose();
    }
  });
}

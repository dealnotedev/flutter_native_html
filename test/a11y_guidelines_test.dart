import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('social icon links are named even when the images are decorative', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<a href="https://alpha.example.test" aria-label="Follow Alpha">'
                  '<img src="https://example.test/alpha.png" alt="" width="48" height="48"></a>'
                  '<a href="https://beta.example.test">'
                  '<img src="https://example.test/beta.png" alt="" width="48" height="48"></a>',
              config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
            ),
          ),
        ),
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    } finally {
      handle.dispose();
    }
  });
}

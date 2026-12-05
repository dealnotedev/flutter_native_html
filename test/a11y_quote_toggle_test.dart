import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('quote toggle offers a 48 px accessible target and expand action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<p>Current reply</p><blockquote type="cite"><p>Earlier</p></blockquote>',
              config: HtmlRenderConfig(
                quotedText: HtmlQuotedTextConfig(
                  collapse: HtmlQuoteCollapse.all,
                ),
              ),
            ),
          ),
        ),
      );
      final toggle = find.byType(HtmlQuoteToggle);
      final node = tester.getSemantics(toggle);
      expect(tester.getSize(toggle).height, 32);
      expect(node.rect.height, 48);
      expect(node.getSemanticsData().hasAction(SemanticsAction.expand), isTrue);
      await tester.tapAt(tester.getTopLeft(toggle) + const Offset(12, -4));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(toggle)
            .getSemanticsData()
            .hasAction(SemanticsAction.collapse),
        isTrue,
      );
    } finally {
      handle.dispose();
    }
  });
}

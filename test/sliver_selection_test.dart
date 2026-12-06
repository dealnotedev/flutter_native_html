import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('selection controls and toolbar can come from the app', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailScrollView(
            controller: controller,
            html: '<p>Message</p>',
            config: HtmlRenderConfig(
              selection: HtmlSelectionConfig(
                selectionControls: materialTextSelectionHandleControls,
                contextMenuBuilder: (context, state) => const Text('App menu'),
              ),
            ),
          ),
        ),
      ),
    );
    final region = find.byType(SelectableRegion);
    expect(
      tester.widget<SelectableRegion>(region).selectionControls,
      same(materialTextSelectionHandleControls),
    );
    final text = find.text('Message', findRichText: true);
    await tester.pumpAndSettle();
    await tester.longPressAt(tester.getTopLeft(text) + const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('App menu'), findsOneWidget);
    expect(controller.selectedText, 'Message');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('fold toggles do not add an empty line across chunk boundaries', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    const html =
        '<div>Reply</div><div class="gmail_quote">'
        '<div class="gmail_attr">On Monday, Pat wrote:</div>'
        '<blockquote>Quoted</blockquote></div><div>Signature</div>';
    const config = HtmlRenderConfig(
      quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(
            html: html,
            config: config,
            controller: controller,
          ),
        ),
      ),
    );
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    final expected = controller.selectedText;
    expect(expected, 'Reply\nSignature');
    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailScrollView(
            html: html,
            config: config,
            controller: controller,
          ),
        ),
      ),
    );
    expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(1));
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    expect(controller.selectedText, expected);
  });

  testWidgets('select-all reads structured text across chunks', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailScrollView(
            controller: controller,
            html:
                '<p>One</p><p>Two</p>'
                '<table><tr><td>A</td><td>B</td></tr></table>'
                '<p>Three</p><p style="display:none">Hidden</p>',
          ),
        ),
      ),
    );
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    expect(controller.selectedText, 'One\n\nTwo\n\nA\tB\n\nThree');
    controller.clearSelection();
    await tester.pump();
    expect(controller.selectedText, isNull);
  });
}

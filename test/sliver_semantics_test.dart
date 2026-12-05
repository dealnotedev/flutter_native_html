import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/html_ink_overflow.dart';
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

  for (final hasLink in [false, true]) {
    testWidgets('sliver padded overflow keeps normal link priority: $hasLink', (
      tester,
    ) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailScrollView(
              html:
                  '<p style="margin:0">${hasLink ? '<a href="https://example.test/above">Above link</a>' : 'Above row'}</p>'
                  '<p style="margin:0"><a href="https://example.test/under" '
                  'style="padding:20px 0 0;background:#eee">Padded link</a></p>'
                  '<p>After</p>',
              config: HtmlRenderConfig(
                links: HtmlLinkCallbacks(
                  onTap: (link) => tapped.add(link.uri!.path),
                ),
              ),
            ),
          ),
        ),
      );
      expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(1));
      final link = find.text('Padded link', findRichText: true);
      final chunk = find.ancestor(
        of: link,
        matching: find.byType(HtmlInkOverflowScope),
      );
      final top = tester.getTopLeft(chunk);
      await tester.tapAt(top + const Offset(16, -4));
      await tester.pump();
      expect(tapped, [hasLink ? '/above' : '/under']);
    });
  }

  testWidgets('the enlarged quote toggle responds above its chunk', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailScrollView(
            controller: controller,
            html:
                '<p style="margin:0">Above row</p>'
                '<blockquote type="cite" style="margin:0"><p>Earlier</p></blockquote>'
                '<p>After</p>',
            config: const HtmlRenderConfig(
              quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
            ),
          ),
        ),
      ),
    );
    expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(1));
    expect(controller.quotedText.hasCollapsedSections, isTrue);
    final toggle = find.byType(HtmlQuoteToggle);
    final chunk = find.ancestor(
      of: toggle,
      matching: find.byType(HtmlInkOverflowScope),
    );
    final origin = tester.getTopLeft(toggle);
    final at = origin + const Offset(12, -6);
    expect(at.dy, lessThan(tester.getTopLeft(chunk).dy));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(controller.quotedText.hasCollapsedSections, isFalse);
  });
}

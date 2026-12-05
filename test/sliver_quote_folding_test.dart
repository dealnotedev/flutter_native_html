import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('reading sections plans an unreached message without chunks', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 7000)),
              SliverHtmlEmail(
                controller: controller,
                html:
                    '<p>Reply</p><div class="gmail_quote">'
                    '<div class="gmail_attr">On Monday, Pat wrote:</div>'
                    '<blockquote>Earlier needle</blockquote></div>',
                config: const HtmlRenderConfig(
                  quotedText: HtmlQuotedTextConfig(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final chunks = SliverHtmlEmail.debugChunkBuildCount;
    expect(controller.quotedText.sections, isEmpty);
    await tester.pumpAndSettle();
    expect(controller.quotedText.sections, hasLength(1));
    expect(SliverHtmlEmail.debugChunkBuildCount, chunks);
  });

  testWidgets('first fold expansion updates find without replanning', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final tail = List.generate(
      100,
      (index) => '<p>Paragraph $index</p>',
    ).join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverHtmlEmail(
                html:
                    '<p>Reply</p><div class="gmail_quote">'
                    '<div class="gmail_attr">On Monday, Pat wrote:</div>'
                    '<blockquote>Earlier needle</blockquote></div>$tail',
                config: const HtmlRenderConfig(
                  quotedText: HtmlQuotedTextConfig(
                    collapse: HtmlQuoteCollapse.all,
                  ),
                ),
                controller: controller,
              ),
            ],
          ),
        ),
      ),
    );

    expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(10));
    expect(controller.quotedText.sections, hasLength(1));
    expect(find.text('Earlier needle', findRichText: true), findsNothing);
    expect((await controller.find('needle')).matchCount, 0);
    final plans = SliverHtmlEmail.debugPlanCount;
    final section = controller.quotedText.sections.single;
    controller.quotedText.expand(section);
    await tester.pumpAndSettle();
    expect(find.text('Earlier needle', findRichText: true), findsOneWidget);
    expect(controller.findResult.matchCount, 1);
    expect(SliverHtmlEmail.debugPlanCount, plans);

    final chunks = SliverHtmlEmail.debugChunkBuildCount;
    controller.quotedText.collapse(section);
    await tester.pumpAndSettle();
    expect(find.text('Earlier needle', findRichText: true), findsNothing);
    expect(controller.findResult.matchCount, 0);
    expect(SliverHtmlEmail.debugChunkBuildCount, chunks);
  });
}

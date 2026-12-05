import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('width changes do not report extents measured at the old width', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    final html = '<p>${'word ' * 10}</p>' * 3;
    Widget host(double width) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 175,
            child: CustomScrollView(
              controller: scroll,
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
              slivers: [SliverHtmlEmail(html: html, controller: controller)],
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(host(400));
    final wide = controller.contentSize.value;
    expect(wide.width, 400);
    expect(wide.height, lessThan(175));

    await tester.pumpWidget(host(110));
    expect(controller.contentSize.value, wide);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(controller.contentSize.value.width, 110);
    expect(controller.contentSize.value.height, greaterThan(wide.height));
  });

  testWidgets('sliver reports an exact size after layout only', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final sizes = <Size>[];
    final reports = <HtmlRenderReport>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              SliverHtmlEmail(
                html: '<p>Hello</p><p>World</p>',
                controller: controller,
                config: HtmlRenderConfig(
                  onContentSizeChanged: sizes.add,
                  onRenderReport: reports.add,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(sizes, hasLength(1));
    expect(sizes.single, controller.contentSize.value);
    expect(reports, hasLength(1));
    expect(reports.single.outcome, HtmlRenderOutcome.rendered);
    expect(reports.single.contentSize, sizes.single);
    expect(reports.single.nodeCount, greaterThan(2));
    expect(reports.single.colorDecision, isNotNull);
    expect(reports.single.chunkCount, 2);
    expect(reports.single.singleChunkReason, isNull);
  });

  testWidgets('a long sliver reports its estimated size as unknown', (
    tester,
  ) async {
    final sizes = <Size>[];
    final reports = <HtmlRenderReport>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              SliverHtmlEmail(
                html: List.generate(300, (i) => '<p>Message $i</p>').join(),
                config: HtmlRenderConfig(
                  onContentSizeChanged: sizes.add,
                  onRenderReport: reports.add,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(sizes, isEmpty);
    expect(reports, hasLength(1));
    expect(reports.single.contentSize, isNull);
    expect(reports.single.chunkCount, 300);
  });

  testWidgets('a whole-message sliver reports why it could not split', (
    tester,
  ) async {
    final reports = <HtmlRenderReport>[];
    Future<void> show(String html, HtmlOverflowStrategy overflow) async {
      reports.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              SliverHtmlEmail(
                html: html,
                config: HtmlRenderConfig(
                  overflow: overflow,
                  onRenderReport: reports.add,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(reports.last.chunkCount, 1);
    }

    await show(
      '<div style="float:left">Badge</div><p>Message</p><p>Footer</p>',
      HtmlOverflowStrategy.clip,
    );
    expect(reports.last.singleChunkReason, HtmlSingleChunkReason.floats);
    await show('<p>Message</p><p>Footer</p>', HtmlOverflowStrategy.fitToWidth);
    expect(reports.last.singleChunkReason, HtmlSingleChunkReason.overflow);
  });
}

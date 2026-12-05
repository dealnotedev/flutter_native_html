import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sliver reports an exact size after layout only', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final sizes = <Size>[];
    final reports = <HtmlRenderReport>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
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
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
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
  });
}

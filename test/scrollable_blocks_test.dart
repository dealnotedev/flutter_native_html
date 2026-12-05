import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/block_overflow_scroll.dart';
import 'package:flutter_test/flutter_test.dart';

// HtmlOverflowStrategy.scrollableBlocks: the message is laid out at the
// view's width and clipped like `clip`; blocks wider than their space
// scroll horizontally on their own, as Chrome's overflow-x:auto boxes do.

const _blocks = HtmlRenderConfig(
  overflow: HtmlOverflowStrategy.scrollableBlocks,
);

Widget _host(
  String html, {
  HtmlRenderConfig config = _blocks,
  HtmlEmailController? controller,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 375,
        height: 700,
        child: ListView(
          children: [
            HtmlEmailView(html: html, config: config, controller: controller),
          ],
        ),
      ),
    ),
  ),
);

/// A block scroller of the view whose content overflows: its viewport and
/// its scroll position.
class _Scroller {
  _Scroller(this.viewport);

  final RenderBlockScrollViewport viewport;

  ScrollPosition get position => viewport.offset as ScrollPosition;
}

/// The block scrollers of the view that scroll, outermost first.
List<_Scroller> _scrollers(WidgetTester tester) => [
  for (final viewport in tester.renderObjectList<RenderBlockScrollViewport>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(HtmlBlockScroller),
    ),
  ))
    if (viewport.overflows && viewport.offset is ScrollPosition)
      _Scroller(viewport),
];

Rect _paragraph(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    if (paragraph.text
        .toPlainText(includeSemanticsLabels: false)
        .contains(text)) {
      return MatrixUtils.transformRect(
        paragraph.getTransformTo(null),
        Offset.zero & paragraph.size,
      );
    }
  }
  throw StateError('no $text');
}

void main() {
  final longLine = List.generate(60, (i) => 'word$i').join('_');

  testWidgets('a long <pre> line scrolls alone', (tester) async {
    await tester.pumpWidget(
      _host('<p>Before the code.</p><pre>$longLine</pre><p>After it.</p>'),
    );
    await tester.pump();
    final scrollers = _scrollers(tester);
    expect(scrollers, hasLength(1));
    final position = scrollers.single.position;
    // Chrome: the <pre> box is 375px wide, its line about 3,000px.
    expect(position.maxScrollExtent, greaterThan(1000));
    expect(_paragraph(tester, 'Before').width, 375);
    expect(_paragraph(tester, 'After').width, 375);
    expect(tester.getSize(find.byType(HtmlEmailView)).width, 375);
    // A touch drag pans the block.
    final start = _paragraph(tester, 'word0').topLeft + const Offset(50, 5);
    await tester.dragFrom(start, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(100));
    expect(_paragraph(tester, 'Before').left, 0);
  });

  testWidgets('a scroller shows the overscroll of its scroll behavior', (
    tester,
  ) async {
    // As a Scrollable builds it (and before the scroller drove its own
    // viewport): Material on Android stretches the block that is dragged
    // past its start, not the message around it.
    await tester.pumpWidget(_host('<pre>$longLine</pre><p>After it.</p>'));
    await tester.pump();
    final viewport = _scrollers(tester).single.viewport;
    // The block's own indicator, inside its viewport (the message's list
    // has one of its own around the view), built the first time the block
    // is scrolled past an edge.
    final indicator = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_BlockScrollViewport',
      ),
      matching: find.byType(StretchingOverscrollIndicator),
    );
    expect(indicator, findsNothing);
    final content = find.text(longLine, findRichText: true);
    final paragraph = tester.renderObject(content);
    double stretch() => tester
        .widget<Transform>(
          find
              .descendant(of: indicator, matching: find.byType(Transform))
              .first,
        )
        .transform
        .getMaxScaleOnAxis();
    final start = MatrixUtils.transformPoint(
      viewport.getTransformTo(null),
      const Offset(50, 5),
    );
    final gesture = await tester.startGesture(start);
    // The first move wins the drag, the second scrolls past the start.
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(indicator, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(StretchingOverscrollIndicator),
      ),
      findsOneWidget,
    );
    // The content kept its render objects.
    expect(tester.renderObject(content), same(paragraph));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(stretch(), greaterThan(1));
    // The message's own list does not stretch.
    expect(_paragraph(tester, 'After').left, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(stretch(), 1);
  });

  testWidgets('a wide table in a full-width wrapper scrolls alone', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        '<table width="100%"><tr><td>'
        '<table width="800"><tr><td>inner wide table</td></tr></table>'
        '<p>wrapper text</p>'
        '</td></tr></table>',
      ),
    );
    await tester.pump();
    // Only the inner table scrolls: a block that fits gets no scrollable
    // at all, and the wrapper keeps the view's width.
    final scrollers = _scrollers(tester);
    expect(scrollers, hasLength(1));
    expect(scrollers.single.position.maxScrollExtent, greaterThan(400));
    final inner = scrollers.single.viewport;
    expect(inner.size.width, lessThanOrEqualTo(375));
    expect(_paragraph(tester, 'wrapper text').right, lessThanOrEqualTo(375));
  });

  testWidgets('content that fits lays out like clip and lets a pager page', (
    tester,
  ) async {
    const html =
        '<table width="100%"><tr><td>a cell</td><td>another cell</td></tr>'
        '</table><pre>short code</pre><div style="width:200px">fixed</div>';
    List<Rect> rects() => [
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      ))
        MatrixUtils.transformRect(
          paragraph.getTransformTo(null),
          Offset.zero & paragraph.size,
        ),
    ];
    await tester.pumpWidget(_host(html, config: const HtmlRenderConfig()));
    await tester.pump();
    final clipped = rects();
    await tester.pumpWidget(_host(html));
    await tester.pump();
    expect(rects(), clipped);
    // Nothing overflows: no scrollable claims gestures.
    expect(_scrollers(tester), isEmpty);

    final pages = PageController();
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 375,
            height: 600,
            child: PageView(
              controller: pages,
              children: [
                // A drag on selectable text would start a selection.
                SingleChildScrollView(
                  child: HtmlEmailView(
                    html: html,
                    config: _blocks.copyWith(enableTextSelection: false),
                  ),
                ),
                const Text('next'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.dragFrom(
      tester.getCenter(find.textContaining('another cell')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    expect(pages.page, 1);
  });

  testWidgets('a nested table that fits keeps its clip column widths', (
    tester,
  ) async {
    List<Rect> rects() => [
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      ))
        MatrixUtils.transformRect(
          paragraph.getTransformTo(null),
          Offset.zero & paragraph.size,
        ),
    ];
    for (final html in [
      '<table width="100%" cellpadding="8"><tr><td><table><tr><td>'
          '<b>Wireless headphones</b><br>Colour: midnight blue, quantity two'
          '</td></tr></table></td><td>Delivered to the address on file within '
          'five working days after dispatch from the warehouse</td></tr>'
          '</table>',
      '<table width="100%"><tr><td><table><tr><td>Alpha beta gamma delta '
          'epsilon zeta eta theta</td></tr></table></td><td>Lorem ipsum dolor '
          'sit amet, consectetur adipiscing elit, sed do eiusmod tempor '
          'incididunt ut labore et dolore magna aliqua</td></tr></table>',
    ]) {
      await tester.pumpWidget(_host(html, config: const HtmlRenderConfig()));
      await tester.pump();
      final clipped = rects();
      await tester.pumpWidget(_host(html));
      await tester.pump();
      await tester.pump();
      expect(rects(), clipped, reason: html);
      expect(_scrollers(tester), isEmpty, reason: html);
    }
  });

  testWidgets('an overflow-x:auto block scrolls', (tester) async {
    await tester.pumpWidget(
      _host(
        '<div style="overflow-x:auto"><span style="display:inline-block;'
        'width:900px">a wide inner box</span></div>',
      ),
    );
    await tester.pump();
    final scrollers = _scrollers(tester);
    expect(scrollers, isNotEmpty);
    expect(scrollers.first.position.maxScrollExtent, greaterThan(400));
    // Wheel and trackpad scrolling pan it too.
    final center =
        _paragraph(tester, 'a wide inner box').topLeft + const Offset(20, 5);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pump();
    expect(scrollers.first.position.pixels, greaterThan(0));
  });

  testWidgets('the message stays clipped to the view', (tester) async {
    await tester.pumpWidget(_host('<pre>$longLine</pre>'));
    await tester.pump();
    final view = tester.getRect(find.byType(HtmlEmailView));
    expect(view.width, 375);
    final scroller = _scrollers(tester).single;
    final box = scroller.viewport;
    expect(box.size.width, lessThanOrEqualTo(375));
  });

  testWidgets('copy and find work inside a block scroller', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        '<p>before</p><table width="900"><tr><td>left cell</td>'
        '<td align="right">far cell target</td></tr></table><p>after</p>',
        controller: controller,
      ),
    );
    await tester.pump();
    controller.selectAll();
    await tester.pump();
    expect(
      controller.selectedText,
      'before\n\nleft cell\tfar cell target\n\nafter',
    );
    final result = await controller.find('target');
    await tester.pump();
    expect(result.matchCount, 1);
    final scroller = _scrollers(tester).single;
    expect(scroller.position.pixels, greaterThan(0));
    final rect = controller.debugHighlightRects.current.single;
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(375));
  });

  testWidgets('a find or fragment asked for with the message reveals in a '
      'block scroller', (tester) async {
    const html =
        '<p>before</p><table width="900"><tr><td>left cell</td>'
        '<td align="right"><span id="far">far cell target</span></td></tr>'
        '</table><p>after</p>';
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(html, controller: controller));
    // The first frame found the table overflowing; its scrollable comes in
    // the next frame, and the find waits for it.
    final pending = controller.find('target');
    await tester.pump();
    await tester.pump();
    final result = await pending;
    expect(result.matchCount, 1);
    final scroller = _scrollers(tester).single;
    // Chrome centres the match in the table's scroller (CenterIfNeeded).
    expect(scroller.position.pixels, greaterThan(0));
    final rect = controller.debugHighlightRects.current.single;
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(375));

    // A new message: the fragment's start edge is revealed in its scroller.
    await tester.pumpWidget(
      _host(html.replaceFirst('before', 'other'), controller: controller),
    );
    final navigated = controller.scrollToFragment('far');
    await tester.pump();
    await tester.pump();
    expect(await navigated, isTrue);
    final target = tester.getRect(find.textContaining('far cell target'));
    expect(target.left, greaterThanOrEqualTo(0));
    expect(target.left, lessThan(375));
  });

  test('the strategy takes part in equality and copyWith', () {
    expect(
      _blocks,
      const HtmlRenderConfig(overflow: HtmlOverflowStrategy.scrollableBlocks),
    );
    expect(_blocks, isNot(const HtmlRenderConfig()));
    expect(
      const HtmlRenderConfig()
          .copyWith(overflow: HtmlOverflowStrategy.scrollableBlocks)
          .overflow,
      HtmlOverflowStrategy.scrollableBlocks,
    );
    expect(_blocks.fitToWidth, isFalse);
    expect(_blocks.hashCode, isNot(const HtmlRenderConfig().hashCode));
  });
}

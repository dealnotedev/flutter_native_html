import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

Widget _app(Widget child) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 600, child: child),
    ),
  ),
);

Widget _list(
  String html,
  HtmlEmailController controller, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  ScrollController? scroll,
}) => _app(
  ListView(
    controller: scroll,
    children: [
      HtmlEmailView(html: html, config: config, controller: controller),
    ],
  ),
);

Future<HtmlFindResult> _find(
  WidgetTester tester,
  HtmlEmailController controller,
  String query,
) async {
  final result = await controller.find(query);
  await tester.pump();
  return result;
}

/// The global rects of [text] in the paragraph that holds it.
List<Rect> _textRects(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final start = plain.indexOf(text);
    if (start < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + text.length),
    );
    final transform = paragraph.getTransformTo(null);
    return [
      for (final box in boxes)
        MatrixUtils.transformRect(transform, box.toRect()),
    ];
  }
  return const [];
}

bool _sameRect(Rect a, Rect b) =>
    (a.left - b.left).abs() < 0.01 &&
    (a.top - b.top).abs() < 0.01 &&
    (a.right - b.right).abs() < 0.01 &&
    (a.bottom - b.bottom).abs() < 0.01;

/// The render object that paints the find highlights (internal to the
/// view: found by its type's name).
RenderObject _highlightLayer(WidgetTester tester) {
  RenderObject? layer;
  void visit(RenderObject node) {
    if (node.runtimeType.toString() == 'RenderFindHighlightLayer') {
      layer = node;
      return;
    }
    node.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(HtmlEmailView)));
  return layer!;
}

PaintPattern _highlight(Color color, {required bool multiply}) => paints
  ..something((method, arguments) {
    if (method != #drawRect) return false;
    final paint = arguments[1] as Paint;
    return paint.color.toARGB32() == color.toARGB32() &&
        paint.blendMode == (multiply ? BlendMode.multiply : BlendMode.srcOver);
  });

void main() {
  late HtmlEmailController controller;

  setUpAll(FakeImages.init);
  setUp(() {
    controller = HtmlEmailController();
    CountingImageProvider.reset();
  });
  tearDown(() => controller.dispose());

  testWidgets('highlights are the text boxes of the matches', (tester) async {
    await tester.pumpWidget(
      _list('<p>alpha beta</p><p>gamma <b>beta</b> delta</p>', controller),
    );
    await tester.pump();
    await _find(tester, controller, 'beta');
    final rects = controller.debugHighlightRects;
    expect(rects.matches, hasLength(2));
    final first = _textRects(tester, 'beta');
    expect(_sameRect(rects.matches.first, first.single), isTrue);
    expect(_sameRect(rects.current.single, first.single), isTrue);
  });

  testWidgets('multiplied on a light canvas, translucent on a dark one', (
    tester,
  ) async {
    await tester.pumpWidget(_list('<p>alpha beta alpha</p>', controller));
    await tester.pump();
    await _find(tester, controller, 'alpha');
    final view = _highlightLayer(tester);
    expect(view, _highlight(const Color(0xFFFF9632), multiply: true));
    expect(view, _highlight(const Color(0xFFFFFF00), multiply: true));

    // A new style only repaints.
    final builds = HtmlEmailView.debugDocumentBuildCount;
    controller.highlightStyle = const HtmlFindHighlightStyle(
      matchColor: Color(0xFF00FFFF),
    );
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(view, _highlight(const Color(0xFF00FFFF), multiply: true));

    controller.highlightStyle = const HtmlFindHighlightStyle();
    await tester.pumpWidget(
      _list(
        '<p>alpha beta alpha</p>',
        controller,
        config: const HtmlRenderConfig(brightness: Brightness.dark),
      ),
    );
    await tester.pump();
    await _find(tester, controller, 'alpha');
    final dark = _highlightLayer(tester);
    expect(
      dark,
      _highlight(
        const Color(0xFFFF9632).withValues(alpha: 0.55),
        multiply: false,
      ),
    );
    expect(
      dark,
      _highlight(
        const Color(0xFFFFFF00).withValues(alpha: 0.4),
        multiply: false,
      ),
    );
  });

  testWidgets('translucent over a dark section or theme of the message', (
    tester,
  ) async {
    for (final html in [
      '<body style="background:#000000;color:#ffffff;margin:0">'
          '<p>alpha beta alpha</p></body>',
      '<table width="100%" bgcolor="#111111"><tr><td style="color:#fff">'
          'alpha beta alpha</td></tr></table>',
    ]) {
      await tester.pumpWidget(_list(html, controller));
      await tester.pump();
      await _find(tester, controller, 'alpha');
      final layer = _highlightLayer(tester);
      expect(
        layer,
        _highlight(
          const Color(0xFFFF9632).withValues(alpha: 0.55),
          multiply: false,
        ),
        reason: html,
      );
    }
    // Text a vertical-align shift draws in an overlay counts by the colour
    // it is drawn with, not the transparent one it lays out with.
    await tester.pumpWidget(
      _list(
        '<body style="background:#000000;color:#ffffff;margin:0"><p>abc '
        '<span style="vertical-align:middle;font-size:12px">alpha beta</span>'
        ' def</p></body>',
        controller,
      ),
    );
    await tester.pump();
    await _find(tester, controller, 'alpha');
    expect(
      _highlightLayer(tester),
      _highlight(
        const Color(0xFFFF9632).withValues(alpha: 0.55),
        multiply: false,
      ),
    );
    // Dark text in the same message keeps the multiplied box.
    await tester.pumpWidget(
      _list(
        '<p>alpha</p><table width="100%" bgcolor="#111111"><tr>'
        '<td style="color:#fff">beta</td></tr></table>',
        controller,
      ),
    );
    await tester.pump();
    await _find(tester, controller, 'alpha');
    expect(
      _highlightLayer(tester),
      _highlight(const Color(0xFFFF9632), multiply: true),
    );
  });

  testWidgets('highlights follow an image above them that loads', (
    tester,
  ) async {
    final gate = Completer<void>();
    final resolver = _GatedResolver(gate);
    await tester.pumpWidget(
      _list(
        '<p><img src="https://example.com/a.png"></p><p>target</p>',
        controller,
        config: HtmlRenderConfig(imageResolver: resolver),
      ),
    );
    await tester.pump();
    await _find(tester, controller, 'target');
    final before = controller.debugHighlightRects.current.single;
    gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    final after = controller.debugHighlightRects.current.single;
    final text = _textRects(tester, 'target').single;
    // The image pushed the text down; the highlight followed.
    expect(after.top, greaterThan(before.top + 5));
    expect(_sameRect(after, text), isTrue);
  });

  testWidgets('a box that clips its text clips the highlight', (tester) async {
    await tester.pumpWidget(
      _list(
        '<div style="width:120px;overflow:hidden;white-space:nowrap">'
        'aaaa bbbb cccc dddd eeee ffff target</div><p>target</p>',
        controller,
      ),
    );
    await tester.pump();
    final result = await _find(tester, controller, 'target');
    expect(result.matchCount, 2);
    // The clipped match counts but is not painted.
    expect(controller.debugHighlightRects.matches, hasLength(1));
  });

  testWidgets('highlights scale with the zoom', (tester) async {
    await tester.pumpWidget(
      _list(
        '<p>alpha beta</p>',
        controller,
        config: const HtmlRenderConfig(zoom: HtmlZoomConfig(maxScale: 3)),
      ),
    );
    await tester.pump();
    await _find(tester, controller, 'alpha');
    final before = controller.debugHighlightRects.current.single;
    controller.zoom.zoomTo(2);
    await tester.pump();
    final after = controller.debugHighlightRects.current.single;
    expect(after.width, moreOrLessEquals(before.width * 2, epsilon: 0.01));
    expect(after.height, moreOrLessEquals(before.height * 2, epsilon: 0.01));
  });

  testWidgets('stepping through matches never rebuilds the message', (
    tester,
  ) async {
    await tester.pumpWidget(_list('<p>a b a b a</p>', controller));
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _find(tester, controller, 'a');
    await controller.findNext();
    await tester.pump();
    await controller.findPrevious();
    await tester.pump();
    controller.clearFind();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('a far match is centred, a visible one does not scroll', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final html = [
      for (var i = 0; i < 100; i++) '<p>line $i ${i == 70 ? 'far' : ''}</p>',
      '<p>near</p>',
    ].join();
    await tester.pumpWidget(
      _list('<p>near</p>$html', controller, scroll: scroll),
    );
    await tester.pump();
    await _find(tester, controller, 'near');
    expect(scroll.offset, 0);
    await _find(tester, controller, 'far');
    expect(scroll.offset, greaterThan(0));
    final rect = controller.debugHighlightRects.current.single;
    final viewport = tester.getRect(find.byType(ListView));
    // Chrome centres a match it scrolls to (CenterIfNeeded).
    expect(rect.center.dy, moreOrLessEquals(viewport.center.dy, epsilon: 1));
    // Stepping to a visible match does not scroll.
    final offset = scroll.offset;
    await controller.findNext();
    await tester.pump();
    expect(scroll.offset, offset);
  });

  testWidgets('the horizontal scroller reveals a match off to the side', (
    tester,
  ) async {
    await tester.pumpWidget(
      _list(
        '<table width="1600"><tr><td>start</td>'
        '<td align="right">column three hundred</td></tr></table>',
        controller,
        config: const HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.horizontalScroll,
        ),
      ),
    );
    await tester.pump();
    await _find(tester, controller, 'three hundred');
    await tester.pump();
    final rect = controller.debugHighlightRects.current.single;
    final view = tester.getRect(find.byType(HtmlEmailView));
    expect(rect.left, greaterThanOrEqualTo(view.left));
    expect(rect.right, lessThanOrEqualTo(view.right));
    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scrollable.position.pixels, greaterThan(0));
  });

  testWidgets('the zoom pan reveals a match off to the right', (tester) async {
    await tester.pumpWidget(
      _list(
        '<p style="text-align:right">left side then right</p>',
        controller,
        config: const HtmlRenderConfig(zoom: HtmlZoomConfig(maxScale: 3)),
      ),
    );
    await tester.pump();
    controller.zoom.zoomTo(3);
    await tester.pump();
    expect(controller.zoom.offsetX, 0);
    await _find(tester, controller, 'right');
    await tester.pump();
    expect(controller.zoom.offsetX, greaterThan(0));
    final rect = controller.debugHighlightRects.current.single;
    final view = tester.getRect(find.byType(HtmlEmailView));
    expect(rect.left, greaterThanOrEqualTo(view.left - 0.5));
    expect(rect.right, lessThanOrEqualTo(view.right + 0.5));
    // A focus reveal (showOnScreen) of the left side pans back.
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText).first,
    );
    paragraph.showOnScreen(rect: const Rect.fromLTWH(0, 0, 10, 10));
    await tester.pump();
    expect(controller.zoom.offsetX, 0);
  });

  testWidgets('a pager around the view keeps its page', (tester) async {
    final pages = PageController();
    addTearDown(pages.dispose);
    final html = [
      for (var i = 0; i < 80; i++) '<p>line $i</p>',
      '<p style="text-align:right">far right target</p>',
    ].join();
    await tester.pumpWidget(
      _app(
        PageView(
          controller: pages,
          children: [
            ListView(
              children: [
                HtmlEmailView(
                  html: html,
                  controller: controller,
                  config: const HtmlRenderConfig(
                    zoom: HtmlZoomConfig(maxScale: 3),
                  ),
                ),
              ],
            ),
            const Text('next page'),
          ],
        ),
      ),
    );
    await tester.pump();
    controller.zoom.zoomTo(3);
    await tester.pump();
    await _find(tester, controller, 'target');
    await tester.pump();
    expect(pages.page, 0);
    final rect = controller.debugHighlightRects.current.single;
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(600));
  });

  testWidgets('a clipped match is revealed vertically only', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final html = [
      for (var i = 0; i < 80; i++) '<p>line $i</p>',
      '<table width="1200"><tr><td>x</td><td align="right">hidden target'
          '</td></tr></table>',
    ].join();
    await tester.pumpWidget(_list(html, controller, scroll: scroll));
    await tester.pump();
    final result = await _find(tester, controller, 'target');
    await tester.pump();
    expect(result.matchCount, 1);
    expect(tester.takeException(), isNull);
    expect(scroll.offset, greaterThan(0));
  });
}

/// Serves `https://` images as a [CountingImageProvider] that loads when
/// [gate] completes.
class _GatedResolver extends HtmlImageResolver {
  const _GatedResolver(this.gate);

  final Completer<void> gate;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(CountingImageProvider(src, gate: gate));
}

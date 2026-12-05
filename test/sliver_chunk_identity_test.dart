import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

import 'support/html_geometry.dart';

/// A handler that builds `<x-card>` as a fixed-size decorated block.
class _CardHandler extends HtmlElementHandler {
  const _CardHandler();

  @override
  Set<String> get tags => const {'x-card'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [
        context.decorateBlock(
          const DecoratedBox(
            decoration: BoxDecoration(color: Color(0xFFE0E8F0)),
            child: SizedBox(height: 48, child: Text('Card body')),
          ),
        ),
      ];
}

/// Geometry of `HtmlEmailView` laid out [width] wide.
Future<HtmlGeometry> _viewGeometry(
  WidgetTester tester,
  String html,
  double width,
  HtmlRenderConfig config,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return geometryOf(tester, find.byType(HtmlEmailView));
}

/// Geometry of `SliverHtmlEmail` laid out [width] wide, with a cache
/// extent that builds every chunk.
Future<HtmlGeometry> _sliverGeometry(
  WidgetTester tester,
  String html,
  double width,
  HtmlRenderConfig config,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(100000),
              slivers: [SliverHtmlEmail(html: html, config: config)],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final scrollable = tester.renderObject<RenderBox>(
    find.byType(CustomScrollView),
  );
  final sliver = tester.renderObject<RenderSliver>(
    find.byType(SliverHtmlEmail),
  );
  return HtmlGeometry.of(
    sliver,
    origin: scrollable.localToGlobal(Offset.zero),
    extent: sliver.geometry!.scrollExtent,
  );
}

const _fixtures = <String, String>{
  'body padding and background': '''
<html><body style="margin:12px;padding:10px 14px;background:#f4f4ee">
<p>First paragraph of the message.</p><p>Second paragraph.</p>
<p>Third paragraph with more words to wrap across several lines when the
viewport is narrow enough to need it.</p></body></html>''',
  'centred wrapper': '''
<div style="max-width:600px;margin:0 auto;background:#ffffff;padding:0 16px;
border-left:2px solid #ccd;border-right:2px solid #ccd">
<h2 style="margin:16px 0">Newsletter</h2><p>Intro text of the issue.</p>
<p>Body text that is a bit longer and wraps on narrow screens.</p>
<p>Closing line.</p></div>''',
  'nested blockquotes': '''
<p>Reply text.</p><p>On Monday, Pat wrote:</p>
<blockquote style="margin:0 0 0 .8ex;border-left:1px solid #ccc;padding-left:1ex">
<p>First quoted paragraph.</p>
<blockquote style="margin:0 0 0 .8ex;border-left:1px solid #ccc;padding-left:1ex">
<p>Older quoted paragraph.</p><p>Another older one.</p></blockquote>
<p>Back in the first quote.</p></blockquote><p>Signature line</p>''',
  'outlook separators': '''
<div class="WordSection1"><p style="margin:0">Reply body</p>
<div style="border:none;border-top:solid #E1E1E1 1.0pt;padding:3.0pt 0 0 0">
<p style="margin:0"><b>From:</b> Sam</p><p style="margin:0"><b>Sent:</b>
Monday</p></div><p style="margin:0">&nbsp;</p><p style="margin:0">Quoted</p>
</div>''',
  'empty collapse-through divs': '''
<p style="margin:10px 0">One</p><div></div><div style="margin:20px 0"></div>
<p style="margin:5px 0">Two</p><div><div></div></div><p>Three</p>''',
  'percentage margins': '''
<div style="margin:5% 0">Five percent</div><p style="margin:2% 0 7%">Two</p>
<div style="padding:0 10%"><p style="margin:3% 0">Inside padding</p>
<p>Next</p></div><p>End</p>''',
  'hr, lists and tables': '''
<p>Before the rule</p><hr><ul><li>One</li><li>Two<ul><li>Nested</li></ul></li>
</ul><ol start="3"><li>Three</li><li>Four</li></ol>
<table border="1" cellpadding="4"><tr><td>A</td><td>B</td></tr>
<tr><td colspan="2">Wide cell</td></tr></table><p>After the table</p>''',
  'inline runs between blocks': '''
<div>Leading <b>inline</b> text<p>A block</p>trailing text <i>run</i>
<div>Inner block</div>last run</div>''',
  'text indent': '''
<div style="text-indent:40px">First line indented<p>Block</p>
Text after a block is not indented<p style="text-indent:10px">Own indent</p>
</div>''',
  'link spanning blocks': '''
<p>Before</p><a href="https://example.com/x"><div>Linked block one</div>
<div>Linked block two</div></a><p>After the link</p>''',
};

const _singleChunkFixtures = <String, (String, HtmlRenderConfig)>{
  'float': (
    '<p>Intro</p><img src="cid:a" width="40" height="40" style="float:left">'
        '<p>Text beside the float that wraps around it.</p><p>More</p>',
    HtmlRenderConfig(),
  ),
  'positioned': (
    '<p>One</p><div style="position:relative;top:4px">Shifted</div>'
        '<p>Three</p>',
    HtmlRenderConfig(),
  ),
  'fitToWidth': (
    '<table width="900"><tr><td>Wide layout</td></tr></table><p>Below</p>',
    HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
  ),
  'horizontalScroll': (
    '<table width="900"><tr><td>Wide layout</td></tr></table><p>Below</p>',
    HtmlRenderConfig(overflow: HtmlOverflowStrategy.horizontalScroll),
  ),
  'negative margin': (
    '<p>One</p><p style="margin-top:-8px">Pulled up</p><p>Three</p>',
    HtmlRenderConfig(),
  ),
  'selector budget': (
    '<style>div p span { color: red } .a .b .c { color: blue }</style>'
        '<div class="a"><p class="b"><span class="c">x</span></p></div>'
        '<div class="a"><p class="b"><span class="c">y</span></p></div>'
        '<div class="a"><p class="b"><span class="c">z</span></p></div>',
    HtmlRenderConfig(maxCssMatchVisits: 5),
  ),
};

void main() {
  for (final width in const [375.0, 800.0]) {
    for (final brightness in Brightness.values) {
      final config = HtmlRenderConfig(brightness: brightness);
      for (final MapEntry(key: name, value: html) in _fixtures.entries) {
        testWidgets('$name at $width px, ${brightness.name}', (tester) async {
          final view = await _viewGeometry(tester, html, width, config);
          final sliver = await _sliverGeometry(tester, html, width, config);
          // The message was split.
          expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(1));
          expect(view.lines, isNotEmpty);
          expect(sliver, view);
        });
      }
    }
  }

  for (final MapEntry(key: name, value: (html, config))
      in _singleChunkFixtures.entries) {
    testWidgets('single chunk: $name', (tester) async {
      final view = await _viewGeometry(tester, html, 375, config);
      final sliver = await _sliverGeometry(tester, html, 375, config);
      expect(SliverHtmlEmail.debugLastPlanChunks, 1);
      expect(view.lines, isNotEmpty);
      expect(sliver, view);
    });
  }

  testWidgets('frame backgrounds and borders are painted once', (tester) async {
    // A chunk painted its frame's background over the ink the chunk before
    // it draws below its line boxes; the view paints the background once.
    Future<Uint8List> shot(Widget child) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: const ValueKey('shot'),
                child: SizedBox(width: 375, height: 400, child: child),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      late Uint8List bytes;
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('shot')),
            )
            .toImage();
        bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
      });
      return bytes;
    }

    for (final html in [
      '<div style="background:#eef"><p>One</p><p>Two</p><p>Three</p></div>',
      '<body style="background:#eef"><p>One</p><p>Two</p><p>Three</p></body>',
      '<div style="border:2px solid #2323f4;margin-left:1.25px">'
          '<p>First</p><p>Second</p><p>Third</p></div>',
      '<div style="background:#eef">'
          '${'<p style="font-size:30px;line-height:10px">Big gy</p>' * 4}</div>',
      '<div style="background:#f4f4f4;padding:10px"><h1 style="line-height:1">'
          'Heading gy</h1><p>Para one</p><p>Para two</p></div>',
    ]) {
      final view = await shot(
        SingleChildScrollView(child: HtmlEmailView(html: html)),
      );
      final sliver = await shot(
        CustomScrollView(slivers: [SliverHtmlEmail(html: html)]),
      );
      expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(1));
      var differing = 0;
      for (var i = 0; i < view.length; i++) {
        if (view[i] != sliver[i]) differing++;
      }
      expect(differing, 0, reason: html);
    }
  });

  testWidgets('a custom-handler element is built as its own chunk', (
    tester,
  ) async {
    const config = HtmlRenderConfig(handlers: [_CardHandler()]);
    const html =
        '<p>Before the card</p><x-card></x-card><p>After the card</p>'
        '<p>End</p>';
    for (final width in const [375.0, 800.0]) {
      final view = await _viewGeometry(tester, html, width, config);
      final sliver = await _sliverGeometry(tester, html, width, config);
      expect(SliverHtmlEmail.debugLastPlanChunks, 4);
      expect(view.boxes, isNotEmpty);
      expect(sliver, view);
    }
  });

  testWidgets('select-all copies the same text as the view', (tester) async {
    final html = _fixtures['nested blockquotes']!;
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    Future<String?> copy(Widget child) async {
      copied = null;
      await tester.pumpWidget(MaterialApp(home: Material(child: child)));
      await tester.pump();
      final text = find.textContaining('Reply text', findRichText: true);
      await tester.tap(text);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      return copied;
    }

    final fromView = await copy(
      SingleChildScrollView(child: HtmlEmailView(html: html)),
    );
    final fromSliver = await copy(
      SelectionArea(
        child: CustomScrollView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(100000),
          slivers: [SliverHtmlEmail(html: html)],
        ),
      ),
    );
    expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(1));
    expect(fromView, contains('Older quoted paragraph'));
    expect(fromSliver, fromView);
  });
}

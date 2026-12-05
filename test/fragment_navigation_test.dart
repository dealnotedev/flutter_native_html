import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// Links into the message (`<a href="#id">`) scroll the view like Chrome
// scrolls to a fragment: the target's top at the top of the viewport.

String _filler(int lines) =>
    [for (var i = 0; i < lines; i++) '<p>filler line $i</p>'].join();

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlEmailController? controller,
  HtmlRenderConfig config = const HtmlRenderConfig(),
  ScrollController? scroll,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 500,
            child: ListView(
              controller: scroll,
              children: [
                HtmlEmailView(
                  html: html,
                  config: config,
                  controller: controller,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The global rect of the paragraph holding [text].
Rect _paragraphRect(WidgetTester tester, String text) {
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

Future<void> _tapText(WidgetTester tester, String text) async {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + text.length),
        )
        .first;
    await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
    await tester.pump(const Duration(milliseconds: 500));
    return;
  }
  throw StateError('no $text');
}

void main() {
  group('targets in collapsed quotes', _foldedTargets);

  late HtmlEmailController controller;
  late ScrollController scroll;

  setUp(() {
    controller = HtmlEmailController();
    scroll = ScrollController();
  });
  tearDown(() {
    controller.dispose();
    scroll.dispose();
  });

  testWidgets('a link to #id puts the element at the top', (tester) async {
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="#s2">Go to section two</a></p>${_filler(40)}'
      '<h2 id="s2">Section two</h2>${_filler(40)}',
      config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: tapped.add)),
      scroll: scroll,
    );
    await _tapText(tester, 'Go to section two');
    expect(tapped, isEmpty);
    expect(scroll.offset, greaterThan(0));
    // Chrome: the heading's border box at the viewport's top (0px).
    expect(_paragraphRect(tester, 'Section two').top, moreOrLessEquals(0));
  });

  testWidgets('an empty <a name> lands within the next heading\'s margin', (
    tester,
  ) async {
    await _pump(
      tester,
      '${_filler(30)}<a name="s3"></a><h2 style="margin-top:30px">Three</h2>'
      '${_filler(40)}',
      controller: controller,
      scroll: scroll,
    );
    expect(await controller.scrollToFragment('s3'), isTrue);
    await tester.pump();
    // Chrome puts the anchor above the heading's 30px top margin; the view
    // lands on the heading's content, within that margin of it.
    final top = _paragraphRect(tester, 'Three').top;
    expect(top, greaterThanOrEqualTo(-0.5));
    expect(top, lessThanOrEqualTo(30.5));
  });

  testWidgets('the top: "#", "#top", and an element named top', (tester) async {
    await _pump(
      tester,
      '<p>first</p>${_filler(60)}',
      controller: controller,
      scroll: scroll,
    );
    scroll.jumpTo(800);
    await tester.pump();
    expect(await controller.scrollToFragment('#'), isTrue);
    await tester.pump();
    expect(scroll.offset, 0);
    scroll.jumpTo(800);
    await tester.pump();
    expect(await controller.scrollToFragment('TOP'), isTrue);
    await tester.pump();
    expect(scroll.offset, 0);
    scroll.jumpTo(800);
    await tester.pump();
    await controller.scrollToTop();
    await tester.pump();
    expect(scroll.offset, 0);

    // An element whose id is "top" wins over the top of the message.
    await _pump(
      tester,
      '<p>first</p>${_filler(40)}<p id="top">named top</p>${_filler(40)}',
      controller: controller,
      scroll: scroll,
    );
    expect(await controller.scrollToFragment('top'), isTrue);
    await tester.pump();
    expect(_paragraphRect(tester, 'named top').top, moreOrLessEquals(0));
  });

  testWidgets('a fragment without a target reaches the host', (tester) async {
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="#missing">Nowhere</a></p>${_filler(40)}',
      controller: controller,
      config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: tapped.add)),
      scroll: scroll,
    );
    await _tapText(tester, 'Nowhere');
    expect(tapped.single.isFragment, isTrue);
    expect(tapped.single.fragment, 'missing');
    expect(scroll.offset, 0);
    expect(await controller.scrollToFragment('missing'), isFalse);
    expect(scroll.offset, 0);
  });

  testWidgets('percent-encoded fragments, cells and hidden targets', (
    tester,
  ) async {
    await _pump(
      tester,
      '${_filler(30)}<p id="café">coffee</p>${_filler(30)}'
      '<table><tr><td id="cell">in a cell</td></tr></table>${_filler(30)}'
      '<p id="gone" style="display:none">gone</p>'
      '<p id="ghost" style="visibility:hidden">ghost</p>${_filler(30)}',
      controller: controller,
      scroll: scroll,
    );
    expect(await controller.scrollToFragment('#caf%C3%A9'), isTrue);
    await tester.pump();
    expect(_paragraphRect(tester, 'coffee').top, moreOrLessEquals(0));
    expect(await controller.scrollToFragment('cell'), isTrue);
    await tester.pump();
    expect(_paragraphRect(tester, 'in a cell').top, moreOrLessEquals(0));
    final offset = scroll.offset;
    expect(await controller.scrollToFragment('gone'), isFalse);
    expect(scroll.offset, offset);
    // visibility:hidden still renders a box.
    expect(await controller.scrollToFragment('ghost'), isTrue);
  });

  testWidgets('followFragmentLinks: false leaves the taps to the host', (
    tester,
  ) async {
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="#s2">Jump</a></p>${_filler(40)}<h2 id="s2">Two</h2>'
      '${_filler(40)}',
      controller: controller,
      config: HtmlRenderConfig(
        links: HtmlLinkCallbacks(onTap: tapped.add),
        followFragmentLinks: false,
      ),
      scroll: scroll,
    );
    await _tapText(tester, 'Jump');
    expect(tapped.single.fragment, 's2');
    expect(scroll.offset, 0);
    // The controller still navigates.
    expect(await controller.scrollToFragment('s2'), isTrue);
    await tester.pump();
    expect(scroll.offset, greaterThan(0));
  });

  testWidgets('fragment links work without link callbacks or controller', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p><a href="#s2">Jump</a> <a href="https://example.com">Out</a></p>'
      '${_filler(40)}<h2 id="s2">Two</h2>${_filler(40)}',
      scroll: scroll,
    );
    // Only the link into the message is a link (semantics, cursor).
    await _tapText(tester, 'Out');
    expect(scroll.offset, 0);
    await _tapText(tester, 'Jump');
    expect(scroll.offset, greaterThan(0));
    expect(_paragraphRect(tester, 'Two').top, moreOrLessEquals(0));
  });

  testWidgets('ids and names change no geometry', (tester) async {
    Future<(List<Rect>, int)> layout(String html) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
          ),
        ),
      );
      await tester.pump();
      final rects = [
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          find.byType(RichText),
        ))
          MatrixUtils.transformRect(
            paragraph.getTransformTo(null),
            Offset.zero & paragraph.size,
          ),
      ];
      var count = 0;
      void visit(RenderObject node) {
        count++;
        node.visitChildren(visit);
      }

      visit(tester.renderObject(find.byType(HtmlEmailView)));
      return (rects, count);
    }

    const body =
        '<div{a}><h2{b}>Title</h2><p>Some <span{c}>inline</span> text '
        '<a{d}></a>more</p><table><tr><td{e}>cell</td></tr></table>'
        '<ul><li{f}>item</li></ul></div>';
    String fill(Map<String, String> attributes) => body.replaceAllMapped(
      RegExp(r'\{(\w)\}'),
      (match) => attributes[match.group(1)] ?? '',
    );
    final plain = await layout(fill(const {}));
    final named = await layout(
      fill(const {
        'a': ' id="a"',
        'b': ' id="b"',
        'c': ' id="c"',
        'd': ' name="d"',
        'e': ' id="e"',
        'f': ' id="f"',
      }),
    );
    expect(named.$2, plain.$2);
    expect(named.$1, plain.$1);
  });

  testWidgets('before the first layout it completes after the frame', (
    tester,
  ) async {
    // A SingleChildScrollView builds the view in the build phase (a
    // ListView would build it during layout).
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          controller: scroll,
          child: HtmlEmailView(
            html: '${_filler(40)}<h2 id="late">Late</h2>${_filler(40)}',
            controller: controller,
          ),
        ),
      ),
      phase: EnginePhase.build,
    );
    bool? result;
    controller.scrollToFragment('late').then((value) => result = value);
    await tester.pump();
    await tester.pump();
    expect(result, isTrue);
    expect(scroll.offset, greaterThan(0));
  });
}

void _foldedTargets() {
  const quoted =
      '<div>Reply text</div><div style="height:600px"></div>'
      '<div class="gmail_quote"><div class="gmail_attr">On Mon, Ann wrote:'
      '</div><blockquote class="gmail_quote"><p>before</p>'
      '<div id="target">Target text</div></blockquote></div>';
  const config = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());

  testWidgets('scrollToFragment expands a collapsed quote first', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _pump(
      tester,
      '$quoted<div style="height:900px"></div>',
      controller: controller,
      config: config,
      scroll: scroll,
    );
    expect(find.byType(HtmlQuoteToggle), findsOneWidget);
    final done = controller.scrollToFragment('target');
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(await done, isTrue);
    expect(controller.quotedText.hasCollapsedSections, isFalse);
    expect(scroll.offset, greaterThan(0));
    expect(_paragraphRect(tester, 'Target text').top, moreOrLessEquals(0));
  });

  testWidgets('a link into a collapsed quote expands it and scrolls', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final tapped = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<p><a href="#target">Jump</a></p>$quoted'
      '<div style="height:900px"></div>',
      config: HtmlRenderConfig(
        quotedText: const HtmlQuotedTextConfig(),
        links: HtmlLinkCallbacks(onTap: tapped.add),
      ),
      scroll: scroll,
    );
    await _tapText(tester, 'Jump');
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    expect(tapped, isEmpty);
    expect(scroll.offset, greaterThan(0));
    expect(_paragraphRect(tester, 'Target text').top, moreOrLessEquals(0));
  });
}

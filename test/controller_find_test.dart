import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps [html] in a vertical scroll view driven by [controller].
Future<void> _pump(
  WidgetTester tester,
  String html,
  HtmlEmailController controller, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  double width = 400,
  ScrollController? scroll,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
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

Future<HtmlFindResult> _find(
  WidgetTester tester,
  HtmlEmailController controller,
  String query, {
  bool caseSensitive = false,
  bool wholeWord = false,
}) async {
  final result = controller.find(
    query,
    caseSensitive: caseSensitive,
    wholeWord: wholeWord,
  );
  await tester.pump();
  return result;
}

void main() {
  late HtmlEmailController controller;

  setUp(() => controller = HtmlEmailController());
  tearDown(() => controller.dispose());

  testWidgets('counts matches across paragraphs, ignoring case', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p>Apple pie</p><p>An apple a day</p><div>APPLE and apple</div>',
      controller,
    );
    final result = await _find(tester, controller, 'apple');
    expect(result.matchCount, 4);
    expect(result.currentIndex, 0);
    expect(result.hasMatches, isTrue);
    expect(controller.findResult, result);
    expect(controller.debugHighlightRects.matches, hasLength(4));

    final exact = await _find(tester, controller, 'apple', caseSensitive: true);
    expect(exact.matchCount, 2);
    expect(exact.caseSensitive, isTrue);
  });

  testWidgets('whole words', (tester) async {
    await _pump(tester, '<p>cat concatenate cat.</p>', controller);
    expect((await _find(tester, controller, 'cat')).matchCount, 3);
    expect(
      (await _find(tester, controller, 'cat', wholeWord: true)).matchCount,
      2,
    );
  });

  testWidgets('matches cross inline elements but not blocks', (tester) async {
    await _pump(tester, '<p>a wo<b>rd</b> here</p>', controller);
    expect((await _find(tester, controller, 'word')).matchCount, 1);
    await _pump(tester, '<p>wo</p><p>rd</p>', controller);
    expect((await _find(tester, controller, 'word')).matchCount, 0);
  });

  testWidgets('white space runs are equivalent', (tester) async {
    await _pump(
      tester,
      '<p>new&nbsp;york</p><p>new<br>york</p><p>new   \t york</p>',
      controller,
    );
    expect((await _find(tester, controller, 'new york')).matchCount, 3);
    expect((await _find(tester, controller, 'new  york')).matchCount, 3);
  });

  testWidgets('soft hyphens and zero-width spaces are ignored', (tester) async {
    await _pump(
      tester,
      '<p>co&shy;op</p><p>https://exa&#8203;mple.com/long</p>',
      controller,
    );
    expect((await _find(tester, controller, 'coop')).matchCount, 1);
    expect((await _find(tester, controller, 'example.com')).matchCount, 1);
    expect((await _find(tester, controller, 'co­op')).matchCount, 1);
  });

  testWidgets('diacritics are ignored unless case-sensitive', (tester) async {
    await _pump(
      tester,
      '<p>Un café</p><p>Un café noir</p><p>Ёлка и елка</p>'
      '<p>Straße</p>',
      controller,
    );
    expect((await _find(tester, controller, 'cafe')).matchCount, 2);
    expect((await _find(tester, controller, 'CAFÉ')).matchCount, 2);
    expect((await _find(tester, controller, 'елка')).matchCount, 2);
    expect(
      (await _find(tester, controller, 'cafe', caseSensitive: true)).matchCount,
      0,
    );
    expect(
      (await _find(tester, controller, 'café', caseSensitive: true)).matchCount,
      1,
    );
    // A one-to-one folding: ß never matches ss.
    expect((await _find(tester, controller, 'strasse')).matchCount, 0);
    expect((await _find(tester, controller, 'STRAßE')).matchCount, 1);
  });

  testWidgets('hidden text, markers and unbuilt content are not searched', (
    tester,
  ) async {
    await _pump(
      tester,
      '<div style="display:none;max-height:0;opacity:0;overflow:hidden">'
      'secret preheader</div>'
      '<div style="opacity:0;max-height:0;overflow:hidden">secret two</div>'
      '<p>shown <span style="visibility:hidden">secret</span> text</p>'
      '<p style="display:none">secret</p>'
      '<ol><li>first</li><li>second</li></ol>'
      '<details><summary>Summary</summary><p>secret details</p></details>'
      '<p>visible secret</p>',
      controller,
    );
    expect((await _find(tester, controller, 'secret')).matchCount, 1);
    expect((await _find(tester, controller, 'summary')).matchCount, 1);
    // The list markers are not the message's text.
    expect((await _find(tester, controller, '1.')).matchCount, 0);
    expect((await _find(tester, controller, 'first')).matchCount, 1);
    // Hidden text between two words is left out.
    expect((await _find(tester, controller, 'shown')).matchCount, 1);
  });

  testWidgets('the text of an inline box is searched in its place', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p>one x <span style="display:inline-block;border:1px solid red">'
      'two x</span> three x</p>',
      controller,
    );
    final result = await _find(tester, controller, 'x');
    expect(result.matchCount, 3);
    final lefts = <double>[];
    for (var i = 0; i < 3; i++) {
      lefts.add(controller.debugHighlightRects.current.single.left);
      await controller.findNext();
      await tester.pump();
    }
    // Document order: before, inside and after the inline-block.
    expect(lefts[0], lessThan(lefts[1]));
    expect(lefts[1], lessThan(lefts[2]));
    // An inline box separates text: no match across it.
    expect((await _find(tester, controller, 'x two')).matchCount, 0);
  });

  testWidgets('a nowrap run is found as text of its line', (tester) async {
    // Chrome finds phrases across a `white-space:nowrap` run, which the
    // view keeps as one unbreakable box of text.
    await _pump(
      tester,
      '<p>Call <span style="white-space:nowrap">555 0100 ext 7</span> now</p>'
      '<p>Order <nobr>No. 12345</nobr> shipped</p>',
      controller,
      width: 300,
    );
    for (final query in [
      'Call 555',
      'ext 7 now',
      '555 0100',
      'Call 555 0100 ext 7 now',
      'Order No',
    ]) {
      expect(
        (await _find(tester, controller, query)).matchCount,
        1,
        reason: query,
      );
    }
    // The match is highlighted on both sides of the box.
    await _find(tester, controller, 'Call 555');
    final rects = controller.debugHighlightRects.current;
    expect(rects, hasLength(2));
    expect(rects.first.right, lessThanOrEqualTo(rects.last.left + 0.5));
  });

  testWidgets('findNext and findPrevious wrap around', (tester) async {
    await _pump(tester, '<p>a b a b a</p>', controller);
    var result = await _find(tester, controller, 'a');
    expect(result.currentIndex, 0);
    result = await controller.findNext();
    expect(result.currentIndex, 1);
    result = await controller.findNext();
    expect(result.currentIndex, 2);
    result = await controller.findNext();
    expect(result.currentIndex, 0);
    result = await controller.findPrevious();
    expect(result.currentIndex, 2);
    expect(controller.findResult.currentIndex, 2);

    // Without matches nothing changes.
    final none = await _find(tester, controller, 'zzz');
    expect(none.matchCount, 0);
    expect(none.currentIndex, -1);
    expect(await controller.findNext(), none);
  });

  testWidgets('the first match starts at the top of the visible part', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final html = [for (var i = 0; i < 60; i++) '<p>line $i target</p>'].join();
    await _pump(tester, html, controller, scroll: scroll);
    scroll.jumpTo(1000);
    await tester.pump();
    final result = await _find(tester, controller, 'target');
    expect(result.matchCount, 60);
    expect(result.currentIndex, greaterThan(10));
    // It is visible: the find did not scroll.
    expect(scroll.offset, 1000);
    final listTop = tester.getTopLeft(find.byType(ListView)).dy;
    final current = controller.debugHighlightRects.current.single;
    expect(current.top, greaterThanOrEqualTo(listTop - 0.5));
    expect(current.top, lessThan(listTop + 60));
  });

  testWidgets('typing more letters keeps the place', (tester) async {
    await _pump(tester, '<p>ab ac ab ac abc</p>', controller);
    await _find(tester, controller, 'a');
    await controller.findNext();
    await controller.findNext(); // the third "a": "ab" #2
    var result = await _find(tester, controller, 'ab');
    // "ab" matches at 0, 6 and 12; the place (6) is kept.
    expect(result.currentIndex, 1);
    result = await _find(tester, controller, 'abc');
    expect(result.matchCount, 1);
    expect(result.currentIndex, 0);
  });

  testWidgets('an empty query clears the find', (tester) async {
    await _pump(tester, '<p>alpha</p>', controller);
    var notified = 0;
    controller.addListener(() => notified++);
    await _find(tester, controller, 'alp');
    expect(notified, 1);
    final cleared = await _find(tester, controller, '');
    expect(cleared, HtmlFindResult.none);
    expect(controller.findResult, HtmlFindResult.none);
    expect(controller.debugHighlightRects.matches, isEmpty);
    expect(notified, 2);
    controller.clearFind();
    expect(notified, 2);
  });

  testWidgets('keeps at most 10,000 matches', (tester) async {
    final html = [
      for (var i = 0; i < 120; i++) '<p>${List.filled(100, 'x').join(' ')}</p>',
    ].join();
    await _pump(tester, html, controller);
    final result = await _find(tester, controller, 'x');
    expect(result.matchCount, 10000);
    expect(result.isTruncated, isTrue);
  });

  testWidgets('a rebuild across a breakpoint runs the find again', (
    tester,
  ) async {
    const html =
        '<style>@media (max-width: 500px) { .wide { display: none } }</style>'
        '<p>keep one</p><p class="wide">keep two</p><p class="wide">keep three'
        '</p>';
    await _pump(tester, html, controller, width: 700);
    var result = await _find(tester, controller, 'keep');
    expect(result.matchCount, 3);
    await controller.findNext();
    await controller.findNext();
    expect(controller.findResult.currentIndex, 2);
    var notified = 0;
    controller.addListener(() => notified++);
    await _pump(tester, html, controller, width: 400);
    await tester.pump();
    result = controller.findResult;
    expect(result.matchCount, 1);
    expect(result.currentIndex, 0);
    expect(notified, 1);
    expect(controller.debugHighlightRects.matches, hasLength(1));
  });

  testWidgets('a new message clears the find', (tester) async {
    await _pump(tester, '<p>alpha</p>', controller);
    await _find(tester, controller, 'alpha');
    var notified = 0;
    controller.addListener(() => notified++);
    await _pump(tester, '<p>alpha beta</p>', controller);
    await tester.pump();
    expect(controller.findResult, HtmlFindResult.none);
    expect(notified, 1);
    expect(controller.debugHighlightRects.matches, isEmpty);
  });

  test('results and styles have value equality', () {
    const a = HtmlFindResult(query: 'x', matchCount: 2, currentIndex: 1);
    const b = HtmlFindResult(query: 'x', matchCount: 2, currentIndex: 1);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(const HtmlFindResult(query: 'x', matchCount: 2)));
    expect(HtmlFindResult.none.hasMatches, isFalse);
    expect(HtmlFindResult.none.currentIndex, -1);
    expect(a.toString(), contains('2/2'));
    expect(
      const HtmlFindHighlightStyle(),
      const HtmlFindHighlightStyle(
        matchColor: Color(0xFFFFFF00),
        currentMatchColor: Color(0xFFFF9632),
      ),
    );
    expect(
      const HtmlFindHighlightStyle(),
      isNot(const HtmlFindHighlightStyle(matchColor: Color(0xFF00FF00))),
    );
  });

  testWidgets('a detached controller does nothing', (tester) async {
    final detached = HtmlEmailController();
    addTearDown(detached.dispose);
    expect(detached.isAttached, isFalse);
    expect(await detached.find('x'), HtmlFindResult.none);
    expect(await detached.findNext(), HtmlFindResult.none);
    expect(await detached.findPrevious(), HtmlFindResult.none);
    expect(await detached.scrollToFragment('x'), isFalse);
    expect(detached.selectAll(), isFalse);
    expect(await detached.copySelection(), isFalse);
    expect(detached.selectedText, isNull);
    expect(detached.loadRemoteImages(), isFalse);
    expect(detached.retryFailedImages(), 0);
    expect(detached.plainText, '');
    expect(await detached.captureImages(), isEmpty);
    expect(detached.contentSize.value, Size.zero);
  });

  testWidgets('attaching and detaching follow the view', (tester) async {
    await _pump(tester, '<p>alpha</p>', controller);
    expect(controller.isAttached, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(controller.isAttached, isFalse);
  });

  testWidgets('attaching a controller does not rebuild the message', (
    tester,
  ) async {
    Widget view(HtmlEmailController? controller) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: HtmlEmailView(html: '<p>alpha</p>', controller: controller),
        ),
      ),
    );
    await tester.pumpWidget(view(null));
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText).first,
    );
    await tester.pumpWidget(view(controller));
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(
      tester.renderObject<RenderParagraph>(find.byType(RichText).first),
      same(paragraph),
    );
    expect((await _find(tester, controller, 'alpha')).matchCount, 1);
    await tester.pumpWidget(view(null));
    expect(controller.isAttached, isFalse);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('find sees a quote expanded again after a collapse', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p>Hi there needle</p><div class="gmail_quote"><div>On Mon, A '
      'wrote:</div><blockquote class="gmail_quote"><p>old needle text</p>'
      '</blockquote></div>',
      controller,
      config: const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
    );
    expect((await _find(tester, controller, 'needle')).matchCount, 1);
    controller.quotedText.expandAll();
    await tester.pump();
    await tester.pump();
    expect(controller.findResult.matchCount, 2);
    controller.quotedText.collapseAll();
    await tester.pump();
    await tester.pump();
    expect((await _find(tester, controller, 'needle')).matchCount, 1);
    controller.clearFind();
    controller.quotedText.expandAll();
    await tester.pump();
    await tester.pump();
    expect((await _find(tester, controller, 'needle')).matchCount, 2);
    // An active find follows the next collapse and expansion by itself.
    controller.quotedText.collapseAll();
    await tester.pump();
    await tester.pump();
    expect(controller.findResult.matchCount, 1);
    controller.quotedText.expandAll();
    await tester.pump();
    await tester.pump();
    expect(controller.findResult.matchCount, 2);
  });

  testWidgets('moving the view with a GlobalKey keeps the find', (
    tester,
  ) async {
    final key = GlobalKey();
    Widget view({required bool scrolled}) {
      final email = HtmlEmailView(
        key: key,
        html: '<p>alpha beta alpha</p>',
        controller: controller,
      );
      return MaterialApp(
        home: Scaffold(
          body: scrolled
              ? SingleChildScrollView(child: email)
              : Column(children: [email]),
        ),
      );
    }

    await tester.pumpWidget(view(scrolled: true));
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    expect((await _find(tester, controller, 'alpha')).matchCount, 2);
    await controller.findNext();
    await tester.pump();
    var notified = 0;
    controller.addListener(() => notified++);
    await tester.pumpWidget(view(scrolled: false));
    await tester.pump();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(controller.isAttached, isTrue);
    expect(
      controller.findResult,
      const HtmlFindResult(query: 'alpha', matchCount: 2, currentIndex: 1),
    );
    expect(controller.debugHighlightRects.matches, hasLength(2));
    expect(notified, 0);

    // Another view taking the controller clears the find.
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView(html: '<p>gamma</p>', controller: controller),
      ),
    );
    await tester.pump();
    expect(controller.findResult, HtmlFindResult.none);
    expect(controller.debugHighlightRects.matches, isEmpty);
    expect(notified, 1);
  });

  testWidgets('a controller on two views is an error', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            HtmlEmailView(html: '<p>a</p>', controller: controller),
            HtmlEmailView(html: '<p>b</p>', controller: controller),
          ],
        ),
      ),
    );
    final error = tester.takeException();
    expect(error, isA<FlutterError>());
    expect('$error', contains('two HtmlEmailViews'));
  });

  testWidgets('find before the first layout completes after it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: HtmlEmailView(
            html: '<p>one two one</p>',
            controller: controller,
          ),
        ),
      ),
      phase: EnginePhase.build,
    );
    HtmlFindResult? first;
    HtmlFindResult? second;
    controller.find('two').then((result) => first = result);
    controller.find('one').then((result) => second = result);
    await tester.pump();
    await tester.pump();
    expect(second?.matchCount, 2);
    // The older call completes with the newest result.
    expect(first, second);
  });
}

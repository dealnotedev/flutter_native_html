// Cross-lane contracts of wave 4, stage 2: the controller, quoted text and
// plain-text bodies, and asynchronous preparation working together.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/block_overflow_scroll.dart';
import 'package:flutter_test/flutter_test.dart';

const _quote =
    '<div class="gmail_quote"><div class="gmail_attr">On Mon, 3 Mar 2025 at '
    '10:00, Ann &lt;ann@example.com&gt; wrote:</div><blockquote '
    'class="gmail_quote">Lunch on Friday?</blockquote></div>';

const _reply = '<div>Thanks, see you then.</div>$_quote';

const _folding = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());

Widget _app(Widget view) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: SingleChildScrollView(child: view)),
    ),
  ),
);

Future<HtmlFindResult> _find(
  WidgetTester tester,
  HtmlEmailController controller,
  String query,
) async {
  final result = controller.find(query);
  await tester.pump();
  return result;
}

String _filler(int lines) =>
    [for (var i = 0; i < lines; i++) '<p>filler line $i</p>'].join();

/// [sliver] in a 600px-high scroll view driven by [scroll].
Widget _thread(Widget sliver, ScrollController scroll) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 600,
        child: CustomScrollView(controller: scroll, slivers: [sliver]),
      ),
    ),
  ),
);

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
    // Revealing a chunk takes a few frames.
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    return;
  }
  throw StateError('no $text');
}

void main() {
  late HtmlEmailController controller;

  setUp(() => controller = HtmlEmailController());
  tearDown(() => controller.dispose());

  group('the controller and quoted text', () {
    testWidgets('the controller\'s quoted-text controller drives the folds', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          HtmlEmailView(html: _reply, config: _folding, controller: controller),
        ),
      );
      await tester.pump();
      final quotes = controller.quotedText;
      expect(quotes.sections, hasLength(1));
      expect(quotes.hasCollapsedSections, isTrue);
      expect((await _find(tester, controller, 'Friday')).matchCount, 0);

      quotes.expandAll();
      await tester.pump();
      await tester.pump();
      expect(quotes.isExpanded(quotes.sections.single), isTrue);
      expect((await _find(tester, controller, 'Friday')).matchCount, 1);
    });

    testWidgets('a view\'s quotedTextController takes precedence', (
      tester,
    ) async {
      final own = HtmlQuotedTextController();
      addTearDown(own.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _reply,
            config: _folding,
            controller: controller,
            quotedTextController: own,
          ),
        ),
      );
      await tester.pump();
      expect(own.sections, hasLength(1));
      expect(controller.quotedText.sections, isEmpty);

      // Dropping the view's own controller hands the sections to the
      // controller's, without a message build.
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(
        _app(
          HtmlEmailView(html: _reply, config: _folding, controller: controller),
        ),
      );
      await tester.pump();
      expect(controller.quotedText.sections, hasLength(1));
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
    });

    testWidgets('finds skip the toggle\'s label', (tester) async {
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: _reply,
            config: HtmlRenderConfig(
              quotedText: HtmlQuotedTextConfig(
                toggleBuilder: (context, info) => GestureDetector(
                  onTap: info.onToggle,
                  child: const Text('Show trimmed content'),
                ),
              ),
            ),
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Show trimmed content'), findsOneWidget);
      expect((await _find(tester, controller, 'trimmed')).matchCount, 0);
      expect((await _find(tester, controller, 'Thanks')).matchCount, 1);
    });
  });

  group('the controller and plain-text bodies', () {
    testWidgets('find, plain text and a new message', (tester) async {
      const first = 'Hello Ann,\n\nthe report is attached.\n\nBob';
      await tester.pumpWidget(
        _app(HtmlEmailView.plainText(first, controller: controller)),
      );
      await tester.pump();
      expect(controller.isAttached, isTrue);
      expect(controller.plainText, first);
      final result = await _find(tester, controller, 'report');
      expect(result.matchCount, 1);

      var notified = 0;
      controller.addListener(() => notified++);
      const second = 'Another message without the word.';
      await tester.pumpWidget(
        _app(HtmlEmailView.plainText(second, controller: controller)),
      );
      await tester.pump();
      expect(controller.findResult, HtmlFindResult.none);
      expect(controller.plainText, second);
      expect(notified, greaterThan(0));

      // A new format is a new message too.
      notified = 0;
      await tester.pumpWidget(
        _app(
          HtmlEmailView.plainText(
            second,
            format: HtmlPlainTextFormat.flowed,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(notified, greaterThan(0));
    });

    testWidgets('a quoted plain-text reply folds through the controller', (
      tester,
    ) async {
      const text =
          'Sounds good.\n\nOn Mon, Ann <ann@example.com> wrote:\n'
          '> Lunch on Friday?\n';
      await tester.pumpWidget(
        _app(
          HtmlEmailView.plainText(
            text,
            config: _folding,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(controller.quotedText.sections, isNotEmpty);
      expect((await _find(tester, controller, 'Friday')).matchCount, 0);
      controller.quotedText.expandAll();
      await tester.pump();
      await tester.pump();
      expect((await _find(tester, controller, 'Friday')).matchCount, 1);
    });
  });

  group('links into a sliver message', () {
    late ScrollController scroll;
    setUp(() => scroll = ScrollController());
    tearDown(() => scroll.dispose());

    const html =
        '<p><a href="#s2">Go to section two</a></p>'
        '<p><a href="#top">Back to the top</a></p>';

    testWidgets('scroll there without a host handler', (tester) async {
      await tester.pumpWidget(
        _thread(
          SliverHtmlEmail(
            html:
                '$html${_filler(60)}<h2 id="s2">Section two</h2>'
                '<p><a href="#top">Up again</a></p>${_filler(60)}',
          ),
          scroll,
        ),
      );
      await tester.pump();
      await _tapText(tester, 'Go to section two');
      expect(scroll.offset, greaterThan(0));
      // The chunk that builds the heading starts at the top of the
      // viewport, with the heading's collapsed top margin (0.83em).
      expect(
        _paragraphRect(tester, 'Section two').top,
        moreOrLessEquals(0.83 * 21, epsilon: 0.5),
      );

      await _tapText(tester, 'Up again');
      expect(scroll.offset, 0);
    });

    testWidgets('scroll instead of reaching onTap, unless opted out', (
      tester,
    ) async {
      final tapped = <HtmlLinkInfo>[];
      Future<void> show({required bool follow}) async {
        await tester.pumpWidget(
          _thread(
            SliverHtmlEmail(
              html: '$html${_filler(60)}<h2 id="s2">Section two</h2>',
              config: HtmlRenderConfig(
                links: HtmlLinkCallbacks(onTap: tapped.add),
                followFragmentLinks: follow,
              ),
            ),
            scroll,
          ),
        );
        await tester.pump();
      }

      await show(follow: true);
      await _tapText(tester, 'Go to section two');
      expect(tapped, isEmpty);
      expect(scroll.offset, greaterThan(0));

      scroll.jumpTo(0);
      await show(follow: false);
      await tester.pump();
      await _tapText(tester, 'Go to section two');
      expect(tapped.single.fragment, 's2');
      expect(scroll.offset, 0);
    });
  });

  group('text/plain bodies prepared ahead', () {
    const text =
        'Sounds good.\n\nOn Mon, Ann <ann@example.com> wrote:\n'
        '> Lunch on Friday?\n';

    testWidgets('SliverHtmlEmail.prepared renders a plain-text body', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final prepared = PreparedHtmlEmail.fromParsed(parsePlainTextEmail(text));
      await tester.pumpWidget(
        _thread(SliverHtmlEmail.prepared(prepared: prepared), scroll),
      );
      await tester.pump();
      expect(_paragraphRect(tester, 'Sounds good.').top, 0);
      expect(_paragraphRect(tester, 'Lunch on Friday?').height, greaterThan(0));
    });

    testWidgets('HtmlEmailView.prepared folds a plain-text quote', (
      tester,
    ) async {
      final prepared = PreparedHtmlEmail.fromParsed(parsePlainTextEmail(text));
      await tester.pumpWidget(
        _app(
          HtmlEmailView.prepared(
            prepared: prepared,
            config: _folding,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(controller.quotedText.sections, isNotEmpty);
      expect(find.byType(HtmlQuoteToggle), findsOneWidget);
      expect((await _find(tester, controller, 'Sounds')).matchCount, 1);
      expect((await _find(tester, controller, 'Friday')).matchCount, 0);
    });

    testWidgets('a new prepared message or future resets the controller', (
      tester,
    ) async {
      final first = PreparedHtmlEmail.fromParsed(
        parsePlainTextEmail('Hello there'),
      );
      await tester.pumpWidget(
        _app(HtmlEmailView.prepared(prepared: first, controller: controller)),
      );
      await tester.pump();
      expect((await _find(tester, controller, 'there')).matchCount, 1);

      final second = PreparedHtmlEmail.fromParsed(
        parsePlainTextEmail('Hello there again'),
      );
      await tester.pumpWidget(
        _app(HtmlEmailView.prepared(prepared: second, controller: controller)),
      );
      await tester.pump();
      expect(controller.findResult, HtmlFindResult.none);
      expect((await _find(tester, controller, 'again')).matchCount, 1);

      await tester.pumpWidget(
        _app(
          HtmlEmailView.future(
            future: SynchronousFuture(first),
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      expect(controller.findResult, HtmlFindResult.none);
      expect((await _find(tester, controller, 'there')).matchCount, 1);
    });
  });

  testWidgets('a sliver message under scrollableBlocks scrolls a wide <pre> '
      'alone', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final line = [for (var i = 0; i < 400; i++) 'word$i'].join(' ');
    await tester.pumpWidget(
      _thread(
        SliverHtmlEmail(
          html: '<p>Before the code.</p><pre>$line</pre><p>After it.</p>',
          config: const HtmlRenderConfig(
            overflow: HtmlOverflowStrategy.scrollableBlocks,
          ),
        ),
        scroll,
      ),
    );
    await tester.pump();
    await tester.pump();
    final scrollers = [
      for (final viewport in tester.renderObjectList<RenderBlockScrollViewport>(
        find.descendant(
          of: find.byType(SliverHtmlEmail),
          matching: find.byType(HtmlBlockScroller),
        ),
      ))
        if (viewport.overflows && viewport.offset is ScrollPosition)
          viewport.offset as ScrollPosition,
    ];
    expect(scrollers, hasLength(1));
    expect(scrollers.single.maxScrollExtent, greaterThan(1000));
    expect(_paragraphRect(tester, 'Before').width, 400);
  });

  testWidgets('a find waits for a pending future after a rejected message', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        HtmlEmailView(
          html: '<p>${'x' * 200}</p>',
          config: const HtmlRenderConfig(maxHtmlCharacters: 100),
          controller: controller,
        ),
      ),
    );
    await tester.pump();

    final completer = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(
      _app(
        HtmlEmailView.future(future: completer.future, controller: controller),
      ),
    );
    final pending = controller.find('report');
    await tester.pump();
    completer.complete(
      PreparedHtmlEmail.fromParsed(
        HtmlEmailParser.fromConfig(
          const HtmlRenderConfig(),
        ).parse('<p>The report is attached.</p>'),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect((await pending).matchCount, 1);
    expect(controller.plainText, contains('The report is attached.'));
  });
}

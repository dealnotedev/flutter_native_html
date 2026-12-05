import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/plain_text/plain_text_document.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

Widget _app(Widget view, {double width = 400}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(child: view),
      ),
    ),
  ),
);

Future<void> _show(
  WidgetTester tester,
  String text, {
  HtmlPlainTextFormat format = HtmlPlainTextFormat.fixed,
  bool delSp = false,
  HtmlPlainTextStyle style = const HtmlPlainTextStyle(),
  HtmlRenderConfig config = const HtmlRenderConfig(),
  double width = 400,
  Key? key,
}) async {
  await tester.pumpWidget(
    _app(
      HtmlEmailView.plainText(
        text,
        key: key,
        format: format,
        delSp: delSp,
        style: style,
        config: config,
      ),
      width: width,
    ),
  );
  await tester.pump();
}

List<RenderParagraph> _paragraphs(WidgetTester tester) => {
  for (final object in tester.allRenderObjects)
    if (object is RenderParagraph) object,
}.toList();

List<String> _texts(WidgetTester tester) => [
  for (final paragraph in _paragraphs(tester)) paragraph.text.toPlainText(),
];

RenderParagraph _paragraph(WidgetTester tester, String text) => _paragraphs(
  tester,
).firstWhere((paragraph) => paragraph.text.toPlainText().contains(text));

/// The bars of the quote levels, outermost first.
List<BorderSide> _bars(WidgetTester tester) => [
  for (final box in tester.widgetList<DecoratedBox>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(DecoratedBox),
    ),
  ))
    if ((box.decoration as BoxDecoration).border case final Border border)
      border.left.width > 0 ? border.left : border.right,
];

Future<String?> _copyAll(WidgetTester tester) async {
  String? clipboard;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = (call.arguments as Map)['text'] as String;
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  tester
      .state<SelectableRegionState>(find.byType(SelectableRegion))
      .selectAll(SelectionChangedCause.keyboard);
  await tester.pump();
  Actions.invoke(
    tester.element(find.byType(RichText).first),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return clipboard;
}

/// How many lines [paragraph] is laid out on.
int _lineCount(RenderParagraph paragraph) =>
    (paragraph.size.height /
            paragraph.getFullHeightForCaret(const TextPosition(offset: 0)))
        .round();

/// Taps the character at [index] of the paragraph holding [text].
Future<void> _tapCharacter(WidgetTester tester, String text, int index) async {
  final paragraph = _paragraph(tester, text);
  final offset = paragraph.getOffsetForCaret(
    TextPosition(offset: index),
    Rect.zero,
  );
  final height = paragraph.getFullHeightForCaret(TextPosition(offset: index));
  await tester.tapAt(paragraph.localToGlobal(offset + Offset(3, height / 2)));
  await tester.pump(const Duration(milliseconds: 500));
}

/// Links `TICKET-<digits>` to the example tracker.
class _TicketDetector extends HtmlLinkDetector {
  const _TicketDetector();

  @override
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) sync* {
    for (final match in RegExp(r'TICKET-\d+').allMatches(text)) {
      yield HtmlDetectedLink(
        start: match.start,
        end: match.end,
        url: 'https://tickets.example.com/${match.group(0)}',
      );
    }
  }
}

/// Counts the quote levels it builds and renders them by default.
class _QuoteHandler extends HtmlElementHandler {
  _QuoteHandler();

  int calls = 0;

  @override
  Set<String> get tags => const {'blockquote'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    calls++;
    return context.buildDefault(element);
  }
}

const _message =
    'Hi Ann,\n'
    '\n'
    'Sounds good.\n'
    '\n'
    'On Mon, 3 Mar 2025, Ann wrote:\n'
    '> Lunch on Friday?\n'
    '>> Are you free this week?\n'
    '> Let me know.\n'
    '\n'
    '-- \n'
    'Bob\n'
    'Example Inc.';

void main() {
  group('blank lines', () {
    double top(WidgetTester tester, String text) =>
        _paragraph(tester, text).localToGlobal(Offset.zero).dy;

    testWidgets('a blank line at a chunk boundary is one line tall', (
      tester,
    ) async {
      await _show(
        tester,
        'Thanks!\n\nOn Mon, Ann wrote:\n> Lunch?\n\n-- \nBob',
      );
      // 14px lines: Thanks!, a blank line, the attribution, the quote, a
      // blank line, the signature.
      expect(top(tester, 'On Mon'), 28);
      expect(top(tester, 'Lunch?'), 42);
      expect(top(tester, '-- '), 70);
      await _show(tester, 'first\n\n> quoted');
      expect(top(tester, 'quoted'), 28);
      // Within one chunk too: three lines.
      await _show(tester, 'first\n\nsecond');
      expect(tester.getSize(find.byType(HtmlEmailView)).height, 42);
    });

    testWidgets('a right-to-left quote has its toggle on the right', (
      tester,
    ) async {
      for (final text in [
        'תודה רבה!\n\n> ציטוט עברי',
        'תודה רבה!\n\nביום ב׳, ענת כתבה:\n> ציטוט עברי',
      ]) {
        await _show(
          tester,
          text,
          config: const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
        );
        final view = tester.getRect(find.byType(HtmlEmailView));
        final pill = tester.getRect(
          find.descendant(
            of: find.byType(HtmlQuoteToggle),
            matching: find.byType(CustomPaint),
          ),
        );
        expect(pill.right, closeTo(view.right, 0.5), reason: text);
      }
      // A left-to-right quote keeps it on the left.
      await _show(
        tester,
        'Thanks!\n\n> quoted',
        config: const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
      );
      final pill = tester.getRect(
        find.descendant(
          of: find.byType(HtmlQuoteToggle),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(pill.left, closeTo(0, 0.5));
    });

    testWidgets('a <br> ending a pre-wrap block starts no line', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const HtmlEmailView(
            html:
                '<div style="white-space:pre-wrap"><div>a</div><div><br></div>'
                '<div>b</div><div>c<br></div><div>d</div></div>',
          ),
        ),
      );
      await tester.pump();
      // Chrome: b one blank line below a; d right below c.
      expect(top(tester, 'b'), 28);
      expect(top(tester, 'd') - top(tester, 'c'), 14);
    });

    testWidgets('a trimmed final break measures as it lays out', (
      tester,
    ) async {
      // A parent that measures first (a table, a float's neighbour) sees
      // the trimmed height before the paragraph is ever laid out.
      debugCheckIntrinsicSizes = true;
      try {
        await tester.pumpWidget(
          _app(
            const HtmlEmailView(
              html:
                  '<table cellpadding=0 cellspacing=0><tr>'
                  '<td style="white-space:pre-wrap">a<br></td><td>b</td>'
                  '</tr></table><div>c</div>',
            ),
            width: 200,
          ),
        );
        await tester.pump();
      } finally {
        debugCheckIntrinsicSizes = false;
      }
      expect(tester.takeException(), isNull);
      expect(top(tester, 'c') - top(tester, 'a'), 14);
      // Chrome: the block is one line tall beside a float shorter or
      // taller than that line; the empty line after a break in larger
      // text is as tall as that text's lines.
      for (final (html, height) in [
        (
          '<div style="float:left;width:50px;height:5px"></div>'
              '<div style="white-space:pre-wrap">a<br></div><div>XX</div>',
          14.0,
        ),
        (
          '<div style="float:left;width:50px;height:30px"></div>'
              '<div style="white-space:pre-wrap">a<br></div><div>XX</div>',
          14.0,
        ),
        (
          '<div style="white-space:pre-wrap;font-size:20px;line-height:1.5">'
              'a<br><span style="font-size:30px">b<br></span></div>'
              '<div>XX</div>',
          75.0,
        ),
      ]) {
        await tester.pumpWidget(_app(HtmlEmailView(html: html), width: 200));
        await tester.pump();
        expect(top(tester, 'XX'), height, reason: html);
        for (final trim in tester.renderObjectList<RenderBox>(
          find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == 'FinalLineBreakTrim',
          ),
        )) {
          expect(
            trim.getDryLayout(trim.constraints).height,
            trim.size.height,
            reason: html,
          );
          expect(
            trim.getMaxIntrinsicHeight(trim.size.width),
            trim.size.height,
            reason: html,
          );
        }
      }
    });

    testWidgets('trailing blank lines copy as the decoded text', (
      tester,
    ) async {
      await _show(tester, 'a\nb\n\n\n');
      expect(await _copyAll(tester), 'a\nb\n\n');
      await _show(tester, '\n\na');
      expect(await _copyAll(tester), '\n\na');
    });

    testWidgets('a blank line after a paragraph of several lines copies', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const HtmlEmailView(
            html: '<div>a<br><br>b</div><div><br></div><div>c</div>',
          ),
        ),
      );
      await tester.pump();
      expect(await _copyAll(tester), 'a\n\nb\n\nc');
    });
  });

  group('copy', () {
    testWidgets('a select-all copy is the decoded text', (tester) async {
      await _show(tester, _message);
      // The text without quote markers; blank lines kept.
      expect(
        await _copyAll(tester),
        'Hi Ann,\n\nSounds good.\n\nOn Mon, 3 Mar 2025, Ann wrote:\n'
        'Lunch on Friday?\nAre you free this week?\nLet me know.\n\n-- \n'
        'Bob\nExample Inc.',
      );
    });

    testWidgets('a flowed paragraph wraps as one and copies without soft '
        'breaks', (tester) async {
      const flowed =
          'This paragraph was written as one long line and sent \n'
          'with soft line breaks so that it reflows to the width \n'
          'of the window it is shown in.\n'
          'Second paragraph.';
      await _show(
        tester,
        flowed,
        format: HtmlPlainTextFormat.flowed,
        width: 300,
      );
      const joined =
          'This paragraph was written as one long line and sent with soft '
          'line breaks so that it reflows to the width of the window it is '
          'shown in.';
      expect(_texts(tester), ['$joined\nSecond paragraph.']);
      final paragraph = _paragraph(tester, 'This paragraph');
      // One paragraph wrapped to the 300px width over many lines.
      expect(paragraph.size.width, lessThanOrEqualTo(300));
      expect(paragraph.size.height, greaterThan(14 * 1.0 * 6));
      expect(await _copyAll(tester), '$joined\nSecond paragraph.');
    });

    testWidgets('every line stays a line: chunks of 64, blank lines '
        'between them', (tester) async {
      final lines = [
        for (var i = 0; i < 150; i++) i % 50 == 20 ? '' : 'line $i',
      ];
      await _show(tester, lines.join('\n'));
      expect(await _copyAll(tester), lines.join('\n'));
    });
  });

  group('quote levels', () {
    testWidgets('each level has its bar colour and width, cycling after '
        'five levels', (tester) async {
      await _show(
        tester,
        '> one\n>> two\n>>> three\n>>>> four\n>>>>> five\n'
        '>>>>>> six',
      );
      final bars = _bars(tester);
      expect(bars, hasLength(6));
      for (var i = 0; i < 6; i++) {
        expect(
          bars[i].color,
          HtmlPlainTextStyle.defaultQuoteBarColors[i % 5],
          reason: 'level ${i + 1}',
        );
        expect(bars[i].width, 2);
      }
      // Each level is indented by its bar and 8px.
      final one = _paragraph(tester, 'one');
      final two = _paragraph(tester, 'two');
      expect(
        two.localToGlobal(Offset.zero).dx - one.localToGlobal(Offset.zero).dx,
        10,
      );
    });

    testWidgets('a custom width, indent and palette', (tester) async {
      await _show(
        tester,
        '> one',
        style: const HtmlPlainTextStyle(
          quoteBarWidth: 4,
          quoteIndent: 12,
          quoteBarColors: [Color(0xff123456)],
        ),
      );
      expect(
        _bars(tester).single,
        const BorderSide(color: Color(0xff123456), width: 4),
      );
      expect(_paragraph(tester, 'one').localToGlobal(Offset.zero).dx, 16);
    });

    testWidgets('a right-to-left quote has its bar on the right', (
      tester,
    ) async {
      await _show(tester, 'Reply\n> שלום עולם\n> > ציטוט');
      final boxes = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(HtmlEmailView),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => (box.decoration as BoxDecoration).border! as Border)
          .toList();
      expect(boxes, hasLength(2));
      for (final border in boxes) {
        expect(border.left.width, 0);
        expect(border.right.width, 2);
      }
      final quote = _paragraph(tester, 'שלום');
      final right = quote.localToGlobal(Offset(quote.size.width, 0)).dx;
      // Right-aligned text inside the 2px bar and 8px indent.
      expect(right, closeTo(400 - 10, 0.5));
    });
  });

  group('presentation', () {
    testWidgets('monospace uses monospaceFontFamily', (tester) async {
      await _show(
        tester,
        'Hello',
        style: const HtmlPlainTextStyle(
          monospace: true,
          monospaceFontFamily: 'Example "Mono"; }',
        ),
      );
      final style = _paragraph(tester, 'Hello').text.style!;
      expect(style.fontFamily, 'Example "Mono"; }');
      await _show(
        tester,
        'Hello',
        key: const ValueKey('generic'),
        style: const HtmlPlainTextStyle(monospace: true),
      );
      expect(_paragraph(tester, 'Hello').text.style!.fontFamily, 'monospace');
    });

    testWidgets('softWrap false keeps a long line on one line', (tester) async {
      final long = List.filled(40, 'word').join(' ');
      await _show(
        tester,
        long,
        width: 200,
        style: const HtmlPlainTextStyle(softWrap: false),
      );
      final paragraph = _paragraph(tester, 'word');
      expect(_lineCount(paragraph), 1);
      await _show(tester, long, key: const ValueKey('wrapped'), width: 200);
      expect(_lineCount(_paragraph(tester, 'word')), greaterThan(1));
    });

    testWidgets('long URLs wrap instead of widening the message', (
      tester,
    ) async {
      final url = 'https://example.com/${'a' * 120}';
      await _show(tester, url, width: 200);
      expect(_paragraph(tester, 'example').size.width, lessThanOrEqualTo(200));
    });

    testWidgets('tab stops are every eight columns', (tester) async {
      await _show(tester, 'a\tb\nabcdefgh|');
      final paragraph = _paragraph(tester, 'a');
      final text = paragraph.text.toPlainText();
      double x(int index) => paragraph
          .getOffsetForCaret(TextPosition(offset: index), Rect.zero)
          .dx;
      // Chrome: the "b" after the tab sits where the ninth column starts.
      expect(x(text.indexOf('b')), closeTo(x(text.indexOf('|')), 0.5));
    });

    testWidgets('the signature sits under the configured opacity', (
      tester,
    ) async {
      await _show(tester, _message);
      final opacity = tester.widget<Opacity>(
        find.ancestor(
          of: find.textContaining('Example Inc.', findRichText: true),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.6);
      expect(
        find.ancestor(
          of: find.text('Sounds good.', findRichText: true),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
    });

    testWidgets('markup-like text is shown literally', (tester) async {
      const text =
          '<b>x</b>\n<img src=x onerror=alert(1)>\n'
          '</div><style>*{color:red}</style>\n&amp; &lt;';
      await _show(tester, text);
      expect(_texts(tester), [text]);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('custom handlers apply to quote levels', (tester) async {
      final handler = _QuoteHandler();
      await _show(
        tester,
        'Reply\n> quoted\n>> deeper',
        config: HtmlRenderConfig(handlers: [handler]),
      );
      expect(handler.calls, 2);
      expect(_texts(tester), ['Reply', 'quoted', 'deeper']);
    });
  });

  group('links', () {
    testWidgets('URLs, addresses and bare domains are auto-links', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      const text = 'https://example.com/a\nbob@example.com\nexample.org';
      await _show(
        tester,
        text,
        config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
      );
      await _tapCharacter(tester, 'https://', 2);
      await _tapCharacter(tester, 'https://', text.indexOf('bob') + 1);
      await _tapCharacter(tester, 'https://', text.indexOf('example.org') + 1);
      expect(
        [for (final link in taps) link.url],
        [
          'https://example.com/a',
          'mailto:bob@example.com',
          // The default detector links a bare domain over https.
          'https://example.org',
        ],
      );
      expect(taps.every((link) => link.isAutoDetected), isTrue);
    });

    testWidgets('a link in angle brackets links without the brackets', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await _show(
        tester,
        'See <https://example.com/a>.',
        config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
      );
      await _tapCharacter(tester, 'See', 'See <h'.length);
      expect(taps.single.url, 'https://example.com/a');
    });

    testWidgets('a custom link detector is used', (tester) async {
      final taps = <HtmlLinkInfo>[];
      await _show(
        tester,
        'Fixed in TICKET-42.',
        config: HtmlRenderConfig(
          linkDetector: const _TicketDetector(),
          links: HtmlLinkCallbacks(onTap: taps.add),
        ),
      );
      await _tapCharacter(tester, 'Fixed', 'Fixed in TI'.length);
      expect(taps.single.url, 'https://tickets.example.com/TICKET-42');
      expect(taps.single.isAutoDetected, isTrue);
    });
  });

  group('folding', () {
    const folded = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());

    testWidgets('a trailing quote folds behind a toggle', (tester) async {
      await _show(
        tester,
        'Thanks!\n\nOn Mon, 3 Mar 2025, Ann wrote:\n> Lunch?\n> Friday.\n\n',
        config: folded,
      );
      expect(find.byType(HtmlQuoteToggle), findsOneWidget);
      // The reply and its blank line, the fold, then the body's last
      // (blank) line.
      expect(_texts(tester), ['Thanks!', '\n', '\n']);
      await tester.tap(find.byType(HtmlQuoteToggle));
      await tester.pump();
      await tester.pump();
      expect(_texts(tester), contains('Lunch?\nFriday.'));
      expect(_texts(tester), contains('On Mon, 3 Mar 2025, Ann wrote:'));
    });

    testWidgets('top-quoted and bottom-posted replies do not fold', (
      tester,
    ) async {
      await _show(tester, '> Lunch?\n\nYes, Friday.', config: folded);
      expect(find.byType(HtmlQuoteToggle), findsNothing);
      await _show(
        tester,
        'On Mon, Ann wrote:\n> Lunch?\n\nYes.\n\n> Friday?\n\nSure.',
        key: const ValueKey('interleaved'),
        config: folded,
      );
      expect(find.byType(HtmlQuoteToggle), findsNothing);
      await _show(
        tester,
        '> Lunch?',
        key: const ValueKey('quote only'),
        config: folded,
      );
      expect(find.byType(HtmlQuoteToggle), findsNothing);
    });

    testWidgets('a signature folds only with collapseSignatures', (
      tester,
    ) async {
      const text = 'Thanks!\n-- \nBob\nExample Inc.';
      await _show(tester, text, config: folded);
      expect(find.byType(HtmlQuoteToggle), findsNothing);
      final infos = <HtmlQuoteToggleInfo>[];
      await _show(
        tester,
        text,
        key: const ValueKey('signatures'),
        config: HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(
            collapseSignatures: true,
            toggleBuilder: (context, info) {
              infos.add(info);
              return HtmlQuoteToggle(info);
            },
          ),
        ),
      );
      expect(find.byType(HtmlQuoteToggle), findsOneWidget);
      expect(_texts(tester), ['Thanks!']);
      expect(infos.last.section, isA<HtmlSignatureSection>());
    });

    testWidgets('separators fold the reply history to the end', (tester) async {
      await _show(
        tester,
        'See below.\n\n-----Original Message-----\nFrom: Ann\nSent: Monday\n'
        'Subject: Lunch\n\nLunch?',
        config: folded,
      );
      expect(find.byType(HtmlQuoteToggle), findsOneWidget);
      expect(_texts(tester), ['See below.', '\n']);
    });

    testWidgets('HtmlEmailView.document of parsePlainTextEmail folds the '
        'same', (tester) async {
      final document = parsePlainTextEmail(
        'Thanks!\n\nOn Mon, Ann wrote:\n> Lunch?',
      );
      expect(document, isA<PlainTextParsedEmail>());
      expect(document.colorScheme, 'light dark');
      await tester.pumpWidget(
        _app(HtmlEmailView.document(document: document, config: folded)),
      );
      await tester.pump();
      expect(find.byType(HtmlQuoteToggle), findsOneWidget);
      expect(_texts(tester), ['Thanks!', '\n']);
    });
  });

  group('lifecycle', () {
    testWidgets('a parent rebuild with equal arguments converts and builds '
        'nothing again', (tester) async {
      await _show(tester, _message, style: const HtmlPlainTextStyle());
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await _show(
        tester,
        // An equal, not identical, text and style.
        String.fromCharCodes(_message.codeUnits),
        style: HtmlPlainTextStyle(
          quoteBarColors: List.of(HtmlPlainTextStyle.defaultQuoteBarColors),
        ),
      );
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      await _show(tester, '$_message!');
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
    });

    testWidgets('one view switches between HTML and plain text', (
      tester,
    ) async {
      const key = ValueKey('view');
      Future<void> html(String body) async {
        await tester.pumpWidget(_app(HtmlEmailView(key: key, html: body)));
        await tester.pump();
      }

      await html('<p><b>HTML</b> body</p>');
      expect(_texts(tester), ['HTML body']);
      await _show(tester, '<b>Plain</b> body', key: key);
      expect(_texts(tester), ['<b>Plain</b> body']);
      await html('<p><b>HTML</b> body</p>');
      expect(_texts(tester), ['HTML body']);
      await html('');
      await _show(tester, 'Plain again', key: key);
      expect(_texts(tester), ['Plain again']);
    });

    testWidgets('text over the limit reaches contentLimitBuilder', (
      tester,
    ) async {
      HtmlContentLimitException? limit;
      await _show(
        tester,
        'x' * 101,
        config: HtmlRenderConfig(
          maxHtmlCharacters: 100,
          contentLimitBuilder: (context, exception) {
            limit = exception;
            return const Text('Too large');
          },
        ),
      );
      expect(limit?.limit, HtmlContentLimit.htmlCharacters);
      expect(limit?.observed, 101);
      expect(limit?.allowed, 100);
      expect(find.text('Too large'), findsOneWidget);
    });

    testWidgets('without a builder the limit notice shows the text', (
      tester,
    ) async {
      await _show(
        tester,
        '<b>${'x' * 120}</b>',
        config: const HtmlRenderConfig(maxHtmlCharacters: 100),
      );
      expect(find.text('Email content is too large to render.'), findsOne);
      expect(find.textContaining('<b>xxx'), findsOneWidget);
    });

    testWidgets('errorBuilder receives the original text', (tester) async {
      String? plainText;
      await _show(
        tester,
        'Hello there\n> quoted',
        config: HtmlRenderConfig(
          handlers: [_ThrowingQuote()],
          onError: (_, _) {},
          errorBuilder: (context, error, text) {
            plainText = text;
            return const Text('failed');
          },
        ),
      );
      tester.takeException();
      expect(find.text('failed'), findsOneWidget);
      expect(plainText, 'Hello there\n> quoted');
    });
  });

  group('parsePlainTextEmail', () {
    test('rejects text over its limits', () {
      expect(
        () => parsePlainTextEmail('x' * 11, maxCharacters: 10),
        throwsA(
          isA<HtmlContentLimitException>()
              .having((e) => e.limit, 'limit', HtmlContentLimit.htmlCharacters)
              .having((e) => e.observed, 'observed', 11)
              .having((e) => e.allowed, 'allowed', 10),
        ),
      );
      expect(
        () => parsePlainTextEmail(
          [for (var i = 0; i < 40; i++) i.isEven ? '> a' : 'b'].join('\n'),
          maxDomNodes: 50,
        ),
        throwsA(
          isA<HtmlContentLimitException>().having(
            (e) => e.limit,
            'limit',
            HtmlContentLimit.domNodes,
          ),
        ),
      );
    });

    test('builds text nodes only, under <html><body>', () {
      final document = parsePlainTextEmail(
        '<script>x</script>\n> <a href="https://evil.example">y</a>',
      );
      expect(document.root.localName, 'body');
      expect(document.root.parent!.localName, 'html');
      final tags = <String>{};
      final pending = <dom.Node>[document.root];
      while (pending.isNotEmpty) {
        final node = pending.removeLast();
        if (node is dom.Element) tags.add(node.localName!);
        pending.addAll(node.nodes);
      }
      expect(tags, {'body', 'div', 'blockquote'});
      expect(
        document.root.querySelector('blockquote')!.attributes['type'],
        'cite',
      );
    });

    test('runs in Isolate.run', () async {
      final text = await Isolate.run(
        () => parsePlainTextEmail('Hi\n> quoted').root.text,
      );
      expect(text, 'Hiquoted');
    });

    test('HtmlEmailView.plainText is const', () {
      const view = HtmlEmailView.plainText(
        'Hello',
        format: HtmlPlainTextFormat.flowed,
        delSp: true,
        style: HtmlPlainTextStyle(monospace: true),
      );
      expect(view.plainText, 'Hello');
      expect(view.plainTextFormat, HtmlPlainTextFormat.flowed);
      expect(view.plainTextDelSp, isTrue);
      expect(view.plainTextStyle, const HtmlPlainTextStyle(monospace: true));
      expect(view.html, '');
      expect(view.document, isNull);
      expect(const HtmlEmailView(html: 'x').plainText, isNull);
    });
  });
}

/// Fails to build a quote level.
class _ThrowingQuote extends HtmlElementHandler {
  @override
  Set<String> get tags => const {'blockquote'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      throw StateError('broken quote');
}

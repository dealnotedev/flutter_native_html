import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

// Synthetic messages in the structure each client writes.

const _gmailQuote =
    '<div class="gmail_quote"><div dir="ltr" class="gmail_attr">On Mon, 3 Mar '
    '2025 at 10:00, Ann &lt;ann@example.com&gt; wrote:<br></div>'
    '<blockquote class="gmail_quote" style="margin:0px 0px 0px 0.8ex;'
    'border-left:1px solid rgb(204,204,204);padding-left:1ex">'
    '<div dir="ltr">Lunch on Friday?</div></blockquote></div>';

const _gmailReply = '<div dir="ltr">Thanks, see you then.</div>$_gmailQuote';

const _appleReply =
    '<div>Reply text</div>'
    '<div>On Mar 3, 2025, at 10:00, Ann &lt;ann@example.com&gt; wrote:<br>'
    '</div><blockquote type="cite"><div>Original text</div></blockquote>';

const _thunderbirdReply =
    '<div>Reply text</div>'
    '<div class="moz-cite-prefix">On 3/3/25 10:00, Ann wrote:<br></div>'
    '<blockquote type="cite"><div>Original text</div></blockquote>';

const _yahooReply =
    '<div>Reply text</div>'
    '<div class="yahoo_quoted" id="yahoo_quoted_1"><div>On Monday, March 3, '
    '2025, 10:00 AM, Ann wrote:</div><blockquote><div>Original text</div>'
    '</blockquote></div>';

const _protonReply =
    '<div>Reply text</div>'
    '<div class="protonmail_quote">On Monday, March 3rd, 2025 at 10:00, Ann '
    'wrote:<br><blockquote class="protonmail_quote" type="cite">'
    '<div>Original text</div></blockquote></div>';

const _outlookDesktopReply =
    '<div class="WordSection1"><p class="MsoNormal">Reply text</p>'
    '<div style="border:none;border-top:solid #E1E1E1 1.0pt;'
    'padding:3.0pt 0in 0in 0in"><p class="MsoNormal"><b>From:</b> Ann '
    '&lt;ann@example.com&gt;<br><b>Sent:</b> Monday, March 3, 2025 10:00 AM'
    '<br><b>To:</b> Bob<br><b>Subject:</b> Lunch</p></div>'
    '<p class="MsoNormal">Original text</p>'
    '<p class="MsoNormal">More original text</p></div>';

const _outlookWebReply =
    '<div>Reply text</div>'
    '<hr style="display:inline-block;width:98%">'
    '<div id="divRplyFwdMsg" dir="ltr"><b>From:</b> Ann '
    '&lt;ann@example.com&gt;<br><b>Sent:</b> Monday, March 3, 2025 10:00<br>'
    '<b>To:</b> Bob<br><b>Subject:</b> Lunch</div>'
    '<div>Original text</div>';

const _quoted = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());

Widget _app(
  Widget view, {
  double width = 400,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  themeAnimationDuration: Duration.zero,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(platformBrightness: brightness),
    child: child!,
  ),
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

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = _quoted,
  HtmlQuotedTextController? controller,
  double width = 400,
  Key? key,
}) async {
  await tester.pumpWidget(
    _app(
      HtmlEmailView(
        key: key,
        html: html,
        config: config,
        quotedTextController: controller,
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

/// The text of every paragraph of the message, top to bottom.
List<String> _texts(WidgetTester tester) => [
  for (final paragraph in _paragraphs(tester)) paragraph.text.toPlainText(),
];

/// The global rect of each paragraph, by its text.
Map<String, Rect> _rects(WidgetTester tester) => {
  for (final paragraph in _paragraphs(tester))
    paragraph.text.toPlainText(): MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      Offset.zero & paragraph.size,
    ),
};

Finder get _toggles => find.byType(HtmlQuoteToggle);

/// Matches a rect whose edges are within 0.01 of [expected]'s.
Matcher _rectCloseTo(Rect expected) => isA<Rect>()
    .having((rect) => rect.left, 'left', closeTo(expected.left, 0.01))
    .having((rect) => rect.top, 'top', closeTo(expected.top, 0.01))
    .having((rect) => rect.right, 'right', closeTo(expected.right, 0.01))
    .having((rect) => rect.bottom, 'bottom', closeTo(expected.bottom, 0.01));

Future<void> _tapToggle(WidgetTester tester, [int index = 0]) async {
  await tester.tap(_toggles.at(index));
  await tester.pump();
  await tester.pump();
}

/// A quote detector that counts the scans (it is asked about `<body>` once
/// per scan) and finds Gmail quotes.
class _CountingDetector extends HtmlQuoteDetector {
  _CountingDetector();

  int scans = 0;

  @override
  String get id => 'counting';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) {
    if (element.localName == 'body') scans++;
    return HtmlQuoteDetector.gmail.matchElement(element);
  }
}

/// Counts how often it builds `<x-probe>`.
class _ProbeHandler extends HtmlElementHandler {
  _ProbeHandler();

  int calls = 0;

  @override
  Set<String> get tags => const {'x-probe'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    calls++;
    return const [BlockResult(SizedBox(width: 10, height: 10))];
  }
}

/// Allows remote images and counts the requests for each source.
class _CountingResolver extends HtmlImageResolver {
  _CountingResolver();

  final Map<String, int> calls = {};

  static const _inner = DefaultHtmlImageResolver(allowRemoteImages: true);

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    calls.update(src, (count) => count + 1, ifAbsent: () => 1);
    return _inner.resolve(src, attributes);
  }
}

/// Copies the whole selection of the view and returns the copied text.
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

void main() {
  group('HtmlQuotedTextConfig', () {
    test('has value equality and a hash code', () {
      Widget builder(BuildContext context, HtmlQuoteToggleInfo info) =>
          const SizedBox();
      Widget other(BuildContext context, HtmlQuoteToggleInfo info) =>
          const SizedBox();
      expect(const HtmlQuotedTextConfig(), const HtmlQuotedTextConfig());
      expect(
        const HtmlQuotedTextConfig().hashCode,
        const HtmlQuotedTextConfig().hashCode,
      );
      // Detector lists compare by their elements.
      expect(
        HtmlQuotedTextConfig(
          quoteDetectors: [HtmlQuoteDetector.gmail],
          signatureDetectors: [HtmlSignatureDetector.sigDash],
        ),
        HtmlQuotedTextConfig(
          quoteDetectors: [HtmlQuoteDetector.gmail],
          signatureDetectors: [HtmlSignatureDetector.sigDash],
        ),
      );
      // Builders compare by presence.
      expect(
        HtmlQuotedTextConfig(toggleBuilder: builder),
        HtmlQuotedTextConfig(toggleBuilder: other),
      );
      expect(
        HtmlQuotedTextConfig(toggleBuilder: builder).hashCode,
        HtmlQuotedTextConfig(toggleBuilder: other).hashCode,
      );
      expect(
        HtmlQuotedTextConfig(toggleBuilder: builder),
        isNot(const HtmlQuotedTextConfig()),
      );
      for (final changed in [
        const HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
        const HtmlQuotedTextConfig(quoteDetectors: []),
        const HtmlQuotedTextConfig(signatureDetectors: []),
        const HtmlQuotedTextConfig(collapseForwarded: true),
        const HtmlQuotedTextConfig(collapseSignatures: true),
        const HtmlQuotedTextConfig(showLabel: 'More'),
        const HtmlQuotedTextConfig(hideLabel: 'Less'),
        const HtmlQuotedTextConfig(showSignatureLabel: 'Sig'),
        const HtmlQuotedTextConfig(hideSignatureLabel: 'No sig'),
      ]) {
        expect(changed, isNot(const HtmlQuotedTextConfig()));
      }
    });

    test('copyWith replaces fields and clears the toggle builder', () {
      Widget builder(BuildContext context, HtmlQuoteToggleInfo info) =>
          const SizedBox();
      const base = HtmlQuotedTextConfig();
      final copy = base.copyWith(
        collapse: HtmlQuoteCollapse.all,
        collapseForwarded: true,
        collapseSignatures: true,
        toggleBuilder: builder,
        showLabel: 'a',
        hideLabel: 'b',
        showSignatureLabel: 'c',
        hideSignatureLabel: 'd',
      );
      expect(copy.collapse, HtmlQuoteCollapse.all);
      expect(copy.collapseForwarded, isTrue);
      expect(copy.collapseSignatures, isTrue);
      expect(copy.toggleBuilder, same(builder));
      expect(
        [copy.showLabel, copy.hideLabel, copy.showSignatureLabel],
        ['a', 'b', 'c'],
      );
      expect(copy.hideSignatureLabel, 'd');
      expect(copy.copyWith().toggleBuilder, same(builder));
      expect(copy.copyWith(clearToggleBuilder: true).toggleBuilder, isNull);
      expect(base.copyWith(), base);
      expect(
        base.labelFor(HtmlMessageSectionKind.signature, expanded: true),
        'Hide signature',
      );
      expect(
        base.labelFor(HtmlMessageSectionKind.forward, expanded: false),
        'Show quoted text',
      );
    });

    test('HtmlRenderConfig.quotedText takes part in ==, hashCode and '
        'copyWith', () {
      const config = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());
      expect(
        config,
        const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
      );
      expect(
        config.hashCode,
        const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()).hashCode,
      );
      expect(config, isNot(const HtmlRenderConfig()));
      expect(
        config,
        isNot(
          const HtmlRenderConfig(
            quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
          ),
        ),
      );
      expect(const HtmlRenderConfig().quotedText, isNull);
      expect(config.copyWith().quotedText, const HtmlQuotedTextConfig());
      expect(
        const HtmlRenderConfig()
            .copyWith(quotedText: const HtmlQuotedTextConfig())
            .quotedText,
        const HtmlQuotedTextConfig(),
      );
      expect(config.copyWith(clearQuotedText: true).quotedText, isNull);
      expect(config.copyWith(clearQuotedText: true), const HtmlRenderConfig());
    });
  });

  group('without quotedText', () {
    testWidgets('a Gmail reply renders as before: no toggle, same layout', (
      tester,
    ) async {
      var before = HtmlEmailView.debugDocumentBuildCount;
      await _pump(tester, _gmailReply, config: const HtmlRenderConfig());
      final plainBuilds = HtmlEmailView.debugDocumentBuildCount - before;
      final plain = _rects(tester);
      expect(_toggles, findsNothing);
      expect(plain.keys, contains('Lunch on Friday?'));

      // The fold layer active but folding nothing gives the same message.
      before = HtmlEmailView.debugDocumentBuildCount;
      await _pump(
        tester,
        _gmailReply,
        key: const ValueKey('none'),
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.none),
        ),
      );
      expect(HtmlEmailView.debugDocumentBuildCount - before, plainBuilds);
      expect(_toggles, findsNothing);
      expect(_rects(tester), plain);
    });
  });

  group('which sections fold', () {
    testWidgets('a Gmail reply folds its quote behind one toggle', (
      tester,
    ) async {
      final controller = HtmlQuotedTextController();
      await _pump(tester, _gmailReply, controller: controller);
      expect(_texts(tester), ['Thanks, see you then.']);
      expect(_toggles, findsOneWidget);
      final section = controller.sections.single as HtmlQuotedSection;
      expect(section.detector, 'gmail');
      expect(section.isTrailing, isTrue);
      expect(section.hasContentBefore, isTrue);
      expect(section.attribution, startsWith('On Mon, 3 Mar 2025'));
      await _tapToggle(tester);
      expect(_texts(tester), [
        'Thanks, see you then.',
        'On Mon, 3 Mar 2025 at 10:00, Ann <ann@example.com> wrote:',
        'Lunch on Friday?',
      ]);
    });

    testWidgets('new text between quotes keeps them in trailing mode and '
        'folds both in all mode', (tester) async {
      const html =
          '<blockquote type="cite"><div>First question?</div></blockquote>'
          '<div>My answer.</div>'
          '<blockquote type="cite"><div>Second question?</div></blockquote>';
      await _pump(tester, html);
      expect(_toggles, findsNothing);
      expect(_texts(tester), [
        'First question?',
        'My answer.',
        'Second question?',
      ]);
      await _pump(
        tester,
        html,
        key: const ValueKey('all'),
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
        ),
      );
      expect(_toggles, findsNWidgets(2));
      expect(_texts(tester), ['My answer.']);
    });

    testWidgets('a bottom-posted reply stays expanded', (tester) async {
      await _pump(tester, '$_gmailQuote<div>My answer below the quote.</div>');
      expect(_toggles, findsNothing);
    });

    for (final (name, html) in [
      ('Apple Mail', _appleReply),
      ('Yahoo', _yahooReply),
      ('Proton', _protonReply),
      ('Thunderbird', _thunderbirdReply),
    ]) {
      testWidgets('$name quotes fold with their attribution', (tester) async {
        await _pump(tester, html);
        expect(_toggles, findsOneWidget);
        expect(_texts(tester), ['Reply text']);
        await _tapToggle(tester);
        expect(_texts(tester).first, 'Reply text');
        expect(_texts(tester), contains('Original text'));
        expect(
          _texts(tester).any((text) => text.startsWith('On ')),
          isTrue,
          reason: 'the attribution is part of the fold',
        );
      });
    }

    for (final (name, html) in [
      ('Outlook for Windows', _outlookDesktopReply),
      ('Outlook on the web', _outlookWebReply),
    ]) {
      testWidgets('$name headers fold with everything after them', (
        tester,
      ) async {
        await _pump(tester, html);
        expect(_toggles, findsOneWidget);
        expect(_texts(tester), ['Reply text']);
        await _tapToggle(tester);
        final texts = _texts(tester);
        expect(texts.first, 'Reply text');
        expect(texts, contains('Original text'));
        expect(texts.any((text) => text.contains('Subject: Lunch')), isTrue);
      });
    }

    testWidgets('a Gmail quote nested in another folds with it', (
      tester,
    ) async {
      const nested =
          '<div>Reply text</div><div class="gmail_quote">'
          '<div class="gmail_attr">On Tue, Bob wrote:</div><blockquote '
          'class="gmail_quote"><div>Middle</div><div class="gmail_quote">'
          '<div class="gmail_attr">On Mon, Ann wrote:</div><blockquote '
          'class="gmail_quote">Oldest</blockquote></div></blockquote></div>';
      final controller = HtmlQuotedTextController();
      await _pump(tester, nested, controller: controller);
      expect(_toggles, findsOneWidget);
      expect(controller.sections, hasLength(1));
      expect(
        (controller.sections.single as HtmlQuotedSection).nestedQuoteDepth,
        1,
      );
      await _tapToggle(tester);
      expect(_toggles, findsOneWidget);
      expect(_texts(tester), contains('Oldest'));
    });

    testWidgets('forward-only and quote-only messages show everything', (
      tester,
    ) async {
      const forward =
          '<div class="gmail_quote"><div class="gmail_attr">---------- '
          'Forwarded message ---------<br>From: Ann &lt;ann@example.com&gt;'
          '</div><div>Forwarded text</div></div>';
      await _pump(
        tester,
        forward,
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapseForwarded: true),
        ),
      );
      expect(_toggles, findsNothing);
      expect(_texts(tester), contains('Forwarded text'));
      await _pump(tester, _gmailQuote, key: const ValueKey('quote only'));
      expect(_toggles, findsNothing);
      expect(_texts(tester), contains('Lunch on Friday?'));
    });

    testWidgets('a forwarded message folds only with collapseForwarded', (
      tester,
    ) async {
      const forward =
          '<div>FYI, see below.</div><div class="gmail_quote">'
          '<div class="gmail_attr">---------- Forwarded message ---------<br>'
          'From: Ann &lt;ann@example.com&gt;</div>'
          '<div>Forwarded text</div></div>';
      final controller = HtmlQuotedTextController();
      await _pump(tester, forward, controller: controller);
      expect(_toggles, findsNothing);
      expect(controller.sections, isEmpty);
      await _pump(
        tester,
        forward,
        key: const ValueKey('forwards'),
        controller: controller,
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapseForwarded: true),
        ),
      );
      expect(_toggles, findsOneWidget);
      expect(_texts(tester), ['FYI, see below.']);
      expect(controller.sections.single.kind, HtmlMessageSectionKind.forward);
    });

    testWidgets('a tracking pixel or a hidden preheader after the quote '
        'leaves it trailing', (tester) async {
      await _pump(
        tester,
        '$_gmailReply'
        '<img src="https://track.example.com/o.gif" width="1" height="1">'
        '<div style="display:none">Hidden preview text</div>'
        '<div style="max-height:0;overflow:hidden">Clipped preview</div>'
        '<span style="opacity:0">Invisible preview</span>'
        '<div>​&nbsp;‌‍﻿</div>',
      );
      expect(_toggles, findsOneWidget);
    });

    testWidgets('a quote in a flex item or a float is not folded', (
      tester,
    ) async {
      for (final (index, html) in [
        '<div>Reply</div><div style="display:flex">$_gmailQuote</div>',
        '<div>Reply</div><div style="display:flex"><div>$_gmailQuote</div>'
            '</div>',
        '<div>Reply</div><div style="float:left;width:200px">$_gmailQuote'
            '</div>',
        '<div>Reply</div><div style="float:right">x</div>'
            '<div class="gmail_quote" style="float:left">Quoted</div>',
      ].indexed) {
        await _pump(tester, html, key: ValueKey(index));
        expect(_toggles, findsNothing, reason: html);
      }
    });

    testWidgets('a display:none quote produces nothing', (tester) async {
      await _pump(
        tester,
        '<div>Reply</div><div class="gmail_quote" style="display:none">'
        'Hidden quote</div>',
      );
      expect(_toggles, findsNothing);
      expect(_texts(tester), ['Reply']);
    });

    testWidgets('detection runs once across a resize over an @media '
        'breakpoint and a brightness change', (tester) async {
      final detector = _CountingDetector();
      final config = HtmlRenderConfig(
        quotedText: HtmlQuotedTextConfig(quoteDetectors: [detector]),
      );
      const html =
          '<style>@media (max-width: 300px) { .reply { color: #c00 } }'
          '</style><div class="reply">Thanks, see you then.</div>'
          '$_gmailQuote';
      Future<void> show(double width, Brightness brightness) async {
        await tester.pumpWidget(
          _app(
            HtmlEmailView(html: html, config: config),
            width: width,
            brightness: brightness,
          ),
        );
        await tester.pump();
      }

      var builds = HtmlEmailView.debugDocumentBuildCount;
      await show(400, Brightness.light);
      expect(_toggles, findsOneWidget);
      await show(250, Brightness.light);
      await show(250, Brightness.dark);
      expect(
        HtmlEmailView.debugDocumentBuildCount - builds,
        3,
        reason: 'the message was built at each width and brightness',
      );
      expect(detector.scans, 1);
      // An equal config with equal detectors does not detect again either.
      builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(
        _app(
          HtmlEmailView(
            html: html,
            config: config.copyWith(linkColor: const Color(0xff00aa00)),
          ),
          width: 250,
          brightness: Brightness.dark,
        ),
      );
      await tester.pump();
      expect(HtmlEmailView.debugDocumentBuildCount - builds, 1);
      expect(detector.scans, 1);
      expect(_toggles, findsOneWidget);
    });
  });

  group('folded content', () {
    testWidgets('is not built, so handlers of its elements are not called '
        'until it is expanded', (tester) async {
      final probe = _ProbeHandler();
      await _pump(
        tester,
        '<div>Reply</div><div class="gmail_quote"><div>Quoted</div>'
        '<x-probe></x-probe></div>',
        config: HtmlRenderConfig(
          handlers: [probe],
          quotedText: const HtmlQuotedTextConfig(),
        ),
      );
      expect(_toggles, findsOneWidget);
      expect(probe.calls, 0);
      await _tapToggle(tester);
      expect(probe.calls, greaterThan(0));
    });

    testWidgets('requests no image until it is expanded', (tester) async {
      final images = _CountingResolver();
      await _pump(
        tester,
        '<div>Reply <img src="https://img.example.com/visible.png" '
        'width="20" height="20"></div><div class="gmail_quote">'
        '<div>Quoted</div><img src="https://img.example.com/quoted.png" '
        'width="20" height="20"></div>',
        config: HtmlRenderConfig(
          imageResolver: images,
          quotedText: const HtmlQuotedTextConfig(),
        ),
      );
      expect(images.calls['https://img.example.com/visible.png'], isNotNull);
      expect(images.calls['https://img.example.com/quoted.png'], isNull);
      await _tapToggle(tester);
      expect(images.calls['https://img.example.com/quoted.png'], isNotNull);
    });

    testWidgets('the first expansion builds the message once, later '
        'toggles never', (tester) async {
      await _pump(tester, _gmailReply);
      var builds = HtmlEmailView.debugDocumentBuildCount;
      await _tapToggle(tester);
      expect(HtmlEmailView.debugDocumentBuildCount - builds, 1);
      expect(_texts(tester), contains('Lunch on Friday?'));
      builds = HtmlEmailView.debugDocumentBuildCount;
      await _tapToggle(tester);
      expect(_texts(tester), isNot(contains('Lunch on Friday?')));
      await _tapToggle(tester);
      expect(_texts(tester), contains('Lunch on Friday?'));
      await _tapToggle(tester);
      expect(HtmlEmailView.debugDocumentBuildCount - builds, 0);
    });

    testWidgets('collapsed content is not laid out', (tester) async {
      await _pump(tester, _gmailReply);
      expect(
        find.descendant(
          of: find.byType(HtmlEmailView),
          matching: find.byType(Offstage),
        ),
        findsNothing,
      );
      expect(find.text('Lunch on Friday?', findRichText: true), findsNothing);
    });

    testWidgets('an expanded Gmail quote has the geometry of the unfolded '
        'message, below the toggle row', (tester) async {
      await _pump(tester, _gmailReply, config: const HtmlRenderConfig());
      final plain = _rects(tester);
      await _pump(tester, _gmailReply, key: const ValueKey('folded'));
      await _tapToggle(tester);
      final folded = _rects(tester);
      expect(folded['Thanks, see you then.'], plain['Thanks, see you then.']);
      // Chrome without folding: the attribution right below the reply, the
      // quoted line 0.8ex + 1px + 1ex in from the left. With the toggle
      // row (4px margin, 32px row, 4px margin) everything moves down 40px.
      for (final text in [
        'On Mon, 3 Mar 2025 at 10:00, Ann <ann@example.com> wrote:',
        'Lunch on Friday?',
      ]) {
        expect(
          folded[text],
          _rectCloseTo(plain[text]!.shift(const Offset(0, 40))),
        );
      }
      final row = tester.getRect(_toggles);
      expect(row.height, 32);
      expect(row.top, plain['Thanks, see you then.']!.bottom + 4);
    });

    testWidgets('in a right-to-left message the toggle is on the right', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div dir="rtl"><div>תודה, נתראה.</div><div class="gmail_quote">'
        '<div class="gmail_attr">ביום ב׳, ענת כתבה:</div><blockquote '
        'class="gmail_quote">ציטוט</blockquote></div></div>',
      );
      final view = tester.getRect(find.byType(HtmlEmailView));
      final pill = tester.getRect(
        find.descendant(of: _toggles, matching: find.byType(CustomPaint)),
      );
      expect(pill.right, closeTo(view.right, 0.5));
      final ltr = tester.getRect(_toggles);
      expect(ltr.right, closeTo(view.right, 0.5));
    });
  });

  group('copy, selection and semantics', () {
    testWidgets('select-all copies the new text while folded, and the whole '
        'message once expanded', (tester) async {
      await _pump(tester, _gmailReply, config: const HtmlRenderConfig());
      final unfolded = await _copyAll(tester);
      await _pump(tester, _gmailReply, key: const ValueKey('folded'));
      expect(await _copyAll(tester), 'Thanks, see you then.');
      await _tapToggle(tester);
      final expanded = await _copyAll(tester);
      // Chrome: "Thanks, see you then.\nOn Mon, … wrote:\nLunch on Friday?".
      expect(expanded, unfolded);
      expect(expanded, contains('Lunch on Friday?'));
      for (final copy in [expanded!]) {
        expect(copy, isNot(contains('•')));
        expect(copy, isNot(contains('quoted text')));
      }
    });

    testWidgets('a copy across a fold separates its two sides by one line '
        'feed', (tester) async {
      await _pump(
        tester,
        '<div>Before</div><blockquote type="cite"><div>Quoted</div>'
        '</blockquote><div>After</div>',
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
        ),
      );
      expect(_toggles, findsOneWidget);
      // Chrome copies a block boundary as one line feed.
      expect(await _copyAll(tester), 'Before\nAfter');
    });

    testWidgets('a toggle row in another view does not change a copy', (
      tester,
    ) async {
      Future<String?> copyRight({required bool folded}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 300,
                    child: HtmlEmailView(
                      html:
                          '<div>Reply</div><div class="gmail_quote">'
                          '<div class="gmail_attr">On Mon, Ann wrote:</div>'
                          '<blockquote class="gmail_quote">Old</blockquote>'
                          '</div>',
                      config: folded ? _quoted : const HtmlRenderConfig(),
                    ),
                  ),
                  const SizedBox(
                    width: 300,
                    child: HtmlEmailView(
                      html:
                          '<p style="margin:0 0 45px">Alpha</p>'
                          '<p style="margin:0">Beta</p>',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(_toggles, folded ? findsOneWidget : findsNothing);
        String? clipboard;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        tester
            .state<SelectableRegionState>(find.byType(SelectableRegion).last)
            .selectAll(SelectionChangedCause.keyboard);
        await tester.pump();
        Actions.invoke(
          tester.element(find.text('Alpha', findRichText: true)),
          CopySelectionTextIntent.copy,
        );
        await tester.pump();
        return clipboard;
      }

      expect(await copyRight(folded: false), 'Alpha\n\nBeta');
      expect(await copyRight(folded: true), 'Alpha\n\nBeta');
    });

    testWidgets('fitToWidth measures again when a fold collapses', (
      tester,
    ) async {
      const html =
          '<div>Reply text</div><div class="gmail_quote"><div '
          'class="gmail_attr">On Mon, Ann wrote:</div><blockquote '
          'class="gmail_quote"><table width="600"><tr><td>Newsletter</td></tr>'
          '</table></blockquote></div>';
      final controller = HtmlQuotedTextController();
      await _pump(
        tester,
        html,
        width: 360,
        controller: controller,
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(),
          overflow: HtmlOverflowStrategy.fitToWidth,
        ),
      );
      double replyHeight() => _rects(tester)['Reply text']!.height;
      expect(replyHeight(), 14);
      controller.expandAll();
      await tester.pump();
      await tester.pump();
      expect(replyHeight(), lessThan(14));
      controller.collapseAll();
      await tester.pump();
      await tester.pump();
      expect(replyHeight(), 14);
    });

    testWidgets('content after an expanded fold moves by the row only', (
      tester,
    ) async {
      const html =
          '<div>Before</div><blockquote type="cite" style="margin:0">'
          '<div>Quoted</div></blockquote><div>After</div>';
      await _pump(tester, html, config: const HtmlRenderConfig());
      final plain = _rects(tester);
      final controller = HtmlQuotedTextController();
      await _pump(
        tester,
        html,
        key: const ValueKey('folded'),
        controller: controller,
        config: const HtmlRenderConfig(
          quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
        ),
      );
      controller.expandAll();
      await tester.pump();
      await tester.pump();
      final expanded = _rects(tester);
      final shift = expanded['Quoted']!.top - plain['Quoted']!.top;
      // The row and its 4px margins.
      expect(shift, HtmlQuoteToggle.rowHeight + 8);
      expect(expanded['After']!.top - plain['After']!.top, shift);
    });

    testWidgets('folded text is not in the semantics tree', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _gmailReply);
      expect(find.bySemanticsLabel(RegExp('Lunch on Friday')), findsNothing);
      expect(find.bySemanticsLabel('Show quoted text'), findsOneWidget);
      await _tapToggle(tester);
      expect(find.bySemanticsLabel(RegExp('Lunch on Friday')), findsOneWidget);
      expect(find.bySemanticsLabel('Hide quoted text'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('collapsing during a select-all drops that part', (
      tester,
    ) async {
      await _pump(tester, _gmailReply);
      await _tapToggle(tester);
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      await _tapToggle(tester);
      expect(tester.takeException(), isNull);
      expect(await _copyAll(tester), 'Thanks, see you then.');
    });
  });

  group('vendor structures', () {
    for (final (name, html, quoted) in [
      ('Gmail', _gmailReply, 'Lunch on Friday?'),
      ('Apple Mail', _appleReply, 'Original text'),
      ('Outlook for Windows', _outlookDesktopReply, 'Original text'),
      ('Outlook on the web', _outlookWebReply, 'Original text'),
      ('Thunderbird', _thunderbirdReply, 'Original text'),
      ('Yahoo', _yahooReply, 'Original text'),
      ('Proton', _protonReply, 'Original text'),
    ]) {
      testWidgets('$name: the collapsed toggle row takes the section\'s '
          'place, and the expanded section keeps its unfolded geometry', (
        tester,
      ) async {
        await _pump(tester, html, config: const HtmlRenderConfig());
        final plain = _rects(tester);
        final reply = plain.keys.firstWhere(
          (text) => text.startsWith('Reply') || text.startsWith('Thanks'),
        );
        final controller = HtmlQuotedTextController();
        await _pump(
          tester,
          html,
          key: const ValueKey('folded'),
          controller: controller,
        );
        // Collapsed: the reply where it was, then only the toggle row.
        final collapsed = _rects(tester);
        expect(collapsed.keys, [reply]);
        expect(collapsed[reply], plain[reply]);
        final row = tester.getRect(_toggles);
        expect(row.height, HtmlQuoteToggle.rowHeight);
        expect(row.top, greaterThanOrEqualTo(plain[reply]!.bottom + 4 - 0.01));
        // Expanded: every line of the section where it was unfolded, moved
        // down by the same distance (the toggle row and its margins).
        controller.expandAll();
        await tester.pump();
        await tester.pump();
        final expanded = _rects(tester);
        expect(expanded[reply], plain[reply]);
        final shift = expanded[quoted]!.top - plain[quoted]!.top;
        expect(shift, greaterThanOrEqualTo(HtmlQuoteToggle.rowHeight));
        for (final MapEntry(key: text, value: rect) in plain.entries) {
          if (text == reply) continue;
          expect(
            expanded[text],
            _rectCloseTo(rect.shift(Offset(0, shift))),
            reason: text,
          );
        }
      });
    }
  });

  testWidgets('folding thousands of sections in one text node is linear', (
    tester,
  ) async {
    // A plain-text thread in one <pre>: each attribution and quote pair is
    // a section, all in one text node. Each fold used to copy and read the
    // rest of the node, so the first frame took 25 s here.
    final html = '<pre>${'On Mon, Ann wrote:\n&gt; q\n' * 8000}</pre>';
    final watch = Stopwatch()..start();
    await tester.pumpWidget(_app(HtmlEmailView(html: html, config: _quoted)));
    watch.stop();
    expect(find.byType(HtmlEmailView), findsOneWidget);
    expect(watch.elapsedMilliseconds, lessThan(3000));
  });
}

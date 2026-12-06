// Auto mode's decision to adapt a message to the dark appearance: tracking
// pixels, signature logos and layout tables no longer keep personal mail
// light, designed mail still does, and custom handlers only keep it light
// when they opt out and render part of the message. Sender opt-outs
// (`color-scheme: only light`) follow HtmlRenderConfig.lightOnlyPolicy.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

const _canvas = Color(0xff181818);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

Future<HtmlEmailColorDecision> _decide(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  Brightness brightness = Brightness.dark,
}) async {
  HtmlEmailColorDecision? decision;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: HtmlEmailView(
            // A fresh view per call: an equal decision is reported once per
            // message and view.
            key: UniqueKey(),
            html: html,
            config: config.copyWith(
              brightness: config.brightness ?? brightness,
              enableTextSelection: false,
              onColorDecision: (value) => decision = value,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  expect(decision, isNotNull);
  return decision!;
}

Color _textColor(WidgetTester tester, String text) {
  Color? found;
  void visit(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (span is TextSpan) {
      if (span.text?.contains(text) ?? false) found = style.color;
      for (final child in span.children ?? <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final rich in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(RichText),
    ),
  )) {
    visit(rich.text, const TextStyle());
  }
  expect(found, isNotNull, reason: text);
  return found!;
}

const _personal = '''
<p>Hi Alex,</p><p>Thanks for the notes, see you on Monday.</p>
<table cellpadding="0" cellspacing="0"><tr>
<td width="64" valign="top"><img src="cid:logo" width="56" height="56" alt="Logo"></td>
<td style="padding-left:12px;color:#555555">Sam Example<br>Example Ltd.</td>
</tr></table>
<img src="https://tracker.example.com/open.gif" width="1" height="1" alt="">
''';

class _Badge extends HtmlElementHandler {
  const _Badge({this.light = false});

  final bool light;

  @override
  Set<String> get tags => const {'x-badge'};

  @override
  bool get supportsAutoDarkMode => !light;

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [const InlineResult(TextSpan(text: 'Badge'))];

  @override
  bool operator ==(Object other) => other is _Badge && other.light == light;

  @override
  int get hashCode => light.hashCode;
}

void main() {
  testWidgets('personal mail with a signature logo and a tracking pixel '
      'is adapted', (tester) async {
    final decision = await _decide(tester, _personal);
    expect(decision.treatment, HtmlEmailColorTreatment.adapted);
    expect(decision.reason, HtmlEmailColorReason.simpleMessage);
    expect(decision.canvasColor, _canvas);
    // Chrome light: #000 on white. Adapted: light text on the canvas.
    final body = _textColor(tester, 'Thanks for the notes');
    expect(_contrast(body, _canvas), greaterThanOrEqualTo(7));
    final signature = _textColor(tester, 'Sam Example');
    expect(_contrast(signature, _canvas), greaterThanOrEqualTo(4.5));
    // The signature's grey stays less prominent than the body text.
    expect(signature.computeLuminance(), lessThan(body.computeLuminance()));
  });

  testWidgets('quote and layout tables without backgrounds are adapted', (
    tester,
  ) async {
    final decision = await _decide(
      tester,
      '<p>Reply above.</p><table width="100%"><tr><td style="border-left:'
      '2px solid #cccccc;padding-left:8px;color:#666666">Quoted text</td>'
      '</tr></table>',
    );
    expect(decision.adapted, isTrue);
  });

  testWidgets('designed mail stays light', (tester) async {
    for (final html in [
      // A 600px newsletter column.
      '<table width="600" align="center"><tr><td>Newsletter</td></tr></table>',
      // A brand-coloured header.
      '<div style="background:#ff6600;color:#fff">Sale</div><p>Body</p>',
      // A banner image of unknown size.
      '<p>Body</p><img src="cid:banner" alt="Banner">',
      // A large banner image.
      '<p>Body</p><img src="cid:banner" width="600" height="300" alt="">',
      // A background image.
      '<div style="background:url(cid:paper)"><p>Body</p></div>',
      // Flex layouts, inline and legacy ones included.
      '<div style="display:flex"><div>Left</div><div>Right</div></div>',
      '<p>Body <span style="display:inline-flex">Badge</span></p>',
      '<div style="display:-webkit-box"><div>Left</div></div>',
    ]) {
      final decision = await _decide(tester, html);
      expect(
        decision.treatment,
        HtmlEmailColorTreatment.original,
        reason: html,
      );
      expect(decision.reason, HtmlEmailColorReason.complexMessage);
      expect(decision.canvasColor, const Color(0xffffffff));
    }
  });

  testWidgets('a hidden image does not count', (tester) async {
    final decision = await _decide(
      tester,
      '<p>Body</p><img src="cid:banner" width="600" height="300" '
      'style="display:none" alt="">'
      '<img src="cid:banner" width="600" height="300" '
      'style="visibility:hidden" alt="">',
    );
    expect(decision.adapted, isTrue);
  });

  group('custom handlers', () {
    testWidgets('a registered handler does not keep the message light', (
      tester,
    ) async {
      // Before: any handler, even for a tag the message does not use, kept
      // simple text mail on a white canvas.
      for (final html in [
        '<p>Plain text</p>',
        '<p>Plain text <x-badge></x-badge></p>',
      ]) {
        final decision = await _decide(
          tester,
          html,
          config: const HtmlRenderConfig(handlers: [_Badge()]),
        );
        expect(decision.adapted, isTrue, reason: html);
      }
    });

    testWidgets('a handler that opts out keeps messages using it light', (
      tester,
    ) async {
      const config = HtmlRenderConfig(handlers: [_Badge(light: true)]);
      final unused = await _decide(tester, '<p>Plain text</p>', config: config);
      expect(unused.adapted, isTrue);
      final used = await _decide(
        tester,
        '<p>Plain text <x-badge></x-badge></p>',
        config: config,
      );
      expect(used.treatment, HtmlEmailColorTreatment.original);
      expect(used.reason, HtmlEmailColorReason.customHandler);
    });
  });

  group('sender opt-outs', () {
    const optOut =
        '<meta name="color-scheme" content="only light"><p>Plain text</p>';

    testWidgets('auto mode keeps an only-light message light', (tester) async {
      final decision = await _decide(tester, optOut);
      expect(decision.treatment, HtmlEmailColorTreatment.original);
      expect(decision.reason, HtmlEmailColorReason.senderPrefersLight);
      expect(decision.senderPrefersLight, isTrue);
    });

    testWidgets('forced dark adapts it unless the policy honours it', (
      tester,
    ) async {
      final forced = await _decide(
        tester,
        optOut,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
      );
      expect(forced.treatment, HtmlEmailColorTreatment.adapted);
      expect(forced.senderPrefersLight, isTrue);
      final honoured = await _decide(
        tester,
        optOut,
        config: const HtmlRenderConfig(
          colorMode: HtmlEmailColorMode.dark,
          lightOnlyPolicy: HtmlLightOnlyPolicy.honor,
        ),
      );
      expect(honoured.treatment, HtmlEmailColorTreatment.original);
      expect(honoured.reason, HtmlEmailColorReason.senderPrefersLight);
    });

    testWidgets('its prefers-color-scheme rules still apply on the light '
        'canvas', (tester) async {
      // Chrome: `only light` keeps the canvas light, but the media query
      // follows the user's dark preference.
      final decision = await _decide(
        tester,
        '<meta name="color-scheme" content="only light">'
        '<style>.logo-dark{display:none}@media (prefers-color-scheme:dark)'
        '{.logo-light{display:none}.logo-dark{display:block}}</style>'
        '<p class="logo-light">Light logo</p><p class="logo-dark">Dark logo</p>',
      );
      expect(decision.treatment, HtmlEmailColorTreatment.authorDarkRules);
      expect(decision.senderPrefersLight, isTrue);
      expect(decision.canvasColor, const Color(0xffffffff));
      expect(find.textContaining('Dark logo'), findsOneWidget);
      expect(find.textContaining('Light logo'), findsNothing);
    });

    testWidgets('the ignore policy adapts it in auto mode', (tester) async {
      final decision = await _decide(
        tester,
        optOut,
        config: const HtmlRenderConfig(
          lightOnlyPolicy: HtmlLightOnlyPolicy.ignore,
        ),
      );
      expect(decision.adapted, isTrue);
      expect(decision.senderPrefersLight, isTrue);
    });

    testWidgets('an element that opts out keeps its original colours', (
      tester,
    ) async {
      const html =
          '<p>Adapted text</p><div style="color-scheme:only light">'
          '<p style="color:#333333">Original text</p></div>';
      await _decide(
        tester,
        html,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
      );
      expect(_textColor(tester, 'Original text'), const Color(0xff333333));
      expect(
        _textColor(tester, 'Adapted text').computeLuminance(),
        greaterThan(0.5),
      );
      // On its original white backdrop.
      final backgrounds = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(HtmlEmailView),
              matching: find.byType(Container),
            ),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color);
      expect(backgrounds, contains(const Color(0xffffffff)));
      // The ignore policy adapts it with the rest.
      await _decide(
        tester,
        html,
        config: const HtmlRenderConfig(
          colorMode: HtmlEmailColorMode.dark,
          lightOnlyPolicy: HtmlLightOnlyPolicy.ignore,
        ),
      );
      expect(
        _textColor(tester, 'Original text').computeLuminance(),
        greaterThan(0.3),
      );
    });
  });

  testWidgets('the decision is reported once per change', (tester) async {
    final decisions = <HtmlEmailColorDecision>[];
    Widget host(Brightness brightness) => MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: HtmlEmailView(
            html: '<p>Plain text</p>',
            config: HtmlRenderConfig(
              brightness: brightness,
              enableTextSelection: false,
              onColorDecision: decisions.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host(Brightness.light));
    await tester.pumpWidget(host(Brightness.light));
    await tester.pump();
    expect(decisions, hasLength(1));
    expect(decisions.single.reason, HtmlEmailColorReason.lightAppearance);
    expect(decisions.single.isDark, isFalse);
    await tester.pumpWidget(host(Brightness.dark));
    await tester.pumpAndSettle();
    expect(decisions.last.adapted, isTrue);
    expect(decisions.last.isDark, isTrue);
    final count = decisions.length;
    await tester.pumpWidget(host(Brightness.dark));
    await tester.pump();
    expect(decisions, hasLength(count));
  });
}

import 'dart:math' as math;

// Author dark themes: a message with its own dark styles (a dark
// color-scheme, prefers-color-scheme rules, or rules for Outlook.com's dark
// mode markers) is shown with them, and the colours they set are not
// transformed again.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _canvas = Color(0xff181818);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

Future<HtmlEmailColorDecision> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(
    colorMode: HtmlEmailColorMode.dark,
  ),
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

Iterable<Color> _backgrounds(WidgetTester tester) => tester
    .widgetList<Container>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(Container),
      ),
    )
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .map((d) => d.color)
    .whereType<Color>();

const _darkRules = '''
<style>
body { background: #ffffff; color: #222222; }
.panel { background: #f4f4f4; }
.cta { background: #1a73e8; color: #ffffff; }
@media (prefers-color-scheme: dark) {
  body { background: #18202a !important; color: #e5edf5 !important; }
  .cta { background: #92c5ff !important; color: #000000 !important; }
}
</style>
<body><div class="panel"><p>Panel text</p>
<a class="cta" href="https://example.com" style="display:inline-block;padding:8px">Open</a>
</div><p>Theme text</p></body>
''';

void main() {
  group('prefers-color-scheme rules in forced dark mode', () {
    testWidgets('the author dark colours are kept, not transformed again', (
      tester,
    ) async {
      final decision = await _pump(tester, _darkRules);
      expect(decision.treatment, HtmlEmailColorTreatment.adapted);
      expect(decision.authorSupportsDark, isTrue);
      final backgrounds = _backgrounds(tester).toList();
      // The author's dark body and light accent button, exactly.
      expect(backgrounds, contains(const Color(0xff18202a)));
      expect(backgrounds, contains(const Color(0xff92c5ff)));
      expect(_textColor(tester, 'Open'), const Color(0xff000000));
      expect(_textColor(tester, 'Theme text'), const Color(0xffe5edf5));
      // The panel the dark rules did not touch is adapted on top: a dark
      // surface, not the light #f4f4f4.
      expect(backgrounds, isNot(contains(const Color(0xfff4f4f4))));
      final panelText = _textColor(tester, 'Panel text');
      expect(panelText.computeLuminance(), greaterThan(0.5));
    });

    testWidgets('an unreadable author dark colour is still made readable', (
      tester,
    ) async {
      // Kit: the dark rules set black text and no background.
      await _pump(
        tester,
        '<style>@media (prefers-color-scheme: dark) '
        '{ body { color: #000000 !important; } }</style>'
        '<body style="color:#06292e"><p>Happy Friday</p></body>',
      );
      expect(
        _contrast(_textColor(tester, 'Happy Friday'), _canvas),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('auto mode applies them on the light canvas', (tester) async {
      final decision = await _pump(
        tester,
        _darkRules,
        config: const HtmlRenderConfig(),
      );
      expect(decision.treatment, HtmlEmailColorTreatment.authorDarkRules);
      expect(decision.reason, HtmlEmailColorReason.authorDarkRules);
      expect(_textColor(tester, 'Open'), const Color(0xff000000));
    });
  });

  group('default text on a surface an author dark rule keeps light', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    for (final (name, html) in const [
      (
        'prefers-color-scheme',
        '<style>@media (prefers-color-scheme: dark){.badge{background-color:'
            '#e8eaed !important}}</style><p>Intro</p>'
            '<div class="badge">Badge text</div>',
      ),
      (
        'Outlook [data-ogsb]',
        '<style>[data-ogsb] .badge{background-color:#f1f3f4 !important}'
            '</style><p>Intro</p><div class="badge">Badge text</div>',
      ),
      (
        'a white cell',
        '<style>@media (prefers-color-scheme: dark){.box{background:#ffffff '
            '!important}}</style><table><tr><td class="box">Badge text</td>'
            '</tr></table>',
      ),
    ]) {
      testWidgets('stays readable: $name', (tester) async {
        // Chrome (prefers dark, no color-scheme): the default black text
        // on the light surface, 16 to 21:1. The host's light default
        // colour must not be kept there as "invisible" text.
        await _pump(tester, html);
        final surface = _backgrounds(
          tester,
        ).firstWhere((color) => color.computeLuminance() > 0.5);
        expect(
          contrast(_textColor(tester, 'Badge text'), surface),
          greaterThan(7),
        );
      });
    }

    testWidgets('on a highlighted span it is as dark as in a <mark>', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p><span style="background:#ffff00">Yellow text</span> and '
        '<mark>Marked text</mark></p>',
      );
      expect(
        _textColor(tester, 'Yellow text').computeLuminance(),
        lessThan(0.02),
      );
    });
  });

  group('a dark color-scheme', () {
    for (final (name, head) in [
      ('meta', '<meta name="color-scheme" content="light dark">'),
      (
        'supported-color-schemes',
        '<meta name="supported-color-schemes" content="light dark">',
      ),
      ('CSS', '<style>:root { color-scheme: light dark; }</style>'),
    ]) {
      testWidgets('($name) renders the author styles untransformed', (
        tester,
      ) async {
        final decision = await _pump(
          tester,
          '$head<style>.box { background: #fafafa; color: #333333; }</style>'
          '<div class="box">Author box</div>',
        );
        expect(decision.treatment, HtmlEmailColorTreatment.authorDark);
        expect(decision.reason, HtmlEmailColorReason.authorColorScheme);
        expect(decision.authorSupportsDark, isTrue);
        // Not transformed: the author's light box stays as written.
        expect(_backgrounds(tester), contains(const Color(0xfffafafa)));
        expect(_textColor(tester, 'Author box'), const Color(0xff333333));
      });
    }
  });

  group("Outlook.com's dark mode markers", () {
    const outlook = '''
<style>
.hdr { color: #222222; }
.band { background-color: #eeeeee; }
[data-ogsc] .hdr { color: #ffd700 !important; }
[data-ogsb] .band { background-color: #000000 !important; }
</style>
<div class="band"><p class="hdr">Header</p></div><p>Body text</p>
''';

    testWidgets('rules for them apply when the message is adapted', (
      tester,
    ) async {
      final decision = await _pump(tester, outlook);
      expect(decision.adapted, isTrue);
      expect(decision.authorSupportsDark, isTrue);
      // Kept as the author wrote them for Outlook's dark mode.
      expect(_textColor(tester, 'Header'), const Color(0xffffd700));
      expect(_backgrounds(tester), contains(const Color(0xff000000)));
      // The rest is adapted.
      expect(
        _contrast(_textColor(tester, 'Body text'), _canvas),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('they do not apply in the light presentation', (tester) async {
      await _pump(
        tester,
        outlook,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.original),
      );
      expect(_textColor(tester, 'Header'), const Color(0xff222222));
      expect(_backgrounds(tester), contains(const Color(0xffeeeeee)));
    });

    testWidgets('a message that has the attributes itself keeps them', (
      tester,
    ) async {
      // A forwarded Outlook.com message: the markers are real attributes,
      // and Chrome matches them in every mode.
      await _pump(
        tester,
        '<style>[data-ogsc] .hdr { color: #ff0000; }</style>'
        '<div data-ogsc=""><p class="hdr">Header</p></div>',
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.original),
      );
      expect(_textColor(tester, 'Header'), const Color(0xffff0000));
    });
  });
}

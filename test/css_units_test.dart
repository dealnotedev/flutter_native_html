import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_media_query.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

// CSS units and numbers. Lengths are compared with what Chrome computes;
// `ex` and `ch` have no font metrics here and are half an em (Chrome uses
// the font's x-height and "0" advance, about 0.52em and 0.55em for Arial).

double? _px(String value, {double fontSize = 16, double root = 16}) =>
    CssLength.tryParse(value, allowUnitless: false)?.resolve(
      fontSize: fontSize,
      rootFontSize: root,
      percentBase: 200,
      viewportWidth: 400,
      viewportHeight: 800,
    );

HtmlStyle _resolve(String html, {String css = '', String tag = 'div'}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16),
    availableWidth: 400,
    media: const CssMediaEnvironment(width: 400, height: 800),
  );
  var inherited = const HtmlStyle(fontSize: 16);
  HtmlStyle? result;
  void visit(dynamic element) {
    final style = resolver.resolve(element, inherited);
    if (element.localName == tag) result ??= style;
    final saved = inherited;
    inherited = style.inheritedOnly();
    for (final child in element.children) {
      visit(child);
    }
    inherited = saved;
  }

  visit(document.documentElement!);
  return result!;
}

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html:
                  '<div style="font-family:Arial;font-size:16px;'
                  'line-height:20px">$html</div>',
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      ),
    ),
  );
}

Rect _rect(WidgetTester tester, String text) =>
    tester.getRect(find.textContaining(text));

void main() {
  group('length units', () {
    for (final (value, expected) in <(String, double)>[
      ('12px', 12),
      ('12PX', 12),
      ('72pt', 96),
      ('1pc', 16),
      ('1in', 96),
      ('2.54cm', 96),
      ('25.4mm', 96),
      ('101.6q', 96),
      ('2em', 32),
      ('2rem', 20), // root 10px below
      ('1ex', 8),
      ('2ch', 16),
      ('25%', 50),
      ('10vw', 40),
      ('10vh', 80),
      ('10svh', 80),
      ('10dvw', 40),
      ('10vmin', 40),
      ('10vmax', 80),
      ('1e3px', 1000),
      ('1.5E-1em', 2.4),
      ('+4px', 4),
      ('.5em', 8),
      ('0', 0),
      ('-0', 0),
    ]) {
      test('$value resolves to ${expected}px', () {
        final root = value.endsWith('rem') ? 10.0 : 16.0;
        expect(_px(value, root: root), closeTo(expected, 1e-9));
      });
    }

    for (final value in [
      '12',
      '12 px',
      '12qq',
      'px',
      '1e999px',
      '${'9' * 400}px',
      'calc(',
      '10px 20px',
    ]) {
      test('"$value" is not a CSS length', () {
        expect(CssLength.tryParse(value, allowUnitless: false), isNull);
      });
    }

    test('HTML attribute lengths keep bare numbers as px', () {
      expect(CssLength.tryParse('600'), const CssLength(600, CssLengthUnit.px));
      expect(CssLength.tryParse('600', allowUnitless: false), isNull);
    });
  });

  group('computed lengths', () {
    test('rem uses the root element font size, not the default', () {
      // Chrome: html{font-size:10px} p{font-size:2rem} -> 20px.
      final style = _resolve(
        '<p style="font-size:2rem;margin-left:1rem">x</p>',
        css: 'html{font-size:10px}',
        tag: 'p',
      );
      expect(style.fontSize, 20);
      expect(style.margin?.left, const CssLength(10, CssLengthUnit.px));
    });

    test('rem from a custom property or an escaped unit uses the root', () {
      // The resolver looks up the root element only when a declaration may
      // use rem; a var() reference and an escape both hide the unit.
      final viaVar = _resolve(
        '<p style="--gap:1rem;margin-left:var(--gap)">x</p>',
        css: 'html{font-size:10px}',
        tag: 'p',
      );
      expect(viaVar.margin?.left, const CssLength(10, CssLengthUnit.px));
      final escaped = _resolve(
        r'<p style="margin-left:2r\65 m">x</p>',
        css: 'html{font-size:10px}',
        tag: 'p',
      );
      expect(escaped.margin?.left, const CssLength(20, CssLengthUnit.px));
    });

    test('rem on the root element is relative to the initial size', () {
      final style = _resolve(
        '<p>x</p>',
        css: 'html{font-size:2rem}',
        tag: 'html',
      );
      expect(style.fontSize, 32);
    });

    test('viewport units compute against the viewport', () {
      final style = _resolve(
        '<div style="width:50vw;height:10vh;padding-top:1vmax">x</div>',
      );
      expect(style.width, const CssLength(200, CssLengthUnit.px));
      expect(style.height, const CssLength(80, CssLengthUnit.px));
      expect(style.padding?.top, const CssLength(8, CssLengthUnit.px));
    });

    test('a huge exponent font size is clamped like other huge sizes', () {
      final style = _resolve('<div style="font-size:1e6px">x</div>');
      expect(style.fontSize, StyleResolver.maxFontSize);
    });

    test('overflowing numbers never reach the style', () {
      final style = _resolve(
        '<div style="width:10px;width:1e400px;margin-left:3px;'
        'margin-left:-1e999em;opacity:1e999;line-height:1e999">x</div>',
      );
      expect(style.width, const CssLength(10, CssLengthUnit.px));
      expect(style.margin?.left, const CssLength(3, CssLengthUnit.px));
      expect(style.opacity, isNull);
      expect(style.lineHeight, isNull);
    });
  });

  group('email shorthands with any unit', () {
    testWidgets('Outlook margin:0cm removes the UA paragraph margins', (
      tester,
    ) async {
      // Chrome: the two 20px lines touch (no 16px paragraph margins).
      await _pump(
        tester,
        '<p class="MsoNormal" style="margin:0cm 0cm 0cm 0cm">Alpha</p>'
        '<p class="MsoNormal" style="margin:0in;margin-bottom:.0001pt">'
        'Bravo</p><p style="margin:0mm">Charlie</p>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom,
        closeTo(0, 0.01),
      );
      expect(
        _rect(tester, 'Charlie').top - _rect(tester, 'Bravo').bottom,
        closeTo(0, 0.01),
      );
    });

    testWidgets('Outlook padding:3.0pt 0in 0in 0in pads the top by 4px', (
      tester,
    ) async {
      // Chrome: 3pt = 4px of padding above "Bravo".
      await _pump(
        tester,
        '<div>Alpha</div>'
        '<div style="padding:3.0pt 0in 0in 0in">Bravo</div>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom,
        closeTo(4, 0.01),
      );
    });

    testWidgets('a Gmail quote keeps its ex inset instead of UA margins', (
      tester,
    ) async {
      // Chrome (Arial 16px, ex = 8.3px): margin-left 6.6px + 1px border +
      // padding 8.3px = text at 15.9px, flush with the lines around it. Here
      // 1ex is 8px: 6.4 + 1 + 8 = 15.4px; no 40px UA blockquote margins.
      await _pump(
        tester,
        '<div>Alpha</div><blockquote class="gmail_quote" '
        'style="margin:0px 0px 0px 0.8ex;border-left:1px solid #ccc;'
        'padding-left:1ex">Bravo</blockquote><div>Charlie</div>',
      );
      final alpha = _rect(tester, 'Alpha');
      final bravo = _rect(tester, 'Bravo');
      final charlie = _rect(tester, 'Charlie');
      expect(bravo.left - alpha.left, closeTo(15.4, 0.01));
      expect(bravo.top - alpha.bottom, closeTo(0, 0.01));
      expect(charlie.top - bravo.bottom, closeTo(0, 0.01));
    });

    testWidgets('a 50vw box is half the view wide', (tester) async {
      // Chrome in a 400px viewport: 200px.
      await _pump(
        tester,
        '<div style="width:50vw;background:#eee">Alpha</div>',
      );
      final box = tester.getSize(
        find
            .ancestor(
              of: find.textContaining('Alpha'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(box.width, closeTo(200, 0.01));
    });
  });
}

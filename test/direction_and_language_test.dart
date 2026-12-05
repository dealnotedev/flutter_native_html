import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/bidi_direction.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// The `dir` attribute (with `dir=auto`, HTML "the directionality"), the
// logical `text-align` values, and the `lang` attribute. Expected values
// are Chrome's.

// Invisible bidi controls, built from their code points so that the
// source stays readable.
final _rli = String.fromCharCode(0x2067);
final _pdi = String.fromCharCode(0x2069);
final _rlm = String.fromCharCode(0x200f);
final _lrm = String.fromCharCode(0x200e);

/// Resolves [selector] in [html] through its ancestors, as the builder does.
HtmlStyle _style(String html, String selector, {String css = ''}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16, textDirection: TextDirection.ltr),
  );
  final element = document.querySelector(selector)!;
  final path = <dom.Element>[];
  for (dom.Element? e = element; e != null; e = e.parent) {
    if (e.localName == 'html') break;
    path.insert(0, e);
  }
  var parent = resolver.rootStyle.inheritedOnly();
  late HtmlStyle style;
  for (final e in path) {
    style = resolver.resolve(e, parent);
    parent = style.inheritedOnly();
  }
  return style;
}

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: SingleChildScrollView(
        child: HtmlEmailView(
          html: html,
          config: const HtmlRenderConfig(enableTextSelection: false),
        ),
      ),
    ),
  ),
);

RichText _paragraph(WidgetTester tester, String containing) => tester
    .widgetList<RichText>(find.byType(RichText))
    .firstWhere((rich) => rich.text.toPlainText().contains(containing));

TextStyle _span(WidgetTester tester, String text) {
  TextSpan? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) found = span;
      return true;
    });
  }
  return found!.style!;
}

void main() {
  group('dir=auto', () {
    test('takes the direction of the first strong character', () {
      expect(
        _style('<div dir="auto">שלום world</div>', 'div').textDirection,
        TextDirection.rtl,
      );
      expect(
        _style('<div dir="auto">مرحبا</div>', 'div').textDirection,
        TextDirection.rtl,
      );
      expect(
        _style('<div dir="auto">123 Hello שלום</div>', 'div').textDirection,
        TextDirection.ltr,
      );
      // Digits, punctuation and Arabic-Indic digits are not strong.
      expect(
        _style('<div dir="auto">١٢٣ - (42) שלום</div>', 'div').textDirection,
        TextDirection.rtl,
      );
    });

    test('skips bdi, script, style and dir-attributed descendants', () {
      expect(
        _style(
          '<div dir="auto"><bdi>שלום</bdi><span dir="rtl">עולם</span>'
              '<style>p{}</style> hello</div>',
          'div',
        ).textDirection,
        TextDirection.ltr,
      );
    });

    test('skips isolated runs in the text', () {
      // U+2067 RLI … U+2069 PDI isolates "abc"; the first strong character
      // outside it is Hebrew.
      expect(
        _style(
          '<div dir="auto">${_rli}abc$_pdi שלום</div>',
          'div',
        ).textDirection,
        TextDirection.rtl,
      );
    });

    test(
      'is left-to-right without a strong character, whatever the parent',
      () {
        expect(
          _style(
            '<div dir="rtl"><p dir="auto">123</p></div>',
            'p',
          ).textDirection,
          TextDirection.ltr,
        );
      },
    );

    test('bdi without dir is auto', () {
      expect(
        _style('<p><bdi>שלום</bdi></p>', 'bdi').textDirection,
        TextDirection.rtl,
      );
      expect(
        _style('<p dir="rtl"><bdi>Name</bdi></p>', 'bdi').textDirection,
        TextDirection.ltr,
      );
    });

    test('dir on any element is inherited; CSS direction wins', () {
      expect(
        _style('<section dir="rtl"><p>x</p></section>', 'p').textDirection,
        TextDirection.rtl,
      );
      expect(
        _style('<p dir="rtl" style="direction:ltr">x</p>', 'p').textDirection,
        TextDirection.ltr,
      );
    });

    testWidgets('an RTL paragraph in a dir=auto container lays out RTL', (
      tester,
    ) async {
      await _pump(tester, '<div dir="auto">שלום, עולם</div>');
      final rich = _paragraph(tester, 'שלום');
      expect(rich.textDirection, TextDirection.rtl);
    });

    test('first strong character scanner', () {
      expect(BidiDirection.firstStrongDirection('  12, '), isNull);
      expect(
        BidiDirection.firstStrongDirection('${_rlm}123'),
        TextDirection.rtl,
      );
      expect(BidiDirection.firstStrongDirection(_lrm), TextDirection.ltr);
      expect(BidiDirection.firstStrongDirection('日本'), TextDirection.ltr);
    });
  });

  group('logical text-align', () {
    test('start and end resolve against the direction', () {
      // Chrome: start is right and end is left in RTL.
      expect(
        _style('<p dir="rtl" style="text-align:start">x</p>', 'p').textAlign,
        TextAlign.right,
      );
      expect(
        _style('<p dir="rtl" style="text-align:end">x</p>', 'p').textAlign,
        TextAlign.left,
      );
      expect(
        _style('<p style="text-align:end">x</p>', 'p').textAlign,
        TextAlign.right,
      );
    });

    test('an inherited start resolves in each descendant', () {
      // `start` is inherited as a keyword: an RTL child of a `start` block
      // aligns right.
      final rtl = _style(
        '<div style="text-align:start"><p dir="rtl">x</p></div>',
        'p',
      );
      expect(rtl.textAlign, TextAlign.right);
      expect(rtl.logicalTextAlign, TextAlign.start);
    });

    test('match-parent takes the parent resolution', () {
      // The parent's start is right (RTL); the LTR child keeps right.
      expect(
        _style(
          '<div dir="rtl" style="text-align:start">'
              '<p dir="ltr" style="text-align:match-parent">x</p></div>',
          'p',
        ).textAlign,
        TextAlign.right,
      );
    });

    test('-webkit- alignments also align block children', () {
      final centred = _style(
        '<div style="text-align:-webkit-center">x</div>',
        'div',
      );
      expect(centred.textAlign, TextAlign.center);
      expect(centred.legacyTextAlign, isTrue);
      expect(
        _style(
          '<div style="text-align:-webkit-right">x</div>',
          'div',
        ).textAlign,
        TextAlign.right,
      );
    });

    testWidgets('an RTL start paragraph is right-aligned', (tester) async {
      await _pump(
        tester,
        '<div dir="rtl" style="text-align:start">שלום</div>'
        '<div style="text-align:end">Ends</div>',
      );
      expect(_paragraph(tester, 'שלום').textAlign, TextAlign.right);
      expect(_paragraph(tester, 'Ends').textAlign, TextAlign.right);
    });
  });

  group('lang', () {
    test('lang sets the locale; it is inherited', () {
      expect(
        _style('<div lang="ja"><p>x</p></div>', 'p').locale,
        const Locale('ja'),
      );
      expect(
        _style('<p lang="zh-Hant-TW">x</p>', 'p').locale,
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hant',
          countryCode: 'TW',
        ),
      );
      expect(
        _style('<p lang="en_us">x</p>', 'p').locale,
        const Locale('en', 'US'),
      );
    });

    test('lang="" makes the language unknown; xml:lang is read', () {
      expect(
        _style('<div lang="ja"><p lang="">x</p></div>', 'p').locale,
        isNull,
      );
      expect(
        _style('<div lang="ja"><p xml:lang="ko">x</p></div>', 'p').locale,
        const Locale('ko'),
      );
    });

    testWidgets('text carries the locale', (tester) async {
      await _pump(
        tester,
        '<html lang="ja"><body><p>直角</p><p lang="zh-CN">直线</p>'
        '</body></html>',
      );
      // The same Han code points select Japanese or Chinese glyphs.
      expect(_span(tester, '直角').locale, const Locale('ja'));
      expect(_span(tester, '直线').locale, const Locale('zh', 'CN'));
    });
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/list_counter_styles.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_native_html/src/rendering/layout/list_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// The user-agent style sheet (WHATWG HTML Rendering §15.3, Chrome's
// html.css). Geometry is measured in a 400px wide view with 16px text on
// 20px lines; the expected values are what Chrome lays out for the same
// markup.

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html: '<div style="font-size:16px;line-height:20px">$html</div>',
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

double _left(WidgetTester tester, String text) =>
    _rect(tester, text).left - tester.getRect(find.byType(HtmlEmailView)).left;

TextSpan? _span(WidgetTester tester, String text) {
  TextSpan? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) found = span;
      return true;
    });
  }
  return found;
}

String? _paragraph(WidgetTester tester, String containing) {
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    final text = rich.text.toPlainText();
    if (text.contains(containing)) return text;
  }
  return null;
}

/// The computed style of the first [tag] in [html], children of a 16px
/// parent.
HtmlStyle _style(String html, String tag, {HtmlStyle? inherited}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(''),
    rootStyle: const HtmlStyle(fontSize: 16),
  );
  final element = document.querySelector(tag)!;
  return _resolvePath(resolver, element, inherited);
}

HtmlStyle _resolvePath(
  StyleResolver resolver,
  dom.Element element,
  HtmlStyle? inherited,
) {
  final path = <dom.Element>[];
  for (dom.Element? e = element; e != null; e = e.parent) {
    if (e.localName == 'body' || e.localName == 'html') break;
    path.insert(0, e);
  }
  var parent = inherited ?? const HtmlStyle(fontSize: 16);
  late HtmlStyle style;
  for (final e in path) {
    style = resolver.resolve(e, parent);
    parent = style.inheritedOnly();
  }
  return style;
}

void main() {
  group('blocks', () {
    for (final tag in [
      'address',
      'article',
      'aside',
      'footer',
      'header',
      'hgroup',
      'main',
      'nav',
      'section',
      'search',
      'figcaption',
      'summary',
      'legend',
      'fieldset',
      'center',
      'listing',
      'xmp',
    ]) {
      testWidgets('<$tag> is a block', (tester) async {
        // Chrome: "Before", the element and "After" are three lines.
        await _pump(tester, 'Before<$tag>Inside</$tag>After');
        expect(find.text('Before'), findsOneWidget);
        expect(find.text('Inside'), findsOneWidget);
        expect(find.text('After'), findsOneWidget);
        expect(
          _rect(tester, 'Inside').top,
          greaterThanOrEqualTo(_rect(tester, 'Before').bottom),
        );
      });
    }

    test('<plaintext> is a preformatted block', () {
      // The parser turns everything after `<plaintext>` into its text, so
      // only its computed style is checked.
      final style = _style('<plaintext>x', 'plaintext');
      expect(style.display, CssDisplay.block);
      expect(style.whiteSpace, CssWhiteSpace.pre);
    });

    testWidgets('<dialog> shows only when open', (tester) async {
      await _pump(
        tester,
        '<dialog>Closed dialog</dialog><dialog open>Open dialog</dialog>',
      );
      expect(find.textContaining('Closed dialog'), findsNothing);
      expect(find.textContaining('Open dialog'), findsOneWidget);
    });

    testWidgets('<address> is an italic block', (tester) async {
      await _pump(tester, 'Write to<address>1 Example Street</address>');
      expect(
        _span(tester, '1 Example Street')!.style!.fontStyle,
        FontStyle.italic,
      );
      expect(find.text('Write to'), findsOneWidget);
    });
  });

  group('box defaults', () {
    testWidgets('blockquote and figure: margin 1em 40px', (tester) async {
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p><blockquote>Quoted</blockquote>'
        '<figure>Figure</figure><p style="margin:0">Omega</p>',
      );
      // Chrome: left 40px; the 16px margins collapse between the blocks.
      expect(_left(tester, 'Quoted'), 40);
      expect(_left(tester, 'Figure'), 40);
      expect(_rect(tester, 'Quoted').top - _rect(tester, 'Alpha').bottom, 16);
      expect(_rect(tester, 'Figure').top - _rect(tester, 'Quoted').bottom, 16);
      expect(_rect(tester, 'Omega').top - _rect(tester, 'Figure').bottom, 16);
    });

    testWidgets('dl has 1em margins, dd 40px, dt is not bold', (tester) async {
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p><dl><dt>Term</dt><dd>Definition</dd>'
        '</dl><p style="margin:0">Omega</p>',
      );
      // Chrome: dl { margin-block: 1em }, dd { margin-inline-start: 40px }.
      expect(_rect(tester, 'Term').top - _rect(tester, 'Alpha').bottom, 16);
      expect(
        _rect(tester, 'Omega').top - _rect(tester, 'Definition').bottom,
        16,
      );
      expect(_left(tester, 'Term'), 0);
      expect(_left(tester, 'Definition'), 40);
      expect(
        _span(tester, 'Term')!.style!.fontWeight ?? FontWeight.normal,
        FontWeight.normal,
      );
    });

    testWidgets('a list nested in a list has no vertical margins', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul><li>Outer<ul><li>Inner</li></ul></li></ul>'
        '<p style="margin:0">After</p>',
      );
      // Chrome: the inner list starts right under "Outer" and the outer
      // list's 16px bottom margin separates "After".
      expect(_rect(tester, 'Inner').top - _rect(tester, 'Outer').bottom, 0);
      expect(_rect(tester, 'After').top - _rect(tester, 'Inner').bottom, 16);
      expect(_left(tester, 'Inner') - _left(tester, 'Outer'), 40);
    });

    for (final tag in ['menu', 'dir']) {
      testWidgets('<$tag> is a bulleted list like <ul>', (tester) async {
        await _pump(tester, '<$tag><li>First item</li></$tag>');
        // Chrome: a disc marker and 40px of padding. Like Chrome, the
        // renderer draws the disc as a shape, not as a font's bullet.
        expect(
          find.byWidgetPredicate(
            (w) => w is CssListMarkerSymbol && w.symbol == CssMarkerSymbol.disc,
          ),
          findsOneWidget,
        );
        expect(_left(tester, 'First item'), 40);
      });
    }

    test('headings: Chrome sizes and margins', () {
      // Chrome (16px parent): font-size 32, 24, 18.72, 16, 13.28, 10.72px;
      // margin-block 21.44, 19.92, 18.72, 21.28, 22.18, 24.98px.
      const expected = {
        'h1': (32.0, 21.44),
        'h2': (24.0, 19.92),
        'h3': (18.72, 18.72),
        'h4': (16.0, 21.28),
        'h5': (13.28, 22.1776),
        'h6': (10.72, 24.9776),
      };
      for (final MapEntry(key: tag, value: (size, margin))
          in expected.entries) {
        final style = _style('<$tag>Title</$tag>', tag);
        expect(style.fontSize, closeTo(size, 0.01), reason: tag);
        expect(style.fontWeight, FontWeight.bold, reason: tag);
        final top = style.margin!.top!.resolve(
          fontSize: style.fontSize!,
          rootFontSize: 16,
        )!;
        expect(top, closeTo(margin, 0.01), reason: tag);
      }
    });
  });

  group('phrasing', () {
    test('italic and bolder', () {
      for (final tag in ['i', 'em', 'cite', 'dfn', 'var', 'address']) {
        expect(
          _style('<$tag>x</$tag>', tag).fontStyle,
          FontStyle.italic,
          reason: tag,
        );
      }
      for (final tag in ['b', 'strong']) {
        // `bolder`: normal (400) → 700, bold (700) → 900.
        expect(_style('<$tag>x</$tag>', tag).fontWeight, FontWeight.w700);
        expect(
          _style(
            '<$tag>x</$tag>',
            tag,
            inherited: const HtmlStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ).fontWeight,
          FontWeight.w900,
        );
      }
    });

    test('small, big, sub and sup scale by 1.2', () {
      // Chrome: `smaller` is 16 / 1.2 = 13.33px, `larger` 19.2px.
      expect(
        _style('<small>x</small>', 'small').fontSize,
        closeTo(13.333, 0.01),
      );
      expect(_style('<big>x</big>', 'big').fontSize, closeTo(19.2, 0.01));
      final sub = _style('<sub>x</sub>', 'sub');
      expect(sub.fontSize, closeTo(13.333, 0.01));
      expect(sub.verticalAlign, 'sub');
      final sup = _style('<sup>x</sup>', 'sup');
      expect(sup.fontSize, closeTo(13.333, 0.01));
      expect(sup.verticalAlign, 'super');
    });

    testWidgets('sub and sup shift by the parent font size', (tester) async {
      await _pump(
        tester,
        '<p style="font-size:30px;line-height:60px">x<sup>2</sup>y<sub>3</sub>'
        '</p>',
      );
      // Chrome: `sub` lowers the baseline by 30/5 + 1 = 7px, `super` raises
      // it by 30/3 + 1 = 11px; both are 25px text, so their boxes are 18px
      // apart.
      expect(
        tester.getRect(find.text('3')).top - tester.getRect(find.text('2')).top,
        closeTo(18, 0.01),
      );
    });

    test('monospace families', () {
      for (final tag in [
        'code',
        'kbd',
        'samp',
        'tt',
        'pre',
        'listing',
        'xmp',
        'plaintext',
      ]) {
        expect(_style('<$tag>x</$tag>', tag).fontFamilies, [
          'monospace',
        ], reason: tag);
      }
      expect(_style('<pre>x</pre>', 'pre').whiteSpace, CssWhiteSpace.pre);
      expect(_style('<xmp>x</xmp>', 'xmp').whiteSpace, CssWhiteSpace.pre);
      expect(_style('<nobr>x</nobr>', 'nobr').whiteSpace, CssWhiteSpace.nowrap);
    });

    test('decorations', () {
      for (final tag in ['u', 'ins']) {
        expect(
          _style('<$tag>x</$tag>', tag).textDecoration,
          TextDecoration.underline,
        );
      }
      for (final tag in ['s', 'strike', 'del']) {
        expect(
          _style('<$tag>x</$tag>', tag).textDecoration,
          TextDecoration.lineThrough,
        );
      }
      for (final tag in ['abbr', 'acronym']) {
        // `abbr[title] { text-decoration: dotted underline }`.
        final titled = _style('<$tag title="T">x</$tag>', tag);
        expect(titled.textDecoration, TextDecoration.underline);
        expect(titled.textDecorationStyle, TextDecorationStyle.dotted);
        expect(_style('<$tag>x</$tag>', tag).textDecoration, isNull);
      }
    });

    testWidgets('mark is black on yellow', (tester) async {
      await _pump(tester, '<p style="color:#888888">A <mark>marked</mark></p>');
      final style = _span(tester, 'marked')!.style!;
      expect(style.color, const Color(0xff000000));
      // The background is drawn by the inline span.
      bool yellow(InlineSpan span) =>
          span.style?.backgroundColor == const Color(0xffffff00) ||
          (span is TextSpan && (span.children ?? const []).any(yellow));
      expect(
        tester
            .widgetList<RichText>(find.byType(RichText))
            .any((rich) => yellow(rich.text)),
        isTrue,
      );
    });

    testWidgets('abbr[title] text is dotted-underlined', (tester) async {
      await _pump(tester, '<p>The <abbr title="World Health">WHO</abbr></p>');
      final style = _span(tester, 'WHO')!.style!;
      expect(style.decoration, TextDecoration.underline);
      expect(style.decorationStyle, TextDecorationStyle.dotted);
    });
  });

  group('not rendered', () {
    testWidgets('[hidden] and template content are not rendered', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p hidden>Secret paragraph</p>'
        '<span hidden="until-found">Found later</span>'
        '<template><p>Template paragraph</p></template>'
        '<p>Visible paragraph</p>',
      );
      expect(find.textContaining('Secret paragraph'), findsNothing);
      expect(find.textContaining('Found later'), findsNothing);
      expect(find.textContaining('Template paragraph'), findsNothing);
      expect(find.textContaining('Visible paragraph'), findsOneWidget);
    });

    test('author CSS can show a [hidden] element', () {
      // `[hidden] { display: none }` is a user-agent rule.
      final document = html_parser.parse(
        '<p hidden style="display:block">x</p>',
      );
      final resolver = StyleResolver(
        stylesheet: CssParser.parseStylesheet(''),
        rootStyle: const HtmlStyle(fontSize: 16),
      );
      final style = resolver.resolve(
        document.querySelector('p')!,
        const HtmlStyle(),
      );
      expect(style.display, CssDisplay.block);
    });
  });

  group('quotes', () {
    testWidgets('<q> adds curly quotes; nested levels alternate', (
      tester,
    ) async {
      await _pump(tester, '<p>He said <q>go <q>now</q> please</q>.</p>');
      // Chrome (quotes: auto, no lang): “go ‘now’ please”.
      expect(_paragraph(tester, 'He said'), 'He said “go ‘now’ please”.');
    });

    testWidgets('quotation marks follow the language', (tester) async {
      await _pump(
        tester,
        '<p lang="de">Er sagte <q>Hallo</q></p>'
        '<p lang="ja">彼は<q>こんにちは</q></p>',
      );
      expect(_paragraph(tester, 'Er sagte'), 'Er sagte „Hallo“');
      expect(_paragraph(tester, '彼は'), '彼は「こんにちは」');
    });

    testWidgets('quotes:none removes them', (tester) async {
      await _pump(tester, '<p>A <q style="quotes:none">bare</q> quote</p>');
      expect(_paragraph(tester, 'bare'), 'A bare quote');
    });
  });

  group('bidi isolation', () {
    test('bdi isolates, bdo overrides, [dir] isolates', () {
      expect(_style('<bdi>x</bdi>', 'bdi').unicodeBidi, CssUnicodeBidi.isolate);
      expect(
        _style('<bdo dir="rtl">x</bdo>', 'bdo').unicodeBidi,
        CssUnicodeBidi.bidiOverride,
      );
      expect(
        _style('<span dir="rtl">x</span>', 'span').unicodeBidi,
        CssUnicodeBidi.isolate,
      );
      expect(_style('<span>x</span>', 'span').unicodeBidi, isNull);
      expect(
        _style(
          '<span style="unicode-bidi:plaintext">x</span>',
          'span',
        ).unicodeBidi,
        CssUnicodeBidi.plaintext,
      );
    });
  });
}

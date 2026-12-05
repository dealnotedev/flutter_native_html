import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_stylesheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

const _html = '<div id="box" class="box"><p id="x" class="p">text</p></div>';

/// The `color` [css] gives `<p id="x">` at [width].
String? _color(String css, {double width = 600}) {
  final element = html_parser.parse(_html).querySelector('#x')!;
  return CssParser.parseStylesheet(
    css,
  ).declarationsFor(element, width).values['color'];
}

void main() {
  // Expected colours are what Chrome computes for `#x` with the same
  // stylesheet in a 600px-wide viewport.
  group('@supports', () {
    for (final (condition, applies) in <(String, bool)>[
      ('(display: flex)', true),
      ('(DISPLAY: flex)', true),
      ('(color: red !important)', true),
      ('(--brand: #fff)', true),
      ('(frobnicate: 1)', false),
      ('not (display: flex)', false),
      ('not (frobnicate: 1)', true),
      ('(display: flex) and (color: red)', true),
      ('(display: flex) and (frobnicate: 1)', false),
      ('(frobnicate: 1) or (color: red)', true),
      ('(frobnicate: 1) or (zorg: 2)', false),
      ('((display: flex) or (zorg: 1)) and (not (zorg: 2))', true),
      ('(display: flex) and (color: red) or (zorg: 2)', false),
      ('not (display: flex) and (color: red)', false),
      ('selector(.a > .b)', true),
      // selector() parses :is() and :where() unforgivingly (Chrome 108+).
      ('selector(:is(p, :unknown-thing))', false),
      ('selector(:where(p, .a))', true),
      ('selector(p:unknown-thing)', false),
      ('selector(a, b)', false),
      ('not selector(p::unknown)', true),
      ('display: flex', false),
      ('(display)', false),
      ('(display:)', false),
      ('font-format(woff2)', false),
      // The unclosed `(` swallows the `{`: the at-rule has no block.
      ('(display: flex', false),
    ]) {
      test(condition, () {
        expect(
          _color('p { color: blue } @supports $condition { p { color: red } }'),
          applies ? 'red' : 'blue',
        );
      });
    }

    test('@media nested inside @supports', () {
      const css =
          '@supports (display: flex) { @media (max-width: 500px) '
          '{ p { color: red } } }';
      expect(_color(css, width: 400), 'red');
      expect(_color(css, width: 600), isNull);
    });

    test('@supports nested inside @media', () {
      const css =
          '@media (max-width: 500px) { @supports (display: flex) '
          '{ p { color: red } } }';
      expect(_color(css, width: 400), 'red');
      expect(_color(css, width: 600), isNull);
    });
  });

  group('@layer', () {
    test('unlayered rules beat layered ones of any specificity', () {
      expect(
        _color('@layer base { #x.p { color: red } } p { color: blue }'),
        'blue',
      );
    });

    test('later layers beat earlier ones', () {
      expect(
        _color('@layer a { #x { color: red } } @layer b { p { color: blue } }'),
        'blue',
      );
    });

    test('a statement fixes the layer order', () {
      expect(
        _color(
          '@layer b, a; @layer a { p { color: red } } '
          '@layer b { #x { color: blue } }',
        ),
        'red',
      );
    });

    test('the first declaration of a layer fixes its position', () {
      expect(
        _color(
          '@layer a { p { color: red } } @layer b { p { color: blue } } '
          '@layer a { p { color: green } }',
        ),
        'blue',
      );
    });

    test('anonymous layers are ordered by appearance', () {
      expect(
        _color('@layer { #x { color: red } } @layer { p { color: blue } }'),
        'blue',
      );
      // Each anonymous block is a new layer, so it never merges with another.
      expect(
        _color(
          '@layer { p { color: red } } @layer named { p { color: blue } } '
          '@layer { p { color: green } }',
        ),
        'green',
      );
    });

    test("a layer's own rules beat its sublayers", () {
      expect(
        _color(
          '@layer outer { @layer inner { #x { color: red } } '
          'p { color: blue } }',
        ),
        'blue',
      );
    });

    test('dotted names address nested layers', () {
      expect(
        _color(
          '@layer outer.inner { p { color: red } } '
          '@layer outer { @layer inner { #x { color: green } } }',
        ),
        'green',
      );
      expect(
        _color(
          '@layer outer { @layer a, b; } @layer outer.b { p { color: red } } '
          '@layer outer.a { #x { color: blue } }',
        ),
        'red',
      );
    });

    test('!important declarations reverse the layer order', () {
      expect(
        _color(
          '@layer base { p { color: red !important } } '
          'p { color: blue !important }',
        ),
        'red',
      );
      expect(
        _color(
          '@layer a, b; @layer a { p { color: red !important } } '
          '@layer b { #x { color: blue !important } }',
        ),
        'red',
      );
      // A normal unlayered declaration still loses to a layered important.
      expect(
        _color('@layer a { p { color: red !important } } #x { color: blue }'),
        'red',
      );
    });

    test('@media nested inside @layer', () {
      const css =
          '@layer theme { @media (max-width: 500px) { p { color: red } } } '
          '@layer base { p { color: blue } }';
      // `theme` was declared first, so `base` wins where both apply.
      expect(_color(css, width: 400), 'blue');
      expect(_color('@layer base, theme; $css', width: 400), 'red');
    });

    test('an invalid layer name drops its block', () {
      expect(
        _color('p { color: blue } @layer a b { p { color: red } }'),
        'blue',
      );
      expect(
        _color('p { color: blue } @layer a, { p { color: red } }'),
        'blue',
      );
      expect(_color('@layer a.; p { color: blue }'), 'blue');
    });

    test('a stylesheet without layers stays unlayered', () {
      final sheet = CssParser.parseStylesheet('p { color: red }');
      expect(sheet.hasLayers, isFalse);
      expect(sheet.rules.single.layer, CssRule.unlayered);
    });
  });

  group('other at-rules', () {
    test('@container without a size container does not match', () {
      expect(
        _color(
          'p { color: blue } @container (min-width: 1px) { p { color: red } } '
          '@container card (width > 0) { p { color: red } }',
        ),
        'blue',
      );
    });

    for (final prelude in [
      '@charset "utf-8";',
      '@import url("https://example.com/a.css");',
      '@import "b.css" screen;',
      '@namespace svg url(http://www.w3.org/2000/svg);',
      '@page { margin: 1cm } @page :first { margin-top: 2cm }',
      '@keyframes spin { from { color: red } to { color: green } }',
      '@-webkit-keyframes spin { 0% { color: red } 100% { color: green } }',
      '@font-feature-values Example { @swash { fancy: 1 } }',
      '@property --x { syntax: "<color>"; inherits: false; '
          'initial-value: red }',
      '@counter-style thumbs { system: cyclic; symbols: "*"; }',
      '@unknown-rule foo { p { color: red } }',
      '@unknown-statement foo bar;',
      '@media { p { color: green } } p { color: red }',
    ]) {
      test('$prelude leaves later rules intact', () {
        final css = '$prelude p { color: blue }';
        expect(_color(css), 'blue');
        // Rules before the at-rule apply too.
        expect(_color('#x { color: navy } $prelude'), 'navy');
      });
    }

    test('@font-face rules are collected, not applied', () {
      final sheet = CssParser.parseStylesheet('''
@font-face {
  font-family: "Example Sans";
  src: url(https://example.com/example.woff2) format("woff2"),
       url(https://example.com/example.woff) format("woff");
  font-weight: 400 700;
  FONT-DISPLAY: swap;
}
@media (max-width: 600px) {
  @font-face { font-family: Narrow; src: local(Narrow) }
}
@supports (frobnicate: 1) { @font-face { font-family: Unsupported } }
@layer fonts { @font-face { font-family: Layered } }
@font-face { }
p { font-family: "Example Sans", sans-serif }
''');
      expect(sheet.rules, hasLength(1));
      expect(sheet.fontFaces, hasLength(3));
      final face = sheet.fontFaces.first;
      expect(face.family, '"Example Sans"');
      expect(face.source, startsWith('url(https://example.com/example.woff2)'));
      expect(face.source, endsWith('format("woff")'));
      expect(face.descriptors['font-weight'], '400 700');
      expect(face.descriptors['font-display'], 'swap');
      expect(face.media, isNull);
      final narrow = sheet.fontFaces[1];
      expect(narrow.family, 'Narrow');
      // The loader decides with the face's @media condition.
      expect(
        narrow.media!.matches(const CssMediaEnvironment(width: 400)),
        isTrue,
      );
      expect(
        narrow.media!.matches(const CssMediaEnvironment(width: 700)),
        isFalse,
      );
      expect(sheet.fontFaces.last.family, 'Layered');
    });
  });

  testWidgets('@supports and @layer style a rendered message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: HtmlEmailView(
              html: '''
<style>
  @layer reset, theme;
  @layer theme { .box { height: 40px; background: #00ff00 } }
  @layer reset { .box { height: 10px; background: #0000ff } }
  @supports (display: flex) { .box { width: 120px } }
  @supports not (display: flex) { .box { width: 10px } }
  @container (min-width: 1px) { .box { height: 90px } }
</style>
<div class="box"></div>''',
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      ),
    );
    // Chrome: the theme layer wins (40px, green) and @supports adds the
    // 120px width; @container never applies here.
    final box = tester.getRect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xff00ff00),
      ),
    );
    expect(box.size, const Size(120, 40));
  });

  testWidgets(
    'named container uses its content width, then updates on resize',
    (tester) async {
      const html = '''
<style>
  .outer { container-type: inline-size; container-name: card; width: 80%; }
  .inner { container-type: inline-size; width: 100px; }
  .box { height: 20px; background: #00ff00; }
  @container card (min-width: 240px) { .box { height: 40px; } }
  @container (min-width: 200px) { .box { height: 90px; } }
</style>
<div class="outer"><div class="inner"><div class="box"></div></div></div>
''';
      Future<void> render(double width) => tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const HtmlEmailView(html: html),
            ),
          ),
        ),
      );
      final box = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xff00ff00),
      );
      await render(400);
      expect(tester.getSize(box).height, 40);
      await render(260);
      expect(tester.getSize(box).height, 20);
    },
  );
}

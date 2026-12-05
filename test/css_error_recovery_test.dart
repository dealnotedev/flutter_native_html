import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// The author declarations [css] gives the element matching [selector] in
/// [html].
Map<String, String> _declarations(String css, String html, String selector) {
  final element = html_parser.parse(html).querySelector(selector)!;
  return CssParser.parseStylesheet(css).declarationsFor(element, 600).values;
}

Widget _host(String html) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        child: HtmlEmailView(
          html: html,
          config: const HtmlRenderConfig(enableTextSelection: false),
        ),
      ),
    ),
  ),
);

Rect _boxOf(WidgetTester tester, Color color) => tester.getRect(
  find.byWidgetPredicate(
    (widget) =>
        widget is Container &&
        widget.decoration is BoxDecoration &&
        (widget.decoration! as BoxDecoration).color == color,
  ),
);

void main() {
  group('a bad string ends only its own declaration', () {
    test('an unterminated quote recovers at the next line', () {
      const css = '''
        .a { font-family: 'Open Sans;
             color: red; font-weight: bold }
        .b { color: blue }
      ''';
      const html = '<p class="a b">x</p>';
      // Chrome: the bad string runs to the end of its line; the declaration
      // it is in ends at the next `;` and is dropped; the rest applies.
      final values = _declarations(css, html, 'p');
      expect(values['font-family'], isNull);
      expect(values['font-weight'], 'bold');
      expect(values['color'], 'blue');
    });

    test('an escaped backslash closes its string', () {
      const css = r'.a { content: "\\"; color: red } .b { font-weight: bold }';
      final values = _declarations(css, '<p class="a b">x</p>', 'p');
      expect(values['color'], 'red');
      expect(values['font-weight'], 'bold');
    });

    test('a brace inside a quoted attribute value is text', () {
      const css = 'a[title="{"] { color: red } p { color: blue }';
      expect(_declarations(css, '<a title="{">x</a>', 'a')['color'], 'red');
      expect(_declarations(css, '<p>x</p>', 'p')['color'], 'blue');
    });

    testWidgets('rules after a bad string still lay out', (tester) async {
      await tester.pumpWidget(
        _host('''
<style>
  .card { font-family: 'Open Sans;
          height: 10px; }
  .box { height: 40px; background: #ff0000 }
</style>
<div class="box"></div>'''),
      );
      // Chrome: the .box rule survives the bad string above it: 40px tall.
      expect(_boxOf(tester, const Color(0xffff0000)).height, 40);
    });
  });

  group('declaration recovery', () {
    for (final (name, css, expected)
        in <(String, String, Map<String, String?>)>[
          (
            'a declaration without a colon is skipped',
            'p { color red; font-weight: bold }',
            {'color': null, 'font-weight': 'bold'},
          ),
          (
            'IE hacks are skipped up to the next semicolon',
            'p { *zoom: 1; _height: 1px; color: red }',
            {'color': 'red'},
          ),
          (
            'a nested rule is skipped past its block',
            'p { .x { color: blue } color: red }',
            {'color': 'red'},
          ),
          (
            'a bad url drops its declaration only',
            'p { background-image: url(a b.png); color: red }',
            {'background-image': null, 'color': 'red'},
          ),
          (
            'an unmatched parenthesis drops its declaration',
            'p { color: red); font-weight: bold }',
            {'color': null, 'font-weight': 'bold'},
          ),
          (
            'an at-rule inside a block is skipped',
            'p { @apply --x; color: red }',
            {'color': 'red'},
          ),
          (
            'property names resolve escapes and ignore case',
            r'p { c\olor: red; FONT-WEIGHT: bold }',
            {'color': 'red', 'font-weight': 'bold'},
          ),
          (
            'comments inside values separate tokens',
            'p { margin: 1px/**/2px }',
            {'margin-top': '1px', 'margin-right': '2px'},
          ),
          (
            'an unclosed block ends at the end of the stylesheet',
            'p { color: red',
            {'color': 'red'},
          ),
        ]) {
      test(name, () {
        final values = _declarations(css, '<p>x</p>', 'p');
        expected.forEach((property, value) {
          expect(values[property], value, reason: property);
        });
      });
    }

    test('!important is read from tokens, comments and spaces included', () {
      final decls = CssParser.parseInlineDeclarations(
        'color: red /* why */ ! /* not */ IMPORTANT; width: 10px!important',
      );
      expect(decls.values['color'], 'red');
      expect(decls.important, containsAll(['color', 'width']));
      final plain = CssParser.parseInlineDeclarations('color: red important');
      expect(plain.important, isEmpty);
    });
  });

  group('rule recovery', () {
    test('an unknown at-rule is skipped with its block', () {
      const css =
          '@-moz-document url-prefix() { p { color: red } } '
          'p { font-weight: bold }';
      final values = _declarations(css, '<p>x</p>', 'p');
      expect(values['color'], isNull);
      expect(values['font-weight'], 'bold');
    });

    test('a stray semicolon makes the next selector invalid', () {
      // Chrome (CSS Syntax): the `;` belongs to the next rule's prelude, so
      // `; .b` is not a selector and that rule is dropped.
      const css =
          'p { color: red }; .b { font-weight: bold } .c { color: blue }';
      final values = _declarations(css, '<p class="b c">x</p>', 'p');
      expect(values['font-weight'], isNull);
      expect(values['color'], 'blue');
    });

    test('CDO and CDC around rules are ignored', () {
      const css = '<!-- p { color: red } --> .b { font-weight: bold }';
      final values = _declarations(css, '<p class="b">x</p>', 'p');
      expect(values['color'], 'red');
      expect(values['font-weight'], 'bold');
    });

    test('a prelude without a block at the end is dropped', () {
      final sheet = CssParser.parseStylesheet('p { color: red } a, b');
      expect(sheet.rules.length, 1);
    });

    test('statement at-rules end at their semicolon', () {
      const css =
          '@import url("https://example.com/a.css") screen; '
          '@charset "utf-8"; @namespace svg url(http://www.w3.org/2000/svg); '
          'p { color: red }';
      expect(_declarations(css, '<p>x</p>', 'p')['color'], 'red');
    });
  });

  test('style attributes use the same declaration parser', () {
    final element = html_parser
        .parse(
          '''<p style="font-family:'Open Sans;\ncolor:red;font-weight:bold">x</p>''',
        )
        .querySelector('p')!;
    final decls = CssParser.parseInlineDeclarations(
      element.attributes['style']!,
    );
    // The bad string drops `font-family` and `color` (up to the `;`).
    expect(decls.values['font-family'], isNull);
    expect(decls.values['color'], isNull);
    expect(decls.values['font-weight'], 'bold');
    expect(element, isA<dom.Element>());
  });
}

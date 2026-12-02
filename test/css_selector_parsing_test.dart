import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

final dom.Document _document = html_parser.parse('''
<table class="body wide"><tr>
  <td id="first" class="cell a" data-x="one-two" lang="en-US">
    <a href="https://example.com/a,b" class="btn">Go</a>
  </td>
  <td class="cell b café" data-x="other">Two</td>
  <td class="cell c">Three</td>
</tr></table>
<div><p class="lead">One</p><p>Two</p><span>Three</span><em>Four</em></div>
''');

List<String> _matching(String selectorText) {
  final selector = CssSelector.tryParse(selectorText);
  expect(selector, isNotNull, reason: selectorText);
  return [
    for (final element in _document.querySelectorAll('*'))
      if (selector!.matches(element, CssMatchContext())) _describe(element),
  ];
}

String _describe(dom.Element element) {
  final id = element.id.isEmpty ? '' : '#${element.id}';
  final classes = element.classes.isEmpty
      ? ''
      : '.${element.classes.join('.')}';
  return '${element.localName}$id$classes';
}

void main() {
  group('supported selectors keep matching', () {
    for (final (selector, expected) in <(String, List<String>)>[
      ('td.cell[class="cell a"]', ['td#first.cell.a']),
      ('table[class~="wide"] td.c', ['td.cell.c']),
      ('[data-x^="one"]', ['td#first.cell.a']),
      (r'[data-x$=two]', ['td#first.cell.a']),
      ('[data-x*="the"]', ['td.cell.b.café']),
      ('[lang|=en]', ['td#first.cell.a']),
      ('[ data-x = "other" ]', ['td.cell.b.café']),
      ('a[href="https://example.com/a,b"]', ['a.btn']),
      ('*.btn', ['a.btn']),
      ('#first.cell', ['td#first.cell.a']),
      ('td:first-child', ['td#first.cell.a']),
      ('td:LAST-CHILD', ['td.cell.c']),
      ('td:nth-child(2n+1)', ['td#first.cell.a', 'td.cell.c']),
      ('a:link', ['a.btn']),
      ('div > p + p ~ em', ['em']),
      ('td:not(.a)', ['td.cell.b.café', 'td.cell.c']),
      ('.café', ['td.cell.b.café']),
    ]) {
      test(selector, () => expect(_matching(selector), expected));
    }
  });

  test('CSS whitespace (CR and FF included) separates compounds', () {
    for (final separator in ['\r', '\f', '\r\n', ' \t ']) {
      expect(_matching('div${separator}p.lead'), ['p.lead']);
    }
  });

  test('every :not() argument applies (Selectors 4)', () {
    // The former parser kept only the last `:not()`.
    expect(_matching('td:not(.a):not(.c)'), ['td.cell.b.café']);
    final specificity = CssSelector.tryParse('td:not(.a):not(#b)')!.specificity;
    expect(specificity, (1, 1, 1));
  });

  group('malformed or unsupported selectors are dropped without throwing', () {
    for (final selector in [
      '',
      '[',
      ']',
      'a[',
      'a[x=',
      'a[x="y]',
      'a[1x]',
      'a:',
      'a:not(',
      'a:not()',
      'a:first-child(1)',
      'a:nth-child',
      'a..b',
      '.',
      '#',
      'a(b)',
      'a*b',
      '[x]div',
      '${'[' * 1000}a',
      '[a${' ' * 1000}!]',
      ':not(:not(:not(:not(:not(.a)))))',
    ]) {
      test(
        '"${selector.length > 40 ? '${selector.substring(0, 40)}…' : selector}"',
        () {
          expect(() => CssSelector.tryParse(selector), returnsNormally);
          expect(CssSelector.tryParse(selector), isNull);
        },
      );
    }
  });

  group('selectors Chrome accepts parse (some never match)', () {
    // Each of these was rejected by the former parser; Chrome accepts them.
    for (final (selector, expected) in <(String, List<String>)>[
      // The `i` flag compares ASCII case-insensitively.
      ('td[data-x="ONE-TWO" i]', ['td#first.cell.a']),
      // `-x` is a valid identifier.
      ('a[-x]', []),
      ('a:not(.b .c)', ['a.btn']),
      // An escaped colon is part of the type name `a:b`.
      (r'a\:b', []),
      ('*|a', ['a.btn']),
      // Valid, but no element has two ids, hovers or generates boxes.
      ('#a#b', []),
      ('a:hover', []),
      ('::before', []),
      ('a::after', []),
    ]) {
      test(selector, () => expect(_matching(selector), expected));
    }
  });

  test(':not() nests up to the documented depth', () {
    var selector = '.a';
    for (var i = 0; i < CssSelector.maxNotDepth; i++) {
      selector = ':not($selector)';
    }
    expect(CssSelector.tryParse(selector), isNotNull);
    expect(CssSelector.tryParse(':not($selector)'), isNull);
  });

  test('selectors longer than maxLength are dropped', () {
    final atLimit = '.${'a' * (CssSelector.maxLength - 1)}';
    expect(CssSelector.tryParse(atLimit), isNotNull);
    expect(CssSelector.tryParse('$atLimit a'), isNull);
    // Surrounding whitespace does not count.
    expect(CssSelector.tryParse('  $atLimit\n'), isNotNull);
  });

  test('compound and simple-selector counts are capped', () {
    final compounds = List.filled(CssSelector.maxCompounds, 'td');
    expect(CssSelector.tryParse(compounds.join(' ')), isNotNull);
    expect(CssSelector.tryParse([...compounds, 'td'].join(' > ')), isNull);

    final simple = '.a' * CssSelector.maxSimpleSelectors;
    expect(CssSelector.tryParse('td$simple'), isNotNull);
    expect(CssSelector.tryParse('td$simple.a'), isNull);
  });

  test('a stylesheet keeps its valid rules around dropped selectors', () {
    // The unclosed `[` run comes last: like Chrome (CSS Syntax), it
    // swallows the rest of the stylesheet. `td:hover` is valid but never
    // matches, and the over-long selector is left out of its list.
    final sheet = CssParser.parseStylesheet('''
      td:hover, td.c, ${'.x' * 600} { color: blue }
      [a${' ' * 3000}x] { color: green }
      p.lead { color: black }
      ${'[' * 5000} { color: red }
    ''');
    expect(sheet.rules.length, 2);
    final cell = _document.querySelector('td.c')!;
    expect(
      sheet.declarationsFor(cell, 600).values,
      containsPair('color', 'blue'),
    );
  });
}

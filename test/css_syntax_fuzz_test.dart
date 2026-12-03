import 'dart:math';

import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_native_html/src/css/css_stylesheet.dart';
import 'package:flutter_native_html/src/css/css_tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

/// Characters and fragments with a meaning to the tokenizer, the rule
/// parser, selectors or media queries.
const _fragments = [
  'a',
  'Z',
  '-',
  '--',
  '_',
  '0',
  '9',
  '.',
  '+',
  'e',
  'E',
  '%',
  '#',
  '@',
  '!',
  '"',
  "'",
  r'\',
  '\n',
  '\r\n',
  '\f',
  '\t',
  ' ',
  '(',
  ')',
  '[',
  ']',
  '{',
  '}',
  ':',
  ';',
  ',',
  '/',
  '*',
  '<',
  '>',
  '=',
  '~',
  '|',
  '^',
  r'$',
  'url(',
  'URL(',
  '/*',
  '*/',
  '<!--',
  '-->',
  'é',
  '\u0000',
  '\ud800',
  '\u{1F600}',
  '\\\n',
  r'\0',
  r'\ffffff',
  r'\41 ',
  '@media',
  '@supports',
  '@layer',
  '@import',
  '@font-face',
  '@container',
  '@page',
  '!important',
  'var(',
  'calc(',
  'not',
  'and',
  'or',
  'only',
  'screen',
  'print',
  '12px',
  '1e3px',
  '2dppx',
  '50%',
  ' i]',
  ' s]',
  ':is(',
  ':has(',
  ':where(',
  ':not(',
  ':nth-child(',
  ' of ',
  '2n+1',
  '-n+3',
  '::before',
  ':hover',
  'selector(',
  '(width',
  '>=',
  '<=',
  '600px)',
  'color',
  'display',
  'flex',
  'p',
  'td',
  '.a',
  '#b',
  '[x',
  '="y"',
];

String _randomCss(Random random, int length) {
  final css = StringBuffer();
  while (css.length < length) {
    css.write(_fragments[random.nextInt(_fragments.length)]);
  }
  return css.toString();
}

List<String> _describe(List<CssToken> tokens) => [
  for (final token in tokens) '${token.start}:${token.end}:$token',
];

/// Checks the structural invariants of the tokens of [css].
void _checkTokens(String css) {
  final tokens = CssTokenizer.tokenize(css);
  expect(tokens.length, lessThanOrEqualTo(css.length));
  var previous = 0;
  for (final token in tokens) {
    expect(token.start, greaterThanOrEqualTo(previous));
    expect(token.end, greaterThan(token.start));
    expect(token.end, lessThanOrEqualTo(css.length));
    // Only comments lie between two tokens.
    final gap = css.substring(previous, token.start);
    expect(gap.isEmpty || gap.startsWith('/*'), isTrue, reason: gap);
    previous = token.end;
  }
  final tail = css.substring(previous);
  expect(tail.isEmpty || tail.startsWith('/*'), isTrue, reason: tail);

  // Every opener knows its closer (or that it runs to the end), and
  // skipping a token always moves forward.
  final list = CssTokenList(css);
  for (var i = 0; i < list.length; i++) {
    expect(list.skip(i), greaterThan(i));
    final close = list.closeOf(i);
    final expected = closingTokenType(list[i].type);
    if (expected != null && close < list.length) {
      expect(list[close].type, expected);
    }
  }
}

/// Checks that component values nest inside their parents' spans.
void _checkComponentValues(String css) {
  void check(List<CssComponentValue> values, int start, int end) {
    var previous = start;
    for (final value in values) {
      expect(value.start, greaterThanOrEqualTo(previous));
      expect(value.end, lessThanOrEqualTo(end));
      previous = value.end;
      switch (value) {
        case CssFunction(:final arguments):
          check(arguments, value.start, value.end);
        case CssSimpleBlock(:final content):
          check(content, value.start, value.end);
        case CssToken():
          break;
      }
    }
  }

  check(parseComponentValues(css), 0, css.length);
}

/// A comparable summary of a parsed stylesheet.
List<Object?> _summary(CssStylesheet sheet) => [
  for (final rule in sheet.rules) ...[
    rule.order,
    rule.layer,
    rule.selector.specificity,
    rule.declarations.values.toString(),
    rule.declarations.important.toString(),
  ],
  sheet.fontFaces.length,
];

const _budget = Duration(milliseconds: 250);

void main() {
  final document = html_parser.parse(
    '<div class="a" id="b"><p x="y" lang="en">text</p><td>cell</td></div>',
  );
  final elements = document.querySelectorAll('*');

  group('seeded tokenizer and parser fuzz', () {
    for (var seed = 1; seed <= 60; seed++) {
      test('seed $seed', () {
        final random = Random(seed);
        final css = _randomCss(random, 400 + random.nextInt(1600));
        _checkTokens(css);
        _checkComponentValues(css);
        // Deterministic.
        expect(
          _describe(CssTokenizer.tokenize(css)),
          _describe(CssTokenizer.tokenize(css)),
        );
        final sheet = CssParser.parseStylesheet(css);
        expect(_summary(sheet), _summary(CssParser.parseStylesheet(css)));
        // The other entry points accept the same text.
        CssParser.parseInlineDeclarations(css);
        CssSelector.tryParseList(css);
        CssMediaQuery.parse(
          css,
        ).matches(const CssMediaEnvironment(width: 600, height: 800));
        final context = CssMatchContext();
        for (final element in elements) {
          sheet.declarationsFor(element, 600, matchContext: context);
        }
      });
    }
  });

  group('linear time', () {
    test('random stylesheets: 16x the input costs about 16x the time', () {
      final random = Random(7);
      for (var round = 0; round < 8; round++) {
        final css = _randomCss(random, 2000) * 16;
        final watch = Stopwatch()..start();
        CssTokenizer.tokenize(css);
        parseComponentValues(css);
        CssParser.parseStylesheet(css);
        watch.stop();
        expect(
          watch.elapsed,
          lessThan(_budget),
          reason: 'round $round: ${watch.elapsedMilliseconds} ms',
        );
      }
    });

    for (final fragment in [
      "'",
      '"',
      r'\',
      '\\\n',
      'url(',
      'url(a',
      '/*',
      '*/',
      '(',
      ')',
      '[',
      '{',
      '}',
      '@a',
      '@media (',
      '@supports (',
      '@layer a.',
      '@layer{',
      '<!--',
      '-->',
      '1e',
      '1e+',
      '#',
      '--',
      'a{',
      'a{b:',
      'a{b:c;',
      ':is(',
      ':has(',
      ':not(',
      ':nth-child(',
      '[x=',
      '!important',
      '!',
      'p,',
      '+',
      ' ',
      '\u0000',
      '\ud800',
    ]) {
      final label = fragment
          .replaceAll('\n', r'\n')
          .replaceAll('\u0000', r'\0');
      test('40k chars of $label', () {
        final css = fragment * (40000 ~/ fragment.length);
        final watch = Stopwatch()..start();
        _checkTokens(css);
        parseComponentValues(css);
        final sheet = CssParser.parseStylesheet(css);
        CssParser.parseInlineDeclarations(css);
        CssSelector.tryParseList(css);
        CssMediaQuery.parse(css);
        for (final element in elements) {
          sheet.declarationsFor(element, 600);
        }
        watch.stop();
        expect(
          watch.elapsed,
          lessThan(_budget * 4),
          reason: '${watch.elapsedMilliseconds} ms',
        );
      });
    }
  });
}

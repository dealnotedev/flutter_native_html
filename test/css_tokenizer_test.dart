import 'package:flutter_native_html/src/css/css_tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';

/// A compact description of a token, for the conformance table.
String _describe(CssToken token) => switch (token) {
  CssIdentToken(:final value) => 'ident($value)',
  CssFunctionToken(:final name) => 'function($name)',
  CssAtKeywordToken(:final value) => 'at($value)',
  CssHashToken(:final value, :final isId) => 'hash($value${isId ? ',id' : ''})',
  CssStringToken(:final value) => 'string($value)',
  CssUrlToken(:final value) => 'url($value)',
  CssDelimToken(:final value) => 'delim($value)',
  CssNumberToken(:final value, :final isInteger, :final hasSign) =>
    'number(${_n(value)}${isInteger ? ',int' : ''}${hasSign ? ',signed' : ''})',
  CssPercentageToken(:final value) => 'percentage(${_n(value)})',
  CssDimensionToken(:final value, :final unit, :final isInteger) =>
    'dimension(${_n(value)},$unit${isInteger ? ',int' : ''})',
  CssSimpleToken(:final type) => switch (type) {
    CssTokenType.whitespace => 'ws',
    CssTokenType.badString => 'bad-string',
    CssTokenType.badUrl => 'bad-url',
    CssTokenType.cdo => 'CDO',
    CssTokenType.cdc => 'CDC',
    CssTokenType.colon => ':',
    CssTokenType.semicolon => ';',
    CssTokenType.comma => ',',
    CssTokenType.leftBracket => '[',
    CssTokenType.rightBracket => ']',
    CssTokenType.leftParen => '(',
    CssTokenType.rightParen => ')',
    CssTokenType.leftBrace => '{',
    CssTokenType.rightBrace => '}',
    _ => type.name,
  },
};

String _n(double value) =>
    value == value.truncateToDouble() && value.abs() < 1e15
    ? value.toInt().toString()
    : value.toString();

List<String> _tokens(String css) =>
    CssTokenizer.tokenize(css).map(_describe).toList();

void main() {
  // Expected tokens follow CSS Syntax Level 3 (§4) and its examples, which
  // Chrome's tokenizer implements.
  group('tokenizer conformance', () {
    for (final (css, expected) in <(String, List<String>)>[
      // Identifiers and escapes.
      ('foo', ['ident(foo)']),
      ('-foo', ['ident(-foo)']),
      ('--', ['ident(--)']),
      ('--custom-prop', ['ident(--custom-prop)']),
      ('-', ['delim(-)']),
      (r'\66 oo', ['ident(foo)']),
      (r'\31 23', ['ident(123)']),
      (r'-\31', ['ident(-1)']),
      (r'sm\:hidden', ['ident(sm:hidden)']),
      (r'\0', ['ident(\u{fffd})']),
      (r'\110000', ['ident(\u{fffd})']),
      (r'\D800', ['ident(\u{fffd})']),
      (r'\1F600 x', ['ident(\u{1F600}x)']),
      ('\\', ['ident(\u{fffd})']),
      ('\\\nx', ['delim(\\)', 'ws', 'ident(x)']),
      ('café', ['ident(café)']),
      ('a\u0000b', ['ident(a\u{fffd}b)']),
      // Functions and URLs.
      ('foo(', ['function(foo)']),
      ('url(foo.png)', ['url(foo.png)']),
      ('URL(  foo.png  )', ['url(foo.png)']),
      (
        'url( "foo.png" )',
        ['function(url)', 'ws', 'string(foo.png)', 'ws', ')'],
      ),
      ("url('a')", ['function(url)', 'string(a)', ')']),
      ('url(foo bar)', ['bad-url']),
      ('url(a"b) x', ['bad-url', 'ws', 'ident(x)']),
      (r'url(a\)b)', ['url(a)b)']),
      (r'url(a\', ['url(a\u{fffd})']),
      ('url(a', ['url(a)']),
      // At-keywords and hashes.
      ('@media', ['at(media)']),
      ('@-x', ['at(-x)']),
      ('@1', ['delim(@)', 'number(1,int)']),
      ('#fff', ['hash(fff,id)']),
      ('#123', ['hash(123)']),
      ('#-', ['hash(-)']),
      ('#', ['delim(#)']),
      // Strings.
      (r'"a\"b"', ['string(a"b)']),
      ("'abc", ['string(abc)']),
      ('"abc\nx', ['bad-string', 'ws', 'ident(x)']),
      ('"a\\\nb"', ['string(ab)']),
      ('"a\\\r\nb"', ['string(ab)']),
      (r'"\41 b"', ['string(Ab)']),
      // Numbers, percentages and dimensions.
      ('12', ['number(12,int)']),
      ('+12', ['number(12,int,signed)']),
      ('-1.5', ['number(-1.5,signed)']),
      ('.5', ['number(0.5)']),
      ('+.5', ['number(0.5,signed)']),
      ('1e3', ['number(1000)']),
      ('1E-2', ['number(0.01)']),
      ('1e3px', ['dimension(1000,px)']),
      ('12px', ['dimension(12,px,int)']),
      ('1em', ['dimension(1,em,int)']),
      ('1e', ['dimension(1,e,int)']),
      ('1.', ['number(1,int)', 'delim(.)']),
      ('50%', ['percentage(50)']),
      ('1px-2', ['dimension(1,px-2,int)']),
      ('2n+1', ['dimension(2,n,int)', 'number(1,int,signed)']),
      ('2n-1', ['dimension(2,n-1,int)']),
      ('U+26', ['ident(U)', 'number(26,int,signed)']),
      // Punctuation, CDO/CDC, comments and whitespace.
      (',:;[](){}', [',', ':', ';', '[', ']', '(', ')', '{', '}']),
      ('<!-- -->', ['CDO', 'ws', 'CDC']),
      ('a/**/b', ['ident(a)', 'ident(b)']),
      ('a /* c */ b', ['ident(a)', 'ws', 'ws', 'ident(b)']),
      ('/* unclosed', []),
      (' \t\r\n\f', ['ws']),
      ('!important', ['delim(!)', 'ident(important)']),
      ('+', ['delim(+)']),
      ('.', ['delim(.)']),
      ('<', ['delim(<)']),
      ('a>b~c', ['ident(a)', 'delim(>)', 'ident(b)', 'delim(~)', 'ident(c)']),
    ]) {
      test(css.replaceAll('\n', r'\n'), () => expect(_tokens(css), expected));
    }
  });

  test('tokens record their source offsets', () {
    const css = 'a { color: red /* c */ !important }';
    final tokens = CssTokenizer.tokenize(css);
    for (final token in tokens) {
      expect(token.end, greaterThan(token.start));
    }
    final ident = tokens.whereType<CssIdentToken>().first;
    expect(css.substring(ident.start, ident.end), 'a');
    final list = CssTokenList(css);
    final red = list.tokens.indexWhere(
      (t) => t is CssIdentToken && t.value == 'red',
    );
    final important = list.tokens.lastIndexWhere(
      (t) => t is CssIdentToken && t.value == 'important',
    );
    // The comment is left out of the text; spacing around it is kept.
    expect(list.text(red, important + 1), 'red  !important');
  });

  test('a comment between two tokens reads as a space', () {
    final list = CssTokenList('1px/**/solid red');
    expect(list.text(0, list.length), '1px solid red');
  });

  test('block structure pairs openers with closers', () {
    final list = CssTokenList('a(b[c]{d}) ) e(');
    final open = list.tokens.indexWhere((t) => t is CssFunctionToken);
    final close = list.closeOf(open);
    expect(list[close].type, CssTokenType.rightParen);
    expect(list.skip(open), close + 1);
    // The stray `)` closes nothing and the last function never closes.
    final stray = list.tokens.lastIndexWhere(
      (t) => t.type == CssTokenType.rightParen,
    );
    expect(list.matching[stray], -1);
    expect(list.closeOf(list.length - 1), list.length);
  });

  group('parseComponentValues', () {
    test('groups functions and blocks', () {
      final values = parseComponentValues('rgb(1, 2) [a] {b} (c) x');
      final function = values[0] as CssFunction;
      expect(function.name, 'rgb');
      expect(
        function.arguments.whereType<CssNumberToken>().map((n) => n.value),
        [1, 2],
      );
      expect((values[2] as CssSimpleBlock).open, CssTokenType.leftBracket);
      expect((values[4] as CssSimpleBlock).open, CssTokenType.leftBrace);
      expect((values[6] as CssSimpleBlock).open, CssTokenType.leftParen);
      expect((values[8] as CssIdentToken).value, 'x');
      expect(
        values.whereType<CssToken>().where((t) => t.isWhitespace).length,
        4,
      );
    });

    test('nested values keep their source spans', () {
      const css = 'linear-gradient(to right, rgb(0 0 0), #fff)';
      final gradient = parseComponentValues(css).single as CssFunction;
      expect(css.substring(gradient.start, gradient.end), css);
      final rgb = gradient.arguments.whereType<CssFunction>().single;
      expect(css.substring(rgb.start, rgb.end), 'rgb(0 0 0)');
      expect(rgb.arguments.whereType<CssNumberToken>().length, 3);
    });

    test('unclosed values end at the end of the input', () {
      final values = parseComponentValues('f(a [b');
      final function = values.single as CssFunction;
      expect(function.end, 6);
      final block = function.arguments.last as CssSimpleBlock;
      expect((block.content.single as CssIdentToken).value, 'b');
    });

    test('a closer that matches no opener is a preserved token', () {
      final values = parseComponentValues('a ) ( ] )');
      expect(values[2], isA<CssSimpleToken>());
      final block = values[4] as CssSimpleBlock;
      // `]` inside a `(` block is preserved; `)` closes the block.
      expect(block.content.whereType<CssSimpleToken>().map((t) => t.type), [
        CssTokenType.whitespace,
        CssTokenType.rightBracket,
        CssTokenType.whitespace,
      ]);
    });

    test('deep nesting does not recurse', () {
      final values = parseComponentValues('${'(' * 50000}x${')' * 50000}');
      var depth = 0;
      CssComponentValue value = values.single;
      while (value is CssSimpleBlock) {
        depth++;
        value = value.content.single;
      }
      expect(depth, 50000);
      expect((value as CssIdentToken).value, 'x');
    });
  });

  test('ASCII case helpers', () {
    expect(cssEqualsIgnoreCase('URL', 'url'), isTrue);
    expect(cssEqualsIgnoreCase('urls', 'url'), isFalse);
    expect(cssAsciiLowerCase('MiXeD-É'), 'mixed-É');
    const lower = 'already';
    expect(identical(cssAsciiLowerCase(lower), lower), isTrue);
  });
}

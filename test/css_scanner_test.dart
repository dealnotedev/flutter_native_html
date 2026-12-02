import 'dart:math';

import 'package:flutter_native_html/src/css/css_scanner.dart';
import 'package:flutter_test/flutter_test.dart';

// The regular expressions the scanners replaced. They are kept here as the
// reference behaviour: on short inputs they are fast, so a seeded random
// corpus can check that each scanner returns exactly what its expression did.
final _importantPattern = RegExp(r'\s*!\s*important\s*$', caseSensitive: false);
final _urlPattern = RegExp(r'url\(\s*([^)]+?)\s*\)', caseSensitive: false);
final _colorTokenPattern = RegExp(
  r'#[0-9a-f]{3,8}\b|(?:rgb|rgba|hsl|hsla)\([^)]*\)',
  caseSensitive: false,
);
final _slashPattern = RegExp(r'\s*/\s*');
final _groupPattern = RegExp(r'\(([^)]*)\)');

String? _referenceWithoutImportant(String value) =>
    _importantPattern.hasMatch(value)
    ? value.replaceAll(_importantPattern, '').trim()
    : null;

String? _referenceUrl(String value) {
  final m = _urlPattern.firstMatch(value);
  if (m == null) return null;
  var url = m.group(1)!.trim();
  if (url.length >= 2 &&
      ((url.startsWith('"') && url.endsWith('"')) ||
          (url.startsWith("'") && url.endsWith("'")))) {
    url = url.substring(1, url.length - 1);
  }
  return url.isEmpty ? null : url;
}

String _randomString(Random random, String alphabet, int maxLength) {
  final length = random.nextInt(maxLength + 1);
  return String.fromCharCodes([
    for (var i = 0; i < length; i++)
      alphabet.codeUnitAt(random.nextInt(alphabet.length)),
  ]);
}

void main() {
  test('isRegExpSpace agrees with RegExp \\s on every UTF-16 code unit', () {
    final space = RegExp(r'\s');
    for (var c = 0; c <= 0xffff; c++) {
      expect(
        isRegExpSpace(c),
        space.hasMatch(String.fromCharCode(c)),
        reason: 'U+${c.toRadixString(16)}',
      );
    }
  });

  test('isCssWhitespace accepts only the five CSS whitespace characters', () {
    final accepted = [
      for (var c = 0; c < 0x3000; c++)
        if (isCssWhitespace(c)) c,
    ];
    expect(accepted, [0x09, 0x0a, 0x0c, 0x0d, 0x20]);
  });

  test('isCustomPropertyName matches ^--[\\w-]+\$', () {
    final reference = RegExp(r'^--[\w-]+$');
    final random = Random(7);
    for (var i = 0; i < 3000; i++) {
      final name = '--${_randomString(random, 'ab-_9 .é', 6)}';
      expect(
        isCustomPropertyName(name),
        reference.hasMatch(name),
        reason: name,
      );
    }
    expect(isCustomPropertyName('--'), isFalse);
    expect(isCustomPropertyName('-a'), isFalse);
    expect(isCustomPropertyName('--brand-Color_2'), isTrue);
  });

  test('containsVar agrees with contains("var(")', () {
    expect(containsVar('var(--a)'), isTrue);
    expect(containsVar('x, var(--a)'), isTrue);
    expect(containsVar('VAR(--a)'), isFalse);
    expect(containsVar('var (--a)'), isFalse);
    expect(containsVar('(var'), isFalse);
    for (final short in ['', 'v', 'va', 'var', '(', 'r(']) {
      expect(containsVar(short), isFalse, reason: short);
    }
    final random = Random(5);
    for (var i = 0; i < 5000; i++) {
      final value = _randomString(random, 'var(V )', 12);
      expect(containsVar(value), value.contains('var('), reason: value);
    }
  });

  group('withoutImportant', () {
    test('strips the flag like the former expression', () {
      expect(withoutImportant('red !important'), 'red');
      expect(withoutImportant('red!important'), 'red');
      expect(withoutImportant('red ! IMPORTANT  '), 'red');
      expect(withoutImportant('!important'), '');
      expect(withoutImportant('red'), isNull);
      expect(withoutImportant('red important'), isNull);
      expect(withoutImportant('red !importantx'), isNull);
      expect(withoutImportant('red !impor tant'), isNull);
    });

    test('agrees with the former expression on a random corpus', () {
      final random = Random(11);
      for (var i = 0; i < 5000; i++) {
        final value = _randomString(random, ' \t!iImportantx', 24);
        expect(
          withoutImportant(value),
          _referenceWithoutImportant(value),
          reason: '"$value"',
        );
      }
    });
  });

  group('url() scanning', () {
    test('extracts the first url argument', () {
      expect(cssUrlArgument('url(a.png)'), 'a.png');
      expect(cssUrlArgument('URL( "a.png" ) no-repeat'), 'a.png');
      expect(
        cssUrlArgument("#fff url('https://example.com/a b.png')"),
        'https://example.com/a b.png',
      );
      expect(cssUrlArgument('url() url(b.png)'), 'b.png');
      expect(cssUrlArgument('url(   )'), isNull);
      expect(cssUrlArgument('url(a.png'), isNull);
      expect(cssUrlArgument('none'), isNull);
    });

    test('keeps a parenthesis inside a quoted url (browser tokenization)', () {
      // The former expression stopped at the first `)`, returning `"a`.
      expect(cssUrlArgument('url("a).png") center'), 'a).png');
      expect(cssUrlArgument(r'url("a\").png")'), r'a\").png');
      // An unterminated string is a bad url: no image.
      expect(cssUrlArgument('url("a.png) center'), isNull);
    });

    test('agrees with the former expression without quotes or escapes', () {
      final random = Random(13);
      for (var i = 0; i < 5000; i++) {
        final value = _randomString(random, 'urlURL( )xa.', 24);
        expect(cssUrlArgument(value), _referenceUrl(value), reason: '"$value"');
        expect(
          replaceCssUrls(value),
          value.replaceAll(_urlPattern, ' '),
          reason: '"$value"',
        );
      }
    });

    test('reports match bounds and resumes after them', () {
      const value = 'a url(x.png) b URL(y.png)';
      final first = findCssUrl(value)!;
      expect(value.substring(first.start, first.end), 'url(x.png)');
      expect(first.argument, 'x.png');
      final second = findCssUrl(value, first.end)!;
      expect(second.argument, 'y.png');
      expect(findCssUrl(value, second.end), isNull);
      expect(replaceCssUrls(value, '_'), 'a _ b _');
    });
  });

  group('firstColorToken', () {
    test('finds the leftmost colour like the former expression', () {
      expect(
        firstColorToken('linear-gradient(to right, #ff0000, #00f)'),
        '#ff0000',
      );
      expect(
        firstColorToken('linear-gradient(RGBA(0, 0, 0, .5) 0%, #fff 100%)'),
        'RGBA(0, 0, 0, .5)',
      );
      expect(firstColorToken('#abcdefabc #123'), '#123');
      expect(firstColorToken('#12 #12g #123_'), isNull);
      expect(firstColorToken('rgb(1, 2, 3 #abc'), '#abc');
    });

    test('agrees with the former expression on a random corpus', () {
      final random = Random(17);
      for (var i = 0; i < 5000; i++) {
        final value = _randomString(random, '#aF09g_ rgbhslA(),', 24);
        expect(
          firstColorToken(value),
          _colorTokenPattern.firstMatch(value)?.group(0),
          reason: '"$value"',
        );
      }
    });
  });

  test('joinSlashes agrees with replacing \\s*/\\s*', () {
    expect(joinSlashes('14px / 20px Arial'), '14px/20px Arial');
    expect(joinSlashes('a / / b'), 'a//b');
    final random = Random(19);
    for (var i = 0; i < 5000; i++) {
      final value = _randomString(random, ' \t/ab', 20);
      expect(
        joinSlashes(value),
        value.replaceAll(_slashPattern, '/'),
        reason: '"$value"',
      );
    }
  });

  test('parenthesizedGroups agrees with \\(([^)]*)\\)', () {
    final random = Random(23);
    for (var i = 0; i < 5000; i++) {
      final value = _randomString(random, '(()) a', 20);
      expect(
        [
          for (final (open, close) in parenthesizedGroups(value))
            value.substring(open, close + 1),
        ],
        [for (final m in _groupPattern.allMatches(value)) m.group(0)],
        reason: '"$value"',
      );
      expect(
        replaceParenthesizedGroups(value),
        value.replaceAll(_groupPattern, ' '),
        reason: '"$value"',
      );
    }
  });
}

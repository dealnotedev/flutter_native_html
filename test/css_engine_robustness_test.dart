import 'dart:math';
import 'dart:ui' show Brightness;

import 'package:flutter/widgets.dart' show Color;
import 'package:flutter_native_html/src/css/css_declaration_mapper.dart';
import 'package:flutter_native_html/src/css/css_length.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_native_html/src/css/css_variables.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Every pathological input below took seconds (some tens of seconds) with
/// the backtracking expressions the scanners replaced; each must now finish
/// well inside this budget, even in a debug test run.
const _budget = Duration(milliseconds: 200);

T _withinBudget<T>(String label, T Function() body) {
  final watch = Stopwatch()..start();
  final result = body();
  watch.stop();
  expect(
    watch.elapsed,
    lessThan(_budget),
    reason: '$label took ${watch.elapsedMilliseconds} ms',
  );
  return result;
}

/// Parses [html], resolves every element below `<html>` with [css] as the
/// author stylesheet, and returns the resolved styles in document order.
List<(dom.Element, HtmlStyle)> _resolveAll(
  String html, {
  String css = '',
  Brightness brightness = Brightness.light,
}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16),
    availableWidth: 600,
    brightness: brightness,
  );
  final results = <(dom.Element, HtmlStyle)>[];
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    results.add((element, style));
    resolver.computedDeclarationsFor(element);
    resolver.resolvedSheetDeclarationsFor(element);
    resolver.colorSchemeFor(element);
    resolver.hasDarkStylesFor(element);
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(document.body!, const HtmlStyle(fontSize: 16));
  return results;
}

void main() {
  // Compile the resolver's code paths first, so the budgets below measure the
  // inputs rather than JIT warm-up when a single test is run on its own.
  setUpAll(
    () => _resolveAll(
      '<div class="a" style="font:bold 12px/1.5 serif;margin:0 auto">'
      '<p style="background:#fff url(a.png) no-repeat;--x:1">x</p></div>',
      css:
          ':root{--c:red} .a > p:not(.b)[style]{color:var(--c, blue)} '
          '@media (max-width:600px){p{width:100% !important}}',
    ),
  );

  group('url()', () {
    for (final spaces in [2000, 20000]) {
      test('url( + $spaces spaces and no closing parenthesis', () {
        final value = 'url(${' ' * spaces}x';
        // An unclosed `url(` swallows the rest of its block (including any
        // `;`), so each property gets a block of its own.
        final parsed = _withinBudget('inline', () {
          return [
            for (final property in [
              'background-image',
              'background',
              'background-repeat',
              'background-position',
            ])
              CssParser.parseInlineDeclarations('$property:#fff $value'),
          ];
        });
        // CSS Syntax 3 closes a `url(` left open at the end of the input:
        // it is still a URL token, and Chrome loads `x`. The shorthand and
        // `background-image` keep it; the other properties reject it.
        for (final decls in parsed) {
          expect(
            decls.values['background-image'],
            anyOf(isNull, 'none', startsWith('url(')),
          );
        }
        final styles = _withinBudget(
          'resolve',
          () => _resolveAll(
            '<div style="background:red $value">a</div>',
            css: 'div{background-image:$value}',
          ),
        );
        expect(styles.last.$2.backgroundImage, anyOf(isNull, 'x'));
      });
    }

    test('a closed url( with long padding still resolves', () {
      final value =
          "url(${' ' * 20000}'https://example.com/a.png'${' ' * 20000})";
      final styles = _withinBudget(
        'resolve',
        () => _resolveAll('<div style="background-image:$value">a</div>'),
      );
      expect(styles.last.$2.backgroundImage, 'https://example.com/a.png');
    });
  });

  group('!important', () {
    test('40k spaces before !important', () {
      final decls = _withinBudget(
        'parse',
        () => CssParser.parseInlineDeclarations(
          'color:red${' ' * 40000}!important;'
          'width:10px${' ' * 40000}!${' ' * 40000}IMPORTANT',
        ),
      );
      expect(decls.values['color'], 'red');
      expect(decls.important, containsAll(['color', 'width']));
    });

    test('40k interior spaces without a flag', () {
      final decls = _withinBudget(
        'parse',
        () => CssParser.parseInlineDeclarations(
          'font-family:a${' ' * 40000}b;color:blue',
        ),
      );
      expect(decls.important, isEmpty);
      expect(decls.values['color'], 'blue');
    });
  });

  group('selectors', () {
    test("'[' x 20k", () {
      final sheet = _withinBudget(
        'parse',
        () => CssParser.parseStylesheet(
          '${'[' * 20000}{color:red} p{color:blue}',
        ),
      );
      // CSS Syntax: an unclosed `[` block runs to the end of the
      // stylesheet, so Chrome drops `p{color:blue}` too.
      expect(sheet.rules, isEmpty);
      _withinBudget('tryParse', () => CssSelector.tryParse('[' * 20000));
    });

    test('[a + 80k spaces', () {
      final sheet = _withinBudget(
        'parse',
        () => CssParser.parseStylesheet(
          '[a${' ' * 80000}x]{color:red} [a${' ' * 80000}]{color:red}',
        ),
      );
      expect(sheet.rules, isEmpty);
    });

    test('hundreds of near-limit selectors stay linear', () {
      // Below the length cap the scanner itself must be linear: each of
      // these took the former expressions quadratic time in its length.
      // One `<style>` block per kind: an unclosed `[` or `(` swallows the
      // rest of its own block (CSS Syntax, as in Chrome), not later blocks.
      final blocks = [
        for (final line in [
          '${'[' * 1000}{color:red}\n',
          '[a${' ' * 1000}!]{color:red}\n',
          'td:not(${'(' * 1000}){color:red}\n',
          '.a${'[x]' * 30}{color:red}\n',
        ])
          (line * 100, null),
      ];
      final sheet = _withinBudget(
        'parse',
        () => CssParser.parseStyleBlocks(blocks),
      );
      expect(sheet.rules.length, 100);
    });
  });

  group('declaration values', () {
    test('font shorthand with a 40k whitespace run and no slash', () {
      final decls = _withinBudget(
        'parse',
        () => CssParser.parseInlineDeclarations(
          'font:12px${' ' * 40000}x;font:bold 14px ${' ' * 40000}/ 20px serif',
        ),
      );
      expect(decls.values['font-size'], '14px');
      expect(decls.values['line-height'], '20px');
    });

    test('a 20k digit run before an unknown unit', () {
      final digits = '1' * 20000;
      _withinBudget('tryParse', () => CssLength.tryParse('${digits}x'));
      expect(CssLength.tryParse('${digits}x'), isNull);
      final decls = _withinBudget(
        'parse',
        () => CssParser.parseInlineDeclarations(
          'width:${digits}x;height:0.${digits}px;margin:${digits}q',
        ),
      );
      expect(decls.values.keys, ['height']);
    });

    test('gradient with 10k unclosed colour functions', () {
      final value = 'linear-gradient(${'rgb(' * 10000}#abc';
      final style = _withinBudget(
        'map',
        () => CssDeclarationMapper.map(
          {'background': value},
          parentFontSize: 16,
          rootFontSize: 16,
          resolveParentStyle: () => null,
        ),
      );
      // The first stop that parses is the solid fallback.
      expect(style.backgroundColor, const Color(0xffaabbcc));
      _withinBudget(
        'resolve',
        () => _resolveAll(
          '<div style="background:$value">a</div>'
          '<p style="background:$value)">b</p>',
        ),
      );
    });

    test('media prelude with 20k unclosed parentheses', () {
      final sheet = _withinBudget(
        'parse',
        () => CssParser.parseStyleBlocks([
          ('@media screen and ${'(' * 20000}{p{color:red}}', null),
          ('@media ${'(max-width:600px)' * 2000}{p{color:blue}}', null),
        ]),
      );
      // The unclosed parentheses swallow the rest of their block (CSS
      // Syntax); the second query lacks `and`, so it is `not all`.
      expect(sheet.rules.length, 1);
      final p = html_parser.parse('<p>x</p>').querySelector('p')!;
      expect(sheet.declarationsFor(p, 500).isEmpty, isTrue);
    });
  });

  group('custom properties', () {
    test('a 1000-link var() chain on one element', () {
      final variables = CssVariables({
        '--v0': 'red',
        for (var i = 1; i < 1000; i++) '--v$i': 'var(--v${i - 1})',
      });
      final result = _withinBudget(
        'resolve',
        () => variables.resolve('var(--v999, blue)'),
      );
      // Deeper than the 32-level limit: invalid, so the fallback is used.
      expect(result, ' blue');
      expect(variables.resolve('var(--v20)'), 'red');
    });

    test('30 levels of doubling references', () {
      final variables = CssVariables({
        '--v0': 'xy',
        for (var i = 1; i <= 30; i++)
          '--v$i': 'var(--v${i - 1}) var(--v${i - 1})',
      });
      final result = _withinBudget(
        'resolve',
        () => variables.resolve('var(--v30, fallback)'),
      );
      expect(result, ' fallback');
      expect(
        variables.budget.spentCharacters,
        lessThan(4 * CssVariables.maxValueLength),
      );
    });

    test('1000 nested var() fallbacks', () {
      final value = '${'var(--missing, ' * 1000}red${')' * 1000}';
      final variables = CssVariables(const {'--other': 'blue'});
      final result = _withinBudget('resolve', () => variables.resolve(value));
      expect(result, isNull);
    });

    test('a token chain through 150 nested elements', () {
      final html = StringBuffer();
      for (var i = 1; i <= 150; i++) {
        html.write('<div style="--t$i:var(--t${i - 1}) var(--t${i - 1})">');
      }
      html
        ..write('<p style="color:var(--t150, green)">x</p>')
        ..write('</div>' * 150);
      final styles = _withinBudget(
        'resolve',
        () => _resolveAll(html.toString(), css: 'body{--t0:${'w' * 3000}}'),
      );
      expect(styles.last.$2.color, const Color(0xff008000));
    });

    test('10k elements using var()', () {
      final stack = [
        '"Example Sans"',
        for (var i = 0; i < 300; i++) 'Fallback$i',
        'sans-serif',
      ].join(', ');
      final css =
          ':root{--brand:#123456;--stack:$stack}'
          '*{font-family:x, var(--stack);color:var(--brand)}';
      (StyleResolver, List<dom.Element>) prepare(int count) {
        final document = html_parser.parse(
          '<div>${'<span>x</span>' * count}</div>',
        );
        final resolver = StyleResolver(
          stylesheet: CssParser.parseStylesheet(css),
          rootStyle: const HtmlStyle(fontSize: 16),
        );
        final elements = document.querySelectorAll('*');
        // Selector matching is not what this test measures.
        for (final element in elements) {
          resolver.sheetDeclarationsFor(element);
        }
        return (resolver, elements);
      }

      // Let the JIT optimize the substitution path on a smaller document.
      final (warm, warmElements) = prepare(2000);
      warmElements.forEach(warm.computedDeclarationsFor);

      final (resolver, elements) = prepare(10000);
      expect(elements.length, greaterThan(10000));
      final colors = _withinBudget('substitute', () {
        return [
          for (final element in elements)
            resolver.computedDeclarationsFor(element)['color'],
        ];
      });
      expect(colors.toSet(), {'#123456'});
      final span = resolver.resolve(elements.last, const HtmlStyle());
      expect(span.color, const Color(0xff123456));
      expect(span.fontFamilies?.length, 303);
    });
  });

  group('seeded CSS fuzz', () {
    const selectorParts = [
      'td',
      'p',
      'div',
      'span',
      'a',
      '*',
      '.a',
      '.b',
      '#c',
      '[x]',
      '[x="y"]',
      '[data-x^=o]',
      '[',
      ']',
      '(',
      ')',
      ':not(',
      ':not(.a)',
      ':nth-child(2n+1)',
      ':first-child',
      ':root',
      ':link',
      ':hover',
      '::before',
      '>',
      '+',
      '~',
      ' ',
      ',',
      '"',
      "'",
      r'\',
      '|',
      '=',
      'é',
      ':is(',
      ':where(.a, ',
      ':has(> p)',
      ':has(+ .b)',
      ':nth-child(2n of .a)',
      ':nth-last-of-type(-n+2)',
      '[x="y" i]',
      '[x|="y" s]',
      ':lang(en)',
      ':dir(rtl)',
      ':empty',
      '::marker',
      '*|',
      r'\31 ',
    ];
    const properties = [
      'color',
      'background',
      'background-image',
      'background-color',
      'background-position',
      'background-repeat',
      'background-size',
      'font',
      'font-family',
      'font-size',
      'font-weight',
      'line-height',
      'width',
      'max-width',
      'height',
      'margin',
      'padding',
      'border',
      'border-radius',
      'border-spacing',
      'display',
      'flex',
      'text-decoration',
      'text-align',
      'list-style',
      'color-scheme',
      '--x',
      '--y',
      '--Z',
      'word-wrap',
    ];
    const valueParts = [
      'red',
      '#fff',
      '#12345678',
      'rgb(1,2,3)',
      'hsla(1,2%,3%,.5)',
      'url(',
      'url(a.png)',
      'url("b.png")',
      ')',
      '(',
      '"',
      "'",
      '!important',
      '!',
      'important',
      ' ',
      '/',
      'var(--x)',
      'var(--y, ',
      'var(--Z,red)',
      'var(',
      '--x',
      ',',
      '12px',
      '1.5em',
      '-3rem',
      '100%',
      '0',
      'auto',
      'none',
      'linear-gradient(',
      'calc(',
      'inherit',
      'initial',
      'bold',
      'serif',
      'flex',
      'block',
      'center',
      'no-repeat',
      r'\',
      ';',
      '{',
      '}',
      '/*',
      '*/',
      '<!--',
      '-->',
      'dark',
      'light',
      'é',
    ];

    String pick(Random random, List<String> parts, int max) => [
      for (var i = random.nextInt(max) + 1; i > 0; i--)
        random.nextInt(40) == 0
            ? _run(random)
            : parts[random.nextInt(parts.length)],
    ].join(random.nextBool() ? '' : ' ');

    String declarations(Random random) => [
      for (var i = random.nextInt(6); i > 0; i--)
        '${properties[random.nextInt(properties.length)]}:'
            '${pick(random, valueParts, 6)}',
    ].join(';');

    String stylesheet(Random random) {
      final css = StringBuffer();
      for (var i = random.nextInt(30); i > 0; i--) {
        final rule =
            '${pick(random, selectorParts, 5)}{${declarations(random)}}';
        css.write(switch (random.nextInt(10)) {
          0 => '@media (max-width:${random.nextInt(900)}px){$rule}',
          1 => '@media (prefers-color-scheme:dark){$rule}',
          2 => '${pick(random, valueParts, 3)}$rule',
          3 => '@media (${random.nextInt(900)}px < width){$rule}',
          4 =>
            '@supports (${properties[random.nextInt(properties.length)]}'
                ':${pick(random, valueParts, 2)}){$rule}',
          5 => '@layer l${random.nextInt(3)}{$rule}',
          6 => '@layer l2, l1;@container (min-width:1px){$rule}$rule',
          _ => rule,
        });
      }
      return css.toString();
    }

    for (var seed = 1; seed <= 40; seed++) {
      test('seed $seed', () {
        final random = Random(seed);
        final css = stylesheet(random);
        final body = StringBuffer();
        for (var i = 0; i < 24; i++) {
          final tag = const ['div', 'p', 'td', 'span', 'a'][random.nextInt(5)];
          final classes = const ['a', 'b', 'a b', ''][random.nextInt(4)];
          body.write(
            '<$tag class="$classes" id="${random.nextBool() ? 'c' : ''}" '
            'x="y" data-x="one" href="https://example.com/" '
            'style="${declarations(random).replaceAll('"', '&quot;')}">'
            '${random.nextBool() ? '' : 'text'}',
          );
          if (random.nextInt(3) == 0) body.write('</$tag>');
        }
        for (final brightness in Brightness.values) {
          _withinBudget(
            'seed $seed ($brightness)',
            () => expect(
              () => _resolveAll(
                '<table><tr>$body</tr></table>',
                css: css,
                brightness: brightness,
              ),
              returnsNormally,
            ),
          );
        }
      });
    }
  });
}

/// A long run of one character that has triggered backtracking before.
String _run(Random random) {
  const characters = [' ', '[', '(', '1', '/', ',', 'u', '!', '-'];
  return characters[random.nextInt(characters.length)] *
      (random.nextInt(3000) + 1);
}

import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_values.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'support/perf_budget.dart';

// Font values: the `font` shorthand grammar, font-size keywords, relative
// weights, font-variant and font-stretch, and the cost of long family
// stacks. Expected values are Chrome's with a 16px default font size, scaled
// to the renderer's default size where noted.

HtmlStyle _target(
  String html, {
  String css = '',
  double rootSize = 16,
  HtmlStyle? parent,
}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: HtmlStyle(fontSize: rootSize),
    availableWidth: 600,
  );
  HtmlStyle? found;
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    if (element.id == 't') found = style;
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(document.documentElement!, parent ?? HtmlStyle(fontSize: rootSize));
  return found!;
}

void main() {
  group('font shorthand', () {
    test('bolder before the size is a weight, not a family', () {
      // Chrome: weight 700 (bolder than 400), family Arial.
      final style = _target(
        '<div><span id="t" style="font:bolder 14px Arial">x</span></div>',
      );
      expect(style.fontWeight, FontWeight.w700);
      expect(style.fontSize, 14);
      expect(style.fontFamilies, ['Arial']);
    });

    test('small-caps and bold before the size', () {
      final style = _target(
        '<p id="t" style="font:small-caps bold 14px Arial">x</p>',
      );
      expect(style.fontVariantCaps, CssFontVariantCaps.smallCaps);
      expect(style.fontWeight, FontWeight.bold);
      expect(style.fontFamilies, ['Arial']);
    });

    test('style, variant, weight and stretch in any order', () {
      final style = _target(
        '<p id="t" style="font:condensed 300 italic 12px/1.4 '
        '&quot;Open Sans&quot;, sans-serif">x</p>',
      );
      expect(style.fontStretch, 75);
      expect(style.fontWeight, FontWeight.w300);
      expect(style.fontStyle, FontStyle.italic);
      expect(style.fontSize, 12);
      expect(style.lineHeight, 1.4);
      expect(style.fontFamilies, ['Open Sans', 'sans-serif']);
    });

    test('oblique with an angle, and normal keywords', () {
      final oblique = _target(
        '<p id="t" style="font:oblique 10deg 12px serif">x</p>',
      );
      expect(oblique.fontStyle, FontStyle.italic);
      final normal = _target(
        '<h1 id="t" style="font:normal normal 12px serif">x</h1>',
      );
      expect(normal.fontWeight, FontWeight.normal);
      expect(normal.fontStyle, FontStyle.normal);
    });

    test('the shorthand resets font-variant and font-stretch', () {
      final style = _target(
        '<p id="t" style="font-variant:small-caps tabular-nums;'
        'font-stretch:150%;font:12px serif">x</p>',
      );
      expect(style.fontVariantCaps, CssFontVariantCaps.normal);
      expect(style.fontVariantNumeric, CssFontVariantNumeric.normal);
      expect(style.fontStretch, 100);
    });

    test('font:inherit inherits every font longhand', () {
      final style = _target(
        '<div style="font:italic bold 20px/30px Georgia"><h1 id="t" '
        'style="font:inherit">x</h1></div>',
      );
      expect(style.fontSize, 20);
      expect(style.fontWeight, FontWeight.bold);
      expect(style.fontStyle, FontStyle.italic);
      expect(style.lineHeightPx, 30);
      expect(style.fontFamilies, ['Georgia']);
    });

    test('system font keywords use the platform UI font', () {
      final style = _target('<p id="t" style="font:menu">x</p>');
      expect(style.fontFamilies, ['system-ui']);
      expect(style.fontSize, closeTo(13.333333, 1e-6));
    });

    for (final value in [
      '12px',
      'bold bold 12px serif',
      'italic italic 12px serif',
      '12px/ serif',
      'bold serif',
      'normal normal normal normal normal 12px serif',
      '12px 14px serif',
      '12px foo,',
    ]) {
      test('"font:$value" is invalid and keeps the earlier value', () {
        final style = _target(
          '<p id="t" style="font:13px monospace;font:$value">x</p>',
        );
        expect(style.fontSize, 13);
        expect(style.fontFamilies, ['monospace']);
      });
    }
  });

  group('font-size keywords', () {
    // Chrome's sizes for its default `medium` of 16px, whatever the
    // message's base size (14px here), as for `<font size>`.
    for (final (keyword, expected) in <(String, double)>[
      ('xx-small', 9),
      ('x-small', 10),
      ('small', 13),
      ('medium', 16),
      ('large', 18),
      ('x-large', 24),
      ('xx-large', 32),
      ('xxx-large', 48),
    ]) {
      test('$keyword is ${expected.toStringAsFixed(2)}px', () {
        final style = _target(
          '<div style="font-size:30px"><span id="t" '
          'style="font-size:$keyword">x</span></div>',
          rootSize: 14,
        );
        expect(style.fontSize, closeTo(expected, 1e-9));
      });
    }

    test('smaller and larger scale the parent by 1.2', () {
      final smaller = _target(
        '<div style="font-size:24px"><span id="t" style="font-size:smaller">'
        'x</span></div>',
      );
      final larger = _target(
        '<div style="font-size:24px"><span id="t" style="font-size:larger">'
        'x</span></div>',
      );
      expect(smaller.fontSize, closeTo(20, 1e-9));
      expect(larger.fontSize, closeTo(28.8, 1e-9));
    });
  });

  group('font-weight', () {
    // The CSS Fonts 4 table for bolder and lighter.
    for (final (parent, bolder, lighter) in <(int, int, int)>[
      (50, 400, 50),
      (100, 400, 100),
      (349, 400, 100),
      (350, 700, 100),
      (549, 700, 100),
      (550, 900, 400),
      (749, 900, 400),
      (750, 900, 700),
      (899, 900, 700),
      (900, 900, 700),
      (950, 950, 700),
    ]) {
      test('parent $parent: bolder $bolder, lighter $lighter', () {
        HtmlStyle weight(String value) => _target(
          '<div style="font-weight:$parent">'
          '<span id="t" style="font-weight:$value">x</span></div>',
        );
        expect(weight('bolder').fontWeight, FontWeight(bolder));
        expect(weight('lighter').fontWeight, FontWeight(lighter));
      });
    }

    test('numeric weights keep their value', () {
      final style = _target('<span id="t" style="font-weight:650">x</span>');
      expect(style.fontWeight, const FontWeight(650));
    });
  });

  group('font-variant', () {
    test('font-variant-caps and font-variant-numeric', () {
      final style = _target(
        '<span id="t" style="font-variant-caps:all-small-caps;'
        'font-variant-numeric:oldstyle-nums tabular-nums slashed-zero">'
        'x</span>',
      );
      expect(style.fontVariantCaps, CssFontVariantCaps.allSmallCaps);
      expect(
        style.fontVariantNumeric,
        const CssFontVariantNumeric(
          figure: CssNumericFigure.oldstyle,
          spacing: CssNumericSpacing.tabular,
          slashedZero: true,
        ),
      );
    });

    test('the font-variant shorthand sets both and is inherited', () {
      final style = _target(
        '<div style="font-variant:small-caps lining-nums common-ligatures">'
        '<span id="t">x</span></div>',
      );
      expect(style.fontVariantCaps, CssFontVariantCaps.smallCaps);
      expect(style.fontVariantNumeric?.figure, CssNumericFigure.lining);
    });

    test('conflicting numeric keywords are invalid', () {
      final style = _target(
        '<span id="t" style="font-variant-numeric:ordinal;'
        'font-variant-numeric:lining-nums oldstyle-nums">x</span>',
      );
      expect(style.fontVariantNumeric?.ordinal, isTrue);
    });

    test('font-stretch keywords and percentages', () {
      expect(
        _target(
          '<span id="t" style="font-stretch:semi-expanded">x</span>',
        ).fontStretch,
        112.5,
      );
      expect(
        _target('<span id="t" style="font-stretch:80%">x</span>').fontStretch,
        80,
      );
    });
  });

  group('font-family', () {
    test('quoted names, identifier sequences and generics', () {
      final style = _target(
        '<p id="t" style="font-family:&quot;Segoe UI&quot;, Helvetica  Neue,'
        ' \'Noto Sans\', sans-serif">x</p>',
      );
      expect(style.fontFamilies, [
        'Segoe UI',
        'Helvetica Neue',
        'Noto Sans',
        'sans-serif',
      ]);
    });

    test('10k elements sharing a 4 KB stack resolve within budget', () {
      final stack = [
        for (var i = 0; i < 230; i++) '"Example Family $i"',
        'sans-serif',
      ].join(', ');
      expect(stack.length, greaterThan(4096));
      List<dom.Element> elements(int count) => html_parser
          .parse('<div>${'<span>x</span>' * count}</div>')
          .querySelectorAll('span');
      StyleResolver resolver() => StyleResolver(
        stylesheet: CssParser.parseStylesheet('span{font-family:$stack}'),
        rootStyle: const HtmlStyle(fontSize: 16),
      );
      // Warm the JIT on a smaller document.
      final warm = resolver();
      for (final element in elements(1000)) {
        warm.resolve(element, const HtmlStyle(fontSize: 16));
      }

      final targets = elements(10000);
      final cold = resolver();
      // Selector matching is not what this test measures.
      targets.forEach(cold.sheetDeclarationsFor);
      final parsesBefore = CssValues.debugFamilyListParses;
      final watch = Stopwatch()..start();
      for (final element in targets) {
        cold.resolve(element, const HtmlStyle(fontSize: 16));
      }
      watch.stop();
      // The stack is parsed once per distinct string (the old mapper split
      // it once per element: 10,000 times, about 1.4 s in debug).
      expect(CssValues.debugFamilyListParses - parsesBefore, lessThan(2));
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 300)).inMilliseconds),
        reason: 'took ${watch.elapsedMilliseconds} ms',
      );
      expect(
        cold.resolve(targets.last, const HtmlStyle(fontSize: 16)).fontFamilies,
        hasLength(231),
      );
    }, tags: [perfTag]);
  });
}

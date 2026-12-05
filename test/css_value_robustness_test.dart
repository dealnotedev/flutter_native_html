import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'support/perf_budget.dart';

// Extreme and garbage values: exponents, infinities and NaN from math
// functions, and random token soup never reach layout as non-finite numbers
// and never throw.

bool _finite(CssLength? length) {
  if (length == null) return true;
  if (!length.value.isFinite) return false;
  if (length.isCalc) {
    final value = length.resolve(
      fontSize: 16,
      rootFontSize: 16,
      percentBase: 500,
    );
    return value != null && value.isFinite;
  }
  return true;
}

void _expectFinite(HtmlStyle style, String reason) {
  final lengths = [
    style.width,
    style.minWidth,
    style.maxWidth,
    style.height,
    style.minHeight,
    style.maxHeight,
    style.flexBasis,
    style.margin?.top,
    style.margin?.right,
    style.margin?.bottom,
    style.margin?.left,
    style.padding?.top,
    style.padding?.right,
    style.padding?.bottom,
    style.padding?.left,
  ];
  for (final length in lengths) {
    expect(_finite(length), isTrue, reason: '$reason: $length');
  }
  for (final value in [
    style.fontSize,
    style.lineHeight,
    style.lineHeightPx,
    style.letterSpacing,
    style.opacity,
    style.borderRadius,
    style.borderRadiusPercent,
    style.borderSpacingH,
    style.borderSpacingV,
    style.borders?.top?.width,
    style.borders?.left?.width,
    style.flexGrow,
    style.flexShrink,
    style.fontStretch,
    style.backgroundPositionX,
    style.backgroundPositionY,
  ]) {
    if (value != null) expect(value.isFinite, isTrue, reason: reason);
  }
}

const _extreme =
    'width:calc(1px * infinity);max-width:calc(infinity * 1%);'
    'min-width:calc(-infinity * 1px);height:1e300px;'
    'padding:calc(NaN * 1px) calc(1% * infinity);'
    'margin:calc(-infinity * 1px) 1e999px;'
    'font-size:calc(infinity * 1px);line-height:calc(infinity * 1px);'
    'letter-spacing:1e30px;border:calc(infinity * 1px) solid red;'
    'border-radius:calc(infinity * 1%) calc(NaN * 1px);'
    'border-spacing:1e300px;opacity:calc(infinity);'
    'background-position:calc(infinity * 1px) 1e300px;'
    'flex:calc(infinity) 1e300 calc(NaN * 1px)';

void main() {
  test('extreme values compute to finite numbers', () {
    final document = html_parser.parse(
      '<div style="$_extreme"><p style="$_extreme">x</p></div>',
    );
    final resolver = StyleResolver(
      stylesheet: CssParser.parseStylesheet(''),
      rootStyle: const HtmlStyle(fontSize: 16),
      availableWidth: 500,
    );
    final div = resolver.resolve(
      document.querySelector('div')!,
      const HtmlStyle(fontSize: 16),
    );
    _expectFinite(div, 'div');
    expect(div.fontSize, StyleResolver.maxFontSize);
    // Resolved lengths stay inside the math-function range.
    expect(div.letterSpacing, CssMathExpression.maxMagnitude);
    expect(div.borderSpacingH, CssMathExpression.maxMagnitude);
    expect(div.borders?.top?.width, CssMathExpression.maxMagnitude);
    final p = resolver.resolve(
      document.querySelector('p')!,
      div.inheritedOnly(),
    );
    _expectFinite(p, 'p');
  });

  testWidgets('extreme values lay out without exceptions', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: HtmlEmailView(
              html:
                  '<div style="width:calc(100% - 1e300px)">a</div>'
                  '<div style="width:calc((480px - 100%) * 1e300);'
                  'min-width:50%;max-width:100%">b</div>'
                  '<div style="padding:calc(10% - infinity * 1px)">c</div>'
                  '<div style="font-size:1e6px;line-height:calc(1px * NaN)">'
                  'd</div>',
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('d'), findsWidgets);
  });

  test('random token soup never throws and stays finite', () {
    const properties = [
      'width',
      'max-width',
      'margin',
      'padding',
      'border',
      'border-radius',
      'font',
      'font-size',
      'line-height',
      'background',
      'color',
      'flex',
      'gap',
      'opacity',
      'letter-spacing',
      'border-spacing',
      'all',
      'text-decoration',
      'list-style',
      'font-variant',
    ];
    const parts = [
      '1px',
      '-2em',
      '50%',
      '0',
      '1e400px',
      'calc(',
      'calc(1px + 2%)',
      'min(1px, 2%)',
      'clamp(1px,',
      ')',
      '(',
      '/',
      ',',
      'auto',
      'none',
      'red',
      'rgb(1 2 3 / 50%)',
      'color-mix(in oklch, red, blue)',
      'var(--x)',
      'inherit',
      'bold',
      'serif',
      '"Open Sans"',
      'url(a.png)',
      '#abc',
      'infinity',
      'NaN',
      '!',
      ';',
      '\\',
    ];
    final random = Random(7);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 1500; i++) {
      final property = properties[random.nextInt(properties.length)];
      final value = [
        for (var j = random.nextInt(6) + 1; j > 0; j--)
          parts[random.nextInt(parts.length)],
      ].join(random.nextBool() ? ' ' : '');
      final html =
          '<div style="--x:${parts[random.nextInt(parts.length)]};'
          '$property:$value"><span>x</span></div>';
      final document = html_parser.parse(html.replaceAll('"', '&quot;'));
      final resolver = StyleResolver(
        stylesheet: CssParser.parseStylesheet(''),
        rootStyle: const HtmlStyle(fontSize: 16),
        availableWidth: 500,
      );
      void visit(dom.Element element, HtmlStyle inherited) {
        final style = resolver.resolve(element, inherited);
        _expectFinite(style, '$property:$value');
        for (final child in element.children) {
          visit(child, style.inheritedOnly());
        }
      }

      visit(document.documentElement!, const HtmlStyle(fontSize: 16));
    }
    watch.stop();
    expect(watch.elapsed, lessThan(perfBudget(const Duration(seconds: 20))));
  }, tags: [perfTag]);
}

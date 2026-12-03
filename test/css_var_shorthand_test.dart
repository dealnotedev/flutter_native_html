import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/src/css/css_length.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// var() in shorthands: substitution happens before the shorthand is
// expanded, and a value that does not parse after substitution is invalid
// at computed-value time, so the property behaves as `unset`.

HtmlStyle _target(String html, {String css = ''}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xff000000)),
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

  visit(document.documentElement!, const HtmlStyle(fontSize: 16));
  return found!;
}

const _px = CssLengthUnit.px;

void main() {
  test('padding:var(--p) expands after substitution', () {
    final style = _target(
      '<div id="t" style="--p:10px 20px;padding:var(--p)">x</div>',
    );
    expect(style.padding?.top, const CssLength(10, _px));
    expect(style.padding?.right, const CssLength(20, _px));
    expect(style.padding?.bottom, const CssLength(10, _px));
    expect(style.padding?.left, const CssLength(20, _px));
  });

  test('margin:0 var(--g) mixes literals and references', () {
    final style = _target(
      '<p id="t" style="margin:0 var(--g)">x</p>',
      css: ':root{--g:1cm}',
    );
    expect(style.margin?.top, CssLength.zero);
    expect(style.margin?.left?.unit, _px);
    expect(style.margin?.left?.value, closeTo(96 / 2.54, 1e-9));
  });

  test('border:var(--b) is split after substitution', () {
    // Chrome: a 2px solid red border on every side.
    final style = _target(
      '<div id="t" style="border:var(--b)">x</div>',
      css: ':root{--b:2px solid red}',
    );
    for (final side in [
      style.borders?.top,
      style.borders?.right,
      style.borders?.bottom,
      style.borders?.left,
    ]) {
      expect(side?.width, 2);
      expect(side?.style, CssBorderStyle.solid);
      expect(side?.color, const Color(0xffff0000));
    }
  });

  test('font:var(--font) sets every font longhand', () {
    final style = _target(
      '<div id="t" style="font:var(--font)">x</div>',
      css: ':root{--font:italic bold 20px/30px Georgia, serif}',
    );
    expect(style.fontSize, 20);
    expect(style.lineHeightPx, 30);
    expect(style.fontWeight, FontWeight.bold);
    expect(style.fontStyle, FontStyle.italic);
    expect(style.fontFamilies, ['Georgia', 'serif']);
  });

  test('a fallback is used for an undefined property', () {
    final style = _target('<p id="t" style="margin:var(--m, 4px 0)">x</p>');
    expect(style.margin?.top, const CssLength(4, _px));
    expect(style.margin?.left, CssLength.zero);
  });

  test('an undefined reference makes the shorthand unset', () {
    // Chrome: the inline border wins the cascade but is invalid at
    // computed-value time, so it is unset (no border), not the rule's border.
    final style = _target(
      '<div id="t" style="border:var(--undefined)">x</div>',
      css: 'div{border:1px solid blue}',
    );
    expect(style.borders?.top?.style, CssBorderStyle.none);
    expect(style.borders?.top?.width, 0);
  });

  test('an invalid substituted value is unset, not the UA value', () {
    // Chrome: p margins unset -> 0, not the 1em UA margins.
    final style = _target('<p id="t" style="--m:red;margin:var(--m)">x</p>');
    expect(style.margin?.top, CssLength.zero);
  });

  test('an unset colour inherits instead of the UA link colour', () {
    final style = _target(
      '<div style="color:#008000"><a id="t" href="https://example.com" '
      'style="color:var(--missing)">x</a></div>',
    );
    expect(style.color, const Color(0xff008000));
  });

  test('gap and flex shorthands with var()', () {
    final style = _target(
      '<div id="t" style="--f:2 0 10px;flex:var(--f)">x</div>',
    );
    expect(style.flexGrow, 2);
    expect(style.flexShrink, 0);
    expect(style.flexBasis, const CssLength(10, _px));
  });
}

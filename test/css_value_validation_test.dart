import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/src/css/css_length.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_property_registry.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

// Value validation: a declaration whose value does not match its property's
// grammar (or that the renderer cannot render) is dropped when the block is
// parsed, so an earlier valid declaration of the same property applies, as
// in browsers.

HtmlStyle _style(String inline, {String css = '', String tag = 'div'}) {
  final document = html_parser.parse('<$tag style="$inline">x</$tag>');
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16),
    availableWidth: 600,
  );
  final html = document.documentElement!;
  final body = document.body!;
  final htmlStyle = resolver.resolve(html, const HtmlStyle(fontSize: 16));
  final bodyStyle = resolver.resolve(body, htmlStyle.inheritedOnly());
  return resolver.resolve(
    document.querySelector(tag)!,
    bodyStyle.inheritedOnly(),
  );
}

void main() {
  group('isValidValue', () {
    // (property, value, valid) — what Chrome's CSS.supports() answers,
    // except for valid values the renderer cannot draw (marked "drawn"),
    // which are rejected so that a fallback applies.
    for (final (property, value, valid) in <(String, String, bool)>[
      ('width', '600px', true),
      ('width', '50%', true),
      ('width', 'calc(100% - 40px)', true),
      ('width', 'auto', true),
      ('width', '600', false), // unitless non-zero
      ('width', '0', true),
      ('width', '-10px', false),
      // The intrinsic sizing keywords are drawn now (wave 4); Chrome
      // rejects the -moz- forms.
      ('width', '-webkit-fill-available', true),
      ('width', 'fit-content', true),
      ('width', '-moz-fit-content', false),
      ('max-width', 'none', true),
      ('min-width', 'none', false),
      ('height', '1e3px', true),
      ('display', 'block', true),
      ('display', 'flow-root', true),
      // Chrome accepts the legacy WebKit box (a flex container) but not
      // the Gecko one.
      ('display', '-webkit-box', true),
      ('display', '-moz-box', false),
      // Accepted, laid out as a block (a new formatting context); see
      // the @supports test below, which stays false.
      ('display', 'grid', true),
      ('display', 'inline-flex', true),
      ('margin-left', 'auto', true),
      ('margin-left', '-1.5em', true),
      ('margin', '0cm 0cm 0cm 0cm', true),
      ('margin', '0px 0px 0px 0.8ex', true),
      ('margin', '1px 2px 3px 4px 5px', false),
      ('margin', '1px foo', false),
      ('padding', '3.0pt 0in 0in 0in', true),
      ('padding', '-1px', false),
      ('padding-left', 'calc(5px + 5px)', true),
      ('padding-left', 'calc(5px + 5)', false), // length + number
      ('opacity', '.5', true),
      ('opacity', '50%', true),
      ('opacity', 'calc(1 / 2)', true),
      ('opacity', '0.5px', false),
      ('line-height', 'calc(1em + 4px)', true),
      ('line-height', '1.5', true),
      ('line-height', '-1', false),
      ('vertical-align', 'foo', false),
      ('vertical-align', '-2px', true),
      ('vertical-align', 'middle', true),
      ('font-weight', '650', true),
      ('font-weight', '1001', false),
      ('font-weight', 'bolder', true),
      ('font-size', 'xxx-large', true),
      ('font-size', '-1px', false),
      ('font-family', 'Arial, "Helvetica Neue", sans-serif', true),
      ('font-family', 'Arial,, serif', false),
      ('font-family', '12px', false),
      ('color', 'rgb(0 0 0 / 50%)', true),
      ('color', 'currentColor', true),
      ('color', 'CanvasText', true),
      ('color', 'notacolor', false),
      ('background-color', '#12345', false),
      ('background-image', 'url(a.png)', true),
      ('background-image', 'linear-gradient(red, blue)', true),
      // Chrome draws radial and conic gradients; the prefixes it dropped
      // (-moz-, -o-) stay invalid so the fallback before them applies.
      ('background-image', 'radial-gradient(red, blue)', true),
      ('background-image', 'conic-gradient(red, blue)', true),
      ('background-image', '-moz-linear-gradient(top, red, blue)', false),
      ('background', 'radial-gradient(red, blue)', true),
      ('border', '2px outset #999', true),
      ('border', '2mm solid #999', true),
      ('border', '2qq solid #999', false), // unknown unit is not a colour
      ('border-top-style', 'groove', true),
      ('border-radius', '50% 0', true),
      ('border-radius', '10px / 20px', true),
      ('border-radius', '10px / ', false),
      ('text-align', '-webkit-center', true),
      ('text-align', 'middle', false),
      ('white-space', 'break-spaces', true),
      ('flex', '1 1 0%', true),
      ('flex', '1 1 1 1', false),
      ('font', 'bold 12px/1.5 Arial, sans-serif', true),
      ('font', '12px', false), // the family is required
      ('font', 'menu', true),
      ('gap', 'calc(10% + 4px) 8px', true),
      ('all', 'initial', true),
      ('all', 'red', false),
      ('frobnicate', '1', false),
      ('color', 'inherit', true),
      ('width', 'revert-layer', true),
      ('margin', 'var(--m)', true),
    ]) {
      test('$property: $value is ${valid ? 'valid' : 'invalid'}', () {
        expect(CssPropertyRegistry.isValidValue(property, value), valid);
      });
    }
  });

  group('an invalid later value keeps the earlier fallback', () {
    test('width:600px; width:-moz-fit-content keeps 600px', () {
      // Chrome drops the -moz- form. It accepts -webkit-fill-available:
      // `width:600px; width:-webkit-fill-available` fills the containing
      // block (375px in a 375px view), so that value replaces the fallback
      // (an auto width here; the layout stretches the box).
      expect(
        _style('width:600px;width:-moz-fit-content').width,
        const CssLength(600, CssLengthUnit.px),
      );
      expect(
        _style('width:600px;width:-webkit-fill-available').width,
        CssLength.auto,
      );
    });

    test('display:block; display:-moz-box keeps block', () {
      // Chrome drops -moz-box (it accepts -webkit-box, a flex container).
      final style = _style('display:block;display:-moz-box', tag: 'span');
      expect(style.display, CssDisplay.block);
    });

    test('padding-left:10px; padding-left:calc(5px + 5) keeps 10px', () {
      final style = _style('padding-left:10px;padding-left:calc(5px + 5)');
      expect(style.padding?.left, const CssLength(10, CssLengthUnit.px));
    });

    test('a valid calc() replaces the fallback', () {
      // Chrome: padding-left computes to 10px.
      final style = _style('padding-left:20px;padding-left:calc(5px + 5px)');
      expect(style.padding?.left, const CssLength(10, CssLengthUnit.px));
    });

    test('opacity:.5; opacity:50% is 0.5', () {
      expect(_style('opacity:.2;opacity:50%').opacity, 0.5);
    });

    test('vertical-align:foo keeps the earlier value', () {
      expect(
        _style('vertical-align:top;vertical-align:foo').verticalAlign,
        'top',
      );
    });

    test('a lower-specificity rule survives an invalid inline value', () {
      final style = _style('width:-moz-available', css: 'div{width:300px}');
      expect(style.width, const CssLength(300, CssLengthUnit.px));
    });

    test('an invalid shorthand leaves every longhand alone', () {
      final style = _style('margin:4px;margin:1px nonsense');
      expect(style.margin?.top, const CssLength(4, CssLengthUnit.px));
      expect(style.margin?.left, const CssLength(4, CssLengthUnit.px));
    });
  });

  group('@supports uses the same check', () {
    test('supported and unsupported values', () {
      final sheet = CssParser.parseStylesheet(
        '@supports (display: grid) { p { color: red } } '
        '@supports (display: flex) { p { color: blue } } '
        '@supports (width: calc(100% - 1px)) { p { margin-top: 3px } } '
        '@supports (width: 10qq) { p { margin-top: 9px } }',
      );
      final document = html_parser.parse('<p>x</p>');
      final resolver = StyleResolver(
        stylesheet: sheet,
        rootStyle: const HtmlStyle(fontSize: 16),
      );
      final style = resolver.resolve(
        document.querySelector('p')!,
        const HtmlStyle(fontSize: 16),
      );
      expect(style.color, const Color(0xff0000ff));
      expect(style.margin?.top, const CssLength(3, CssLengthUnit.px));
    });
  });

  group('unitless lengths', () {
    // One policy: CSS values follow standards mode (only zero may omit its
    // unit, plus the properties whose grammar takes numbers), while HTML
    // presentational attributes keep accepting bare pixel numbers.
    test('CSS rejects unitless margins, widths and border widths', () {
      final style = _style(
        'margin-top:5px;margin-top:10;width:20px;width:30;'
        'border:1px solid red;border-top-width:7',
      );
      expect(style.margin?.top, const CssLength(5, CssLengthUnit.px));
      expect(style.width, const CssLength(20, CssLengthUnit.px));
      expect(style.borders?.top?.width, 1);
    });

    test('numbers stay valid where the grammar takes them', () {
      final style = _style('line-height:1.5;opacity:0.4;flex:2;z-index:3');
      expect(style.lineHeight, 1.5);
      expect(style.opacity, 0.4);
      expect(style.flexGrow, 2);
    });

    test('HTML attributes keep bare pixel numbers', () {
      final document = html_parser.parse(
        '<table width="600" height="40"><tr><td>x</td></tr></table>',
      );
      final resolver = StyleResolver(
        stylesheet: CssParser.parseStylesheet(''),
        rootStyle: const HtmlStyle(fontSize: 16),
      );
      final style = resolver.resolve(
        document.querySelector('table')!,
        const HtmlStyle(fontSize: 16),
      );
      expect(style.width, const CssLength(600, CssLengthUnit.px));
      expect(style.height, const CssLength(40, CssLengthUnit.px));
    });
  });
}

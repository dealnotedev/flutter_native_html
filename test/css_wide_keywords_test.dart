import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/src/css/css_length.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// The CSS-wide keywords (inherit, initial, unset, revert, revert-layer) and
// the `all` shorthand, for every property, with the values Chrome computes.

/// Resolves [html] from the root down and returns the style of the element
/// with id `t`.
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

  visit(
    document.documentElement!,
    const HtmlStyle(fontSize: 16, color: Color(0xff000000)),
  );
  return found!;
}

void main() {
  group('inherit', () {
    test('h1 font-size:inherit takes the parent size, not 2em', () {
      // Chrome: 20px (the div's), not 40px.
      final style = _target(
        '<div style="font-size:20px"><h1 id="t">x</h1></div>',
        css: 'h1{font-size:inherit}',
      );
      expect(style.fontSize, 20);
    });

    test('non-inherited properties copy the parent computed value', () {
      // Chrome: width 300px; margin-left 2em of the parent's 10px = 20px.
      final style = _target(
        '<div style="width:300px;font-size:10px;margin-left:2em;'
        'background-color:#123456;border-top:3px dashed #ff0000">'
        '<p id="t" style="width:inherit;font-size:30px;margin-left:inherit;'
        'background-color:inherit;border-top:inherit">x</p></div>',
      );
      expect(style.width, const CssLength(300, CssLengthUnit.px));
      expect(style.margin?.left, const CssLength(20, CssLengthUnit.px));
      expect(style.backgroundColor, const Color(0xff123456));
      expect(style.borders?.top?.width, 3);
      expect(style.borders?.top?.style, CssBorderStyle.dashed);
      expect(style.borders?.top?.color, const Color(0xffff0000));
    });

    test('th text-align:inherit drops the UA centring', () {
      final style = _target(
        '<table style="text-align:right"><tr><th id="t" '
        'style="text-align:inherit">x</th></tr></table>',
      );
      expect(style.textAlign, TextAlign.right);
    });

    test('line-height:inherit keeps a px line height', () {
      final style = _target(
        '<div style="line-height:30px"><span id="t" '
        'style="line-height:2;line-height:inherit">x</span></div>',
      );
      expect(style.lineHeightPx, 30);
      expect(style.lineHeight, isNull);
    });
  });

  group('initial', () {
    test('p margin:initial removes the UA margins', () {
      final style = _target('<p id="t" style="margin:initial">x</p>');
      expect(style.margin?.top, CssLength.zero);
      expect(style.margin?.bottom, CssLength.zero);
    });

    test('display, font-size, font-weight and width', () {
      // Chrome: display inline, font-size medium (16px here), weight 400,
      // width auto over the presentational width.
      final style = _target(
        '<div style="font-size:30px"><b id="t" style="display:initial;'
        'font-size:initial;font-weight:initial;width:initial" '
        'width="200">x</b></div>',
      );
      expect(style.display, CssDisplay.inline);
      expect(style.fontSize, 16);
      expect(style.fontWeight, FontWeight.normal);
      expect(style.width, CssLength.auto);
    });

    test('color:initial is CanvasText', () {
      final style = _target(
        '<div style="color:red"><span id="t" style="color:initial">x'
        '</span></div>',
      );
      expect(style.color, const Color(0xff000000));
    });

    test('max-width:initial is none', () {
      final style = _target(
        '<div id="t" style="max-width:300px;max-width:initial">x</div>',
      );
      expect(style.maxWidth, CssLength.auto);
    });
  });

  group('unset', () {
    test('inherited properties inherit, others are initial', () {
      // Chrome: color red (inherited), margin 0 (initial).
      final style = _target(
        '<div style="color:red"><p id="t" style="color:unset;'
        'margin:unset">x</p></div>',
        css: 'p{color:blue}',
      );
      expect(style.color, const Color(0xffff0000));
      expect(style.margin?.top, CssLength.zero);
    });

    test('a link with color:unset takes the text colour', () {
      final style = _target(
        '<div style="color:#008000"><a id="t" href="https://example.com" '
        'style="color:unset">x</a></div>',
      );
      expect(style.color, const Color(0xff008000));
    });
  });

  group('revert', () {
    test('revert goes back to the user-agent margins', () {
      // Chrome: the author margin:0 is reverted to the UA 1em (16px).
      final style = _target(
        '<p id="t" style="margin:revert">x</p>',
        css: 'p{margin:0}',
      );
      expect(style.margin?.top, const CssLength(1, CssLengthUnit.em));
    });

    test('revert-layer in a style attribute rolls back to the stylesheet', () {
      // The style attribute is a layer of its own above the stylesheet's
      // unlayered rules (Chrome).
      final style = _target(
        '<h1 id="t" style="font-weight:revert-layer">x</h1>',
        css: 'h1{font-weight:300}',
      );
      expect(style.fontWeight, FontWeight.w300);
    });

    test('revert-layer without a lower layer behaves like revert', () {
      final style = _target(
        '<h1 id="t" style="font-weight:revert-layer">x</h1>',
        css: 'p{font-weight:300}',
      );
      expect(style.fontWeight, FontWeight.bold);
    });
  });

  group('all', () {
    test('all:initial resets every property', () {
      final style = _target(
        '<div style="color:red;font-size:30px"><p id="t" '
        'style="all:initial">x</p></div>',
        css: 'p{font-weight:bold}',
      );
      expect(style.display, CssDisplay.inline);
      expect(style.margin?.top, CssLength.zero);
      expect(style.fontSize, 16);
      expect(style.fontWeight, FontWeight.normal);
      expect(style.color, const Color(0xff000000));
    });

    test('all:unset inherits the inherited properties', () {
      final style = _target(
        '<div style="color:red;font-size:30px"><p id="t" '
        'style="all:unset">x</p></div>',
      );
      expect(style.display, CssDisplay.inline);
      expect(style.margin?.top, CssLength.zero);
      expect(style.fontSize, 30);
      expect(style.color, const Color(0xffff0000));
    });

    test('a later longhand overrides all', () {
      final style = _target(
        '<p id="t" style="all:initial;display:block;margin-top:4px">x</p>',
      );
      expect(style.display, CssDisplay.block);
      expect(style.margin?.top, const CssLength(4, CssLengthUnit.px));
      expect(style.margin?.bottom, CssLength.zero);
    });

    test('all keeps direction', () {
      final decls = CssParser.parseInlineDeclarations('all:initial');
      expect(decls.values.containsKey('direction'), isFalse);
      expect(decls.values['margin-top'], 'initial');
    });
  });

  test('every property accepts every CSS-wide keyword', () {
    for (final keyword in [
      'inherit',
      'initial',
      'unset',
      'revert',
      'revert-layer',
    ]) {
      for (final property in [
        'font-size',
        'font-style',
        'text-align',
        'display',
        'text-transform',
        'white-space',
        'border-radius',
        'font',
        'background',
        'flex',
      ]) {
        final decls = CssParser.parseInlineDeclarations('$property:$keyword');
        expect(decls.values, isNotEmpty, reason: '$property:$keyword');
        expect(decls.values.values.toSet(), {
          keyword,
        }, reason: '$property:$keyword');
      }
    }
  });
}

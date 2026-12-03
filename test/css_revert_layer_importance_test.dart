// An `!important` revert-layer rolls back to the normal declarations of the
// layers before its own; the declarations of its own layer, important and
// normal, and of the layers after it (unlayered rules included), important
// or not, are rolled back with it.
// Expected values are Chrome's.

import 'package:flutter/painting.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

Color? _color(String html, String css) {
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
  return found!.color;
}

const _green = Color(0xff00ff00);
const _blue = Color(0xff0000ff);
const _black = Color(0xff000000);

void main() {
  test('rolls back past the normal declarations of its own layer', () {
    // Chrome: green. Layer b's normal blue is rolled back with b.
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: #0f0 } } @layer b { p { color: #00f } } '
            '@layer b { p { color: revert-layer !important } }',
      ),
      _green,
    );
  });

  test('rolls back past unlayered normal declarations', () {
    // Chrome: green. The unlayered blue comes after layer b, so it is
    // rolled back too.
    expect(
      _color(
        '<p id="t" class="x">x</p>',
        '@layer a { p { color: #0f0 } } '
            '@layer b { .x { color: revert-layer !important } } '
            'p { color: #00f }',
      ),
      _green,
    );
  });

  test('important values of later layers are rolled back too', () {
    // Chrome 159: the inherited black, not b's important blue (which the
    // important cascade puts below a): a's revert-layer rolls back to the
    // normal declarations of the layers before a, and there are none.
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: #0f0; color: revert-layer !important } } '
            '@layer b { p { color: #00f !important } }',
      ),
      _black,
    );
    // Chrome: green, then blue; the important red after the reverting
    // layer (layered or not) is rolled back with it.
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: #0f0 } } '
            '@layer b { p { color: revert-layer !important } } '
            '@layer c { p { color: red !important } }',
      ),
      _green,
    );
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: #0f0 } } '
            '@layer b { p { color: revert-layer !important } } '
            'p { color: red !important }',
      ),
      _green,
    );
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: #0f0 } } @layer b { p { color: #00f } } '
            '@layer c { p { color: revert-layer !important } } '
            '@layer d { p { color: red !important } }',
      ),
      _blue,
    );
  });

  test('with no earlier layer it behaves like revert', () {
    // Chrome: the inherited black. The unlayered red is rolled back.
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: revert-layer !important } } p { color: red }',
      ),
      _black,
    );
  });

  test('a normal revert-layer keeps rolling back to the layer below', () {
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { p { color: #0f0 } } @layer b { p { color: #00f } } '
            '@layer b { p { color: revert-layer } }',
      ),
      _green,
    );
  });

  test('nested layers order before their parent layer', () {
    // `a.inner` ranks before `a`; reverting `a` lands on `a.inner`.
    expect(
      _color(
        '<p id="t">x</p>',
        '@layer a { @layer inner { p { color: #0f0 } } p { color: #00f } } '
            '@layer a { p { color: revert-layer !important } }',
      ),
      _green,
    );
  });
}

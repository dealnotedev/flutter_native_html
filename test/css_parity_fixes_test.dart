// CSS cases where the engine used to differ from Chrome: linear-time
// declaration parsing, cascade layer order under @media, revert and
// revert-layer, empty custom properties, selector validity, static form
// pseudo-classes, [hidden], system colours under the color-scheme meta,
// link colours as currentColor, viewport-height units, HTML dimension
// attributes, and huge numbers that must not reach layout.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Resolves [html] from the root down and returns the style of the element
/// with id [id].
HtmlStyle _style(
  String html, {
  String css = '',
  String id = 't',
  double width = 600,
  Brightness brightness = Brightness.light,
  String? documentColorScheme,
}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xff000000)),
    availableWidth: width,
    brightness: brightness,
    documentColorScheme: documentColorScheme,
  );
  HtmlStyle? found;
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    if (element.id == id) found = style;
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

/// The declarations the cascade gives the element with id `t`.
Map<String, String> _declarations(String html, String css) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16),
    availableWidth: 600,
  );
  return resolver.computedDeclarationsFor(document.getElementById('t')!);
}

Widget _view(String html, {Size size = const Size(400, 800)}) => MediaQuery(
  data: MediaQueryData(size: size),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: SingleChildScrollView(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: size.width,
          child: HtmlEmailView(
            html: html,
            config: const HtmlRenderConfig(enableTextSelection: false),
          ),
        ),
      ),
    ),
  ),
);

Finder _boxColored(Color color) => find.byWidgetPredicate(
  (widget) =>
      widget is Container &&
      widget.decoration is BoxDecoration &&
      (widget.decoration! as BoxDecoration).color == color,
);

void main() {
  group('declaration parsing', () {
    int millisecondsToParse(String css) {
      final watch = Stopwatch()..start();
      HtmlEmailParser().parse('<style>$css</style><p>x</p>');
      CssParser.parseInlineDeclarations(css);
      return watch.elapsedMilliseconds;
    }

    test('runs of junk without semicolons parse in linear time', () {
      String junk(int n) => 'p { ${'a:b{} ' * n} color: red }';
      String blocks(int n) => 'p { ${'a{}' * n} color: red }';
      millisecondsToParse(junk(1000));
      final small = millisecondsToParse(junk(8000)) + 1;
      final large = millisecondsToParse(junk(32000));
      // Quadratic parsing took 16 times as long for 4 times the input.
      expect(large, lessThan(small * 8 + 300));
      final smallBlocks = millisecondsToParse(blocks(8000)) + 1;
      final largeBlocks = millisecondsToParse(blocks(32000));
      expect(largeBlocks, lessThan(smallBlocks * 8 + 300));
    });

    test('the declaration after the junk still applies', () {
      final declarations = _declarations(
        '<p id="t">x</p>',
        'p { ${'a{}' * 100} color: red }',
      );
      expect(declarations['color'], 'red');
    });

    test('an empty custom property substitutes nothing', () {
      // The "space toggle": `var(--on) #0000ff` is just the colour.
      final on = _style(
        '<div id="t" class="box"></div>',
        css: '.box { --on: ; height: 20px; background: var(--on) #0000ff }',
      );
      expect(on.backgroundColor, const Color(0xff0000ff));
      // `--x` is defined (empty), so the fallback does not apply and the
      // colour is invalid at computed-value time: inherited.
      final off = _style(
        '<p id="t">x</p>',
        css: 'p { --x: ; color: var(--x, red) }',
      );
      expect(off.color, const Color(0xff000000));
    });
  });

  group('cascade layers', () {
    test('a layer declared only in a @media that does not apply has no '
        'place in the order', () {
      const css =
          '@media print { @layer b { p { color: green } } } '
          '@layer a { p { color: red } } @layer b { p { color: blue } }';
      expect(_declarations('<p id="t">x</p>', css)['color'], 'blue');
    });

    test('a width-dependent @media orders the layers per width', () {
      const css =
          '@media (max-width: 300px) { @layer b { .box { height: 10px } } } '
          '@layer a { .box { height: 20px } } '
          '@layer b { .box { height: 40px } }';
      const html = '<div id="t" class="box"></div>';
      expect(
        _style(html, css: css, width: 400).height,
        const CssLength(40, CssLengthUnit.px),
      );
      // At 250px the @media applies: b is declared first, so a wins.
      expect(
        _style(html, css: css, width: 250).height,
        const CssLength(20, CssLengthUnit.px),
      );
    });
  });

  group('revert and revert-layer', () {
    test('revert-layer rolls back to the previous layer', () {
      final layered = _style(
        '<p id="t">M3</p>',
        css:
            '@layer base { p { color: #00ff00 } } '
            '@layer theme { p { color: #ff0000; color: revert-layer } }',
      );
      expect(layered.color, const Color(0xff00ff00));
      final unlayered = _style(
        '<div style="color:#0000ff"><p id="t" class="rl">x</p></div>',
        css:
            '@layer base { p.rl { color: #0f0 } } p.rl { color: revert-layer }',
      );
      expect(unlayered.color, const Color(0xff00ff00));
    });

    test('an important revert-layer rolls back below its layer', () {
      // Chrome: green. The important layers run in reverse order, and with
      // no important value below layer b the normal cascade applies.
      final toNormal = _style(
        '<p id="t">x</p>',
        css:
            '@layer a { p { color: #00ff00 } } '
            '@layer b { p { color: red !important; '
            'color: revert-layer !important } }',
      );
      expect(toNormal.color, const Color(0xff00ff00));
      // An important value of a later layer (below a for important
      // declarations) is rolled back too (Chrome 159): with no layer
      // before a, the inherited colour.
      final toImportant = _style(
        '<div style="color:#010203"><p id="t">x</p></div>',
        css:
            '@layer a { p { color: revert-layer !important } } '
            '@layer b { p { color: #0000ff !important } }',
      );
      expect(toImportant.color, const Color(0xff010203));
      // Nothing below: revert-layer acts as revert (the inherited colour).
      final none = _style(
        '<div style="color:#00ff00"><p id="t">x</p></div>',
        css: '@layer a { p { color: revert-layer !important } }',
      );
      expect(none.color, const Color(0xff00ff00));
    });

    test('a reverted link colour is the user-agent link colour', () {
      for (final css in [
        'a { color: #ff0000 } a.x { color: revert }',
        'a { color: #ff0000 } a.x { all: revert }',
      ]) {
        final style = _style(
          '<div style="color:#00ff00"><a id="t" class="x" '
          'href="https://example.com">x</a></div>',
          css: css,
        );
        expect(style.color, const Color(0xff1a0dab), reason: css);
      }
    });

    test('revert drops presentational hints', () {
      final style = _style(
        '<table><tr><td id="t" width="100" style="width:revert">x</td></tr>'
        '</table>',
      );
      expect(style.width, isNull);
    });
  });

  group('selectors', () {
    test('a selector list with a pseudo-class Chrome lacks is dropped', () {
      for (final css in [
        ':blank, #t { color: red }',
        ':local-link, #t { color: red }',
        ':target-within, #t { color: red }',
        ':current, #t { color: red }',
        ':matches(p) { color: red }',
      ]) {
        expect(
          _declarations('<p id="t">x</p>', css)['color'],
          isNull,
          reason: css,
        );
      }
    });

    test('static form controls match the validity pseudo-classes', () {
      String? color(String html, String css) =>
          _declarations(html, css)['color'];
      const css =
          ':valid { color: green } :invalid { color: red } '
          ':default { color: blue } :indeterminate { color: gray } '
          ':in-range { color: teal } :out-of-range { color: olive }';
      expect(color('<input id="t" required>', css), 'red');
      expect(color('<input id="t" required value="x">', css), 'green');
      expect(color('<input id="t" type="email" value="nope">', css), 'red');
      expect(
        color('<input id="t" type="number" min="1" max="5" value="9">', css),
        'olive',
      );
      expect(
        color('<input id="t" type="number" min="1" max="5" value="3">', css),
        'teal',
      );
      expect(
        color('<input id="t" type="checkbox" checked>', ':default{color:blue}'),
        'blue',
      );
      expect(color('<input id="t" type="radio" name="r">', css), 'gray');
      expect(color('<progress id="t"></progress>', css), 'gray');
      expect(
        color('<form id="t"><input required></form>', ':invalid{color:red}'),
        'red',
      );
      expect(
        color('<input id="t" required disabled>', ':invalid{color:red}'),
        isNull,
      );
    });
  });

  test('[hidden] shown by author display keeps its tag defaults', () {
    final heading = _style('<h1 id="t" hidden style="display:block">T</h1>');
    expect(heading.display, CssDisplay.block);
    expect(heading.fontSize, 32);
    expect(heading.fontWeight, FontWeight.bold);
    final list = _style('<ul id="t" hidden style="display:block"></ul>');
    expect(list.padding, isNotNull);
    expect(_style('<h1 id="t" hidden>T</h1>').display, CssDisplay.none);
  });

  test('system colours follow the color-scheme meta in a dark view', () {
    final dark = _style(
      '<p id="t" style="color:CanvasText">x</p>',
      brightness: Brightness.dark,
      documentColorScheme: 'light dark',
    );
    expect(dark.color, const Color(0xffffffff));
    final light = _style(
      '<p id="t" style="color:CanvasText">x</p>',
      brightness: Brightness.dark,
    );
    expect(light.color, const Color(0xff000000));
  });

  test('currentColor on a link is the link colour', () {
    final border = _style(
      '<p><a id="t" href="https://example.com" '
      'style="border-bottom:1px solid;text-decoration:none">x</a></p>',
    );
    expect(border.color, const Color(0xff1a0dab));
    expect(border.borders?.bottom?.color, const Color(0xff1a0dab));
    final background = _style(
      '<p><a id="t" href="https://example.com" '
      'style="background-color:currentColor">x</a></p>',
    );
    expect(background.color, const Color(0xff1a0dab));
    expect(background.backgroundColor, const Color(0xff1a0dab));
    // A dark background of its own still takes the light link colour.
    final button = _style(
      '<p><a id="t" href="https://example.com" '
      'style="background-color:#000">x</a></p>',
    );
    expect(button.color, const Color(0xff8ab4f8));
  });

  testWidgets('vh units use the view height and follow its changes', (
    tester,
  ) async {
    const red = Color(0xffff0000);
    await tester.pumpWidget(
      _view('<div style="height:50vh;background:#ff0000"></div>'),
    );
    expect(tester.getSize(_boxColored(red)).height, 400);
    await tester.pumpWidget(
      _view(
        '<style>@media (min-height: 100px) { .unused { color: red } }</style>'
        '<div style="height:50vh;background:#ff0000"></div>',
      ),
    );
    expect(tester.getSize(_boxColored(red)).height, 400);
    await tester.pumpWidget(
      _view(
        '<style>@media (min-height: 100px) { .unused { color: red } }</style>'
        '<div style="height:50vh;background:#ff0000"></div>',
        size: const Size(400, 600),
      ),
    );
    expect(tester.getSize(_boxColored(red)).height, 300);
  });

  test('table dimension attributes read the leading number', () {
    CssLength? width(String value) => _style(
      '<table><tr><td id="t" width="$value">x</td></tr></table>',
    ).width;
    expect(width('300 px'), const CssLength(300, CssLengthUnit.px));
    expect(width('3cm'), const CssLength(3, CssLengthUnit.px));
    expect(width('2in'), const CssLength(2, CssLengthUnit.px));
    expect(width('1e2'), const CssLength(1, CssLengthUnit.px));
    expect(width('50vw'), const CssLength(50, CssLengthUnit.px));
    expect(width('40%'), const CssLength(40, CssLengthUnit.percent));
  });

  group('math functions with percentages', () {
    Future<double> textLeft(WidgetTester tester, String html) async {
      await tester.pumpWidget(_view(html));
      return tester
          .getTopLeft(find.textContaining('Text', findRichText: true))
          .dx;
    }

    testWidgets('padding min(), max() and clamp() resolve against the box', (
      tester,
    ) async {
      // Chrome, 400px: 20, 10, 30 and 16.
      expect(
        await textLeft(tester, '<div style="padding-left:max(10px, 5%)">Text'),
        20,
      );
      expect(
        await textLeft(tester, '<div style="padding-left:min(10px, 5%)">Text'),
        10,
      );
      expect(
        await textLeft(
          tester,
          '<div style="padding-left:clamp(10px, 10%, 30px)">Text',
        ),
        30,
      );
      expect(
        await textLeft(
          tester,
          '<div style="padding:0 max(16px, calc((100% - 300px) / 2))">Text',
        ),
        50,
      );
    });

    testWidgets('margins with percentages resolve against the containing '
        'block', (tester) async {
      // Chrome: 60, 100 and 40.
      expect(
        await textLeft(
          tester,
          '<div style="width:400px"><div '
          'style="margin-left:calc(10% + 20px)">Text</div></div>',
        ),
        60,
      );
      expect(
        await textLeft(
          tester,
          '<div style="margin-left:calc(50% - 100px)">Text</div>',
        ),
        100,
      );
      expect(
        await textLeft(tester, '<div style="margin-left:10%">Text</div>'),
        40,
      );
    });

    testWidgets('a negative percentage margin moves the box out', (
      tester,
    ) async {
      // Chrome, 400px: 40 - 20 and 40 - 30.
      expect(
        await textLeft(
          tester,
          '<div style="margin-left:-5%;padding-left:40px">Text</div>',
        ),
        20,
      );
      expect(
        await textLeft(
          tester,
          '<div style="margin-left:calc(-5% - 10px);padding-left:40px">'
          'Text</div>',
        ),
        10,
      );
    });

    testWidgets("a flex item's percentages refer to the flex container", (
      tester,
    ) async {
      // Chrome, 400px: the item's own width does not matter.
      for (final (html, chrome) in [
        ('<div style="display:flex"><div style="margin-left:50%">Text', 200.0),
        (
          '<div style="display:flex;width:300px">'
              '<div style="margin-left:10%">Text',
          30.0,
        ),
        (
          '<div style="display:flex"><div '
              'style="width:100px;margin-left:calc(10% + 5px)">Text',
          45.0,
        ),
        (
          '<div style="display:flex"><div '
              'style="padding-left:max(10px,10%)">Text',
          40.0,
        ),
        ('<div style="display:flex"><div style="padding-left:10%">Text', 40.0),
      ]) {
        expect(await textLeft(tester, html), chrome, reason: html);
      }
    });

    testWidgets('a flex item follows its container when it is resized', (
      tester,
    ) async {
      const html =
          '<div style="display:flex"><div style="padding-left:10%">Text';
      expect(await textLeft(tester, html), 40);
      // The same render objects, laid out at another width.
      await tester.pumpWidget(_view(html, size: const Size(300, 800)));
      await tester.pump();
      expect(
        tester.getTopLeft(find.textContaining('Text', findRichText: true)).dx,
        30,
      );
    });
  });

  test("font-size keywords take Chrome's sizes", () {
    // Chrome's table for its 16px medium, whatever the base text size.
    for (final (keyword, px) in [
      ('xx-small', 9.0),
      ('x-small', 10.0),
      ('small', 13.0),
      ('medium', 16.0),
      ('large', 18.0),
      ('x-large', 24.0),
      ('xx-large', 32.0),
      ('xxx-large', 48.0),
    ]) {
      final document = html_parser.parse(
        '<p id="t" style="font-size:$keyword">x</p>',
      );
      final resolver = StyleResolver(
        stylesheet: CssParser.parseStylesheet(''),
        rootStyle: const HtmlStyle(fontSize: 14),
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

      visit(document.documentElement!, const HtmlStyle(fontSize: 14));
      expect(found!.fontSize, px, reason: keyword);
    }
  });

  group('huge numbers', () {
    testWidgets('a huge unitless line-height lays out', (tester) async {
      for (final value in ['1e40', '1e300', '1e308']) {
        await tester.pumpWidget(
          _view('<div style="line-height:$value">A</div>'),
        );
        expect(tester.takeException(), isNull, reason: value);
      }
    });

    testWidgets('huge flex factors lay out', (tester) async {
      await tester.pumpWidget(
        _view(
          '<div style="display:flex;width:100px">'
          '<div style="flex:0 1e308 300px">A</div>'
          '<div style="flex:0 1e308 300px">B</div></div>'
          '<div style="display:flex;width:100px">'
          '<div style="flex-shrink:1e306;width:300px">C</div>'
          '<div style="flex-grow:1e308">D</div></div>',
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

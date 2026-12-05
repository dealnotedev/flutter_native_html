import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/legacy_html_values.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

// Presentational attributes (WHATWG HTML Rendering §15.3): each maps to CSS
// only on the elements that support it, with HTML's legacy value parsers.
// Expected values are Chrome's.

/// A 1×1 PNG.
const _pixel =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0l'
    'EQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

/// Resolves every image to the 1×1 PNG.
class _Pixels extends HtmlImageResolver {
  const _Pixels();

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(
        MemoryImage(base64Decode(_pixel.substring(_pixel.indexOf(',') + 1))),
      );
}

/// [length] as (value, unit), which compare by value.
(double, CssLengthUnit)? _len(CssLength? length) =>
    length == null ? null : (length.value, length.unit);

HtmlStyle _style(String html, String selector, {HtmlStyle? inherited}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(''),
    rootStyle: const HtmlStyle(fontSize: 16),
  );
  return resolver.resolve(
    document.querySelector(selector)!,
    inherited ?? const HtmlStyle(fontSize: 16),
  );
}

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html: html,
              config: const HtmlRenderConfig(
                enableTextSelection: false,
                imageResolver: _Pixels(),
                pauseOffscreenImageAnimations: false,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('legacy colour values', () {
    for (final (input, expected) in [
      ('chucknorris', const Color(0xffc00000)),
      ('#FFFFF', const Color(0xfffffff0)),
      ('336699', const Color(0xff336699)),
      ('#abc', const Color(0xffaabbcc)),
      // Three digits without `#` are three one-digit components.
      ('fff', const Color(0xff0f0f0f)),
      ('red', const Color(0xffff0000)),
      ('  #00FF00  ', const Color(0xff00ff00)),
      ('#1234567890', const Color(0xff125690)),
      ('ninjaturtle', const Color(0xff00a000)),
      ('crap', const Color(0xffc0a000)),
      ('#0000000000000000000000ff', const Color(0xff0000ff)),
      // Whitespace only is not empty: it pads to #000000.
      ('   ', const Color(0xff000000)),
    ]) {
      test('"$input" parses as $expected', () {
        expect(LegacyHtmlValues.color(input), expected);
      });
    }

    test('empty and transparent give no colour', () {
      expect(LegacyHtmlValues.color(''), isNull);
      expect(LegacyHtmlValues.color('transparent'), isNull);
      expect(LegacyHtmlValues.color(null), isNull);
    });

    test('bgcolor uses the legacy parser', () {
      expect(
        _style(
          '<table bgcolor="chucknorris"></table>',
          'table',
        ).backgroundColor,
        const Color(0xffc00000),
      );
      expect(
        _style(
          '<table><tr><td bgcolor="#FFFFF">x</td></tr></table>',
          'td',
        ).backgroundColor,
        const Color(0xfffffff0),
      );
    });
  });

  group('hints apply only where HTML maps them', () {
    test('bgcolor, width and height on a div or p are ignored', () {
      final div = _style(
        '<div bgcolor="red" width="300" height="50">x</div>',
        'div',
      );
      expect(div.backgroundColor, isNull);
      expect(div.width, isNull);
      expect(div.height, isNull);
      final p = _style('<p width="10">x</p>', 'p');
      expect(p.width, isNull);
    });

    testWidgets('a div with width and bgcolor fills the line, unpainted', (
      tester,
    ) async {
      await _pump(tester, '<div width="100" bgcolor="#ff0000">Wide text</div>');
      // Chrome: the div is 400px wide; the text is not boxed or painted.
      expect(tester.getSize(find.text('Wide text')).width, 400);
      expect(
        tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .any((d) => d.color == const Color(0xffff0000)),
        isFalse,
      );
    });

    test('body text, bgcolor and background', () {
      final body = _style(
        '<body text="#336699" bgcolor="#eeeeee" background="bg.png">x</body>',
        'body',
      );
      expect(body.color, const Color(0xff336699));
      expect(body.backgroundColor, const Color(0xffeeeeee));
      expect(body.backgroundImage, 'bg.png');
    });
  });

  group('<font>', () {
    test('size keywords and relative sizes', () {
      // x-small, small, medium, large, x-large, xx-large, xxx-large.
      const sizes = {
        '1': 10.0,
        '2': 13.0,
        '3': 16.0,
        '4': 18.0,
        '5': 24.0,
        '6': 32.0,
        '7': 48.0,
        '+1': 18.0,
        '-1': 13.0,
        '+4': 48.0,
        '+10': 48.0,
        '-5': 10.0,
        '0': 10.0,
        '9': 48.0,
        ' 2px': 13.0,
        '2.9': 13.0,
      };
      for (final MapEntry(key: size, value: px) in sizes.entries) {
        expect(
          _style('<font size="$size">x</font>', 'font').fontSize,
          px,
          reason: 'size="$size"',
        );
      }
    });

    test('a size without digits is ignored', () {
      for (final size in ['', 'big', '+', '-']) {
        expect(
          _style('<font size="$size">x</font>', 'font').fontSize,
          16,
          reason: 'size="$size" keeps the inherited 16px',
        );
      }
    });

    test('color and face', () {
      final font = _style(
        '<font color="chucknorris" face="Georgia, Times New Roman, serif">'
            'x</font>',
        'font',
      );
      expect(font.color, const Color(0xffc00000));
      expect(font.fontFamilies, ['Georgia', 'Times New Roman', 'serif']);
    });

    testWidgets('renders the hinted size and colour', (tester) async {
      await _pump(
        tester,
        '<p>Small <font size="1" color="#008000">print</font></p>',
      );
      TextStyle? style;
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        rich.text.visitChildren((span) {
          if (span is TextSpan && span.text == 'print') style = span.style;
          return true;
        });
      }
      expect(style!.fontSize, 10);
      expect(style!.color, const Color(0xff008000));
    });
  });

  group('<img> hints', () {
    test('hspace and vspace set the margins', () {
      final img = _style('<img src="a.png" hspace="10" vspace="5">', 'img');
      expect(img.margin!.left!.value, 10);
      expect(img.margin!.right!.value, 10);
      expect(img.margin!.top!.value, 5);
      expect(img.margin!.bottom!.value, 5);
    });

    test('align floats left and right, aligns the others vertically', () {
      // Chrome: left/right float (and align to the top), middle and
      // absmiddle to the middle, absbottom to the bottom, bottom to the
      // baseline.
      const expected = {
        'left': ('left', 'top'),
        'right': ('right', 'top'),
        'top': (null, 'top'),
        'middle': (null, 'middle'),
        'absmiddle': (null, 'middle'),
        'absbottom': (null, 'bottom'),
        'bottom': (null, 'baseline'),
        'texttop': (null, 'text-top'),
      };
      for (final MapEntry(key: align, value: (float, vertical))
          in expected.entries) {
        final img = _style('<img src="a.png" align="$align">', 'img');
        expect(img.float, float, reason: align);
        expect(img.verticalAlign, vertical, reason: align);
        expect(img.textAlign, isNull, reason: align);
      }
    });

    test('width and height use the dimension value parser', () {
      final img = _style('<img src="a.png" width="600;" height="50%">', 'img');
      expect(_len(img.width), (600, CssLengthUnit.px));
      expect(_len(img.height), (50, CssLengthUnit.percent));
      expect(_style('<img src="a.png" width="auto">', 'img').width, isNull);
    });

    testWidgets('hspace offsets an inline image', (tester) async {
      await _pump(
        tester,
        '<p style="margin:0"><img src="$_pixel" width="40" '
        'height="40" hspace="12" vspace="4"></p>',
      );
      final host = tester.getRect(find.byType(HtmlEmailView));
      final image = tester.getRect(find.byType(Image));
      // Chrome: the image starts 12px in, below a 4px margin.
      expect(image.left - host.left, 12);
      expect(image.top - host.top, greaterThanOrEqualTo(4));
    });

    testWidgets('align="right" places the image at the right edge', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div><img src="$_pixel" width="40" height="40" '
        'align="right">Text beside</div>',
      );
      final host = tester.getRect(find.byType(HtmlEmailView));
      final image = tester.getRect(find.byType(Image));
      expect(image.right, host.right);
    });
  });

  test('dimension values', () {
    expect(_len(LegacyHtmlValues.dimension('600;')), (600, CssLengthUnit.px));
    expect(_len(LegacyHtmlValues.dimension(' 50%')), (
      50,
      CssLengthUnit.percent,
    ));
    expect(_len(LegacyHtmlValues.dimension('10em')), (10, CssLengthUnit.px));
    expect(LegacyHtmlValues.dimension('auto'), isNull);
    expect(LegacyHtmlValues.dimension('-5'), isNull);
    expect(LegacyHtmlValues.nonNegativeInteger(' +7px'), 7);
    expect(LegacyHtmlValues.nonNegativeInteger('x'), isNull);
  });
}

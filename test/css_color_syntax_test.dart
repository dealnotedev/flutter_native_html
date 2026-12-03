import 'package:flutter/widgets.dart';
import 'package:flutter_native_html/src/css/css_color.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// CSS Color 4/5 syntax. Expected values are what Chrome computes, rounded to
// 8-bit channels.

int _argb(String value, {Color? current, Brightness? scheme}) =>
    CssColor.tryParse(
      value,
      currentColor: current,
      colorScheme: scheme ?? Brightness.light,
    )!.toARGB32();

/// Asserts that each channel of [value] is within [tolerance] of [argb].
void _near(String value, int argb, {int tolerance = 1}) {
  final actual = _argb(value);
  for (final shift in [24, 16, 8, 0]) {
    final a = (actual >> shift) & 0xff;
    final e = (argb >> shift) & 0xff;
    expect(
      (a - e).abs(),
      lessThanOrEqualTo(tolerance),
      reason:
          '$value: 0x${actual.toRadixString(16)} vs '
          '0x${argb.toRadixString(16)}',
    );
  }
}

HtmlStyle _target(
  String html, {
  Brightness brightness = Brightness.light,
  String css = '',
}) {
  final document = html_parser.parse(html);
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xff000000)),
    brightness: brightness,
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
  group('hex and named colours', () {
    for (final (value, argb) in <(String, int)>[
      ('#f00', 0xffff0000),
      ('#F008', 0x88ff0000),
      ('#336699', 0xff336699),
      ('#33669980', 0x80336699),
      ('transparent', 0x00000000),
      ('RebeccaPurple', 0xff663399),
      ('lightgoldenrodyellow', 0xfffafad2),
    ]) {
      test(value, () => expect(_argb(value), argb));
    }
    for (final value in ['#12345', '#ggg', '336699', 'notacolor', '']) {
      test('"$value" is invalid', () {
        expect(CssColor.tryParse(value), isNull);
      });
    }
  });

  group('rgb() and hsl()', () {
    for (final (value, argb) in <(String, int)>[
      ('rgb(255, 0, 0)', 0xffff0000),
      ('rgba(0, 0, 255, .25)', 0x400000ff),
      ('rgba(0,0,255,25%)', 0x400000ff),
      ('rgb(100%, 0%, 0%)', 0xffff0000),
      ('rgb(255 0 0 / 50%)', 0x80ff0000),
      ('rgb(255 0 0 / 0.5)', 0x80ff0000),
      ('rgb(50% 100 0)', 0xff806400),
      ('rgb(none 128 0)', 0xff008000),
      ('rgb(calc(255 / 1) 0 0)', 0xffff0000),
      ('rgb(300 -5 0)', 0xffff0000),
      ('RGB(0 0 0)', 0xff000000),
      ('hsl(120deg 100% 25%)', 0xff008000),
      ('hsl(120, 100%, 50%)', 0xff00ff00),
      ('hsla(240, 100%, 50%, 0.5)', 0x800000ff),
      ('hsl(0.5turn 100 50)', 0xff00ffff),
      ('hsl(-120 100% 50%)', 0xff0000ff),
    ]) {
      test(value, () => expect(_argb(value), argb));
    }
    for (final value in [
      'rgb(255, 0 0)', // mixed separators
      'rgb(255,0,0,0.5,1)',
      'rgb(10%, 0, 0)', // legacy syntax mixes numbers and percentages
      'rgb(255 0 0 0.5)', // alpha needs a slash
      'rgb(none, 0, 0)', // none only in the space syntax
      'hsl(120, 100, 50)', // legacy hsl needs percentages
      'rgb(255px 0 0)',
    ]) {
      test('"$value" is invalid', () {
        expect(CssColor.tryParse(value), isNull);
      });
    }
  });

  group('hwb(), lab(), lch(), oklab(), oklch() and color()', () {
    for (final (value, argb) in <(String, int)>[
      ('hwb(0 0% 0%)', 0xffff0000),
      ('hwb(120 50% 50%)', 0xff808080),
      ('hwb(240 20% 20% / 0.5)', 0x803333cc),
      ('lab(50% 0 0)', 0xff777777),
      ('lab(100 0 0)', 0xffffffff),
      ('lch(54.29% 106.84 40.85)', 0xffff0000),
      ('oklab(0.628 0.2249 0.1258)', 0xffff0000),
      ('oklch(62.8% 0.2577 29.23)', 0xffff0000),
      ('oklch(0.452 0.313 264.05)', 0xff0000ff),
      ('color(srgb 1 0.5 0)', 0xffff8000),
      ('color(srgb-linear 0.2158 0.2158 0.2158)', 0xff808080),
      ('color(display-p3 1 0 0)', 0xffff0000),
      ('color(xyz 0.9505 1 1.089)', 0xffffffff),
    ]) {
      test(value, () => _near(value, argb));
    }

    test('out-of-gamut colours are clipped to sRGB', () {
      final color = CssColor.tryParse('oklch(70% 0.4 150)')!;
      expect(color.a, 1);
      expect(color.g, greaterThan(color.r));
      expect(color.g, greaterThan(color.b));
      for (final channel in [color.r, color.g, color.b]) {
        expect(channel, inInclusiveRange(0, 1));
      }
    });
  });

  group('color-mix()', () {
    for (final (value, argb) in <(String, int)>[
      ('color-mix(in srgb, red 50%, blue)', 0xff800080),
      ('color-mix(in srgb, red, blue 25%)', 0xffbf0040),
      ('color-mix(in srgb, red, transparent)', 0x80ff0000),
      ('color-mix(in srgb, red 30%, blue 30%)', 0x99800080),
      ('color-mix(in srgb-linear, white, black)', 0xffbcbcbc),
      ('color-mix(in oklab, white, black)', 0xff636363),
      ('color-mix(in oklch, white, black)', 0xff636363),
      ('color-mix(in srgb, color-mix(in srgb, red, blue), white)', 0xffc080c0),
    ]) {
      test(value, () => _near(value, argb));
    }

    test('oklch interpolates the hue the shorter way', () {
      // Chrome: color-mix(in oklch, red, blue) is a vivid purple, unlike
      // the dull sRGB average.
      final oklch = CssColor.tryParse('color-mix(in oklch, red, blue)')!;
      final srgb = CssColor.tryParse('color-mix(in srgb, red, blue)')!;
      expect(oklch.r + oklch.b, greaterThan(srgb.r + srgb.b));
      expect(oklch.g, lessThan(0.1));
    });

    for (final value in [
      'color-mix(srgb, red, blue)',
      'color-mix(in foo, red, blue)',
      'color-mix(in srgb, red 150%, blue)',
      'color-mix(in srgb, red)',
      'color-mix(in srgb, red 0%, blue 0%)',
    ]) {
      test('"$value" is invalid', () {
        expect(CssColor.tryParse(value), isNull);
      });
    }
  });

  group('currentColor', () {
    test('parses only with a current colour', () {
      expect(CssColor.tryParse('currentColor'), isNull);
      expect(CssColor.isValid('currentColor'), isTrue);
      expect(
        _argb('currentcolor', current: const Color(0xff123456)),
        0xff123456,
      );
      expect(
        _argb(
          'color-mix(in srgb, currentColor 50%, white)',
          current: const Color(0xff000000),
        ),
        0xff808080,
      );
    });

    test('works in every colour property', () {
      final style = _target(
        '<div id="t" style="color:#ff0000;background-color:currentColor;'
        'text-decoration-line:underline;text-decoration-color:currentColor;'
        'border:1px solid currentColor">x</div>',
      );
      expect(style.backgroundColor, const Color(0xffff0000));
      // The decoration colour stays `currentcolor` (null) in the style and
      // takes the element's colour when drawn.
      expect(style.textDecorationColor, isNull);
      expect(style.ownDecoration?.color, const Color(0xffff0000));
      expect(style.borders?.top?.color, const Color(0xffff0000));
    });

    test('color:currentColor inherits', () {
      final style = _target(
        '<div style="color:#0000ff"><span id="t" style="color:currentColor">'
        'x</span></div>',
      );
      expect(style.color, const Color(0xff0000ff));
    });
  });

  group('system colours', () {
    for (final (name, light, dark) in <(String, int, int)>[
      ('Canvas', 0xffffffff, 0xff121212),
      ('CanvasText', 0xff000000, 0xffffffff),
      ('LinkText', 0xff0000ee, 0xff9e9eff),
      ('VisitedText', 0xff551a8b, 0xffd0adf0),
      ('ButtonFace', 0xffefefef, 0xff6b6b6b),
      ('ButtonText', 0xff000000, 0xffffffff),
      ('GrayText', 0xff808080, 0xff808080),
      ('Highlight', 0xffb5d5ff, 0xff99c8ff),
      ('HighlightText', 0xff000000, 0xff000000),
      ('Field', 0xffffffff, 0xff3b3b3b),
      ('FieldText', 0xff000000, 0xffffffff),
      ('Mark', 0xffffff00, 0xffffff00),
      ('MarkText', 0xff000000, 0xff000000),
      ('WindowText', 0xff000000, 0xffffffff),
    ]) {
      test(name, () {
        expect(_argb(name), light);
        expect(_argb(name, scheme: Brightness.dark), dark);
      });
    }

    test('follow the element colour scheme in a dark view', () {
      final dark = _target(
        '<div style="color-scheme:light dark"><p id="t" '
        'style="color:CanvasText;background-color:Canvas">x</p></div>',
        brightness: Brightness.dark,
      );
      expect(dark.color, const Color(0xffffffff));
      expect(dark.backgroundColor, const Color(0xff121212));
      // Without a dark colour scheme the light values apply (Chrome).
      final light = _target(
        '<p id="t" style="color:CanvasText">x</p>',
        brightness: Brightness.dark,
      );
      expect(light.color, const Color(0xff000000));
    });
  });
}

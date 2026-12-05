// The forced-dark colour transform (HtmlOklabColorTransform): neutral and
// tinted fills keep their lightness steps above the canvas, borders keep
// their weight, grey text keeps its hierarchy, translucent colours are
// judged as composited, text contrast has a margin, and invisible text stays
// invisible. Values are asserted numerically (WCAG contrast, OKLab
// lightness).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' show Brightness, Color;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/email_color_transform.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

const _canvas = Color(0xff181818);
const _white = Color(0xffffffff);
const _transform = HtmlOklabColorTransform();
const _onPage = HtmlColorContext(
  canvas: _canvas,
  sourceBackdrop: _white,
  backdrop: _canvas,
);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

double _linear(double c) =>
    c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

/// OKLab lightness and chroma of an opaque colour.
(double, double, double) _oklab(Color color) {
  final r = _linear(color.r), g = _linear(color.g), b = _linear(color.b);
  double cbrt(double x) => math.pow(x, 1 / 3).toDouble();
  final l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  final ll = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
  final aa = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  final bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  return (ll, math.sqrt(aa * aa + bb * bb), math.atan2(bb, aa));
}

double _lightness(Color color) => _oklab(color).$1;

void main() {
  group('backgrounds', () {
    test('the page white becomes the canvas exactly', () {
      expect(_transform.background(_white, _onPage), _canvas);
    });

    test('light and mid neutral fills keep ordered steps above the canvas', () {
      // Lighter originals stay closer to the canvas; each keeps a step.
      const ramp = [
        0xfff4f4f4, // card
        0xffeeeeee, // chip
        0xffe0e0e0, // divider fill
        0xffcccccc, // disabled button
        0xffaaaaaa,
        0xff999999, // mid grey button
        0xff888888,
      ];
      var previous = _lightness(_canvas);
      for (final value in ramp) {
        final adapted = _transform.background(Color(value), _onPage);
        final lightness = _lightness(adapted);
        expect(
          lightness - previous,
          greaterThan(0.004),
          reason: 'Color(0x${value.toRadixString(16)}) above the previous',
        );
        // A light text colour can still reach 4.5:1 on it.
        expect(_contrast(_white, adapted), greaterThanOrEqualTo(4.5));
        previous = lightness;
      }
      // #f4f4f4 on white is a 0.032 OKLab step; it keeps at least that.
      final card = _transform.background(const Color(0xfff4f4f4), _onPage);
      expect(_lightness(card) - _lightness(_canvas), greaterThan(0.03));
    });

    test('there is no cliff around mid grey', () {
      // #757575 and #777777 used to land on opposite sides of a luminance
      // threshold (kept versus collapsed into the canvas).
      final a = _transform.background(const Color(0xff757575), _onPage);
      final b = _transform.background(const Color(0xff777777), _onPage);
      expect((_lightness(a) - _lightness(b)).abs(), lessThan(0.02));
      expect(_contrast(a, _canvas), greaterThan(3));
    });

    test('dark surfaces and brand colours made for white text are kept', () {
      for (final value in [0xff000000, 0xff333333, 0xff1a73e8, 0xff0b5394]) {
        expect(
          _transform.background(Color(value), _onPage),
          Color(value),
          reason: value.toRadixString(16),
        );
      }
    });

    test('tinted panels keep hue and nesting, with less chroma', () {
      const outer = Color(0xffe8f0fe); // pale blue panel
      const inner = Color(0xffd2e3fc); // a deeper blue panel inside it
      final adaptedOuter = _transform.background(outer, _onPage);
      final adaptedInner = _transform.background(
        inner,
        HtmlColorContext(
          canvas: _canvas,
          sourceBackdrop: outer,
          backdrop: adaptedOuter,
        ),
      );
      final (outerL, outerC, outerH) = _oklab(adaptedOuter);
      final (innerL, innerC, innerH) = _oklab(adaptedInner);
      // Both stay dark-mode surfaces, in their original distance order from
      // the page, a visible step apart.
      expect(outerL, greaterThan(_lightness(_canvas)));
      expect(innerL - outerL, greaterThan(0.03));
      // Blue hue kept (within 25 degrees), chroma reduced.
      final (_, sourceC, sourceH) = _oklab(inner);
      expect((innerH - sourceH).abs(), lessThan(25 * math.pi / 180));
      expect(innerC, lessThan(sourceC));
      expect(outerC, greaterThan(0.005));
      expect((outerH - innerH).abs(), lessThan(30 * math.pi / 180));
    });

    test('a same-hue button stays distinct from its panel', () {
      const panel = Color(0xffe8f0fe);
      const button = Color(0xff4285f4);
      final adaptedPanel = _transform.background(panel, _onPage);
      final adaptedButton = _transform.background(
        button,
        HtmlColorContext(
          canvas: _canvas,
          sourceBackdrop: panel,
          backdrop: adaptedPanel,
        ),
      );
      expect(_contrast(adaptedButton, adaptedPanel), greaterThan(2));
      expect(_contrast(_white, adaptedButton), greaterThanOrEqualTo(4.5));
    });

    test('a translucent fill is judged by its composite', () {
      // A 15% white frost over a dark brand panel: a light step above the
      // panel originally, and still one when the panel is kept.
      const panel = Color(0xff0b3d91);
      const frost = Color(0x26ffffff);
      final adapted = _transform.background(
        frost,
        const HtmlColorContext(
          canvas: _canvas,
          sourceBackdrop: panel,
          backdrop: panel,
        ),
      );
      expect(adapted, frost);
      // Over a light page the same frost adapts with the page.
      final onPage = _transform.background(frost, _onPage);
      expect(onPage.a, closeTo(frost.a, 0.001));
      expect(
        _contrast(Color.alphaBlend(onPage, _canvas), _canvas),
        lessThan(1.05),
      );
    });

    test('a nested white card on a grey page keeps its edge', () {
      const page = Color(0xfff4f4f4);
      final adaptedPage = _transform.background(page, _onPage);
      final card = _transform.background(
        _white,
        HtmlColorContext(
          canvas: _canvas,
          sourceBackdrop: page,
          backdrop: adaptedPage,
        ),
      );
      expect(
        (_lightness(card) - _lightness(adaptedPage)).abs(),
        greaterThan(0.03),
      );
    });
  });

  group('borders', () {
    test('subtle light borders stay subtle, strong ones stay strong', () {
      double adapted(int value) =>
          _contrast(_transform.border(Color(value), _onPage), _canvas);
      // Originally 1.14, 1.32 and 1.61 against white.
      expect(adapted(0xfff0f0f0), inInclusiveRange(1.03, 1.3));
      expect(adapted(0xffe0e0e0), inInclusiveRange(1.1, 1.5));
      expect(adapted(0xffcccccc), inInclusiveRange(1.25, 1.9));
      // Ordered like the originals.
      expect(adapted(0xffe0e0e0), greaterThan(adapted(0xfff0f0f0)));
      expect(adapted(0xffcccccc), greaterThan(adapted(0xffe0e0e0)));
      // A black rule stays a strong line (no longer maximum white).
      expect(adapted(0xff000000), inInclusiveRange(7, 15));
    });

    test('borders on kept surfaces are kept', () {
      const header = Color(0xff222222);
      const context = HtmlColorContext(
        canvas: _canvas,
        sourceBackdrop: header,
        backdrop: header,
      );
      expect(
        _transform.border(const Color(0xff000000), context),
        const Color(0xff000000),
      );
    });
  });

  group('text', () {
    test('a white label on mid-grey button fills stays white', () {
      // Chrome (light) draws all four labels white; adapted fills near the
      // cap (#767676, #687981) used to flip theirs to black while their
      // neighbours kept white.
      for (final fill in [0xff757575, 0xff777777, 0xff7a7a7a, 0xff607d8b]) {
        final surface = _transform.background(Color(fill), _onPage);
        final label = _transform.text(
          _white,
          HtmlColorContext(
            canvas: _canvas,
            sourceBackdrop: Color(fill),
            backdrop: surface,
          ),
        );
        expect(
          _lightness(label),
          greaterThan(0.9),
          reason: fill.toRadixString(16),
        );
        expect(
          _contrast(label, surface),
          greaterThanOrEqualTo(4.5),
          reason: fill.toRadixString(16),
        );
      }
    });

    test('grey text keeps its order and every step reaches 4.5:1', () {
      const greys = [
        0xff000000, // primary
        0xff333333, // body
        0xff555555,
        0xff777777, // secondary
        0xff999999, // fine print
        0xffaaaaaa,
        0xffcccccc, // faint disclaimer
      ];
      var previous = double.infinity;
      for (final value in greys) {
        final adapted = _transform.text(Color(value), _onPage);
        final contrast = _contrast(adapted, _canvas);
        expect(
          contrast,
          lessThan(previous),
          reason: '${value.toRadixString(16)} less prominent',
        );
        // A margin above the 4.5 floor, not the bare minimum.
        expect(contrast, greaterThanOrEqualTo(4.9));
        previous = contrast;
      }
      // Primary and body text reach 7:1 and more.
      expect(
        _contrast(_transform.text(const Color(0xff333333), _onPage), _canvas),
        greaterThan(7),
      );
    });

    test('large text needs 3:1', () {
      const panel = Color(0xff5a5a5a); // #999999 adapted
      const context = HtmlColorContext(
        canvas: _canvas,
        sourceBackdrop: Color(0xff999999),
        backdrop: panel,
      );
      final body = _transform.text(const Color(0xffcccccc), context);
      final large = _transform.text(
        const Color(0xffcccccc),
        context,
        largeText: true,
      );
      expect(_contrast(large, panel), greaterThanOrEqualTo(3));
      expect(_contrast(body, panel), greaterThanOrEqualTo(4.5));
    });

    test('coloured text keeps its hue', () {
      const red = Color(0xffd32f2f);
      final adapted = _transform.text(red, _onPage);
      expect(_contrast(adapted, _canvas), greaterThanOrEqualTo(4.9));
      expect(adapted.r, greaterThan(adapted.g + 0.2));
    });

    test('translucent text becomes more opaque when it must', () {
      const ink = Color(0x33000000); // 20% black: 1.6:1 on white
      final adapted = _transform.text(ink, _onPage);
      expect(adapted.a, greaterThan(ink.a));
      expect(_contrast(adapted, _canvas), greaterThanOrEqualTo(4.5));
    });

    test('intentionally invisible text stays invisible', () {
      for (final (ink, page) in [
        (_white, _white),
        (const Color(0xfffefefe), _white),
        (const Color(0xff000000), const Color(0xff020202)),
      ]) {
        final pageAdapted = _transform.background(page, _onPage);
        final adapted = _transform.text(
          ink,
          HtmlColorContext(
            canvas: _canvas,
            sourceBackdrop: page,
            backdrop: pageAdapted,
          ),
        );
        expect(_contrast(adapted, pageAdapted), lessThan(1.2));
      }
    });

    test('light text on a light fill that darkens keeps its colour', () {
      // White text on an orange button: the button darkens, the text stays.
      const button = Color(0xffff9900);
      final adaptedButton = _transform.background(button, _onPage);
      final adapted = _transform.text(
        _white,
        HtmlColorContext(
          canvas: _canvas,
          sourceBackdrop: button,
          backdrop: adaptedButton,
        ),
      );
      expect(adapted, _white);
      expect(_contrast(adapted, adaptedButton), greaterThan(4.5));
    });
  });

  test('transforms compare by value', () {
    expect(
      const HtmlOklabColorTransform(textContrast: 7),
      const HtmlOklabColorTransform(textContrast: 7),
    );
    expect(
      const HtmlOklabColorTransform(textContrast: 7).hashCode,
      const HtmlOklabColorTransform(textContrast: 7).hashCode,
    );
    expect(
      const HtmlOklabColorTransform(textContrast: 7),
      isNot(const HtmlOklabColorTransform()),
    );
    const config = HtmlRenderConfig();
    expect(config.colorTransform, const HtmlOklabColorTransform());
    final custom = config.copyWith(
      colorTransform: const HtmlOklabColorTransform(textContrast: 7),
    );
    expect(custom, isNot(config));
    expect(custom.copyWith(), custom);
    expect(custom.copyWith().hashCode, custom.hashCode);
  });

  test('a higher text contrast target is honoured', () {
    const strict = HtmlOklabColorTransform(textContrast: 7);
    final adapted = strict.text(const Color(0xffcccccc), _onPage);
    expect(_contrast(adapted, _canvas), greaterThanOrEqualTo(7));
  });

  group('in the cascade', () {
    HtmlStyle resolve(String html, String id, {String css = ''}) {
      final document = html_parser.parse(html);
      final resolver = StyleResolver(
        stylesheet: CssParser.parseStylesheet(css),
        rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)),
        availableWidth: 600,
        brightness: Brightness.dark,
        canvasColor: _canvas,
        colorTransform: EmailColorTransform(),
      );
      HtmlStyle? found;
      void visit(dom.Element element, HtmlStyle inherited) {
        final style = resolver.resolve(element, inherited);
        if (element.id == id) found = style;
        for (final child in element.children) {
          visit(child, style.inheritedOnly());
        }
      }

      visit(document.documentElement!, const HtmlStyle(fontSize: 16));
      return found!;
    }

    test('inherited text is adapted from its original colour once', () {
      // The muted grey inherits through three surfaces; it is adapted from
      // #888888 on each surface's original colour, never twice.
      const html =
          '<body style="background:#fff;color:#888888">'
          '<div style="background:#f4f4f4"><div style="background:#eeeeee">'
          '<p id="t">Fine print</p></div></div>'
          '<p id="u">Fine print on the page</p></body>';
      final nested = resolve(html, 't');
      final page = resolve(html, 'u');
      final onPage = _contrast(page.color!, _canvas);
      expect(onPage, greaterThanOrEqualTo(4.9));
      expect(onPage, lessThan(8));
      // Similar prominence on the nested surface.
      expect(
        (_lightness(nested.color!) - _lightness(page.color!)).abs(),
        lessThan(0.08),
      );
    });

    test('a divider drawn as a background stays visible', () {
      const html =
          '<body style="background:#fff"><p>A</p>'
          '<div id="t" style="height:1px;background:#dddddd"></div>'
          '<p>B</p></body>';
      final divider = resolve(html, 't');
      expect(_contrast(divider.backgroundColor!, _canvas), greaterThan(1.15));
      expect(_contrast(divider.backgroundColor!, _canvas), lessThan(1.8));
    });

    test('hr rules and table borders keep their weight', () {
      const html =
          '<body style="background:#fff"><hr id="t">'
          '<table><tr><td id="u" style="border-bottom:1px solid #eeeeee">'
          'Row</td></tr></table></body>';
      final rule = resolve(html, 't');
      final cell = resolve(html, 'u');
      final ruleContrast = _contrast(rule.borders!.top!.color, _canvas);
      // The UA hr is gray (#808080) inset: a mid-strength line.
      expect(ruleContrast, inInclusiveRange(2, 7));
      final cellContrast = _contrast(cell.borders!.bottom!.color, _canvas);
      expect(cellContrast, inInclusiveRange(1.05, 1.35));
    });
  });
}

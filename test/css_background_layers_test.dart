import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// Computed background layer lists, box shadows and outlines, as Chrome
// computes them (getComputedStyle values noted per case).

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

HtmlStyle _style(String declarations, {String parent = ''}) => _target(
  '<div style="$parent"><div id="t" style="$declarations">x</div></div>',
);

const _px = CssLengthUnit.px;
const _percent = CssLengthUnit.percent;

void main() {
  group('background layers', () {
    test('the shorthand sets every layer list', () {
      // Chrome: the colour is a third layer of its own:
      // background-image: linear-gradient(...), url("hero.png"), none;
      // background-position: 0% 0%, 50% 50%, 0% 0%;
      // background-size: auto, cover, auto;
      // background-repeat: repeat, no-repeat, repeat; background-color: white.
      final style = _style(
        'background:linear-gradient(rgba(0,0,0,.5),rgba(0,0,0,.5)),'
        'url(hero.png) center / cover no-repeat,#fff',
      );
      final layers = style.backgroundLayers!;
      expect(layers.images, hasLength(3));
      expect(layers.images![0], isA<CssLinearGradient>());
      expect(layers.images![1], const CssUrlImage('hero.png'));
      expect(layers.images![2], isNull);
      expect(layers.positions, [
        CssBackgroundPosition.topLeft,
        CssBackgroundPosition.center,
        CssBackgroundPosition.topLeft,
      ]);
      expect(layers.sizes, [
        CssBackgroundSize.auto,
        CssBackgroundSize.cover,
        CssBackgroundSize.auto,
      ]);
      expect(layers.repeats, [
        CssBackgroundRepeatStyle.repeat,
        CssBackgroundRepeatStyle.noRepeat,
        CssBackgroundRepeatStyle.repeat,
      ]);
      expect(style.backgroundColor, const Color(0xffffffff));
      // The legacy single-layer fields describe the first layer.
      expect(style.backgroundImage, startsWith('linear-gradient('));
      expect(style.backgroundRepeat, CssBackgroundRepeat.repeat);
    });

    test('layers list the top layer first, other lists repeat', () {
      final layers = _style(
        'background-image:url(a.png),url(b.png),url(c.png);'
        'background-repeat:no-repeat,repeat-x',
      ).backgroundLayers!.layers();
      expect(layers, hasLength(3));
      expect(layers[0].image, const CssUrlImage('a.png'));
      expect(layers[0].repeat, CssBackgroundRepeatStyle.noRepeat);
      expect(layers[1].repeat.x, CssRepeat.repeat);
      expect(layers[1].repeat.y, CssRepeat.noRepeat);
      expect(layers[2].repeat, CssBackgroundRepeatStyle.noRepeat);
    });

    test('background-size values', () {
      List<CssBackgroundSize> sizes(String value) => _style(
        'font-size:10px;background-size:$value',
      ).backgroundLayers!.sizes!;
      expect(sizes('100% 100%'), [
        const CssBackgroundSize(
          width: CssLength(100, _percent),
          height: CssLength(100, _percent),
        ),
      ]);
      expect(sizes('auto 100%'), [
        const CssBackgroundSize(height: CssLength(100, _percent)),
      ]);
      expect(sizes('50%'), [
        const CssBackgroundSize(width: CssLength(50, _percent)),
      ]);
      // Chrome: 2em at font-size:10px computes to 20px.
      expect(sizes('10px 2em'), [
        const CssBackgroundSize(
          width: CssLength(10, _px),
          height: CssLength(20, _px),
        ),
      ]);
      expect(sizes('cover, contain'), [
        CssBackgroundSize.cover,
        CssBackgroundSize.contain,
      ]);
      // The legacy field still reads the first layer.
      expect(_style('background-size:16px, cover').backgroundSize, '16px');
    });

    test('background-size resolves like Chrome', () {
      const area = Size(200, 100);
      const image = Size(50, 25);
      Size of(String value, [Size? intrinsic = image]) => _style(
        'background-size:$value',
      ).backgroundLayers!.sizes!.single.resolve(area, intrinsic);
      expect(of('cover'), const Size(200, 100));
      expect(of('contain'), const Size(200, 100));
      expect(of('cover', const Size(10, 10)), const Size(200, 200));
      expect(of('contain', const Size(10, 10)), const Size(100, 100));
      expect(of('100% 100%'), const Size(200, 100));
      expect(of('auto 100%', const Size(10, 20)), const Size(50, 100));
      expect(of('50%', const Size(10, 20)), const Size(100, 200));
      expect(of('auto'), image);
      // A gradient has no intrinsic size: auto is the positioning area.
      expect(of('auto', null), area);
      expect(of('20px', null), const Size(20, 100));
    });

    test('background-repeat space and round', () {
      final repeats = _style(
        'background-repeat:space round, repeat-y',
      ).backgroundLayers!.repeats!;
      expect(
        repeats[0],
        const CssBackgroundRepeatStyle(CssRepeat.space, CssRepeat.round),
      );
      expect(
        repeats[1],
        const CssBackgroundRepeatStyle(CssRepeat.noRepeat, CssRepeat.repeat),
      );
    });

    test('origin and clip, longhands and shorthand boxes', () {
      final longhands = _style(
        'background-origin:border-box;background-clip:padding-box, text',
      ).backgroundLayers!;
      expect(longhands.origins, [CssBackgroundBox.borderBox]);
      expect(longhands.clips, [
        CssBackgroundBox.paddingBox,
        CssBackgroundBox.text,
      ]);
      // Chrome: `url(a.png) padding-box content-box` sets origin padding-box
      // and clip content-box; one box sets both.
      final two = _style(
        'background:url(a.png) padding-box content-box red',
      ).backgroundLayers!;
      expect(two.origins, [CssBackgroundBox.paddingBox]);
      expect(two.clips, [CssBackgroundBox.contentBox]);
      final one = _style('background:url(a.png) content-box').backgroundLayers!;
      expect(one.origins, [CssBackgroundBox.contentBox]);
      expect(one.clips, [CssBackgroundBox.contentBox]);
    });

    test('positions with keywords and offsets per layer', () {
      final positions = _style(
        'background-position:right 10px top 20%, center bottom',
      ).backgroundLayers!.positions!;
      expect(positions[0].alignment, const Alignment(1, -0.6));
      expect(positions[0].offset, const Offset(-10, 0));
      expect(positions[1].alignment, Alignment.bottomCenter);
      final placed = positions[0].place(
        const Rect.fromLTWH(0, 0, 200, 100),
        const Size(20, 10),
      );
      // Chrome: x = 200 - 20 - 10 = 170, y = 20% of (100 - 10) = 18.
      expect(placed.dx, 170);
      expect(placed.dy, closeTo(18, 1e-9));
    });

    test('an opaque covering gradient keeps a fallback colour; '
        'a translucent or sized one does not', () {
      // Chrome computes background-color: transparent in every case; the
      // renderer keeps an opaque cover gradient's first colour as the box's
      // surface colour (it is painted under the gradient, so invisible).
      expect(
        _style('background:linear-gradient(#3a9bed,#235ecf)').backgroundColor,
        const Color(0xff3a9bed),
      );
      expect(
        _style(
          'background:linear-gradient(rgba(255,255,255,.5),transparent)',
        ).backgroundColor,
        isNull,
      );
      expect(
        _style(
          'background:linear-gradient(#000,#000) no-repeat left / 50% 100%',
        ).backgroundColor,
        isNull,
      );
    });

    test('an image the renderer cannot draw falls back to its colour', () {
      final style = _style('background:-moz-linear-gradient(top,#123456,#fff)');
      expect(style.backgroundColor, const Color(0xff123456));
      expect(style.backgroundImage, isNull);
    });

    test('inherit copies the parent lists', () {
      final style = _style(
        'background-image:inherit;background-clip:inherit',
        parent: 'background-image:url(p.png);background-clip:content-box',
      );
      expect(style.backgroundLayers!.images, [const CssUrlImage('p.png')]);
      expect(style.backgroundLayers!.clips, [CssBackgroundBox.contentBox]);
    });

    test('a legacy-only image replaces cascaded layer images', () {
      final author = _style('background-image:url(a.png),url(b.png)');
      final merged = author.merge(const HtmlStyle(backgroundImage: 'c.png'));
      expect(merged.backgroundImage, 'c.png');
      expect(merged.backgroundLayers?.images, isNull);
      final reset = author.merge(const HtmlStyle(resets: {'background-image'}));
      expect(reset.backgroundImage, isNull);
      expect(reset.backgroundLayers?.images, isNull);
    });

    test('mapColors transforms the gradient stops of every layer', () {
      final layers = _style(
        'background-image:linear-gradient(red,blue),url(a.png)',
      ).backgroundLayers!;
      final mapped = layers.mapColors((color) => const Color(0xff00ff00));
      expect(
        (mapped.images![0]! as CssGradient).colors,
        everyElement(const Color(0xff00ff00)),
      );
      expect(mapped.images![1], const CssUrlImage('a.png'));
    });
  });

  group('box-shadow', () {
    test('multiple shadows with offsets, blur, spread, inset and colour', () {
      // Chrome: rgba(0, 0, 0, 0.5) 1px 2px 3px 4px inset,
      // rgb(0, 0, 255) 0px 0px 1px 0px.
      final shadows = _style(
        'box-shadow:inset 1px 2px 3px 4px rgba(0,0,0,.5), 0 0 1px blue',
      ).boxShadows!;
      expect(shadows, [
        const CssBoxShadow(
          color: Color(0x80000000),
          offset: Offset(1, 2),
          blur: 3,
          spread: 4,
          inset: true,
        ),
        const CssBoxShadow(color: Color(0xff0000ff), blur: 1),
      ]);
    });

    test('the colour defaults to currentColor; lengths compute', () {
      final shadow = _style(
        'color:#336699;font-size:10px;box-shadow:1em 2px',
      ).boxShadows!.single;
      expect(shadow.color, const Color(0xff336699));
      expect(shadow.offset, const Offset(10, 2));
    });

    test('none is an empty list; invalid values are dropped', () {
      expect(_style('box-shadow:none').boxShadows, isEmpty);
      // Chrome rejects a negative blur, percentages and five lengths: the
      // earlier valid declaration stays.
      for (final invalid in [
        '1px 2px -3px red',
        '10% 2px red',
        '1px 2px 3px 4px 5px red',
        '1px',
        'none, 1px 1px red',
      ]) {
        expect(
          _style('box-shadow:0 0 2px red;box-shadow:$invalid').boxShadows,
          [const CssBoxShadow(color: Color(0xffff0000), blur: 2)],
          reason: invalid,
        );
      }
    });

    test('-webkit-box-shadow is an alias', () {
      expect(_style('-webkit-box-shadow:0 1px 2px red').boxShadows, [
        const CssBoxShadow(
          color: Color(0xffff0000),
          offset: Offset(0, 1),
          blur: 2,
        ),
      ]);
    });
  });

  group('outline', () {
    test('the shorthand in any order', () {
      // Chrome: outline: red dashed -> 3px dashed rgb(255, 0, 0).
      expect(
        _style('outline:red dashed').outline,
        const CssOutline(
          style: CssBorderStyle.dashed,
          width: 3,
          color: Color(0xffff0000),
        ),
      );
      expect(
        _style('color:#00ff00;outline:thick double').outline,
        const CssOutline(
          style: CssBorderStyle.doubleLine,
          width: 5,
          color: Color(0xff00ff00),
        ),
      );
    });

    test('longhands, offset and auto', () {
      final outline = _style(
        'font-size:10px;outline-style:auto;outline-width:2px;'
        'outline-color:blue;outline-offset:-0.5em',
      ).outline!;
      expect(outline.style, CssBorderStyle.solid);
      expect(outline.width, 2);
      expect(outline.color, const Color(0xff0000ff));
      expect(outline.offset, -5);
      expect(outline.isVisible, isTrue);
    });

    test('hidden is not an outline style; none draws nothing', () {
      expect(
        _style('outline:1px solid red;outline-style:hidden').outline!.style,
        CssBorderStyle.solid,
      );
      expect(_style('outline:none').outline!.isVisible, isFalse);
    });
  });
}

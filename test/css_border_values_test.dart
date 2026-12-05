import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_values.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// Border styles, widths and radii as Chrome computes them. The 3D styles
// (groove, ridge, inset, outset) are kept as their own values and painted
// as solid lines of the right width until 3D shading is implemented.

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

void main() {
  group('border styles', () {
    for (final (keyword, style) in <(String, CssBorderStyle)>[
      ('none', CssBorderStyle.none),
      ('hidden', CssBorderStyle.hidden),
      ('dotted', CssBorderStyle.dotted),
      ('dashed', CssBorderStyle.dashed),
      ('solid', CssBorderStyle.solid),
      ('double', CssBorderStyle.doubleLine),
      ('groove', CssBorderStyle.groove),
      ('ridge', CssBorderStyle.ridge),
      ('inset', CssBorderStyle.inset),
      ('outset', CssBorderStyle.outset),
    ]) {
      test('$keyword is a distinct computed value', () {
        final side = _target(
          '<div id="t" style="border:4px $keyword #999999">x</div>',
        ).borders!.top!;
        expect(side.style, style);
        // Chrome: none and hidden compute the width to 0.
        expect(side.width, style.isNone ? 0 : 4);
      });
    }

    test('3D styles paint as solid sides of their width', () {
      final borders = _target(
        '<div id="t" style="border:2px outset #999;border-left-style:groove;'
        'border-right-style:inset;border-bottom-style:ridge">x</div>',
      ).borders!.toBorder()!;
      for (final side in [
        borders.top,
        borders.right,
        borders.bottom,
        borders.left,
      ]) {
        expect(side.width, 2);
        expect(side.style, BorderStyle.solid);
        expect(side.color, const Color(0xff999999));
      }
    });

    test('an image border:2px inset keeps its width', () {
      final style = _target(
        '<img id="t" src="https://example.com/a.png" '
        'style="border:2px inset red">',
      );
      expect(style.borders?.top?.width, 2);
      expect(style.borders?.top?.style, CssBorderStyle.inset);
    });

    testWidgets('a groove border is painted, not dropped', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Material(
            child: HtmlEmailView(
              html: '<div style="border:3px groove #999999">Alpha</div>',
            ),
          ),
        ),
      );
      final decorated = tester
          .widgetList<Container>(find.byType(Container))
          .map((container) => container.decoration)
          .whereType<BoxDecoration>()
          .where((decoration) => decoration.border != null);
      expect(decorated, isNotEmpty);
      expect((decorated.first.border! as Border).top.width, 3);
    });
  });

  group('border widths', () {
    test('any length unit is a width, never a colour', () {
      // Chrome: 2mm = 7.559px; the colour stays #999.
      final side = _target(
        '<div id="t" style="border:2mm solid #999999">x</div>',
      ).borders!.top!;
      expect(side.width, closeTo(2 * 96 / 25.4, 1e-9));
      expect(side.color, const Color(0xff999999));
    });

    test('an unknown unit invalidates the shorthand', () {
      final side = _target(
        '<div id="t" style="border:1px solid red;border:2qq solid #999">x</div>',
      ).borders!.top!;
      expect(side.width, 1);
      expect(side.color, const Color(0xffff0000));
    });

    test('thin, medium, thick and em widths', () {
      final style = _target(
        '<div id="t" style="font-size:10px;border-style:solid;'
        'border-width:thin medium thick 0.5em">x</div>',
      );
      expect(style.borders?.top?.width, 1);
      expect(style.borders?.right?.width, 3);
      expect(style.borders?.bottom?.width, 5);
      expect(style.borders?.left?.width, 5);
    });
  });

  group('border radii', () {
    RRect rrect(HtmlStyle style, Size size) =>
        (style.borderRadiusGeometry ??
                BorderRadius.circular(style.borderRadius ?? 0))
            .toRRect(Offset.zero & size);

    test('per-corner percentages resolve against the box', () {
      // Chrome on a 200x100 box: border-radius:50% 0 rounds the top-left
      // and bottom-right corners by 100px x 50px.
      final style = _target('<div id="t" style="border-radius:50% 0">x</div>');
      expect(style.borderRadiusGeometry, isA<CssCornerRadii>());
      final box = rrect(style, const Size(200, 100));
      expect(box.tlRadius, const Radius.elliptical(100, 50));
      expect(box.trRadius, Radius.zero);
      expect(box.brRadius, const Radius.elliptical(100, 50));
      expect(box.blRadius, Radius.zero);
    });

    test('a uniform percentage keeps the percentage path', () {
      final style = _target('<div id="t" style="border-radius:50%">x</div>');
      expect(style.borderRadiusPercent, 50);
      expect(style.borderRadiusGeometry, isNull);
    });

    test('the slash gives elliptical radii', () {
      final style = _target(
        '<div id="t" style="border-radius:10px 20px 30px 40px / 5px">x</div>',
      );
      final geometry = style.borderRadiusGeometry!;
      expect(geometry.topLeft, const Radius.elliptical(10, 5));
      expect(geometry.topRight, const Radius.elliptical(20, 5));
      expect(geometry.bottomRight, const Radius.elliptical(30, 5));
      expect(geometry.bottomLeft, const Radius.elliptical(40, 5));
    });

    test('a corner longhand takes two radii', () {
      final style = _target(
        '<div id="t" style="border-top-left-radius:20px 10%">x</div>',
      );
      final box = rrect(style, const Size(100, 200));
      expect(box.tlRadius, const Radius.elliptical(20, 20));
      expect(box.trRadius, Radius.zero);
    });

    test('overlapping radii scale down together', () {
      // CSS Backgrounds 3: 100% + 50% along a 100px side scales every
      // radius by 2/3.
      final style = _target(
        '<div id="t" style="border-radius:100% 50%">x</div>',
      );
      final box = rrect(style, const Size(100, 100));
      expect(box.tlRadius.x, closeTo(100 * 2 / 3, 1e-9));
      expect(box.trRadius.x, closeTo(50 * 2 / 3, 1e-9));
    });

    test('rem and calc() radii', () {
      final style = _target(
        '<div id="t" style="border-radius:1rem calc(50% - 10px)">x</div>',
      );
      final box = rrect(style, const Size(100, 60));
      expect(box.tlRadius, const Radius.circular(16));
      expect(box.trRadius, const Radius.elliptical(40, 20));
    });

    test('negative radii are invalid', () {
      final style = _target(
        '<div id="t" style="border-radius:4px;border-radius:-1px">x</div>',
      );
      expect(style.borderRadius, 4);
    });
  });
}

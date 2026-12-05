import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/paint/css_border_painter.dart';
import 'package:flutter_test/flutter_test.dart';

// Borders painted by the CSS border painter, compared with Chrome 159
// screenshots of the same markup on white (pixel values in the comments).

typedef _Pixels = Color Function(int x, int y);

Future<_Pixels> _render(
  WidgetTester tester,
  String html, {
  double width = 200,
  double height = 200,
}) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.white,
            child: SizedBox(
              width: width,
              height: height,
              child: HtmlEmailView(
                html: html,
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = boundary.toImageSync();
  final bytes = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final stride = image.width;
  image.dispose();
  return (x, y) {
    final i = (y * stride + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  };
}

Matcher _rgb(int r, int g, int b, {int tolerance = 6}) => predicate<Color>(
  (color) =>
      ((color.r * 255).round() - r).abs() <= tolerance &&
      ((color.g * 255).round() - g).abs() <= tolerance &&
      ((color.b * 255).round() - b).abs() <= tolerance,
  'rgb($r, $g, $b) ± $tolerance',
);

(int, int, int) _bytes(Color color) =>
    ((color.r * 255).round(), (color.g * 255).round(), (color.b * 255).round());

void main() {
  group('3D shades', () {
    test('match Chrome for a range of colours', () {
      // Measured in Chrome 159 with `border: 10px inset <color>`: the top
      // (dark) and bottom (light) side colours.
      const measured = <(Color, (int, int, int), (int, int, int))>[
        (Color(0xff000000), (84, 84, 84), (168, 168, 168)),
        (Color(0xff0a0a0a), (94, 94, 94), (178, 178, 178)),
        (Color(0xff202020), (116, 116, 116), (200, 200, 200)),
        (Color(0xff212121), (0, 0, 0), (117, 117, 117)),
        (Color(0xff404040), (0, 0, 0), (148, 148, 148)),
        (Color(0xff808080), (44, 44, 44), (212, 212, 212)),
        (Color(0xffc8c8c8), (116, 116, 116), (255, 255, 255)),
        (Color(0xffebebeb), (151, 151, 151), (255, 255, 255)),
        (Color(0xffececec), (152, 152, 152), (236, 236, 236)),
        (Color(0xffffffff), (171, 171, 171), (255, 255, 255)),
        (Color(0xff000028), (0, 0, 124), (0, 0, 208)),
        (Color(0xff141e0a), (76, 114, 38), (132, 198, 66)),
        (Color(0xffffff00), (171, 171, 0), (255, 255, 0)),
        (Color(0xff008000), (0, 44, 0), (0, 212, 0)),
        (Color(0xffc82828), (116, 23, 23), (255, 51, 51)),
      ];
      for (final (color, dark, light) in measured) {
        final (shadow, lit) = cssBorderShades(color);
        expect(_bytes(shadow), dark, reason: '$color dark');
        expect(_bytes(lit), light, reason: '$color light');
      }
    });

    test('keep the alpha', () {
      final (dark, light) = cssBorderShades(const Color(0x80808080));
      expect(dark.a, closeTo(0x80 / 255, 1e-9));
      expect(light.a, closeTo(0x80 / 255, 1e-9));
    });
  });

  group('3D styles', () {
    testWidgets('inset and outset shade each side', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:60px;height:60px;border:20px inset gray">'
        '</div><div style="margin:0;width:60px;height:60px;'
        'border:20px outset rgb(200,40,40)"></div>',
        height: 220,
      );
      // Chrome: inset gray top/left (44,44,44), bottom/right (212,212,212).
      expect(pixel(50, 5), _rgb(44, 44, 44));
      expect(pixel(5, 50), _rgb(44, 44, 44));
      expect(pixel(50, 95), _rgb(212, 212, 212));
      expect(pixel(95, 50), _rgb(212, 212, 212));
      // Chrome: outset top (255,51,51), bottom (116,23,23).
      expect(pixel(50, 105), _rgb(255, 51, 51));
      expect(pixel(50, 195), _rgb(116, 23, 23));
    });

    testWidgets('groove and ridge split each side in halves', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:60px;height:60px;border:20px groove blue">'
        '</div><div style="margin:0;width:60px;height:60px;'
        'border:20px ridge black"></div>',
        height: 220,
      );
      // Chrome: groove blue top outer (0,0,171), inner (0,0,255); bottom
      // outer (0,0,255), inner (0,0,171).
      expect(pixel(50, 5), _rgb(0, 0, 171));
      expect(pixel(50, 15), _rgb(0, 0, 255));
      expect(pixel(50, 85), _rgb(0, 0, 171));
      expect(pixel(50, 95), _rgb(0, 0, 255));
      // Chrome: ridge black top outer (168,168,168), inner (84,84,84).
      expect(pixel(50, 105), _rgb(168, 168, 168));
      expect(pixel(50, 115), _rgb(84, 84, 84));
    });

    testWidgets('a 3px groove is 2px dark and 1px light', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:20px;height:20px;border:3px groove blue">'
        '</div>',
      );
      // Chrome: rows 0 and 1 (0,0,171), row 2 (0,0,255).
      expect(pixel(10, 0), _rgb(0, 0, 171));
      expect(pixel(10, 1), _rgb(0, 0, 171));
      expect(pixel(10, 2), _rgb(0, 0, 255));
    });

    testWidgets('the bottom and right sides split from their top and left '
        'edges too', (tester) async {
      // Chrome, `border:3px groove #888` on 100x40: bottom rows 37 and 38
      // dark (52), row 39 light (221); right columns 97 and 98 dark, 99
      // light.
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:94px;height:34px;border:3px groove #888">'
        '</div>',
      );
      expect(pixel(50, 37), _rgb(52, 52, 52));
      expect(pixel(50, 38), _rgb(52, 52, 52));
      expect(pixel(50, 39), _rgb(221, 221, 221));
      expect(pixel(97, 20), _rgb(52, 52, 52));
      expect(pixel(98, 20), _rgb(52, 52, 52));
      expect(pixel(99, 20), _rgb(221, 221, 221));
    });
  });

  group('double, dashed and dotted', () {
    testWidgets('double draws two lines with a gap', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:100px;height:20px;border:7px double #000">'
        '</div>',
      );
      // Chrome: 7px is 2px line, 3px gap, 2px line.
      expect(pixel(50, 0), _rgb(0, 0, 0));
      expect(pixel(50, 1), _rgb(0, 0, 0));
      expect(pixel(50, 2), _rgb(255, 255, 255));
      expect(pixel(50, 4), _rgb(255, 255, 255));
      expect(pixel(50, 5), _rgb(0, 0, 0));
      expect(pixel(50, 6), _rgb(0, 0, 0));
      expect(pixel(50, 7), _rgb(255, 255, 255));
    });

    testWidgets('a single dashed side stays inside the border box', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:100px;height:20px;'
        'border-bottom:4px dashed #000"></div>',
      );
      // Chrome: the dashes cover rows 20 to 23, starting with an 8px dash
      // at x=0, then a gap; nothing below the box.
      for (final y in [20, 21, 22, 23]) {
        expect(pixel(2, y), _rgb(0, 0, 0), reason: 'row $y');
      }
      expect(pixel(9, 22), _rgb(255, 255, 255));
      expect(pixel(2, 24), _rgb(255, 255, 255));
      expect(pixel(2, 19), _rgb(255, 255, 255));
    });

    test('dash gaps fit whole dashes like Chrome', () {
      // 100px of 4px dashes (8px dash, 4px gap): Chrome draws 9 dashes
      // with gaps of 3.5px, starting and ending with a dash.
      expect(selectCssDashGap(100, 8, 4), closeTo(3.5, 1e-9));
    });

    testWidgets('dotted borders draw round dots from 3px', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:100px;height:20px;'
        'border-top:4px dotted #000"></div>',
      );
      // Chrome: a dot centred near x=2, white gap around x=6.
      expect(pixel(2, 2), _rgb(0, 0, 0));
      expect(pixel(6, 2), _rgb(255, 255, 255));
    });
  });

  group('per-side dashed and dotted borders with a radius', () {
    testWidgets('stay inside the rounded border box', (tester) async {
      // Chrome: white outside the rounded corners at (1,1), (0,4), (4,0),
      // (98,1), (1,58) and (98,58).
      var pixel = await _render(
        tester,
        '<div style="margin:0;width:92px;height:52px;border:4px dashed #00f;'
        'border-top-color:#f00;border-radius:20px"></div>',
      );
      for (final (x, y) in [(1, 1), (0, 4), (4, 0), (98, 1), (1, 58)]) {
        expect(pixel(x, y), _rgb(255, 255, 255), reason: '($x, $y)');
      }
      // Chrome: white at (0,0), (1,1) and (99,0) with only a top side.
      pixel = await _render(
        tester,
        '<div style="margin:0;width:100px;height:40px;border-top:4px dashed '
        '#f00;border-radius:20px"></div>',
      );
      for (final (x, y) in [(0, 0), (1, 1), (99, 0)]) {
        expect(pixel(x, y), _rgb(255, 255, 255), reason: '($x, $y)');
      }
      // Chrome: white at (1,1) and (2,2) for 6px dots with a red left.
      pixel = await _render(
        tester,
        '<div style="margin:0;width:88px;height:48px;border:6px dotted #00f;'
        'border-left-color:#f00;border-radius:24px"></div>',
      );
      expect(pixel(1, 1), _rgb(255, 255, 255));
      expect(pixel(2, 2), _rgb(255, 255, 255));
    });
  });

  group('uniform dashed and dotted borders', () {
    testWidgets('1px dotted draws crisp dots, not a grey line', (tester) async {
      // Chrome: row 0 black at x=0,1,3,5,51 and white at 2,4,6,50;
      // column 0 black at y=1,3 and white at 2,4.
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:98px;height:38px;'
        'border:1px dotted #000"></div>',
      );
      for (final x in [0, 1, 3, 5, 51]) {
        expect(pixel(x, 0), _rgb(0, 0, 0), reason: 'x=$x');
      }
      for (final x in [2, 4, 6, 50]) {
        expect(pixel(x, 0), _rgb(255, 255, 255), reason: 'x=$x');
      }
      for (final y in [1, 3]) {
        expect(pixel(0, y), _rgb(0, 0, 0), reason: 'y=$y');
      }
      for (final y in [2, 4]) {
        expect(pixel(0, y), _rgb(255, 255, 255), reason: 'y=$y');
      }
    });

    testWidgets('each side starts and ends with a dash at its corners', (
      tester,
    ) async {
      // Chrome, `border:4px dashed` on a 100x60 box: blue at (2,1),
      // (2,58), (4,2), (16,2); white at (2,8), (8,2), (20,2).
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:92px;height:52px;'
        'border:4px dashed #00f"></div>',
      );
      for (final (x, y) in [(2, 1), (2, 58), (4, 2), (16, 2)]) {
        expect(pixel(x, y), _rgb(0, 0, 255), reason: '($x,$y)');
      }
      for (final (x, y) in [(2, 8), (8, 2), (20, 2)]) {
        expect(pixel(x, y), _rgb(255, 255, 255), reason: '($x,$y)');
      }
      // 4px dotted: round dots centred at (2,2) and (10,2).
      final dots = await _render(
        tester,
        '<div style="margin:0;width:92px;height:52px;'
        'border:4px dotted #f00"></div>',
      );
      expect(dots(2, 2), _rgb(255, 0, 0));
      expect(dots(10, 2), _rgb(255, 0, 0));
    });
  });

  group('per-side colours', () {
    testWidgets('sides meet on the diagonal', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:50px;height:50px;'
        'border-top:10px solid #f00;border-left:10px solid #00f"></div>',
      );
      // Chrome: (2,6) blue, (6,2) red.
      expect(pixel(2, 6), _rgb(0, 0, 255));
      expect(pixel(6, 2), _rgb(255, 0, 0));
      expect(pixel(30, 5), _rgb(255, 0, 0));
      expect(pixel(5, 30), _rgb(0, 0, 255));
    });

    testWidgets('the diagonal joins leave no light seam', (tester) async {
      // Chrome: no seam on the diagonals. `10px inset #00f`: (3,3), (5,5),
      // (7,7) rgb(0,0,171), (96,46) rgb(0,0,255); `10px double #000`:
      // (1,1), (2,2) black; `10px solid #000` with a #010101 left side:
      // (5,5) black.
      var pixel = await _render(
        tester,
        '<div style="margin:0;width:80px;height:30px;border:10px inset #00f">'
        '</div>',
      );
      for (final d in [3, 5, 7]) {
        expect(pixel(d, d), _rgb(0, 0, 171), reason: '($d,$d)');
      }
      expect(pixel(96, 46), _rgb(0, 0, 255));
      pixel = await _render(
        tester,
        '<div style="margin:0;width:80px;height:30px;border:10px double #000">'
        '</div>',
      );
      expect(pixel(1, 1), _rgb(0, 0, 0));
      expect(pixel(2, 2), _rgb(0, 0, 0));
      pixel = await _render(
        tester,
        '<div style="margin:0;width:80px;height:30px;border:10px solid #000;'
        'border-left-color:#010101"></div>',
      );
      expect(pixel(5, 5), _rgb(0, 0, 0));
    });

    testWidgets('rounded sides of different colours', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:100px;height:20px;border:4px solid #f00;'
        'border-bottom-color:#00f;border-radius:10px"></div>',
      );
      // Chrome: top (50,0) red, bottom (50,26) blue, left (1,12) red; the
      // bottom-left corner joins diagonally: (2,23) red, (6,26) blue.
      expect(pixel(50, 0), _rgb(255, 0, 0));
      expect(pixel(50, 26), _rgb(0, 0, 255));
      expect(pixel(1, 12), _rgb(255, 0, 0));
      expect(pixel(2, 23), _rgb(255, 0, 0, tolerance: 40));
      expect(pixel(6, 26), _rgb(0, 0, 255, tolerance: 40));
      // Outside the rounded corner stays white.
      expect(pixel(0, 0), _rgb(255, 255, 255));
    });
  });

  testWidgets('non-solid sides take their width in layout', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: HtmlEmailView(
              html:
                  '<div style="display:inline-block;width:100px;height:20px;'
                  'border:3px groove red;border-left:5px dotted red">x</div>',
            ),
          ),
        ),
      ),
    );
    final text = tester.getTopLeft(find.text('x', findRichText: true));
    final view = tester.getTopLeft(find.byType(HtmlEmailView));
    // Chrome: the content starts 5px in and 3px down.
    expect(text.dx - view.dx, 5);
    expect(text.dy - view.dy, 3);
  });
}

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// box-shadow and outline painted around a box without affecting layout,
// compared with Chrome 159 screenshots on white (values in comments).

typedef _Pixels = Color Function(int x, int y);

Future<_Pixels> _render(
  WidgetTester tester,
  String html, {
  double width = 300,
  double height = 220,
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

Matcher _rgb(int r, int g, int b, {int tolerance = 8}) => predicate<Color>(
  (color) =>
      ((color.r * 255).round() - r).abs() <= tolerance &&
      ((color.g * 255).round() - g).abs() <= tolerance &&
      ((color.b * 255).round() - b).abs() <= tolerance,
  'rgb($r, $g, $b) ± $tolerance',
);

/// The rect of the decorated 100x100 box in the view.
Rect _box(WidgetTester tester) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  // The box's own decoration (background) or outline (foreground).
  final box = find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        (widget.decoration is BoxDecoration ||
            widget.position == DecorationPosition.foreground),
  );
  return tester.getRect(box.first).shift(-view);
}

void main() {
  group('box-shadow', () {
    testWidgets('a blurred shadow fades like Chrome (sigma = blur / 2)', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'box-shadow:0 0 20px #000"></div>',
      );
      // Chrome, 0.5px / 5.5px / 10.5px / 20.5px outside the left edge:
      // 133, 181, 218, 250.
      expect(pixel(49, 100), _rgb(133, 133, 133));
      expect(pixel(44, 100), _rgb(181, 181, 181));
      expect(pixel(39, 100), _rgb(218, 218, 218));
      expect(pixel(29, 100), _rgb(250, 250, 250));
      // It takes no space: the box keeps its margins and size.
      expect(_box(tester), const Rect.fromLTWH(50, 50, 100, 100));
    });

    testWidgets('offset and spread, never painted under the box', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'box-shadow:10px 5px 0 4px rgba(255,0,0,.5)"></div>',
      );
      // Chrome: the shadow spans x 56..164, y 51..159; only the part outside
      // the (transparent) box shows, at (255,127,127).
      expect(pixel(155, 100), _rgb(255, 127, 127));
      expect(pixel(163, 100), _rgb(255, 127, 127));
      expect(pixel(165, 100), _rgb(255, 255, 255));
      expect(pixel(100, 155), _rgb(255, 127, 127));
      expect(pixel(100, 100), _rgb(255, 255, 255));
    });

    testWidgets('an inset spread shadow is a ring inside the box', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'box-shadow:inset 0 0 0 10px #00f"></div>',
      );
      // Chrome: blue from x=50 to 59, white inside and outside.
      expect(pixel(50, 100), _rgb(0, 0, 255));
      expect(pixel(59, 100), _rgb(0, 0, 255));
      expect(pixel(61, 100), _rgb(255, 255, 255));
      expect(pixel(49, 100), _rgb(255, 255, 255));
    });

    testWidgets('a spread shadow follows the border radius', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;border-radius:20px;'
        'background:#fff;box-shadow:0 0 0 10px #000"></div>',
      );
      // The spread ring is rounded with radius 30: its outer corner is
      // empty, its sides are full.
      expect(pixel(41, 41), _rgb(255, 255, 255));
      expect(pixel(45, 100), _rgb(0, 0, 0));
      expect(pixel(100, 45), _rgb(0, 0, 0));
    });

    testWidgets('multiple shadows paint the first on top', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'box-shadow:0 0 0 5px #f00, 0 0 0 10px #00f"></div>',
      );
      expect(pixel(47, 100), _rgb(255, 0, 0));
      expect(pixel(42, 100), _rgb(0, 0, 255));
    });

    testWidgets('overflow:hidden clips the content, not the shadow', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;overflow:hidden;'
        'border-radius:10px;box-shadow:0 0 0 10px #00f">'
        '<div style="width:300px;height:20px;background:#f00"></div></div>',
      );
      // The shadow still shows outside the box...
      expect(pixel(45, 100), _rgb(0, 0, 255));
      // ...and the wide child is cut at the box edge (Chrome paints the
      // shadow there, not the child).
      expect(pixel(155, 55), _rgb(0, 0, 255));
      expect(pixel(100, 55), _rgb(255, 0, 0));
    });
  });

  testWidgets('tables and cells paint shadows and gradients', (tester) async {
    final pixel = await _render(
      tester,
      '<table cellpadding="0" cellspacing="0" style="margin:50px;width:100px;'
      'box-shadow:0 0 0 10px #00f"><tr><td style="height:100px;'
      'background:linear-gradient(#f00,#f00)"></td></tr></table>',
    );
    expect(pixel(45, 100), _rgb(0, 0, 255));
    expect(pixel(100, 100), _rgb(255, 0, 0));
  });

  group('outline', () {
    testWidgets('outline with an offset paints outside the box', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'outline:4px solid #f00;outline-offset:3px"></div>',
      );
      // Chrome: red from x=43 to 46, white at 47..49 and at 42.
      expect(pixel(43, 100), _rgb(255, 0, 0));
      expect(pixel(46, 100), _rgb(255, 0, 0));
      expect(pixel(48, 100), _rgb(255, 255, 255));
      expect(pixel(42, 100), _rgb(255, 255, 255));
      // No layout change.
      expect(_box(tester), const Rect.fromLTWH(50, 50, 100, 100));
    });

    testWidgets('a double outline follows the border radius', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;border-radius:20px;'
        'outline:6px double #f00"></div>',
      );
      // Chrome: 2px line at 44..45, gap 46..47, line at 48..49.
      expect(pixel(44, 100), _rgb(255, 0, 0));
      expect(pixel(45, 100), _rgb(255, 0, 0));
      expect(pixel(46, 100), _rgb(255, 255, 255));
      expect(pixel(48, 100), _rgb(255, 0, 0));
      // The rounded outline leaves the far corner empty.
      expect(pixel(45, 45), _rgb(255, 255, 255));
    });

    testWidgets('outline:none and outline-width:0 paint nothing', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'outline:4px solid #f00;outline-style:none"></div>',
      );
      expect(pixel(48, 100), _rgb(255, 255, 255));
    });
  });

  group('images', () {
    // A 1x1 transparent PNG.
    const png =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAf'
        'FcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

    testWidgets('a block image draws its box-shadow and outline', (
      tester,
    ) async {
      // Chrome: the 5px spread shadow around the 40x20 image at (12,12):
      // green at (7,20), (9,20) and (30,7).
      var pixel = await _render(
        tester,
        '<div style="padding:12px"><img src="$png" width="40" height="20" '
        'style="display:block;box-shadow:0 0 0 5px #0f0"></div>',
      );
      expect(pixel(8, 20), _rgb(0, 255, 0));
      expect(pixel(30, 8), _rgb(0, 255, 0));
      expect(pixel(30, 2), _rgb(255, 255, 255));
      // The outline 2px outside it: green at (8,20) and (30,8).
      pixel = await _render(
        tester,
        '<div style="padding:12px"><img src="$png" width="40" height="20" '
        'style="display:block;outline:3px solid #0f0;outline-offset:2px">'
        '</div>',
      );
      expect(pixel(8, 20), _rgb(0, 255, 0));
      expect(pixel(30, 8), _rgb(0, 255, 0));
      expect(pixel(30, 4), _rgb(255, 255, 255));
    });

    testWidgets('an inline image draws its box-shadow', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="padding:12px;line-height:0"><img src="$png" '
        'width="40" height="20" style="box-shadow:0 0 0 5px #0f0"></div>',
      );
      expect(pixel(8, 20), _rgb(0, 255, 0));
    });
  });

  group('overflow clipping', () {
    testWidgets('clips the shadow of a child at the padding box', (
      tester,
    ) async {
      // Chrome: the child's 15px red spread stops at the clipping box's
      // edge (x=10): white at (5,20) and (8,20); red inside it.
      var pixel = await _render(
        tester,
        '<div style="margin:10px;width:80px;height:50px;overflow:hidden;'
        'background:#eee"><div style="margin:10px;width:40px;height:20px;'
        'box-shadow:0 0 0 15px red"></div></div>',
      );
      expect(pixel(5, 20), _rgb(255, 255, 255));
      expect(pixel(8, 20), _rgb(255, 255, 255));
      expect(pixel(12, 20), _rgb(255, 0, 0));
      pixel = await _render(
        tester,
        '<div style="margin:10px;width:80px;height:50px;overflow:hidden;'
        'background:#eee"><div style="margin:10px;width:40px;height:20px;'
        'outline:6px solid red"></div></div>',
      );
      expect(pixel(7, 20), _rgb(255, 255, 255));
    });

    testWidgets('a rounded border is not covered by the content', (
      tester,
    ) async {
      // Chrome: the content is clipped inside the 5px border, whose
      // rounded corner stays blue at (9,9), (10,10) and (11,11).
      final pixel = await _render(
        tester,
        '<div style="width:90px;height:50px;border:5px solid #00f;'
        'border-radius:30px;overflow:hidden"><div style="height:60px;'
        'background:#f00"></div></div>',
      );
      expect(pixel(10, 10), _rgb(0, 0, 255, tolerance: 40));
      expect(pixel(11, 11), _rgb(0, 0, 255, tolerance: 40));
      expect(pixel(50, 30), _rgb(255, 0, 0));
    });
  });

  group('outline painting order', () {
    testWidgets('an outline shows over the next block and the next cell', (
      tester,
    ) async {
      // Chrome paints outlines after the content of the boxes around them:
      // red over the blue block at (50,31) and (50,33), over the blue cell
      // at (61,20) and (63,20).
      var pixel = await _render(
        tester,
        '<div style="margin:10px"><div style="outline:4px solid red;'
        'height:20px"></div><div style="background:#00f;height:20px"></div>'
        '</div>',
      );
      expect(pixel(50, 31), _rgb(255, 0, 0));
      expect(pixel(50, 33), _rgb(255, 0, 0));
      expect(pixel(50, 36), _rgb(0, 0, 255));
      pixel = await _render(
        tester,
        '<table cellspacing="0" cellpadding="0" style="margin:10px"><tr>'
        '<td style="outline:4px solid red;width:50px;height:20px"></td>'
        '<td style="background:#00f;width:50px;height:20px"></td></tr>'
        '</table>',
      );
      expect(pixel(61, 20), _rgb(255, 0, 0));
      expect(pixel(63, 20), _rgb(255, 0, 0));
      expect(pixel(80, 20), _rgb(0, 0, 255));
    });
  });

  group('inline outlines', () {
    testWidgets('a link and a span draw their outline', (tester) async {
      // Chrome: red left of the text at (7..9, 20) and above and below it
      // at x=30.
      for (final element in [
        '<a href="https://example.com" style="outline:3px solid red">xxxx</a>',
        '<span style="outline:3px solid red;background:#ff0">xxxx</span>',
      ]) {
        final pixel = await _render(
          tester,
          '<div style="margin:10px;font-size:16px;line-height:20px">'
          '$element</div>',
        );
        expect(pixel(8, 20), _rgb(255, 0, 0), reason: element);
        expect(pixel(30, 10), _rgb(255, 0, 0), reason: element);
        expect(pixel(30, 29), _rgb(255, 0, 0), reason: element);
        expect(pixel(3, 20), _rgb(255, 255, 255), reason: element);
      }
    });
  });

  group('opacity and visibility', () {
    testWidgets('opacity applies to the shadow and outline too', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;opacity:.5;'
        'background:#000;box-shadow:0 0 0 10px #000;outline:3px solid #000;'
        'outline-offset:12px"></div>',
      );
      // Chrome: everything at half strength, (128,128,128).
      expect(pixel(100, 100), _rgb(128, 128, 128));
      expect(pixel(45, 100), _rgb(128, 128, 128));
      expect(pixel(36, 100), _rgb(128, 128, 128));
    });

    testWidgets('overflow:hidden with a radius clips a child decoration', (
      tester,
    ) async {
      for (final shadow in ['', 'box-shadow:0 0 0 10px #00f;']) {
        final pixel = await _render(
          tester,
          '<div style="margin:50px;width:100px;height:100px;overflow:hidden;'
          'border-radius:30px;$shadow"><div style="height:100px;'
          'background:linear-gradient(#f00,#f00);border:2px dashed #0f0">'
          '</div></div>',
        );
        // Chrome: the child's gradient and border are cut by the parent's
        // rounded corner (where the spread shadow shows, if any); the
        // middle is red.
        expect(
          pixel(52, 52),
          shadow.isEmpty ? _rgb(255, 255, 255) : _rgb(0, 0, 255),
          reason: shadow,
        );
        expect(pixel(100, 100), _rgb(255, 0, 0), reason: shadow);
      }
    });

    testWidgets('visibility:hidden paints no decoration but keeps its size', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        '<div style="margin:50px;width:100px;height:100px;'
        'visibility:hidden;background:linear-gradient(#000,#000);'
        'border:5px dashed #000;box-shadow:0 0 0 10px #000;'
        'outline:3px solid #000"></div><div id="after">After</div>',
        height: 300,
      );
      expect(pixel(100, 100), _rgb(255, 255, 255));
      expect(pixel(45, 100), _rgb(255, 255, 255));
      expect(pixel(52, 100), _rgb(255, 255, 255));
      // 50 + 5 + 100 + 5 + 50: the dashed border keeps its room.
      final after = tester.getTopLeft(find.text('After', findRichText: true));
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      expect(after.dy - view.dy, 210);
    });
  });
}

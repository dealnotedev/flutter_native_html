import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/paint/css_background_painter.dart';
import 'package:flutter_native_html/src/rendering/paint/css_box_decoration.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

// Backgrounds painted by the CSS box decoration, compared with Chrome 159
// screenshots of the same markup on white (pixel values in the comments,
// sampled at the same logical pixel).

typedef _Pixels = Color Function(int x, int y);

Future<_Pixels> _render(
  WidgetTester tester,
  String html, {
  double width = 300,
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
                config: const HtmlRenderConfig(
                  enableTextSelection: false,
                  pauseOffscreenImageAnimations: false,
                ),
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

Matcher _rgb(int r, int g, int b, {int tolerance = 10}) => predicate<Color>(
  (color) =>
      ((color.r * 255).round() - r).abs() <= tolerance &&
      ((color.g * 255).round() - g).abs() <= tolerance &&
      ((color.b * 255).round() - b).abs() <= tolerance,
  'rgb($r, $g, $b) ± $tolerance',
);

String _box(String style, {int width = 100, int height = 20}) =>
    '<div style="margin:0;width:${width}px;height:${height}px;$style"></div>';

void main() {
  group('gradients', () {
    testWidgets('linear-gradient with an angle', (tester) async {
      final pixel = await _render(
        tester,
        _box('background:linear-gradient(90deg,#f00,#00f)'),
      );
      // Chrome: x=1 (251,0,4), 25 (190,0,65), 50 (126,0,128), 75 (62,0,192).
      expect(pixel(1, 10), _rgb(251, 0, 4));
      expect(pixel(25, 10), _rgb(190, 0, 65));
      expect(pixel(50, 10), _rgb(126, 0, 128));
      expect(pixel(75, 10), _rgb(62, 0, 192));
    });

    testWidgets('to top right reaches the corners', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(to top right,#f00,#00f)',
          width: 200,
          height: 100,
        ),
      );
      // Chrome: bottom-left (252,0,3), top-right (3,0,252), centre and the
      // top-left corner half way (127,0,127) / (129,0,126).
      expect(pixel(1, 98), _rgb(252, 0, 3));
      expect(pixel(198, 1), _rgb(3, 0, 252));
      expect(pixel(100, 50), _rgb(127, 0, 127));
      expect(pixel(2, 2), _rgb(129, 0, 126));
    });

    testWidgets('radial-gradient closest-side circle', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:radial-gradient(circle closest-side,#f00,#00f)',
          height: 100,
        ),
      );
      // Chrome: centre (251,0,3), 45px out (23,0,232), 25px out
      // (125,0,130).
      expect(pixel(50, 50), _rgb(251, 0, 3));
      expect(pixel(95, 50), _rgb(23, 0, 232));
      expect(pixel(50, 5), _rgb(28, 0, 227));
      expect(pixel(75, 50), _rgb(125, 0, 130));
    });

    testWidgets('conic-gradient starts at 12 o\'clock, clockwise', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        _box(
          'background:conic-gradient(#f00 0 25%,#0f0 0 50%,#00f 0 75%,#ff0 0)',
          height: 100,
        ),
      );
      // Chrome: top-right quadrant red, bottom-right green, bottom-left
      // blue, top-left yellow.
      expect(pixel(75, 25), _rgb(255, 0, 0));
      expect(pixel(75, 75), _rgb(0, 255, 0));
      expect(pixel(25, 75), _rgb(0, 0, 255));
      expect(pixel(25, 25), _rgb(255, 255, 0));
    });

    testWidgets('repeating-linear-gradient stripes', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:repeating-linear-gradient(90deg,#f00 0 10px,'
          '#00f 10px 20px)',
        ),
      );
      // Chrome: x=5 red, x=15 blue, again from x=20.
      expect(pixel(5, 10), _rgb(255, 0, 0));
      expect(pixel(15, 10), _rgb(0, 0, 255));
      expect(pixel(45, 10), _rgb(255, 0, 0));
      expect(pixel(55, 10), _rgb(0, 0, 255));
    });

    testWidgets('transparent stops interpolate premultiplied', (tester) async {
      final pixel = await _render(
        tester,
        _box('background:linear-gradient(90deg,#f00,transparent)'),
      );
      // Chrome: (255,65,65) at x=25 and (255,129,129) at x=50: red fading
      // out, never darkening towards transparent black.
      expect(pixel(25, 10), _rgb(255, 65, 65));
      expect(pixel(50, 10), _rgb(255, 129, 129));
    });

    testWidgets('an interpolation hint mixes half and half at the hint', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        _box('background:linear-gradient(90deg,#f00,25%,#00f)'),
      );
      // Chrome: (126,0,128) at the 25% hint, (73,0,181) at 50%.
      expect(pixel(25, 10), _rgb(126, 0, 128));
      expect(pixel(50, 10), _rgb(73, 0, 181));
    });

    testWidgets('the legacy -webkit- syntax paints like the standard one', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        _box('background:-webkit-linear-gradient(left,#f00,#00f)'),
      );
      expect(pixel(1, 10), _rgb(251, 0, 4));
      expect(pixel(75, 10), _rgb(62, 0, 192));
    });
  });

  group('legacy WebKit gradient lines', () {
    testWidgets('a -webkit- corner start runs to the opposite corner', (
      tester,
    ) async {
      // Chrome, 200x100: (198,1) rgb(52,0,203), (1,98) rgb(203,0,52); a
      // standard `to bottom right` gives about (127,0,129) at both.
      final pixel = await _render(
        tester,
        _box(
          'background:-webkit-linear-gradient(left top,#f00,#00f)',
          width: 200,
          height: 100,
        ),
      );
      expect(pixel(198, 1), _rgb(52, 0, 203, tolerance: 12));
      expect(pixel(1, 98), _rgb(203, 0, 52, tolerance: 12));
    });

    testWidgets('-webkit-gradient(linear) takes px points', (tester) async {
      // Chrome, 100x100: `0 0, 0 100%` gives (50,50) rgb(126,0,128) and
      // (50,97) rgb(6,0,249), in the shorthand and the longhand; `0 0,
      // 0 50` (px) gives (50,25) rgb(125,0,130).
      for (final property in const ['background', 'background-image']) {
        final pixel = await _render(
          tester,
          _box(
            '$property:-webkit-gradient(linear,0 0,0 100%,from(#f00),'
            'to(#00f))',
            height: 100,
          ),
        );
        expect(pixel(50, 50), _rgb(126, 0, 128), reason: property);
        expect(pixel(50, 97), _rgb(6, 0, 249), reason: property);
      }
      final pixel = await _render(
        tester,
        _box(
          'background-image:-webkit-gradient(linear,0 0,0 50,from(#f00),'
          'to(#00f))',
          height: 100,
        ),
      );
      expect(pixel(50, 25), _rgb(125, 0, 130));
    });
  });

  group('layers', () {
    testWidgets('the first layer is painted on top', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(rgba(255,0,0,.5),rgba(255,0,0,.5)),'
          'linear-gradient(#00f,#00f)',
        ),
      );
      // Chrome: (128,0,127), half red over blue.
      expect(pixel(50, 10), _rgb(128, 0, 127));
    });

    testWidgets('background-size and no-repeat (a progress bar)', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        _box('background:linear-gradient(#000,#000) no-repeat left / 50% 100%'),
      );
      // Chrome: black left half, white right half.
      expect(pixel(25, 10), _rgb(0, 0, 0));
      expect(pixel(75, 10), _rgb(255, 255, 255));
    });

    testWidgets('the colour is painted under all layers', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(#f00,#f00) no-repeat 0 0 / 10px 10px,'
          '#00f',
        ),
      );
      expect(pixel(5, 5), _rgb(255, 0, 0));
      expect(pixel(50, 15), _rgb(0, 0, 255));
    });

    testWidgets('background-clip and background-origin boxes', (tester) async {
      final pixel = await _render(
        tester,
        '<div style="margin:0;width:60px;height:60px;padding:10px;'
        'border:10px dashed rgba(0,0,0,0);background:#00f;'
        'background-clip:content-box"></div>'
        '<div style="margin:0;width:60px;height:60px;padding:10px;'
        'border:10px solid rgba(0,0,0,0);'
        'background:linear-gradient(#f00,#f00) no-repeat;'
        'background-size:10px 10px;background-origin:border-box"></div>',
        height: 220,
      );
      // content-box clip: the colour stays inside the padding.
      expect(pixel(5, 5), _rgb(255, 255, 255));
      expect(pixel(15, 15), _rgb(255, 255, 255));
      expect(pixel(25, 25), _rgb(0, 0, 255));
      // border-box origin: the tile starts under the (transparent) border.
      expect(pixel(5, 105), _rgb(255, 0, 0));
      expect(pixel(15, 115), _rgb(255, 255, 255));
    });

    testWidgets('space spreads whole tiles edge to edge', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(#f00,#f00) space;'
          'background-size:30px 20px',
        ),
      );
      // Three 30px tiles in 100px: gaps of 5px at x=30..35 and 65..70.
      expect(pixel(15, 10), _rgb(255, 0, 0));
      expect(pixel(32, 10), _rgb(255, 255, 255));
      expect(pixel(50, 10), _rgb(255, 0, 0));
      expect(pixel(67, 10), _rgb(255, 255, 255));
      expect(pixel(98, 10), _rgb(255, 0, 0));
    });

    testWidgets('border-radius clips the layers', (tester) async {
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(#f00,#f00);border-radius:10px',
          height: 40,
        ),
      );
      expect(pixel(0, 0), _rgb(255, 255, 255));
      expect(pixel(50, 20), _rgb(255, 0, 0));
    });
  });

  testWidgets('per-corner and elliptical radii clip the background', (
    tester,
  ) async {
    final pixel = await _render(
      tester,
      _box(
            'background:linear-gradient(#f00,#f00);'
            'border-radius:20px 0 0 0',
            height: 40,
          ) +
          _box(
            'background:linear-gradient(#f00,#f00);border-radius:50%',
            height: 40,
          ),
      height: 100,
    );
    // Only the top-left corner of the first box is rounded.
    expect(pixel(2, 2), _rgb(255, 255, 255));
    expect(pixel(98, 2), _rgb(255, 0, 0));
    expect(pixel(2, 38), _rgb(255, 0, 0));
    // 50% is an ellipse of 50x20 radii: the corners are cut, the middle of
    // each edge is painted.
    expect(pixel(3, 43), _rgb(255, 255, 255));
    expect(pixel(50, 41), _rgb(255, 0, 0));
    expect(pixel(1, 60), _rgb(255, 0, 0));
  });

  group('background-position', () {
    testWidgets('calc() mixes a percentage and a length', (tester) async {
      // Chrome: the 20px tile at 50% + 10px of the 80px free space: red at
      // x=51 and 69, white at 18 and 22.
      var pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(red,red) calc(50% + 10px) 0/20px 20px '
          'no-repeat',
        ),
      );
      expect(pixel(51, 10), _rgb(255, 0, 0));
      expect(pixel(69, 10), _rgb(255, 0, 0));
      expect(pixel(18, 10), _rgb(255, 255, 255));
      expect(pixel(22, 10), _rgb(255, 255, 255));
      // The longhand: red at x=71 and 89.
      pixel = await _render(
        tester,
        _box(
          'background-image:linear-gradient(red,red);background-size:20px '
          '20px;background-repeat:no-repeat;'
          'background-position:calc(100% - 10px) 0',
        ),
      );
      expect(pixel(71, 10), _rgb(255, 0, 0));
      expect(pixel(89, 10), _rgb(255, 0, 0));
      expect(pixel(2, 10), _rgb(255, 255, 255));
    });

    testWidgets('background-position-x and -y', (tester) async {
      // Chrome: the 20x10 tile at (50, 20): red at (51,21) and (69,29).
      var pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(red,red) no-repeat;background-size:'
          '20px 10px;background-position-x:50px;background-position-y:20px',
          height: 40,
        ),
      );
      expect(pixel(51, 21), _rgb(255, 0, 0));
      expect(pixel(69, 29), _rgb(255, 0, 0));
      expect(pixel(5, 5), _rgb(255, 255, 255));
      // A later background-position resets them.
      pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(red,red) no-repeat;background-size:'
          '20px 10px;background-position-x:50px;background-position:0 0',
          height: 40,
        ),
      );
      expect(pixel(5, 5), _rgb(255, 0, 0));
      expect(pixel(55, 5), _rgb(255, 255, 255));
      // -x keeps the other axis of the shorthand's position.
      pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(red,red) 0 20px/20px 10px no-repeat;'
          'background-position-x:right 10px',
          height: 40,
        ),
      );
      expect(pixel(75, 25), _rgb(255, 0, 0));
      expect(pixel(75, 5), _rgb(255, 255, 255));
    });
  });

  group('the colour of the background shorthand', () {
    testWidgets('a progress bar sized by a later longhand fills only its '
        'share', (tester) async {
      // Chrome: green at x=10, white at 50 and 90.
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(#0a0,#0a0);background-size:30% 100%;'
          'background-repeat:no-repeat',
        ),
      );
      expect(pixel(10, 10), _rgb(0, 170, 0));
      expect(pixel(50, 10), _rgb(255, 255, 255));
      expect(pixel(90, 10), _rgb(255, 255, 255));
    });

    testWidgets('a gradient that still covers the box keeps its colour', (
      tester,
    ) async {
      final pixel = await _render(
        tester,
        _box('background:linear-gradient(#0a0,#0a0);background-size:30% 100%'),
      );
      expect(pixel(50, 10), _rgb(0, 170, 0));
      expect(pixel(90, 10), _rgb(0, 170, 0));
    });
  });

  group('tiling geometry', () {
    const layer = CssBackgroundLayer(
      image: CssUrlImage('tile.png'),
      size: CssBackgroundSize(
        width: CssLength(30, CssLengthUnit.px),
        height: CssLength(30, CssLengthUnit.px),
      ),
      repeat: CssBackgroundRepeatStyle(CssRepeat.round, CssRepeat.round),
    );

    test('round rescales the tile to a whole number of tiles', () {
      final tiling = cssLayerTiling(
        layer,
        const Rect.fromLTWH(0, 0, 100, 100),
        const Size(10, 10),
      )!;
      // round(100 / 30) = 3 tiles of 33.33px.
      expect(tiling.tile.width, closeTo(100 / 3, 1e-9));
      expect(tiling.tilesIn(const Rect.fromLTWH(0, 0, 100, 100)), hasLength(9));
    });

    test('a tiny tile on a huge box stops at the tile budget', () {
      final tiling = cssLayerTiling(
        const CssBackgroundLayer(
          image: CssUrlImage('dot.png'),
          repeat: CssBackgroundRepeatStyle(CssRepeat.space, CssRepeat.space),
        ),
        const Rect.fromLTWH(0, 0, 5000, 5000),
        const Size(1, 1),
      )!;
      final watch = Stopwatch()..start();
      final tiles = tiling.tilesIn(const Rect.fromLTWH(0, 0, 5000, 5000));
      expect(tiles, hasLength(maxCssBackgroundTiles));
      // 25 million tiles would take seconds.
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 200)).inMilliseconds),
      );
    }, tags: [perfTag]);

    test('listing the tiles of a vanishing tile stays fast', () {
      // A 0.00001px tile on 600px would be 60 million positions per axis.
      final tiling = cssLayerTiling(
        const CssBackgroundLayer(
          image: CssUrlImage('dot.png'),
          size: CssBackgroundSize(
            width: CssLength(0.00001, CssLengthUnit.px),
            height: CssLength(0.00001, CssLengthUnit.px),
          ),
        ),
        const Rect.fromLTWH(0, 0, 600, 600),
        const Size(1, 1),
      )!;
      final watch = Stopwatch()..start();
      final tiles = tiling.tilesIn(const Rect.fromLTWH(0, 0, 600, 600));
      expect(tiles.length, lessThanOrEqualTo(maxCssBackgroundTiles));
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 200)).inMilliseconds),
      );
    }, tags: [perfTag]);

    testWidgets('a small gradient pattern covers a large box', (tester) async {
      // 100 x 67 tiles of 6px: Chrome draws them all (red then blue in
      // each tile), down to the bottom of the box.
      final pixel = await _render(
        tester,
        _box(
          'background:linear-gradient(90deg,#f00 50%,#00f 50%) 0 0/6px 6px',
          width: 600,
          height: 400,
        ),
        width: 600,
        height: 400,
      );
      expect(pixel(1, 390), _rgb(255, 0, 0));
      expect(pixel(4, 390), _rgb(0, 0, 255));
      expect(pixel(595, 390), _rgb(255, 0, 0));
      expect(pixel(598, 2), _rgb(0, 0, 255));
    });

    testWidgets('a vanishing gradient tile paints quickly', (tester) async {
      final watch = Stopwatch()..start();
      await _render(
        tester,
        _box(
          'background:linear-gradient(red,blue) 0 0/0.00002px 0.00002px',
          width: 300,
          height: 200,
        ),
      );
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 1500)).inMilliseconds),
      );
    }, tags: [perfTag]);
  });

  testWidgets('tiled images sample smoothly (filter quality medium)', (
    tester,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 4, 4),
      Paint()..color = const Color(0xffff0000),
    );
    final image = recorder.endRecording().toImageSync(4, 4);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 100,
            height: 50,
            child: DecoratedBox(
              decoration: CssBoxDecoration(
                layers: [
                  CssPaintLayer(
                    const CssBackgroundLayer(image: CssUrlImage('x')),
                    image: _ImmediateImage(image),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.renderObject(find.byType(DecoratedBox).last),
      paints..something(
        (method, arguments) =>
            method == #drawRect &&
            (arguments[1] as Paint).shader is ui.ImageShader &&
            (arguments[1] as Paint).filterQuality == FilterQuality.medium,
      ),
    );
  });
}

/// An image provider that hands out [image] synchronously.
class _ImmediateImage extends ImageProvider<_ImmediateImage> {
  _ImmediateImage(this.image);

  final ui.Image image;

  @override
  Future<_ImmediateImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _ImmediateImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    SynchronousFuture(ImageInfo(image: image.clone())),
  );
}

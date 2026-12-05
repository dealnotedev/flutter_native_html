// CSS positioning: `position:relative` and `sticky` move a box when it is
// drawn without moving anything else and paint it over its flow in
// z-index order; `position:absolute` and `fixed` take a box out of the flow
// and place it in its containing block (the nearest positioned ancestor or
// the message), within the message's width. Every line is 20px tall; the
// Chrome values in the comments were measured in a 400px-wide
// `display:flow-root` box.

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/positioned_box.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_images.dart';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
  void Function(String url)? onTap,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: HtmlEmailView(
                html:
                    '<div style="font-size:16px;line-height:20px">$html</div>',
                config: HtmlRenderConfig(
                  enableTextSelection: false,
                  pauseOffscreenImageAnimations: false,
                  onLinkTap: onTap == null ? null : (url, _) => onTap(url),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Offset _at(WidgetTester tester, String text) =>
    tester.getTopLeft(find.textContaining(text, findRichText: true).first) -
    tester.getTopLeft(find.byType(HtmlEmailView));

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

const _overlayUrl = 'https://example.test/play';
const _overlayImage =
    '<img style="display:block" src="$kEncodedPixelPngbf780" '
    'width="40" height="40" alt="Play">';

Future<void> _expectOverlayHitRegion(
  WidgetTester tester,
  Rect expected,
  List<String> taps,
) async {
  await tester.pump();
  final origin = tester.getTopLeft(find.byType(HtmlEmailView));
  final image = tester.getRect(
    find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == 'Play',
    ),
  );
  expect(image.shift(-origin), expected);

  await tester.tapAt(origin + expected.topLeft + const Offset(1, 1));
  await tester.tapAt(origin + expected.bottomRight - const Offset(1, 1));
  expect(taps, [_overlayUrl, _overlayUrl]);

  await tester.tapAt(origin + expected.centerLeft - const Offset(1, 0));
  await tester.tapAt(origin + expected.centerRight + const Offset(1, 0));
  await tester.tapAt(origin + expected.bottomCenter + const Offset(0, 1));
  expect(taps, [_overlayUrl, _overlayUrl]);
}

void main() {
  group('position:relative', () {
    testWidgets('moves the box, not the boxes after it', (tester) async {
      // Chrome: Alpha@20,10 Bravo@0,20, height 40.
      await _pump(
        tester,
        '<div style="position:relative;top:10px;left:20px">Alpha</div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(20, 10));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(_height(tester), 40);
    });

    testWidgets('bottom and right move it the other way', (tester) async {
      // Chrome: Bravo@-10,15.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p>'
        '<div style="position:relative;bottom:5px;right:10px">Bravo</div>',
      );
      expect(_at(tester, 'Bravo'), const Offset(-10, 15));
    });

    testWidgets('a percentage left is of the containing block\'s width', (
      tester,
    ) async {
      // Chrome: Alpha@40,0.
      await _pump(
        tester,
        '<div style="position:relative;left:10%">Alpha</div>',
      );
      expect(_at(tester, 'Alpha'), const Offset(40, 0));
    });

    testWidgets('position:sticky is placed as relative', (tester) async {
      // Chrome at scroll 0: Alpha@0,10 Bravo@0,20.
      await _pump(
        tester,
        '<div style="position:sticky;top:10px">Alpha</div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(0, 10));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
    });

    testWidgets('is hit where it is drawn, over the boxes after it', (
      tester,
    ) async {
      // Chrome: Alpha's line is drawn at 15..35 over Bravo's box (20..40);
      // a positioned box paints over the boxes of its flow, so a click at
      // y 25 opens the first link.
      final taps = <String>[];
      await _pump(
        tester,
        '<div style="position:relative;top:15px">'
        '<a href="https://example.com/a">Alpha</a></div>'
        '<div style="background:#eeeeee">'
        '<a href="https://example.com/b">Bravo</a></div>',
        onTap: taps.add,
      );
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + const Offset(8, 25));
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(view + const Offset(8, 36.5));
      await tester.pump(const Duration(seconds: 1));
      expect(taps, ['https://example.com/a', 'https://example.com/b']);
    });

    testWidgets('inside a wrapper it is still hit over the boxes after the '
        'wrapper', (tester) async {
      // Chrome: elementFromPoint(8, 50) is link a: the relative box (drawn
      // at 40..60) inside a plain div paints over the next div (40..60).
      final taps = <String>[];
      await _pump(
        tester,
        '<div><p style="margin:0">Zero</p><div style="position:relative;'
        'top:20px"><a href="https://example.com/a">Alpha</a></div></div>'
        '<div style="background:#eeeeee"><a href="https://example.com/b">'
        'Bravo</a></div>',
        onTap: taps.add,
      );
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + const Offset(8, 50));
      await tester.pump(const Duration(seconds: 1));
      expect(taps, ['https://example.com/a']);
    });

    testWidgets('in a table cell it is hit over the next row', (tester) async {
      // Chrome: elementFromPoint(8, 30) is link a, drawn at 20..40 over the
      // second row (20..40).
      final taps = <String>[];
      await _pump(
        tester,
        '<table cellpadding="0" cellspacing="0"><tr><td><div style="'
        'position:relative;top:20px"><a href="https://example.com/a">Alpha'
        '</a></div></td></tr><tr><td style="background:#eeeeee"><a '
        'href="https://example.com/b">Bravo</a></td></tr></table>',
        onTap: taps.add,
      );
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + const Offset(8, 30));
      await tester.pump(const Duration(seconds: 1));
      expect(taps, ['https://example.com/a']);
    });

    testWidgets('an absolute box outside its positioned ancestor is hit '
        'where it is drawn', (tester) async {
      // Chrome: elementFromPoint(8, 30) is link a.
      final taps = <String>[];
      await _pump(
        tester,
        '<div style="position:relative"><p style="margin:0">Zero</p>'
        '<div style="position:absolute;top:20px;left:0">'
        '<a href="https://example.com/a">Alpha</a></div></div>'
        '<div style="background:#eeeeee"><a href="https://example.com/b">'
        'Bravo</a></div>',
        onTap: taps.add,
      );
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + const Offset(8, 30));
      await tester.pump(const Duration(seconds: 1));
      expect(taps, ['https://example.com/a']);
    });

    testWidgets('z-index orders positioned siblings', (tester) async {
      // Chrome: the first box (z-index 2, drawn at 10..30) is over the
      // second (z-index 1, 20..40): a click at y 25 opens the first link.
      final taps = <String>[];
      await _pump(
        tester,
        '<div style="position:relative;z-index:2;top:10px;height:20px">'
        '<a href="https://example.com/a">Alpha</a></div>'
        '<div style="position:relative;z-index:1;height:20px">'
        '<a href="https://example.com/b">Bravo</a></div>',
        onTap: taps.add,
      );
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + const Offset(8, 25));
      expect(taps, ['https://example.com/a']);
      final order = tester
          .renderObjectList<RenderCssRelativePosition>(
            find.byType(CssRelativePosition),
          )
          .map((box) => box.zIndex)
          .toList();
      expect(order, [2, 1]);
    });
  });

  testWidgets('combined translations use the border box without reflow', (
    tester,
  ) async {
    final taps = <String>[];
    await _pump(
      tester,
      '<div style="width:80px;height:40px;'
      'transform:translate(calc(50% - 4px)) translateY(25%)">'
      '<a href="$_overlayUrl">Play</a></div><p style="margin:0">After</p>',
      onTap: taps.add,
    );
    expect(_at(tester, 'Play'), const Offset(36, 10));
    expect(_at(tester, 'After'), const Offset(0, 40));
    final origin = tester.getTopLeft(find.byType(HtmlEmailView));
    await tester.tapAt(origin + const Offset(8, 19));
    await tester.tapAt(origin + const Offset(44, 19));
    expect(taps, [_overlayUrl]);
  });

  testWidgets('a translated block image uses its own width', (tester) async {
    await _pump(
      tester,
      '<img src="$kEncodedPixelPngbf780" alt="Play" width="40" height="40" '
      'style="display:block;transform:translateX(50%)">',
    );
    await tester.pump();
    final origin = tester.getTopLeft(find.byType(HtmlEmailView));
    final image = tester.getRect(find.byType(Image));
    expect(image.shift(-origin), const Rect.fromLTWH(20, 0, 40, 40));
  });

  group('position:absolute', () {
    for (final (width, frameWidth) in [(400.0, 300.0), (240.0, 180.0)]) {
      testWidgets('a percentage-translated overlay is centered at $width px', (
        tester,
      ) async {
        final taps = <String>[];
        await _pump(
          tester,
          '<div style="position:relative;width:${frameWidth}px;'
          'height:150px;background:#222">'
          '<a href="$_overlayUrl" style="display:block;position:absolute;'
          'left:50%;top:50%;width:40px;height:40px;'
          'transform:translate(-50%, -50%)">$_overlayImage</a></div>',
          width: width,
          onTap: taps.add,
        );
        await _expectOverlayHitRegion(
          tester,
          Rect.fromLTWH(frameWidth / 2 - 20, 55, 40, 40),
          taps,
        );
      });
    }

    testWidgets('translateX can bring an overlay in from the right edge', (
      tester,
    ) async {
      final taps = <String>[];
      await _pump(
        tester,
        '<div style="position:relative;height:100px;background:#222">'
        '<a href="$_overlayUrl" style="display:block;position:absolute;'
        'left:100%;top:20px;width:40px;height:40px;'
        'transform:translateX(-100%)">$_overlayImage</a></div>',
        onTap: taps.add,
      );
      await _expectOverlayHitRegion(
        tester,
        const Rect.fromLTWH(360, 20, 40, 40),
        taps,
      );
    });

    testWidgets('is out of the flow, placed in its positioned ancestor', (
      tester,
    ) async {
      // Chrome: Abs@330,10 (50x30), Alpha@0,0, Bravo@0,100, height 120.
      await _pump(
        tester,
        '<div style="position:relative;height:100px">'
        '<div style="position:absolute;top:10px;right:20px;width:50px;'
        'height:30px">Abs</div>Alpha</div><p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Abs'), const Offset(330, 10));
      expect(_at(tester, 'Alpha'), Offset.zero);
      expect(_at(tester, 'Bravo'), const Offset(0, 100));
      expect(_height(tester), 120);
    });

    testWidgets('shrinks to its content, bottom-anchored', (tester) async {
      // Chrome: Abs@10,80.
      await _pump(
        tester,
        '<div style="position:relative;height:100px">Alpha'
        '<div style="position:absolute;left:10px;bottom:0">Abs</div></div>',
      );
      expect(_at(tester, 'Abs'), const Offset(10, 80));
      expect(
        tester.getSize(find.textContaining('Abs', findRichText: true)).width,
        48,
      );
    });

    testWidgets('left and right set its width in the padding box', (
      tester,
    ) async {
      // Chrome: the box at 32,2, 336px wide (margins 20, border 2).
      await _pump(
        tester,
        '<div style="position:relative;height:50px;margin:0 20px;'
        'border:2px solid"><div style="position:absolute;left:10px;'
        'right:10px;top:0;background:#eeeeee">Abs</div></div>',
      );
      expect(_at(tester, 'Abs'), const Offset(32, 2));
      final layer = tester.renderObject<RenderCssAbsoluteLayer>(
        find.byType(CssAbsoluteLayer),
      );
      expect(layer.lastChild!.size.width, 336);
    });

    testWidgets('its containing block starts below the margin', (tester) async {
      // Chrome: Abs@0,10 Alpha@5,15 Bravo@0,50, height 70.
      await _pump(
        tester,
        '<div style="position:relative;margin:10px 0;padding:5px">'
        '<div style="position:absolute;top:0;left:0">Abs</div>Alpha</div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Abs'), const Offset(0, 10));
      expect(_at(tester, 'Alpha'), const Offset(5, 15));
      expect(_at(tester, 'Bravo'), const Offset(0, 50));
      expect(_height(tester), 70);
    });

    testWidgets('without a positioned ancestor it is placed in the message', (
      tester,
    ) async {
      // Chrome: Abs@200,0 Bravo@0,20, height 40.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p>'
        '<div style="position:absolute;top:0;left:200px">Abs</div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Abs'), const Offset(200, 0));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(_height(tester), 40);
    });

    testWidgets('without offsets it stays where the flow puts it', (
      tester,
    ) async {
      // Chrome: Bravo@0,20 at its static position, out of the flow
      // (Charlie@0,20 under it). Its static position is only known to the
      // flow, so here it stays in the flow: Charlie@0,40.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p>'
        '<div style="position:absolute">Bravo</div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(_at(tester, 'Charlie'), const Offset(0, 40));
    });

    testWidgets('a box moved out of the message is not drawn', (tester) async {
      // Chrome: Hidden@-9999,0 (off screen), Alpha@0,0, height 20.
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        '<div style="position:absolute;left:-9999px">Hidden</div>Alpha',
      );
      expect(_at(tester, 'Alpha'), Offset.zero);
      expect(_height(tester), 20);
      expect(find.bySemanticsLabel(RegExp('Hidden')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Alpha')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a box wider than the space left stays in the message', (
      tester,
    ) async {
      // Chrome draws it at 300 and lets it overflow to 500; the view keeps
      // it within its 400px: at 200.
      await _pump(
        tester,
        '<div style="position:relative;height:40px">'
        '<div style="position:absolute;left:300px;top:0;width:200px">Abs'
        '</div></div>',
      );
      expect(_at(tester, 'Abs'), const Offset(200, 0));
    });
  });

  group('render boxes', () {
    testWidgets('a message with positioned boxes passes the intrinsic size '
        'checks', (tester) async {
      debugCheckIntrinsicSizes = true;
      try {
        await _pump(
          tester,
          '<div style="position:relative;top:4px;z-index:3">Alpha</div>'
          '<div style="position:relative;height:80px;padding:4px">'
          '<img align=left width=60 height=30>Bravo Charlie Delta'
          '<div style="position:absolute;right:0;bottom:0">Echo</div>'
          '<div style="position:absolute;left:-9999px">Foxtrot</div></div>'
          '<table cellspacing=0><tr><td style="position:relative">'
          '<span style="position:relative;left:3px;display:inline-block">'
          'Golf</span></td></tr></table>',
        );
        expect(tester.takeException(), isNull);
      } finally {
        debugCheckIntrinsicSizes = false;
      }
    });

    testWidgets('report intrinsic sizes and dry baselines consistent with '
        'their layout', (tester) async {
      debugCheckIntrinsicSizes = true;
      try {
        await tester.pumpWidget(
          const Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: CssAbsoluteLayer(
                  insets: EdgeInsets.only(left: 4),
                  children: [
                    CssRelativePosition(
                      offsets: CssBoxOffsets(
                        top: CssLength(5, CssLengthUnit.px),
                      ),
                      zIndex: 1,
                      child: Text('Several short words that wrap'),
                    ),
                    CssAbsoluteItem(
                      offsets: CssBoxOffsets(
                        right: CssLength.zero,
                        bottom: CssLength.zero,
                      ),
                      child: Text('Corner'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final layer = tester.renderObject<RenderCssAbsoluteLayer>(
          find.byType(CssAbsoluteLayer),
        );
        expect(
          layer.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(layer.getMaxIntrinsicWidth(double.infinity)),
        );
        expect(
          layer.getDryLayout(const BoxConstraints.tightFor(width: 300)),
          layer.size,
        );
      } finally {
        debugCheckIntrinsicSizes = false;
      }
    });
  });
}

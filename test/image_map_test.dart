import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_map.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF2266AA),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

/// A 200x100 image map: a rect on the left (0..50), a circle around
/// (100,50) with radius 20, a triangle on the right and a default area.
const _areas =
    '<area shape="rect" coords="0,0,50,100" href="https://example.com/left" '
    'alt="Left">'
    '<area shape="circ" coords="100,50,20" href="https://example.com/circle" '
    'alt="Circle">'
    '<area shape="polygon" coords="150,0 200,0 200,100" '
    'href="https://example.com/triangle" alt="Triangle">'
    '<area shape="rect" coords="0,0,100,100" href="https://example.com/second" '
    'alt="Second">';

class _Host {
  final taps = <String>[];
  final imageTaps = <HtmlImageInfo>[];
  final longPresses = <String>[];
  final secondary = <String>[];

  HtmlRenderConfig config() => HtmlRenderConfig(
    links: HtmlLinkCallbacks(
      onTap: (link) => taps.add(link.url),
      onLongPress: (link) => longPresses.add(link.url),
      onSecondaryTap: (link) => secondary.add(link.url),
    ),
    onImageInfoTap: imageTaps.add,
    enableTextSelection: false,
  );
}

Future<Rect> _pump(WidgetTester tester, String html, _Host host) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          // The 200x100 image is shown at half size.
          child: SizedBox(
            width: 100,
            child: HtmlEmailView(html: html, config: host.config()),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 50; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  return tester.getRect(find.byType(RawImage).first);
}

void main() {
  late String image;
  setUpAll(() async {
    image = await _pngDataUri(200, 100);
  });

  test('coords follow the HTML number rules', () {
    expect(htmlParseCoords(' 1, 2;3  4.5,x,7px '), [1, 2, 3, 4.5, 0, 7]);
    expect(HtmlAreaShape.parse('rect', '1,2,3'), isNull);
    expect(HtmlAreaShape.parse(null, '0,0,10,10')!.contains(5, 5), isTrue);
    expect(HtmlAreaShape.parse('circle', '0,0,-1'), isNull);
    expect(HtmlAreaShape.parse('poly', '0,0,1,1'), isNull);
    expect(HtmlAreaShape.parse('default', null)!.contains(999, 999), isTrue);
    expect(HtmlAreaShape.parse('star', '0,0,1,1'), isNull);
  });

  testWidgets('rect, circle, poly and default hits at a scaled size', (
    tester,
  ) async {
    final host = _Host();
    final rect = await _pump(
      tester,
      '<img src="$image" width="200" height="100" usemap="#m">'
      '<map name="m">$_areas'
      '<area shape="default" href="https://example.com/rest" alt="Rest">'
      '</map>',
      host,
    );
    expect(rect.size, const Size(100, 50));
    // CSS px of the image, halved on screen.
    Offset at(double x, double y) => rect.topLeft + Offset(x / 2, y / 2);
    await tester.tapAt(at(10, 50));
    await tester.tapAt(at(100, 50));
    await tester.tapAt(at(190, 20));
    // In the second rect only: the first area containing a point wins,
    // so the circle (listed before it) is not hit here.
    await tester.tapAt(at(75, 90));
    await tester.tapAt(at(160, 90));
    expect(host.taps, [
      'https://example.com/left',
      'https://example.com/circle',
      'https://example.com/triangle',
      'https://example.com/second',
      'https://example.com/rest',
    ]);
    expect(host.imageTaps, isEmpty);
  });

  testWidgets('a nohref area swallows the tap; outside reaches the image', (
    tester,
  ) async {
    final host = _Host();
    final rect = await _pump(
      tester,
      '<img src="$image" width="200" height="100" usemap="#m">'
      '<map name="m"><area shape="rect" coords="0,0,100,100" alt="Inert">'
      '<area shape="rect" coords="100,0,150,100" '
      'href="javascript:alert(1)" alt="Script"></map>',
      host,
    );
    Offset at(double x, double y) => rect.topLeft + Offset(x / 2, y / 2);
    await tester.tapAt(at(50, 50));
    // The javascript: href was removed: the area is inert too.
    await tester.tapAt(at(120, 50));
    expect(host.taps, isEmpty);
    expect(host.imageTaps, isEmpty);
    await tester.tapAt(at(180, 50));
    expect(host.imageTaps, hasLength(1));
  });

  testWidgets('a linked image with a map', (tester) async {
    final host = _Host();
    final rect = await _pump(
      tester,
      '<a href="https://example.com/banner">'
      '<img src="$image" width="200" height="100" usemap="#m"></a>'
      '<map name="m">$_areas</map>',
      host,
    );
    Offset at(double x, double y) => rect.topLeft + Offset(x / 2, y / 2);
    await tester.tapAt(at(10, 10));
    await tester.tapAt(at(160, 90));
    expect(host.taps, [
      'https://example.com/left',
      'https://example.com/banner',
    ]);
    await tester.longPressAt(at(100, 50));
    expect(host.longPresses, ['https://example.com/circle']);
    await tester.tapAt(at(190, 20), buttons: kSecondaryButton);
    expect(host.secondary, ['https://example.com/triangle']);
  });

  testWidgets('one link semantics node per area, labelled with its alt', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      '<img src="$image" width="200" height="100" usemap="#m">'
      '<map name="m">$_areas</map>',
      _Host(),
    );
    for (final label in ['Left', 'Circle', 'Triangle', 'Second']) {
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == label &&
              node.getSemanticsData().flagsCollection.isLink,
        ),
        findsOneWidget,
        reason: label,
      );
    }
    handle.dispose();
  });

  testWidgets('a deceptive alt is flagged', (tester) async {
    final links = <HtmlLinkInfo>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: HtmlEmailView(
                html:
                    '<img src="$image" width="200" height="100" usemap="#m">'
                    '<map name="m"><area shape="default" '
                    'href="https://phish.example.net/login" '
                    'alt="www.bank.example"></map>',
                config: HtmlRenderConfig(
                  links: HtmlLinkCallbacks(onTap: links.add),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(RawImage));
    expect(links.single.text, 'www.bank.example');
    expect(links.single.isDeceptive, isTrue);
  });

  testWidgets('a blocked placeholder that keeps the box uses the map', (
    tester,
  ) async {
    final host = _Host();
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: HtmlEmailView(
                html:
                    '<img src="https://img.example/nav.png" width="200" '
                    'height="100" alt="Navigation" usemap="#m">'
                    '<map name="m">$_areas</map>',
                config: host.config(),
              ),
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byType(HtmlEmailView));
    await tester.tapAt(origin + const Offset(100, 50));
    expect(host.taps, ['https://example.com/circle']);
  });

  testWidgets('maps are found case-insensitively and by id', (tester) async {
    final host = _Host();
    final rect = await _pump(
      tester,
      '<img src="$image" width="200" height="100" usemap="#Nav">'
      '<map name="NAV"><area shape="default" href="https://example.com/a" '
      'alt="A"></map>'
      '<img src="$image" width="200" height="100" usemap="#byid">'
      '<map id="byid"><area shape="default" href="https://example.com/b" '
      'alt="B"></map>',
      host,
    );
    await tester.tapAt(rect.center);
    final second = tester.getRect(find.byType(RawImage).last);
    await tester.tapAt(second.center);
    expect(host.taps, ['https://example.com/a', 'https://example.com/b']);
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_native_html/src/images/image_size_memory.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> _pngDataUri(int width, int height, int color) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = Color(color),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

ImageCache get _cache => PaintingBinding.instance.imageCache;

/// Lets decodes progress for a while.
Future<void> _settle(WidgetTester tester, [int rounds = 40]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

/// The indexes of the images showing a decoded bitmap.
List<int> _decoded(WidgetTester tester) => [
  for (final (i, element) in find.byType(RawImage).evaluate().indexed)
    if ((element.widget as RawImage).image != null) i,
];

int _decodedCount(WidgetTester tester) => find
    .byType(RawImage)
    .evaluate()
    .where((e) => (e.widget as RawImage).image != null)
    .length;

/// 30 images of 300 px, one under the other: 9000 px.
String _tall(List<String> images) => [
  for (final image in images)
    '<img src="$image" width="10" height="300" style="display:block">',
].join();

Future<ScrollController> _pumpScroll(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) async {
  tester.view.physicalSize = const Size(400, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          controller: controller,
          child: HtmlEmailView(html: html, config: config),
        ),
      ),
    ),
  );
  return controller;
}

void main() {
  late List<String> images;
  setUpAll(() async {
    images = [
      for (var i = 0; i < 30; i++)
        await _pngDataUri(10, 300, 0xFF000000 + i * 0x070301),
    ];
  });
  setUp(() {
    _cache
      ..clear()
      ..clearLiveImages();
    HtmlImageSizeMemory.instance.clear();
  });

  testWidgets('only images near the viewport decode; scrolling decodes more '
      'and releases far ones', (tester) async {
    final controller = await _pumpScroll(tester, _tall(images));
    await _settle(tester);
    // The viewport is 600 px tall and decodeDistance 1500 px: the images
    // starting at 2100 px or above it decode (0..7), the others wait.
    expect(_decoded(tester), [0, 1, 2, 3, 4, 5, 6, 7]);
    expect(_cache.liveImageCount, lessThanOrEqualTo(8));

    controller.jumpTo(8400);
    await _settle(tester);
    final decoded = _decoded(tester);
    // Around the bottom (8400..9000): images from 6900 px on decode.
    expect(decoded, containsAll([23, 24, 25, 26, 27, 28, 29]));
    // Images more than releaseDistance (5000 px) away gave their bitmaps
    // back; they keep their boxes.
    expect(decoded, isNot(contains(0)));
    expect(find.byType(RawImage), findsNWidgets(30));
  });

  testWidgets('layout and the scroll offset do not change when images decode', (
    tester,
  ) async {
    final controller = await _pumpScroll(tester, _tall(images));
    await tester.pump();
    final before = tester.getSize(find.byType(HtmlEmailView));
    final boxes = [
      for (final element in find.byType(RawImage).evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ];
    controller.jumpTo(3000);
    await _settle(tester);
    expect(_decodedCount(tester), greaterThan(0));
    expect(tester.getSize(find.byType(HtmlEmailView)), before);
    expect(controller.offset, 3000);
    final after = [
      for (final element in find.byType(RawImage).evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ];
    expect(
      after.map((r) => r.size).toList(),
      boxes.map((r) => r.size).toList(),
    );
  });

  testWidgets('the eager mode decodes everything', (tester) async {
    await _pumpScroll(
      tester,
      _tall(images),
      config: const HtmlRenderConfig(
        enableTextSelection: false,
        imageLoading: HtmlImageLoading.eager,
      ),
    );
    await _settle(tester, 80);
    expect(_decodedCount(tester), 30);
  });

  testWidgets('without a scroll view every image decodes', (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            maxHeight: double.infinity,
            child: HtmlEmailView(html: _tall(images.sublist(0, 12))),
          ),
        ),
      ),
    );
    await _settle(tester, 60);
    expect(_decodedCount(tester), 12);
  });

  testWidgets('maxDecodedBytes releases the farthest images', (tester) async {
    // Each image holds 10 x 300 x 4 = 12000 bytes; at most 3 stay decoded,
    // never a visible one.
    final controller = await _pumpScroll(
      tester,
      _tall(images),
      config: const HtmlRenderConfig(
        enableTextSelection: false,
        imageLoading: HtmlImageLoading(maxDecodedBytes: 36000),
      ),
    );
    await _settle(tester);
    var decoded = _decoded(tester);
    expect(decoded.length, lessThanOrEqualTo(4));
    expect(decoded, containsAll([0, 1]));
    controller.jumpTo(1200);
    await _settle(tester);
    decoded = _decoded(tester);
    // The visible ones (1200..1800: images 4 and 5) are decoded.
    expect(decoded, containsAll([4, 5]));
    expect(decoded.length, lessThanOrEqualTo(4));
  });

  testWidgets('memory pressure releases offscreen images', (tester) async {
    await _pumpScroll(tester, _tall(images));
    await _settle(tester);
    expect(_decoded(tester), [0, 1, 2, 3, 4, 5, 6, 7]);
    tester.binding.handleMemoryPressure();
    await _settle(tester, 10);
    // Visible: 0 and 1 (0..600) and 2, whose top edge touches the
    // viewport.
    expect(_decoded(tester), [0, 1, 2]);
  });

  testWidgets('a zoomed view decodes what the zoom brings near', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final controller = await tester.runAsync(() async => null).then((_) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(
              controller: controller,
              child: HtmlEmailView(
                html: _tall(images),
                zoomController: zoom,
                config: const HtmlRenderConfig(
                  enableTextSelection: false,
                  zoom: HtmlZoomConfig(maxScale: 4),
                ),
              ),
            ),
          ),
        ),
      );
      return controller;
    });
    await _settle(tester);
    expect(_decoded(tester), [0, 1, 2, 3, 4, 5, 6, 7]);
    expect(controller.offset, 0);
    // Zoomed in 4x, image 5 starts 6000 px below the viewport, beyond the
    // release distance: the zoom moved it away and it gave its bitmap back.
    zoom.zoomTo(4);
    await _settle(tester, 10);
    expect(_decoded(tester), [0, 1, 2, 3, 4]);
  });

  group('remote images', () {
    HttpOverrides? previous;
    setUp(() {
      previous = HttpOverrides.current;
      HttpOverrides.global = _RealHttp();
      debugResetHtmlImageNetwork();
    });
    tearDown(() {
      debugResetHtmlImageNetwork();
      HttpOverrides.global = previous;
    });

    testWidgets('every allowed image downloads at open, far ones included', (
      tester,
    ) async {
      final bytes = base64Decode(images.first.split(',').last);
      final requested = <String>{};
      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          requested.add(request.uri.path);
          request.response
            ..headers.contentType = ContentType('image', 'png')
            ..add(bytes);
          await request.response.close();
        });
      });
      addTearDown(() => tester.runAsync(() => server.close(force: true)));
      final html = [
        for (var i = 0; i < 30; i++)
          '<img src="http://127.0.0.1:${server.port}/$i.png" width="10" '
              'height="300" style="display:block">',
      ].join();
      await _pumpScroll(
        tester,
        html,
        config: const HtmlRenderConfig(
          enableTextSelection: false,
          imageResolver: DefaultHtmlImageResolver(
            remoteImages: HtmlRemoteImagePolicy(
              mode: HtmlRemoteImageMode.allow,
              blockPrivateNetworks: false,
            ),
          ),
        ),
      );
      for (var i = 0; i < 200 && requested.length < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      // A WebView downloads them all; waiting for the scroll would tell the
      // sender how far the message was read.
      expect(requested, hasLength(30));
      await _settle(tester);
      // Only the near ones decode.
      expect(_decodedCount(tester), lessThan(30));
      debugResetHtmlImageNetwork();
    });
  });
}

/// Real sockets for the loopback server (the test binding answers every
/// request with 400).
class _RealHttp extends HttpOverrides {}

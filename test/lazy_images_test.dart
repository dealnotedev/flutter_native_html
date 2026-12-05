import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_size_memory.dart';
import 'package:flutter_test/flutter_test.dart';

/// A [width] x [height] PNG as a data URI.
Future<String> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF336699),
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

/// 30 blocks of one 300 px tall image each (9000 px), one chunk each (a
/// block with a fixed height is not cut from its neighbours, so each image
/// sits in a division). Image `i` is `10 + i` px wide, which identifies it.
String _tall(List<String> images, {bool declared = true}) => [
  for (final (i, image) in images.indexed)
    declared
        ? '<div><img src="$image" width="${10 + i}" height="300" '
              'style="display:block"></div>'
        : '<div><img src="$image" style="display:block"></div>',
].join();

/// The images built now (laid out or not), by index.
Map<int, RawImage> _built(WidgetTester tester) => {
  for (final element in find.byType(RawImage, skipOffstage: false).evaluate())
    ((element.renderObject! as RenderBox).size.width.round() - 10):
        element.widget as RawImage,
};

/// The indexes of the built images that show a decoded bitmap.
List<int> _decoded(WidgetTester tester) => [
  for (final MapEntry(key: index, value: image) in _built(
    tester,
  ).entries.toList()..sort((a, b) => a.key - b.key))
    if (image.image != null) index,
];

Future<ScrollController> _pumpSliver(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
  double cacheExtent = 6000,
  HtmlSliverKeepAlive keepAlive = HtmlSliverKeepAlive.none,
}) async {
  tester.view.physicalSize = const Size(400, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ScrollController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: CustomScrollView(
          controller: controller,
          scrollCacheExtent: rendering.ScrollCacheExtent.pixels(cacheExtent),
          slivers: [
            SliverHtmlEmail(html: html, config: config, keepAlive: keepAlive),
          ],
        ),
      ),
    ),
  );
  return controller;
}

void main() {
  late List<String> images;
  setUpAll(() async {
    images = [for (var i = 0; i < 30; i++) await _png(10 + i, 300)];
  });
  setUp(() {
    _cache
      ..clear()
      ..clearLiveImages();
    HtmlImageSizeMemory.instance.clear();
  });

  testWidgets('chunk images decode near the viewport and release far away, '
      'keeping their boxes', (tester) async {
    final controller = await _pumpSliver(tester, _tall(images));
    expect(SliverHtmlEmail.debugLastPlanChunks, 30);
    await _settle(tester);
    // The cache extent (6000 px) builds images 0..21, but only those
    // starting within decodeDistance (1500 px) of the 600 px viewport
    // decode.
    expect(_built(tester).keys, containsAll([for (var i = 0; i < 21; i++) i]));
    expect(_decoded(tester), [0, 1, 2, 3, 4, 5, 6, 7]);

    controller.jumpTo(3000);
    await _settle(tester);
    // 3000..3600: images 8..17 come within 1500 px (17 starts at 5100);
    // 0..7 are less than releaseDistance (5000 px) away and stay decoded.
    expect(_decoded(tester), [for (var i = 0; i <= 17; i++) i]);

    controller.jumpTo(8400);
    await _settle(tester);
    final built = _built(tester);
    final decoded = _decoded(tester);
    // 8400..9000: images 22..29 decode.
    expect(decoded, containsAll([for (var i = 22; i < 30; i++) i]));
    // Images 8..10 end more than 5000 px above the viewport: still built
    // (in the cache extent), they gave their bitmaps back. Image 11 ends
    // 4800 px above it and keeps its bitmap.
    expect(built.keys, containsAll([8, 9, 10, 11]));
    expect(decoded, isNot(anyOf(contains(8), contains(9), contains(10))));
    expect(decoded, contains(11));
    for (final index in [8, 9, 10]) {
      final element = find
          .byWidget(built[index]!, skipOffstage: false)
          .evaluate()
          .single;
      expect(
        (element.renderObject! as RenderBox).size,
        Size(10.0 + index, 300),
      );
    }
  });

  testWidgets('the eager mode decodes every built image', (tester) async {
    await _pumpSliver(
      tester,
      _tall(images),
      config: const HtmlRenderConfig(
        enableTextSelection: false,
        imageLoading: HtmlImageLoading.eager,
      ),
    );
    await _settle(tester, 80);
    final built = _built(tester).keys.toList()..sort();
    expect(built.length, greaterThan(20));
    expect(_decoded(tester), built);
  });

  testWidgets('deferred and eager decoding lay images out alike, with and '
      'without declared sizes', (tester) async {
    for (final declared in [true, false]) {
      Future<Map<int, Rect>> rects(HtmlImageLoading loading) async {
        _cache
          ..clear()
          ..clearLiveImages();
        HtmlImageSizeMemory.instance.clear();
        await _pumpSliver(
          tester,
          _tall(images, declared: declared),
          config: HtmlRenderConfig(
            enableTextSelection: false,
            imageLoading: loading,
          ),
        );
        await _settle(tester, 60);
        final result = <int, Rect>{};
        for (final element
            in find.byType(RawImage, skipOffstage: false).evaluate()) {
          final box = element.renderObject! as RenderBox;
          if (!box.hasSize) continue;
          result[box.size.width.round() - 10] =
              box.localToGlobal(Offset.zero) & box.size;
        }
        await tester.pumpWidget(const SizedBox());
        return result;
      }

      final deferred = await rects(const HtmlImageLoading());
      final eager = await rects(HtmlImageLoading.eager);
      expect(deferred, isNotEmpty, reason: 'declared: $declared');
      expect(deferred, eager, reason: 'declared: $declared');
    }
  });

  testWidgets('memory pressure releases the chunk images off screen', (
    tester,
  ) async {
    await _pumpSliver(tester, _tall(images));
    await _settle(tester);
    expect(_decoded(tester), [0, 1, 2, 3, 4, 5, 6, 7]);
    tester.binding.handleMemoryPressure();
    await _settle(tester, 10);
    // Visible: 0 and 1 (0..600) and 2, whose top edge touches the
    // viewport.
    expect(_decoded(tester), [0, 1, 2]);
  });

  testWidgets('a message built in one piece defers decoding too', (
    tester,
  ) async {
    await _pumpSliver(
      tester,
      _tall(images),
      config: const HtmlRenderConfig(
        enableTextSelection: false,
        overflow: HtmlOverflowStrategy.fitToWidth,
      ),
    );
    await _settle(tester);
    expect(SliverHtmlEmail.debugLastPlanChunks, 1);
    expect(_decoded(tester), [0, 1, 2, 3, 4, 5, 6, 7]);
  });

  testWidgets('kept-alive chunk images far away release their bitmaps', (
    tester,
  ) async {
    final controller = await _pumpSliver(
      tester,
      _tall(images),
      cacheExtent: 0,
      keepAlive: HtmlSliverKeepAlive.visited,
    );
    await _settle(tester);
    // Without a cache extent only the visible chunks are built.
    expect(_decoded(tester), containsAll([0, 1]));

    controller.jumpTo(8400);
    await _settle(tester);
    // Images 0 and 1 were shown and are kept alive (painted nowhere); they
    // are more than releaseDistance away and gave their bitmaps back.
    final built = _built(tester);
    expect(built.keys, containsAll([0, 1]));
    expect(_decoded(tester), isNot(anyOf(contains(0), contains(1))));
    expect(_decoded(tester), containsAll([28, 29]));
  });
}

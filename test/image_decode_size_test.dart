import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/html_image_providers.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF22AA66),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

ImageCache get _cache => PaintingBinding.instance.imageCache;

Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 200 && _cache.pendingImageCount > 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pump();
}

Future<ui.Image> _decoded(
  WidgetTester tester,
  String html, {
  double pixelRatio = 1,
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) async {
  tester.view.devicePixelRatio = pixelRatio;
  tester.view.physicalSize = Size(400 * pixelRatio, 800 * pixelRatio);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: HtmlEmailView(html: html, config: config),
        ),
      ),
    ),
  );
  await _settleImages(tester);
  return tester.widget<RawImage>(find.byType(RawImage)).image!;
}

void main() {
  late String wide;
  setUpAll(() async {
    wide = await _pngDataUri(1600, 100);
  });
  setUp(() {
    _cache.clear();
    _cache.clearLiveImages();
  });

  group('decode target size', () {
    ui.TargetImageSize target(
      int width,
      int height, {
      int? targetWidth,
      int maxDimension = 8192,
      int maxPixels = 16 * 1024 * 1024,
    }) => htmlDecodeTargetSize(
      width,
      height,
      targetWidth: targetWidth,
      maxDimension: maxDimension,
      maxPixels: maxPixels,
    );

    test('a tall email slice keeps its full horizontal resolution', () {
      // A 4096 px square bound decoded this at 614x4096.
      final full = target(1200, 8000);
      expect(full.width, isNull);
      expect(full.height, isNull);
      final laidOut = target(1200, 8000, targetWidth: 1152);
      expect((laidOut.width, laidOut.height), (1152, 7680));
    });

    test('shrinks to the layout width and never upscales', () {
      final photo = target(4000, 3000, targetWidth: 1280);
      expect((photo.width, photo.height), (1280, 960));
      final small = target(100, 50, targetWidth: 512);
      expect(small.width, isNull);
    });

    test('bounds the decoded area and the longest side', () {
      final huge = target(10000, 10000);
      expect(huge.width, huge.height);
      expect(huge.width! * huge.height!, lessThanOrEqualTo(16 * 1024 * 1024));
      final strip = target(20000, 100);
      expect((strip.width, strip.height), (8192, 40));
    });

    test('rounds layout widths up to coarse buckets', () {
      expect(htmlDecodeWidthBucket(1), 128);
      expect(htmlDecodeWidthBucket(128), 128);
      expect(htmlDecodeWidthBucket(129), 256);
      expect(htmlDecodeWidthBucket(600), 640);
    });
  });

  group('images decode at their layout size', () {
    testWidgets('a wide bitmap shown 200 px wide decodes 256 px wide', (
      tester,
    ) async {
      final image = await _decoded(
        tester,
        '<img src="$wide" width="200">',
        // Keeps the Image widget, whose provider is inspected below.
        config: const HtmlRenderConfig(
          enableTextSelection: false,
          pauseOffscreenImageAnimations: false,
        ),
      );
      expect((image.width, image.height), (256, 16));
      final provider =
          tester.widget<Image>(find.byType(Image)).image as HtmlBoundedImage;
      expect(provider.targetWidth, 256);
      // Layout still uses the declared size.
      expect(tester.getSize(find.byType(Image)), const Size(200, 12.5));
    });

    testWidgets('the device pixel ratio scales the decode width', (
      tester,
    ) async {
      final image = await _decoded(
        tester,
        '<img src="$wide" width="200">',
        pixelRatio: 3,
      );
      expect(image.width, 640);
    });

    testWidgets('pinch zoom keeps the bitmap sharp up to its limit', (
      tester,
    ) async {
      final image = await _decoded(
        tester,
        '<img src="$wide" width="200">',
        config: const HtmlRenderConfig(
          zoom: HtmlZoomConfig(maxScale: 2),
          enableTextSelection: false,
        ),
      );
      expect(image.width, 512);
    });

    testWidgets('a width-less image decodes at most at the viewport width', (
      tester,
    ) async {
      // The 400 px viewport is below the 640 px email column assumed for
      // images without a width.
      final image = await _decoded(tester, '<img src="$wide">');
      expect(image.width, 640);
    });

    testWidgets('layout sizing can be disabled', (tester) async {
      final image = await _decoded(
        tester,
        '<img src="$wide" width="200">',
        config: const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(decodeAtLayoutSize: false),
          enableTextSelection: false,
        ),
      );
      expect(image.width, 1600);
    });
  });
}

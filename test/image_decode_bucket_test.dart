import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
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

Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 200; i++) {
    if (_cache.pendingImageCount == 0 && i > 3) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
  HtmlRenderConfig config = const HtmlRenderConfig(
    enableTextSelection: false,
    pauseOffscreenImageAnimations: false,
  ),
}) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: HtmlEmailView(html: html, config: config),
        ),
      ),
    ),
  ),
);

/// Never completes: an image that stays pending.
class _Pending extends ImageProvider<_Pending> {
  const _Pending();

  @override
  Future<_Pending> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Pending key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
}

class _HintResolver extends HtmlImageResolver {
  _HintResolver(this.provider, this.hint);

  final ImageProvider provider;
  final Size hint;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(provider, intrinsicSize: hint);
}

HtmlBoundedImage _provider(WidgetTester tester) =>
    tester.widget<Image>(find.byType(Image)).image as HtmlBoundedImage;

void main() {
  late String wide; // 2000x10
  late String photo; // 40x20
  setUpAll(() async {
    wide = await _pngDataUri(2000, 10, 0xFF2266AA);
    photo = await _pngDataUri(40, 20, 0xFFAA6622);
  });
  setUp(() {
    _cache
      ..clear()
      ..clearLiveImages();
    HtmlImageSizeMemory.instance.clear();
  });

  testWidgets('a width change inside one @media interval keeps the message', (
    tester,
  ) async {
    // Before, any image made the build depend on the exact width (for its
    // decode size), so every resize built the message again.
    await _pump(
      tester,
      '<p>Text</p><img src="$photo" style="width:50%"><img src="$photo">',
    );
    await _settleImages(tester);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pump(
      tester,
      '<p>Text</p><img src="$photo" style="width:50%"><img src="$photo">',
      width: 360,
    );
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    // Chrome: the 50% image is half of the new width.
    expect(tester.getSize(find.byType(Image).first).width, 180);
  });

  testWidgets('the decode upgrades when laid out wider and never shrinks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const config = HtmlRenderConfig(
      enableTextSelection: false,
      pauseOffscreenImageAnimations: false,
      overflow: HtmlOverflowStrategy.horizontalScroll,
    );
    // An unsized 2000 px image in a table that does not shrink it: wider
    // than the 640 px the decode is first sized for.
    final html =
        '<table style="width:2000px"><tr><td style="padding:0">'
        '<img src="$wide" style="display:block"></td></tr></table>';
    await _pump(tester, html, config: config);
    expect(_provider(tester).targetWidth, 640);
    await _settleImages(tester);
    await tester.pump();
    await _settleImages(tester);
    expect(_provider(tester).targetWidth, 2048);
    final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect(image.width, 2000);
    // The laid-out size is the intrinsic one, whatever the decode size.
    expect(tester.getSize(find.byType(RawImage)), const Size(2000, 10));

    // Laid out narrower again: the decode keeps its size while mounted.
    await _pump(
      tester,
      html,
      config: config.copyWith(linkColor: const Color(0xFF000001)),
    );
    await _settleImages(tester);
    expect(_provider(tester).targetWidth, greaterThanOrEqualTo(640));
  });

  testWidgets('a decode narrower than the image keeps its CSS size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A 2000 px image decoded for a 400 px wide view lays out at its
    // natural 2000 px in a 2000 px table, not at the decoded width.
    await _pump(
      tester,
      '<div style="width:2000px"><img src="$wide" style="display:block">'
      '</div>',
      config: const HtmlRenderConfig(
        enableTextSelection: false,
        pauseOffscreenImageAnimations: false,
        overflow: HtmlOverflowStrategy.horizontalScroll,
        imageLoading: HtmlImageLoading.eager,
      ),
    );
    await _settleImages(tester);
    expect(tester.getSize(find.byType(RawImage)).width, 2000);
  });

  group('size hints', () {
    testWidgets('a hint shapes the pending box', (tester) async {
      await _pump(
        tester,
        '<img src="cid:a">',
        config: HtmlRenderConfig(
          imageResolver: _HintResolver(const _Pending(), const Size(200, 100)),
          enableTextSelection: false,
          pauseOffscreenImageAnimations: false,
        ),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(RawImage)), const Size(200, 100));
    });

    testWidgets('a wrong hint is replaced by the decoded size', (tester) async {
      final provider = await tester.runAsync(
        () async => HtmlBoundedImage(
          MemoryImage(base64Decode(photo.substring(photo.indexOf(',') + 1))),
          maxDimension: 4096,
          maxPixels: 1 << 24,
        ),
      );
      await _pump(
        tester,
        '<img src="cid:a">',
        config: HtmlRenderConfig(
          imageResolver: _HintResolver(provider!, const Size(100, 100)),
          enableTextSelection: false,
          pauseOffscreenImageAnimations: false,
        ),
      );
      expect(tester.getSize(find.byType(RawImage)), const Size(100, 100));
      await _settleImages(tester);
      expect(tester.getSize(find.byType(RawImage)), const Size(40, 20));
    });

    testWidgets('reopening after imageCache.clear() keeps the layout', (
      tester,
    ) async {
      final html = '<img src="$photo"><p style="margin:0">After</p>';
      await _pump(tester, html);
      await _settleImages(tester);
      final after = tester.getTopLeft(find.text('After'));
      expect(tester.getSize(find.byType(RawImage)), const Size(40, 20));

      await tester.pumpWidget(const SizedBox());
      _cache
        ..clear()
        ..clearLiveImages();
      await _pump(tester, html);
      // Before the image decodes again, it already has its box.
      expect(_cache.pendingImageCount + _cache.liveImageCount, greaterThan(0));
      expect(tester.getSize(find.byType(RawImage)), const Size(40, 20));
      expect(tester.getTopLeft(find.text('After')), after);
      final raw = tester.widget<RawImage>(find.byType(RawImage));
      expect(raw.image, isNull);
    });
  });
}

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('capture waits for a background image in an unreached chunk', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    final resolver = _BackgroundResolver();
    final errors = <Object>[];
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    final html =
        '${'<p>Before the image</p>' * 24}'
        '<div style="height:24px;background:url(cid:capture-art);'
        'background-repeat:repeat">Artwork</div>';
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 220,
            height: 100,
            child: CustomScrollView(
              controller: scroll,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                SliverHtmlEmail(
                  html: html,
                  controller: controller,
                  config: HtmlRenderConfig(
                    imageResolver: resolver,
                    onError: (error, _) => errors.add(error),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final builds = SliverHtmlEmail.debugChunkBuildCount;
    final hasRedPixel = await tester.runAsync(() async {
      final provider = resolver.provider = _GatedBackground();
      final capture = controller.captureImages(
        pixelRatio: 1,
        maxTileHeight: 96,
      );
      final decoding = await Future.any([
        provider.started.future.then((_) => true),
        capture.then((_) => false),
      ]).timeout(const Duration(seconds: 8), onTimeout: () => false);
      expect(
        decoding,
        isTrue,
        reason:
            'capture errors $errors, provider started ${provider.started.isCompleted}',
      );

      final picture = ui.PictureRecorder();
      Canvas(picture).drawColor(const Color(0xffec1837), BlendMode.src);
      final art = picture.endRecording();
      try {
        provider.frame.complete(ImageInfo(image: await art.toImage(16, 16)));
      } finally {
        art.dispose();
      }
      final tiles = await capture;
      try {
        for (final tile in tiles) {
          final pixels = (await tile.toByteData())!;
          for (var y = 0; y < tile.height; y++) {
            final offset = (y * tile.width + 5) * 4;
            if (pixels.getUint32(offset) == 0xec1837ff) return true;
          }
        }
        return false;
      } finally {
        for (final tile in tiles) {
          tile.dispose();
        }
      }
    });
    expect(hasRedPixel, isTrue);
    expect(scroll.offset, 0);
    expect(SliverHtmlEmail.debugChunkBuildCount, builds);
  });

  testWidgets('captures uncached chunks in tiles without moving the viewport', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    final html = List.generate(40, (i) => '<p>Capture $i</p>').join();
    final errors = <Object>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 120,
            child: CustomScrollView(
              controller: scroll,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              slivers: [
                SliverHtmlEmail(
                  html: html,
                  controller: controller,
                  config: HtmlRenderConfig(
                    onError: (error, stack) => errors.add(
                      '$error\n${stack.toString().split('\n').take(12).join('\n')}',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final builds = SliverHtmlEmail.debugChunkBuildCount;
    final images = (await tester.runAsync(
      () => controller.captureImages(pixelRatio: 1, maxTileHeight: 100),
    ))!;
    addTearDown(() {
      for (final image in images) {
        image.dispose();
      }
    });
    expect(errors, isEmpty);
    expect(images.length, greaterThan(5));
    expect(images.every((image) => image.width == 400), isTrue);
    expect(images.every((image) => image.height <= 100), isTrue);
    expect(scroll.offset, 0);
    expect(SliverHtmlEmail.debugChunkBuildCount, builds);
    expect(SliverHtmlEmail.debugMaxCaptureChunks, lessThan(10));
  });
}

class _BackgroundResolver extends HtmlImageResolver {
  _GatedBackground? provider;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    final image = provider;
    return src == 'cid:capture-art' && image != null
        ? HtmlImageResolution.image(image)
        : const HtmlImageResolution.unavailable();
  }
}

class _GatedBackground extends ImageProvider<_GatedBackground> {
  final started = Completer<void>();
  final frame = Completer<ImageInfo>();

  @override
  Future<_GatedBackground> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _GatedBackground key,
    ImageDecoderCallback decode,
  ) {
    if (!started.isCompleted) started.complete();
    return OneFrameImageStreamCompleter(frame.future);
  }
}

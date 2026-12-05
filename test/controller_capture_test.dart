import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// HtmlEmailController.captureImages: the message's painting at zoom scale
// 1, without the find highlights, in tiles under a texture height limit.

const _html =
    '<div style="height:100px;background:#ff0000">red</div>'
    '<div style="height:150px;background:#0000ff">blue</div>'
    '<p style="margin:0;height:50px">find me</p>';

Widget _host(
  HtmlEmailController controller, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  String html = _html,
  bool sliver = false,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        child: sliver
            ? CustomScrollView(
                slivers: [
                  SliverHtmlEmail(
                    html: html,
                    config: config,
                    controller: controller,
                  ),
                ],
              )
            : SingleChildScrollView(
                child: HtmlEmailView(
                  html: html,
                  config: config,
                  controller: controller,
                ),
              ),
      ),
    ),
  ),
);

/// The RGBA bytes of [image].
Future<Uint8List> _rgba(ui.Image image) async =>
    (await image.toByteData())!.buffer.asUint8List();

/// The colour of the pixel at ([x], [y]) of an image [width] pixels wide.
Color _pixel(Uint8List rgba, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
}

void main() {
  testWidgets('captures the message in tiles under the height limit', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller));
    await tester.pump();
    final size = controller.contentSize.value;
    expect(size, const Size(200, 300));

    final images = (await tester.runAsync(
      () => controller.captureImages(pixelRatio: 2, maxTileHeight: 256),
    ))!;
    addTearDown(() {
      for (final image in images) {
        image.dispose();
      }
    });
    // 300 logical px at 2x are 600 physical px: tiles of 128 logical
    // (256 physical) px, the last one 44 px.
    expect(images, hasLength(3));
    expect([for (final image in images) image.width], [400, 400, 400]);
    expect([for (final image in images) image.height], [256, 256, 88]);

    final first = (await tester.runAsync(() => _rgba(images[0])))!;
    final second = (await tester.runAsync(() => _rgba(images[1])))!;
    // The red box fills the first 100 logical px, the blue one the next 150.
    expect(_pixel(first, 400, 390, 10), const Color(0xFFFF0000));
    expect(_pixel(second, 400, 390, 100), const Color(0xFF0000FF));
  });

  testWidgets('without the find highlights and at zoom scale 1', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final controller = HtmlEmailController(zoom: zoom);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(controller, config: const HtmlRenderConfig(zoom: HtmlZoomConfig())),
    );
    await tester.pump();

    Future<Uint8List> capture() async {
      final images = (await tester.runAsync(
        () => controller.captureImages(pixelRatio: 1),
      ))!;
      expect(images, hasLength(1));
      final image = images.single;
      expect(image.width, 200);
      expect(image.height, 300);
      final bytes = (await tester.runAsync(() => _rgba(image)))!;
      image.dispose();
      return bytes;
    }

    final plain = await capture();
    final result = await controller.find('find me');
    await tester.pump();
    expect(result.matchCount, 1);
    expect(controller.debugHighlightRects.current, isNotEmpty);
    zoom.zoomTo(2);
    await tester.pumpAndSettle();
    expect(zoom.scale, 2);
    // Neither the highlight nor the zoom reaches the capture.
    expect(await capture(), plain);
  });

  testWidgets('waits for a message that has not been painted yet', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    // Built and laid out, not painted.
    await tester.pumpWidget(_host(controller), phase: EnginePhase.layout);
    final pending = controller.captureImages(pixelRatio: 1);
    await tester.pump();
    final images = (await tester.runAsync(() => pending))!;
    expect(images, hasLength(1));
    expect(images.single.height, 300);
    images.single.dispose();
  });

  testWidgets('a detached controller captures nothing', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    expect(await controller.captureImages(), isEmpty);
  });

  for (final sliver in [false, true]) {
    final host = sliver ? 'sliver' : 'box';
    testWidgets('$host streams tiles with one borrowed image at a time', (
      tester,
    ) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller, sliver: sliver));
      await tester.pump();

      final borrowed = <ui.Image>[];
      final heights = <int>[];
      ui.Image? retained;
      addTearDown(() => retained?.dispose());
      final completed = await tester.runAsync(
        () => controller.captureImageTiles(
          (image) async {
            expect(borrowed.every((tile) => tile.debugDisposed), isTrue);
            retained ??= image.clone();
            borrowed.add(image);
            await Future<void>.delayed(const Duration(milliseconds: 1));
            expect(image.debugDisposed, isFalse);
            expect(image.width, 200);
            heights.add(image.height);
          },
          pixelRatio: 1,
          maxTileHeight: 128,
          maxPixels: 60000,
        ),
      );

      expect(completed, isTrue);
      expect(heights, [128, 128, 44]);
      expect(borrowed.every((tile) => tile.debugDisposed), isTrue);
      expect(retained?.debugDisposed, isFalse);
    });

    testWidgets('$host stops before delivering a tile over the pixel budget', (
      tester,
    ) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller, sliver: sliver));
      await tester.pump();

      final borrowed = <ui.Image>[];
      await tester.runAsync(
        () => expectLater(
          controller.captureImageTiles(
            borrowed.add,
            pixelRatio: 1,
            maxTileHeight: 128,
            maxPixels: 59999,
          ),
          throwsA(isA<HtmlCapturePixelLimitException>()),
        ),
      );
      expect(borrowed, hasLength(2));
      expect(borrowed.every((tile) => tile.debugDisposed), isTrue);
    });

    testWidgets('$host can cancel an active capture and start another', (
      tester,
    ) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller, sliver: sliver));
      await tester.pump();

      final cancellation = HtmlCaptureCancellationToken();
      final borrowed = <ui.Image>[];
      final completed = await tester.runAsync(
        () => controller.captureImageTiles(
          (image) {
            borrowed.add(image);
            cancellation.cancel();
          },
          pixelRatio: 1,
          maxTileHeight: 128,
          cancellationToken: cancellation,
        ),
      );
      expect(completed, isFalse);
      expect(borrowed, hasLength(1));
      expect(borrowed.single.debugDisposed, isTrue);

      expect(
        await tester.runAsync(
          () => controller.captureImageTiles((_) {}, pixelRatio: 1),
        ),
        isTrue,
      );
    });

    testWidgets('$host disposes the borrowed tile on callback failure', (
      tester,
    ) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(controller, sliver: sliver));
      await tester.pump();

      final error = StateError('Tile processing failed');
      ui.Image? borrowed;
      await tester.runAsync(
        () => expectLater(
          controller.captureImageTiles((image) {
            borrowed = image;
            throw error;
          }),
          throwsA(same(error)),
        ),
      );
      expect(borrowed?.debugDisposed, isTrue);
    });
  }

  testWidgets('capture cancellation can finish before the first paint', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller), phase: EnginePhase.layout);
    final cancellation = HtmlCaptureCancellationToken();
    final completed = controller.captureImageTiles(
      (_) => fail('Cancelled capture produced an image'),
      cancellationToken: cancellation,
    );
    cancellation.cancel();
    expect(await completed, isFalse);
  });

  testWidgets('replacing the message cancels its pending capture', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller), phase: EnginePhase.layout);
    final completed = controller.captureImageTiles(
      (_) => fail('Capture of the previous message produced an image'),
    );
    await tester.pumpWidget(_host(controller, html: '<p>New message</p>'));
    expect(await completed, isFalse);
  });

  testWidgets('changing the image policy stops an in-progress sliver capture', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        controller,
        sliver: true,
        config: const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(allowRemoteImages: true),
        ),
      ),
    );
    await tester.pump();
    late Completer<void> processed;
    late Future<bool> capture;
    var tiles = 0;
    await tester.runAsync(() async {
      final started = Completer<void>();
      processed = Completer<void>();
      capture = controller.captureImageTiles(
        (_) async {
          tiles++;
          started.complete();
          await processed.future;
        },
        pixelRatio: 1,
        maxTileHeight: 128,
      );
      await started.future;
    });

    await tester.pumpWidget(_host(controller, sliver: true));
    expect(
      await tester.runAsync(() {
        processed.complete();
        return capture;
      }),
      isFalse,
    );
    expect(tiles, 1);
  });

  testWidgets('capture budget counts the rounded physical tile areas', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller));
    await tester.pump();

    final heights = <int>[];
    await tester.runAsync(
      () => expectLater(
        controller.captureImageTiles(
          (tile) => heights.add(tile.height),
          pixelRatio: 1.25,
          maxTileHeight: 128,
          maxPixels: 93999,
        ),
        throwsA(isA<HtmlCapturePixelLimitException>()),
      ),
    );
    // Two rounded-up 128 pixel tiles and a final 120 pixel tile, each 250
    // pixels wide, require 94,000 pixels. The last tile is not allocated.
    expect(heights, [128, 128]);
  });
}

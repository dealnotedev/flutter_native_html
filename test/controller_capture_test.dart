import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        child: SingleChildScrollView(
          child: HtmlEmailView(
            html: _html,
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
}

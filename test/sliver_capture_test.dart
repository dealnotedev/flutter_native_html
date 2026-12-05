import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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

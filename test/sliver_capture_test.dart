import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final ratio in [1.0, 2.0]) {
    for (final (leftMargin, uniform, description) in [
      (1.0, false, 'integer side borders'),
      (1.0, true, 'uniform border'),
      (1.25, true, 'fractional uniform border'),
    ]) {
      testWidgets(
        'capture tiles match the view at ${ratio.toInt()}x with $description',
        (tester) async {
          final topAndBottom = uniform
              ? 'border-top:3px solid #2a4772;border-bottom:3px solid #2a4772;'
              : '';
          final html =
              '<body style="margin:0;background:#f5d592">'
              '<p style="margin:0;padding-bottom:29px;line-height:20px">Lead</p>'
              '<div style="border-left:3px solid #2a4772;'
              'border-right:3px solid #2a4772;$topAndBottom'
              'margin-left:${leftMargin}px;padding:0 5px;background:#f79673">'
              '<p style="margin:0;padding-bottom:28px;line-height:20px">Inside one</p>'
              '<p style="margin:0;padding-bottom:41px;line-height:20px;background:#a0cf88">'
              'Inside two</p></div></body>';
          final box = HtmlEmailController();
          final sliver = HtmlEmailController();
          final scroll = ScrollController();
          addTearDown(box.dispose);
          addTearDown(sliver.dispose);
          addTearDown(scroll.dispose);

          await _pumpCaptureComparison(
            tester,
            SingleChildScrollView(
              child: HtmlEmailView(html: html, controller: box),
            ),
          );
          final reference = await _captureTiles(tester, box, ratio);
          final widths = [for (final tile in reference) tile.width];
          final heights = [for (final tile in reference) tile.height];
          expect(widths, List.filled(3, (192 * ratio).round()));
          expect(heights, [
            for (final height in [64, 64, uniform ? 36 : 30])
              (height * ratio).round(),
          ]);

          await _pumpCaptureComparison(
            tester,
            CustomScrollView(
              controller: scroll,
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
              slivers: [SliverHtmlEmail(html: html, controller: sliver)],
            ),
          );
          expect(SliverHtmlEmail.debugLastPlanChunks, 3);
          expect(find.text('Inside two', findRichText: true), findsNothing);
          final builds = SliverHtmlEmail.debugChunkBuildCount;
          final tiles = await _captureTiles(tester, sliver, ratio);
          final fractional = leftMargin != leftMargin.floorToDouble();
          _expectTileParity(
            reference,
            tiles,
            // A single fractional column plus a few pixels at each corner.
            allowedBorderPixels: uniform
                ? ((fractional ? 135 : 14) * ratio).ceil()
                : 0,
            isAntialiasedBorder: uniform
                ? (x, y, width) {
                    // The uniform rectangle and the cut frame use different
                    // Flutter border painters at their corners.
                    final insideFrame = y >= 49 * ratio && y < 164 * ratio;
                    final leftEdge = x == (leftMargin * ratio).floor();
                    final outerCornerRow = y < 52 * ratio || y >= 161 * ratio;
                    final outerCornerColumn =
                        x < ((leftMargin + 3) * ratio).ceil() ||
                        x >= width - (3 * ratio).ceil();
                    return insideFrame &&
                        (fractional && leftEdge ||
                            outerCornerRow && outerCornerColumn);
                  }
                : null,
          );
          expect(scroll.offset, 0);
          expect(SliverHtmlEmail.debugChunkBuildCount, builds);
        },
      );
    }
  }

  testWidgets('capture keeps quoted content collapsed in both views', (
    tester,
  ) async {
    const html =
        '<body style="margin:0;background:#fff">'
        '<p style="margin:0;line-height:20px">Reply<wbr> text</p>'
        '<div class="gmail_quote" style="background:#e90083">'
        '<div class="gmail_attr">On Monday, Pat wrote:</div>'
        '<blockquote>Hidden reply</blockquote></div>'
        '<p style="margin:0;line-height:20px">Later text</p></body>';
    const config = HtmlRenderConfig(
      quotedText: HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all),
    );
    final box = HtmlEmailController();
    final sliver = HtmlEmailController();
    addTearDown(box.dispose);
    addTearDown(sliver.dispose);

    await _pumpCaptureComparison(
      tester,
      SingleChildScrollView(
        child: HtmlEmailView(html: html, config: config, controller: box),
      ),
    );
    expect(box.quotedText.hasCollapsedSections, isTrue);
    final reference = await _captureTiles(tester, box, 1);

    await _pumpCaptureComparison(
      tester,
      CustomScrollView(
        scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
        slivers: [
          SliverHtmlEmail(html: html, config: config, controller: sliver),
        ],
      ),
    );
    expect(SliverHtmlEmail.debugLastPlanChunks, 3);
    expect(sliver.quotedText.hasCollapsedSections, isTrue);
    expect(find.text('Hidden reply', findRichText: true), findsNothing);
    _expectTileParity(reference, await _captureTiles(tester, sliver, 1));
    expect(sliver.quotedText.hasCollapsedSections, isTrue);
  });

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
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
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
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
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

Future<void> _pumpCaptureComparison(
  WidgetTester tester,
  Widget scrollable,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 192, height: 72, child: scrollable),
        ),
      ),
    ),
  );
  await tester.pump();
}

typedef _CaptureTile = ({int width, int height, ByteData rgba});

Future<List<_CaptureTile>> _captureTiles(
  WidgetTester tester,
  HtmlEmailController controller,
  double ratio,
) async => (await tester.runAsync(() async {
  final images = await controller.captureImages(
    pixelRatio: ratio,
    maxTileHeight: 64 * ratio,
  );
  try {
    return [
      for (final image in images)
        (
          width: image.width,
          height: image.height,
          rgba: (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!,
        ),
    ];
  } finally {
    for (final image in images) {
      image.dispose();
    }
  }
}))!;

void _expectTileParity(
  List<_CaptureTile> reference,
  List<_CaptureTile> tiles, {
  int allowedBorderPixels = 0,
  bool Function(int x, int y, int width)? isAntialiasedBorder,
}) {
  expect(
    tiles.map((tile) => (tile.width, tile.height)),
    reference.map((tile) => (tile.width, tile.height)),
  );
  var relaxedPixels = 0;
  var tileTop = 0;
  final differences = <String>[];
  for (var tileIndex = 0; tileIndex < tiles.length; tileIndex++) {
    final expected = reference[tileIndex];
    final actual = tiles[tileIndex];
    var maximumDelta = 0;
    var differentPixels = 0;
    (int, int)? firstDifference;
    var region = Rect.zero;
    for (var y = 0; y < expected.height; y++) {
      for (var x = 0; x < expected.width; x++) {
        final index = (y * expected.width + x) * 4;
        var pixelDelta = 0;
        for (var channel = 0; channel < 4; channel++) {
          final offset = index + channel;
          final delta =
              (expected.rgba.getUint8(offset) - actual.rgba.getUint8(offset))
                  .abs();
          if (delta > pixelDelta) pixelDelta = delta;
        }
        if (pixelDelta <= 2) continue;
        if (pixelDelta <= 52 &&
            isAntialiasedBorder?.call(x, tileTop + y, expected.width) == true) {
          relaxedPixels++;
        } else {
          if (pixelDelta > maximumDelta) maximumDelta = pixelDelta;
          firstDifference ??= (x, y);
          final point = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          region = differentPixels == 0 ? point : region.expandToInclude(point);
          differentPixels++;
        }
      }
    }
    if (maximumDelta > 2) {
      differences.add(
        'Tile $tileIndex has $differentPixels differing pixels with maximum '
        'channel delta $maximumDelta. First $firstDifference, bounds $region.',
      );
    }
    tileTop += expected.height;
  }
  expect(differences, isEmpty);
  expect(relaxedPixels, lessThanOrEqualTo(allowedBorderPixels));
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

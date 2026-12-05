import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

// "Show images" without rebuilding the message: blocked remote images are
// switched in place to what a build with the consenting resolver shows.

const _images =
    '<p>Inline <img src="https://example.com/inline.png" alt="inline" '
    'width="40" height="20"> text</p>'
    '<img src="https://example.com/block.png" style="display:block" '
    'alt="block" width="120" height="60">'
    '<p><a href="https://example.com/x"><img '
    'src="https://example.com/linked.png" alt="linked"></a></p>'
    '<table><tr><td><img src="https://example.com/cell.png" alt="cell" '
    'width="80"></td><td>beside</td></tr></table>'
    '<p>after</p>';

Widget _host(
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlEmailController? controller,
  double width = 400,
  ScrollController? scroll,
}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: 600,
        child: ListView(
          controller: scroll,
          children: [
            HtmlEmailView(html: html, config: config, controller: controller),
          ],
        ),
      ),
    ),
  ),
);

/// The global rects of the view's paragraphs and images, in tree order.
List<Rect> _geometry(WidgetTester tester) {
  final rects = <Rect>[];
  void visit(RenderObject node) {
    if ((node is RenderParagraph || node is RenderImage) &&
        node is RenderBox &&
        node.hasSize) {
      rects.add(
        MatrixUtils.transformRect(
          node.getTransformTo(null),
          Offset.zero & node.size,
        ),
      );
    }
    node.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(HtmlEmailView)));
  rects.add(tester.getRect(find.byType(HtmlEmailView)));
  return rects;
}

void main() {
  late HtmlEmailController controller;

  setUpAll(FakeImages.init);
  setUp(() {
    controller = HtmlEmailController();
    CountingImageProvider.reset();
    // Every test loads its images anew.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });
  tearDown(() => controller.dispose());

  for (final mode in [
    HtmlBlockedImagePlaceholder.declaredBox,
    HtmlBlockedImagePlaceholder.compact,
  ]) {
    testWidgets('images replace the ${mode.name} placeholders in place', (
      tester,
    ) async {
      final config = HtmlRenderConfig(
        imageResolver: const FakeRemoteResolver(),
        blockedImagePlaceholder: mode,
      );
      await tester.pumpWidget(_host(_images, config: config));
      await tester.pumpWidget(
        _host(_images, config: config, controller: controller),
      );
      await tester.pump();
      expect(CountingImageProvider.totalLoads, 0);
      expect(controller.remoteImagesLoaded, isFalse);
      final builds = HtmlEmailView.debugDocumentBuildCount;
      var notified = 0;
      controller.addListener(() => notified++);

      expect(controller.loadRemoteImages(), isTrue);
      expect(notified, 1);
      expect(controller.remoteImagesLoaded, isTrue);
      await tester.pump();
      await tester.pump();
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      expect(CountingImageProvider.totalLoads, 4);
      final inPlace = _geometry(tester);

      // The same as a view built with the consenting resolver.
      await tester.pumpWidget(
        _host(
          _images,
          config: config.copyWith(
            imageResolver: const FakeRemoteResolver(allowed: true),
          ),
        ),
      );
      await tester.pump();
      expect(inPlace, _geometry(tester));
      expect(controller.loadRemoteImages(), isFalse);
    });
  }

  testWidgets('a host placeholder is replaced too', (tester) async {
    final config = HtmlRenderConfig(
      imageResolver: const FakeRemoteResolver(),
      blockedImageInfoBuilder: (context, info) =>
          const ColoredBox(color: Color(0xFFFF0000)),
    );
    await tester.pumpWidget(
      _host(_images, config: config, controller: controller),
    );
    await tester.pump();
    expect(find.byType(ColoredBox), findsWidgets);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    controller.loadRemoteImages();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0xFFFF0000),
      ),
      findsNothing,
    );
    expect(find.byType(RawImage), findsNWidgets(4));
  });

  testWidgets('hidden placeholders are shown after one rebuild', (
    tester,
  ) async {
    final config = HtmlRenderConfig(
      imageResolver: const FakeRemoteResolver(),
      blockedImagePlaceholder: HtmlBlockedImagePlaceholder.hidden,
    );
    await tester.pumpWidget(
      _host(_images, config: config, controller: controller),
    );
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    controller.loadRemoteImages();
    await tester.pump();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
    final shown = _geometry(tester);
    await tester.pumpWidget(
      _host(
        _images,
        config: config.copyWith(
          imageResolver: const FakeRemoteResolver(allowed: true),
        ),
      ),
    );
    await tester.pump();
    expect(shown, _geometry(tester));
  });

  testWidgets('while blocked, consent slots change no geometry', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _images,
        config: const HtmlRenderConfig(
          imageResolver: FakeRemoteResolver(consent: false),
        ),
      ),
    );
    await tester.pump();
    final without = _geometry(tester);
    await tester.pumpWidget(
      _host(
        _images,
        controller: controller,
        config: const HtmlRenderConfig(imageResolver: FakeRemoteResolver()),
      ),
    );
    await tester.pump();
    expect(_geometry(tester), without);
    // Without a consenting variant nothing can be loaded.
    await tester.pumpWidget(
      _host(
        _images,
        controller: controller,
        config: const HtmlRenderConfig(
          imageResolver: FakeRemoteResolver(consent: false),
        ),
      ),
    );
    expect(controller.loadRemoteImages(), isFalse);
    expect(controller.remoteImagesLoaded, isFalse);
  });

  testWidgets('trackers stay blocked unless included', (tester) async {
    const html =
        '<p>text</p><img src="https://example.com/pixel.gif" width="1" '
        'height="1"><img src="https://example.com/photo.png" width="40" '
        'height="20">';
    const config = HtmlRenderConfig(imageResolver: FakeRemoteResolver());
    await tester.pumpWidget(
      _host(html, config: config, controller: controller),
    );
    await tester.pump();
    controller.loadRemoteImages();
    await tester.pump();
    expect(CountingImageProvider.loads['https://example.com/photo.png'], 1);
    expect(
      CountingImageProvider.loads['https://example.com/pixel.gif'],
      isNull,
    );
    // A theme rebuild keeps the consent and the tracker blocked.
    await tester.pumpWidget(
      _host(
        html,
        config: config.copyWith(brightness: Brightness.dark),
        controller: controller,
      ),
    );
    await tester.pump();
    expect(controller.remoteImagesLoaded, isTrue);
    expect(find.byType(RawImage), findsOneWidget);
    expect(
      CountingImageProvider.loads['https://example.com/pixel.gif'],
      isNull,
    );

    // With the trackers: fetched, never displayed.
    final other = HtmlEmailController();
    addTearDown(other.dispose);
    await tester.pumpWidget(
      _host('$html<p>another</p>', config: config, controller: other),
    );
    await tester.pump();
    other.loadRemoteImages(includeTrackers: true);
    await tester.pump();
    expect(CountingImageProvider.loads['https://example.com/pixel.gif'], 1);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('includeTrackers fetches hidden trackers too', (tester) async {
    const html =
        '<p>text</p><img src="https://example.com/px.png" width="1" '
        'height="1"><img src="https://example.com/hidden.png" width="100" '
        'height="50" style="visibility:hidden">';
    const config = HtmlRenderConfig(imageResolver: FakeRemoteResolver());
    await tester.pumpWidget(
      _host(html, config: config, controller: controller),
    );
    await tester.pump();
    controller.loadRemoteImages(includeTrackers: true);
    await tester.pump();
    await tester.pump();
    expect(CountingImageProvider.loads['https://example.com/px.png'], 1);
    expect(CountingImageProvider.loads['https://example.com/hidden.png'], 1);
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('consent survives a width rebuild, not a new message', (
    tester,
  ) async {
    const html =
        '<style>@media (max-width: 300px) { p { color: red } }</style>'
        '<p><img src="https://example.com/a.png" width="40" height="20"></p>';
    const config = HtmlRenderConfig(imageResolver: FakeRemoteResolver());
    await tester.pumpWidget(
      _host(html, config: config, controller: controller),
    );
    await tester.pump();
    controller.loadRemoteImages();
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await tester.pumpWidget(
      _host(html, config: config, controller: controller, width: 250),
    );
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, greaterThan(builds));
    expect(controller.remoteImagesLoaded, isTrue);
    expect(find.byType(RawImage), findsOneWidget);

    var notified = 0;
    controller.addListener(() => notified++);
    await tester.pumpWidget(
      _host('$html<p>next</p>', config: config, controller: controller),
    );
    await tester.pump();
    expect(controller.remoteImagesLoaded, isFalse);
    expect(find.byType(RawImage), findsNothing);
    // One notification after the frame tells a banner to show again.
    expect(notified, 1);
  });

  testWidgets('zoom, scroll, find and selection are kept', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final html = [
      for (var i = 0; i < 40; i++) '<p>line $i</p>',
      '<p><img src="https://example.com/a.png" width="40" height="20"> '
          'target</p>',
      for (var i = 0; i < 40; i++) '<p>more $i</p>',
    ].join();
    final config = const HtmlRenderConfig(
      imageResolver: FakeRemoteResolver(),
      zoom: HtmlZoomConfig(maxScale: 3),
    );
    await tester.pumpWidget(
      _host(html, config: config, controller: controller, scroll: scroll),
    );
    await tester.pump();
    controller.zoom.zoomTo(2);
    await tester.pump();
    await controller.find('target');
    await tester.pump();
    final offset = scroll.offset;
    final find0 = controller.findResult;
    controller.selectAll();
    await tester.pump();
    final selected = controller.selectedText;
    expect(selected, isNotNull);

    controller.loadRemoteImages();
    await tester.pump();
    await tester.pump();
    expect(controller.zoom.scale, 2);
    expect(scroll.offset, offset);
    expect(controller.findResult, find0);
    expect(controller.selectedText, selected);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('a background is painted in place on a light canvas', (
    tester,
  ) async {
    const html =
        '<div style="background:#eeeeee url(https://example.com/bg.png);'
        'padding:20px">over a background</div>';
    await tester.pumpWidget(
      _host(
        html,
        config: const HtmlRenderConfig(imageResolver: FakeRemoteResolver()),
        controller: controller,
      ),
    );
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    expect(CountingImageProvider.totalLoads, 0);
    controller.loadRemoteImages();
    await tester.pump();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(CountingImageProvider.loads['https://example.com/bg.png'], 1);
    expect(_paintsImage(tester), isTrue);
  });

  testWidgets('a background without a colour is painted in place too', (
    tester,
  ) async {
    for (final (html, url) in [
      (
        '<table><tr><td background="https://example.com/bg1.png" '
            'width="200" height="50">cell text</td></tr></table>',
        'https://example.com/bg1.png',
      ),
      (
        '<div style="background-image:url(https://example.com/bg2.png);'
            'padding:20px">over a background</div>',
        'https://example.com/bg2.png',
      ),
      (
        '<p>a <span style="background-image:url(https://example.com/bg3.png)">'
            'span</span> b</p>',
        'https://example.com/bg3.png',
      ),
    ]) {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          html,
          config: const HtmlRenderConfig(imageResolver: FakeRemoteResolver()),
          controller: controller,
        ),
      );
      await tester.pump();
      final before = _geometry(tester);
      final builds = HtmlEmailView.debugDocumentBuildCount;
      controller.loadRemoteImages();
      await tester.pump();
      await tester.pump();
      expect(HtmlEmailView.debugDocumentBuildCount, builds, reason: html);
      expect(CountingImageProvider.loads[url], 1, reason: html);
      expect(_paintsImage(tester), isTrue, reason: html);
      expect(_geometry(tester), before, reason: html);
    }
  });

  testWidgets('an adapted dark message is rebuilt once', (tester) async {
    // A frame whose blocked pattern the dark presentation adapts like a
    // plain background (its colours depend on whether the image paints).
    const html =
        '<body style="background:#fff">'
        '<table background="https://example.com/bg.png" bgcolor="#ffffff" '
        'width="100%"><tr><td><p style="color:#333333">Frame text</p>'
        '</td></tr></table></body>';
    await tester.pumpWidget(
      _host(
        html,
        config: const HtmlRenderConfig(
          imageResolver: FakeRemoteResolver(),
          colorMode: HtmlEmailColorMode.dark,
        ),
        controller: controller,
      ),
    );
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    controller.loadRemoteImages();
    await tester.pump();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
    expect(CountingImageProvider.loads['https://example.com/bg.png'], 1);
  });
}

/// Whether a box of the view paints an image (a background layer).
bool _paintsImage(WidgetTester tester) {
  final pattern = paints
    ..something(
      (method, arguments) =>
          (method == #drawRect &&
              (arguments[1] as Paint).shader is ui.ImageShader) ||
          method == #drawImageRect ||
          method == #drawImage,
    );
  for (final box in tester.renderObjectList<RenderDecoratedBox>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(DecoratedBox),
    ),
  )) {
    if ((pattern as Matcher).matches(box, <Object?, Object?>{})) return true;
  }
  return false;
}

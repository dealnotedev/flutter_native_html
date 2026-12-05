import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/remote_image_provider.dart';
import 'package:flutter_native_html/src/images/image_size_memory.dart';
import 'package:flutter_native_html/src/images/image_transport.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFCC6633),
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

Future<void> _pump(
  WidgetTester tester,
  String html, {
  // The tests inspect the Image widget, which pausing offscreen animations
  // replaces with a RawImage.
  HtmlRenderConfig config = const HtmlRenderConfig(
    enableTextSelection: false,
    pauseOffscreenImageAnimations: false,
  ),
  bool settle = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) await _settleImages(tester);
}

Finder get _image => find.byType(Image);

Finder _ancestorOfImage(bool Function(Widget widget) test) =>
    find.ancestor(of: _image, matching: find.byWidgetPredicate(test));

/// Serves [images] in order, one per load; null fails that load.
class _ScriptedImages extends HtmlImageResolver {
  _ScriptedImages(this.provider);

  final ImageProvider provider;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(provider);
}

class _ScriptedProvider extends ImageProvider<_ScriptedProvider> {
  _ScriptedProvider(this.images);

  final List<ui.Image?> images;
  int loads = 0;

  @override
  Future<_ScriptedProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _ScriptedProvider key,
    ImageDecoderCallback decode,
  ) {
    final image = images[loads++];
    return OneFrameImageStreamCompleter(
      image == null
          ? Future<ImageInfo>.error(StateError('load $loads failed'))
          : Future.value(ImageInfo(image: image.clone())),
    );
  }
}

void main() {
  late String landscape; // 200x100
  late String square; // 100x100
  late String photo; // 300x200
  // Each test starts without remembered image sizes, so the boxes before
  // decode are the provisional ones.
  setUp(HtmlImageSizeMemory.instance.clear);

  setUpAll(() async {
    landscape = await _pngDataUri(200, 100);
    square = await _pngDataUri(100, 100);
    photo = await _pngDataUri(300, 200);
  });
  setUp(() {
    _cache.clear();
    _cache.clearLiveImages();
  });

  group('CSS auto sizes beat the attributes', () {
    testWidgets('height:auto uses the bitmap ratio once decoded', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$landscape" width="200" height="200" style="height:auto">',
        settle: false,
      );
      // Before decoding, the attributes' ratio holds the space.
      expect(tester.getSize(_image), const Size(200, 200));
      await _settleImages(tester);
      expect(tester.getSize(_image), const Size(200, 100));
    });

    testWidgets('width:auto takes the width from the bitmap ratio', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$landscape" width="50" height="100" style="width:auto">',
      );
      expect(tester.getSize(_image), const Size(200, 100));
    });
  });

  group('the image box', () {
    testWidgets('paints border, background, padding and opacity', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$landscape" width="100" height="50" style="border:3px '
        'solid #ff0000;background-color:#0000ff;padding:2px;opacity:0.5">',
      );
      expect(tester.getSize(_image), const Size(100, 50));
      final decorated = _ancestorOfImage((widget) {
        final decoration = widget is DecoratedBox ? widget.decoration : null;
        return decoration is BoxDecoration &&
            decoration.color == const Color(0xFF0000FF);
      });
      expect(decorated, findsOneWidget);
      final decoration =
          tester.widget<DecoratedBox>(decorated).decoration as BoxDecoration;
      expect((decoration.border! as Border).top.color, const Color(0xFFFF0000));
      expect((decoration.border! as Border).top.width, 3);
      expect(tester.getSize(decorated), const Size(110, 60));
      expect(
        _ancestorOfImage((w) => w is Opacity && w.opacity == 0.5),
        findsOneWidget,
      );
    });

    testWidgets('the border attribute takes the current (link) colour', (
      tester,
    ) async {
      await _pump(
        tester,
        '<a href="https://example.com/"><img src="$square" width="20" '
        'height="20" border="2"></a>',
        config: const HtmlRenderConfig(
          linkColor: Color(0xFF123456),
          enableTextSelection: false,
          pauseOffscreenImageAnimations: false,
        ),
      );
      final decorated = _ancestorOfImage(
        (widget) =>
            widget is DecoratedBox &&
            (widget.decoration as BoxDecoration).border != null,
      );
      final border =
          (tester.widget<DecoratedBox>(decorated).decoration as BoxDecoration)
                  .border!
              as Border;
      expect(border.top.color, const Color(0xFF123456));
      expect(tester.getSize(decorated), const Size(24, 24));
    });

    testWidgets('min-width and min-height enlarge the box', (tester) async {
      await _pump(
        tester,
        '<img src="$landscape" width="50" style="min-width:120px">'
        '<br><img src="$landscape" width="100" height="50" '
        'style="min-height:80px">',
      );
      final sizes = tester
          .widgetList(_image)
          .map((image) => tester.getSize(find.byWidget(image)))
          .toList();
      expect(sizes, [const Size(120, 60), const Size(100, 80)]);
    });

    testWidgets('object-fit defaults to fill, as in CSS', (tester) async {
      await _pump(
        tester,
        '<img src="$landscape" width="100" height="100">'
        '<img src="$landscape" width="100" height="100" '
        'style="object-fit:contain">',
      );
      expect(tester.widgetList<Image>(_image).map((image) => image.fit), [
        BoxFit.fill,
        BoxFit.contain,
      ]);
    });
  });

  group('block images', () {
    testWidgets('margin:0 auto centres a width-less block image', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div><img src="$landscape" style="display:block;margin:0 auto">'
        '</div>',
      );
      expect(tester.getRect(_image), const Rect.fromLTWH(100, 0, 200, 100));
    });

    testWidgets('a single auto margin pushes the image to the other side', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$landscape" width="100" height="50" '
        'style="display:block;margin-left:auto;margin-right:10px">',
      );
      expect(tester.getRect(_image).right, 390);
    });

    testWidgets('CSS text-align does not move a display:block image', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="text-align:center"><img src="$landscape" width="100" '
        'height="50" style="display:block"></div>',
      );
      expect(tester.getRect(_image).left, 0);
    });

    testWidgets('legacy center alignment does move it', (tester) async {
      await _pump(
        tester,
        '<div align="center"><img src="$landscape" width="100" height="50" '
        'style="display:block"></div>'
        '<center><img src="$landscape" width="100" height="50" '
        'style="display:block"></center>',
      );
      for (final image in tester.widgetList(_image)) {
        expect(tester.getRect(find.byWidget(image)).left, 150);
      }
    });
  });

  group('CSS aspect-ratio', () {
    testWidgets('squares a full-width avatar with object-fit:cover', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="width:225px"><img src="$photo" width="300" '
        'height="200" style="width:100%;height:auto;aspect-ratio:1/1;'
        'object-fit:cover"></div>',
      );
      expect(tester.getSize(_image), const Size(225, 225));
      expect(tester.widget<Image>(_image).fit, BoxFit.cover);
    });

    testWidgets('sizes the height from a fixed width', (tester) async {
      await _pump(
        tester,
        '<img src="$photo" style="width:320px;aspect-ratio:16 / 9">',
      );
      expect(tester.getSize(_image), const Size(320, 180));
    });

    testWidgets('an auto ratio only holds space until decoded', (tester) async {
      await _pump(
        tester,
        '<img src="$square" style="width:300px;aspect-ratio:auto 2/1">',
        settle: false,
      );
      expect(tester.getSize(_image), const Size(300, 150));
      await _settleImages(tester);
      expect(tester.getSize(_image), const Size(300, 300));
    });
  });

  group('failed images', () {
    HtmlRenderConfig failing() => HtmlRenderConfig(
      imageResolver: _ScriptedImages(_ScriptedProvider([null])),
      enableTextSelection: false,
    );

    testWidgets('a width-only image without alt collapses', (tester) async {
      await _pump(
        tester,
        '<img src="cid:a" width="300" style="display:block">'
        '<p style="margin:0">After</p>',
        config: failing(),
      );
      await tester.pump();
      expect(tester.getTopLeft(find.text('After')).dy, 0);
    });

    testWidgets('a width-only image shows its alt text', (tester) async {
      await _pump(
        tester,
        '<img src="cid:a" width="300" alt="Spring sale" '
        'style="display:block"><p style="margin:0">After</p>',
        config: failing(),
      );
      await tester.pump();
      final alt = tester.getRect(find.text('Spring sale'));
      expect(tester.getTopLeft(find.text('After')).dy, alt.bottom);
      expect(alt.height, lessThan(40));
    });

    testWidgets('a fully sized image keeps its declared box', (tester) async {
      await _pump(
        tester,
        '<img src="cid:a" width="300" height="100" style="display:block">'
        '<p style="margin:0">After</p>',
        config: failing(),
      );
      await tester.pump();
      expect(tester.getTopLeft(find.text('After')).dy, 100);
    });

    testWidgets('is loaded again when re-requested after a delay', (
      tester,
    ) async {
      final bitmap = await tester.runAsync(
        () => createTestImage(width: 40, height: 20),
      );
      final provider = _ScriptedProvider([null, bitmap]);
      final bounded = HtmlBoundedImage(
        provider,
        maxDimension: 4096,
        maxPixels: 1 << 24,
      );
      Future<void> pump(int i) => _pump(
        tester,
        '<img src="cid:a" alt="Logo">',
        config: HtmlRenderConfig(
          imageResolver: _ScriptedImages(bounded),
          linkColor: Color(0xFF000000 + i),
          enableTextSelection: false,
        ),
        settle: false,
      );
      await pump(0);
      await tester.pump();
      expect(provider.loads, 1);
      expect(find.text('Logo'), findsOneWidget);

      // Rebuilds right after the failure do not hammer the source.
      await pump(1);
      await tester.pump();
      expect(provider.loads, 1);

      await tester.pump(const Duration(seconds: 3));
      await pump(2);
      await tester.pump();
      expect(provider.loads, 2);
      expect(find.text('Logo'), findsNothing);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    });

    testWidgets('evict the bounded cache key, not the wrapped one', (
      tester,
    ) async {
      final provider = HtmlBoundedImage(
        _ScriptedProvider([null]),
        maxDimension: 4096,
        maxPixels: 1 << 24,
      );
      final key = await provider.obtainKey(ImageConfiguration.empty);
      Object? error;
      provider
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener((_, _) {}, onError: (e, _) => error = e),
          );
      expect(_cache.statusForKey(key).pending, isTrue);
      await tester.pump();
      expect(error, isA<StateError>());
      expect(_cache.statusForKey(key).untracked, isTrue);
    });
  });

  group('protocol-relative sources', () {
    const uri = '//cdn.example.com/logo.png';

    test('are blocked, not unavailable, without consent', () {
      final result = const DefaultHtmlImageResolver().resolve(uri, const {});
      expect(result.blockedRemote, isTrue);
    });

    test('load over https once remote images are allowed', () {
      const resolver = DefaultHtmlImageResolver(allowRemoteImages: true);
      final provider =
          resolver.resolve(uri, const {}).provider! as HtmlBoundedImage;
      expect(
        provider.imageProvider,
        remoteImageProvider(
          Uri.parse('https://cdn.example.com/logo.png'),
          original: Uri.parse('https://cdn.example.com/logo.png'),
          transport: HtmlImageTransport.of(HtmlRemoteImagePolicy.allowAll),
          maxBytes: resolver.maxRemoteImageBytes,
        ),
      );
    });

    test('relative sources stay unavailable', () {
      for (final resolver in const [
        DefaultHtmlImageResolver(),
        DefaultHtmlImageResolver(allowRemoteImages: true),
      ]) {
        final result = resolver.resolve('images/logo.png', const {});
        expect(result.hasImage, isFalse);
        expect(result.blockedRemote, isFalse);
      }
    });

    testWidgets('show the blocked placeholder', (tester) async {
      await _pump(
        tester,
        '<img src="$uri" width="80" height="40" alt="Logo">'
        '<img src="images/badge.png" alt="Badge">',
      );
      expect(find.byType(HtmlImagePlaceholder), findsOneWidget);
      expect(find.text('Badge'), findsOneWidget);
    });
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_native_html/src/images/image_size_memory.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

/// A synthetic PNG of the given size.
Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

ImageCache get _cache => PaintingBinding.instance.imageCache;

/// Lets real image work (decoding, sockets) progress between frames.
Future<void> _settle(WidgetTester tester, [bool Function()? done]) async {
  for (var i = 0; i < 200; i++) {
    if (done != null ? done() : _cache.pendingImageCount == 0 && i > 2) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

Future<void> _pump(WidgetTester tester, String html, HtmlRenderConfig config) =>
    tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    );

/// Fails its first [failures] loads, then shows [image].
class _FlakyImage extends ImageProvider<_FlakyImage> {
  _FlakyImage(this.failures, [this.image]);

  final int failures;
  ui.Image? image;
  int loads = 0;

  @override
  Future<_FlakyImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FlakyImage key, ImageDecoderCallback decode) {
    loads++;
    final image = this.image;
    return OneFrameImageStreamCompleter(
      loads <= failures || image == null
          ? Future<ImageInfo>.error(StateError('load $loads failed'))
          : Future.value(ImageInfo(image: image.clone())),
    );
  }
}

class _ProviderResolver extends HtmlImageResolver {
  _ProviderResolver(this.provider);

  final ImageProvider provider;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(provider);
}

void main() {
  late String pngUri;
  setUpAll(() async {
    pngUri = 'data:image/png;base64,${base64Encode(await _png(40, 20))}';
  });
  setUp(() {
    _cache
      ..clear()
      ..clearLiveImages();
    HtmlImageSizeMemory.instance.clear();
  });

  group('long press and secondary click', () {
    testWidgets('an unlinked image reports its rect and provider', (
      tester,
    ) async {
      final pressed = <HtmlImageInfo>[];
      await _pump(
        tester,
        '<p>Before <img src="$pngUri" width="40" height="20" alt="Logo"></p>',
        HtmlRenderConfig(onImageLongPress: pressed.add),
      );
      await _settle(tester);
      final image = find.byType(RawImage);
      await tester.longPress(image);
      expect(pressed, hasLength(1));
      final info = pressed.single;
      expect(info.globalRect, tester.getRect(image));
      expect(info.alt, 'Logo');
      // The provider without the layout's decode width, for a viewer.
      final provider = info.provider! as HtmlBoundedImage;
      expect(provider.targetWidth, isNull);
      expect(info.naturalSize, const Size(40, 20));
      expect(info.link, isNull);
      expect(info.isBlocked, isFalse);
      // The long press did not start a text selection.
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Select all'), findsNothing);
      // The image exposes the long press to assistive technologies.
      final semantics = tester.getSemantics(image);
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.longPress),
        isTrue,
      );
    });

    testWidgets('a linked image reports the link instead of the link', (
      tester,
    ) async {
      final pressed = <HtmlImageInfo>[];
      final linkPresses = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<a href="https://shop.example.com/sale">'
        '<img src="$pngUri" width="40" height="20" alt="www.bank.example">'
        '</a>',
        HtmlRenderConfig(
          onImageLongPress: pressed.add,
          links: HtmlLinkCallbacks(onTap: (_) {}, onLongPress: linkPresses.add),
        ),
      );
      await _settle(tester);
      await tester.longPress(find.byType(RawImage));
      expect(linkPresses, isEmpty);
      final link = pressed.single.link!;
      expect(link.url, 'https://shop.example.com/sale');
      expect(link.text, '');
      expect(pressed.single.linkHref, 'https://shop.example.com/sale');
    });

    testWidgets('the link text and its deception are reported', (tester) async {
      final pressed = <HtmlImageInfo>[];
      await _pump(
        tester,
        '<a href="https://evil.example.net/login">www.bank.example '
        '<img src="$pngUri" width="40" height="20"></a>',
        HtmlRenderConfig(onImageLongPress: pressed.add),
      );
      await _settle(tester);
      await tester.longPress(find.byType(RawImage));
      final link = pressed.single.link!;
      expect(link.text, 'www.bank.example');
      expect(link.isDeceptive, isTrue);
    });

    testWidgets('without onImageLongPress the link long press still works', (
      tester,
    ) async {
      final linkPresses = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<a href="https://shop.example.com/sale">'
        '<img src="$pngUri" width="40" height="20"></a>',
        HtmlRenderConfig(
          links: HtmlLinkCallbacks(onTap: (_) {}, onLongPress: linkPresses.add),
        ),
      );
      await _settle(tester);
      await tester.longPress(find.byType(RawImage));
      expect(linkPresses.single.url, 'https://shop.example.com/sale');
    });

    testWidgets('a secondary click reports the image, also inside a link', (
      tester,
    ) async {
      final clicked = <HtmlImageInfo>[];
      final linkClicks = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<img src="$pngUri" width="40" height="20" alt="A">'
        '<a href="https://shop.example.com/b">'
        '<img src="$pngUri" width="40" height="20" alt="B"></a>',
        HtmlRenderConfig(
          onImageSecondaryTap: clicked.add,
          links: HtmlLinkCallbacks(
            onTap: (_) {},
            onSecondaryTap: linkClicks.add,
          ),
        ),
      );
      await _settle(tester);
      final images = find.byType(RawImage);
      await tester.tap(images.at(0), buttons: kSecondaryButton);
      await tester.tap(images.at(1), buttons: kSecondaryButton);
      expect(clicked.map((i) => i.alt), ['A', 'B']);
      expect(clicked[0].globalRect, tester.getRect(images.at(0)));
      expect(clicked[1].link?.url, 'https://shop.example.com/b');
      expect(linkClicks, isEmpty);
    });

    testWidgets('a blocked placeholder reports its image', (tester) async {
      final pressed = <HtmlImageInfo>[];
      await _pump(
        tester,
        '<img src="https://img.example.com/a.png" width="80" height="40" '
        'alt="Banner">',
        HtmlRenderConfig(onImageLongPress: pressed.add),
      );
      await tester.longPress(find.byType(HtmlImagePlaceholder));
      expect(pressed.single.isBlocked, isTrue);
      expect(pressed.single.blockReason, HtmlImageBlockReason.remoteContent);
      expect(pressed.single.provider, isNull);
    });
  });

  testWidgets('a linked image tap still follows the link; hidden images '
      'report nothing', (tester) async {
    final taps = <HtmlLinkInfo>[];
    final imageTaps = <HtmlImageInfo>[];
    final pressed = <HtmlImageInfo>[];
    await _pump(
      tester,
      '<a href="https://shop.example.com/x">'
      '<img src="$pngUri" width="40" height="20"></a>'
      '<img src="$pngUri" width="40" height="20" '
      'style="visibility:hidden">',
      HtmlRenderConfig(
        links: HtmlLinkCallbacks(onTap: taps.add),
        onImageInfoTap: imageTaps.add,
        onImageLongPress: pressed.add,
      ),
    );
    await _settle(tester);
    final images = find.byType(RawImage);
    await tester.tap(images.at(0));
    expect(taps.single.url, 'https://shop.example.com/x');
    expect(imageTaps, isEmpty);
    await tester.longPress(images.at(1), warnIfMissed: false);
    await tester.tap(images.at(1), warnIfMissed: false);
    expect(pressed, isEmpty);
    expect(imageTaps, isEmpty);
  });

  testWidgets('a new closure takes effect without a message rebuild', (
    tester,
  ) async {
    final first = <HtmlImageInfo>[];
    final second = <HtmlImageInfo>[];
    const html = '<img src="cid:logo" width="40" height="20" alt="L">';
    final provider = _FlakyImage(99);
    await _pump(
      tester,
      html,
      HtmlRenderConfig(
        imageResolver: _ProviderResolver(provider),
        onImageLongPress: first.add,
      ),
    );
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pump(
      tester,
      html,
      HtmlRenderConfig(
        imageResolver: _ProviderResolver(provider),
        onImageLongPress: second.add,
      ),
    );
    // A new resolver instance is a new configuration; keep the same one.
    expect(HtmlEmailView.debugDocumentBuildCount, greaterThanOrEqualTo(builds));
    final resolver = _ProviderResolver(provider);
    await _pump(
      tester,
      html,
      HtmlRenderConfig(imageResolver: resolver, onImageLongPress: first.add),
    );
    final before = HtmlEmailView.debugDocumentBuildCount;
    await _pump(
      tester,
      html,
      HtmlRenderConfig(imageResolver: resolver, onImageLongPress: second.add),
    );
    expect(HtmlEmailView.debugDocumentBuildCount, before);
    await tester.longPress(find.byType(HtmlImagePlaceholder));
    expect(second, hasLength(1));
    expect(first, isEmpty);
  });

  group('loading', () {
    HttpOverrides? previous;
    setUp(() {
      previous = HttpOverrides.current;
      HttpOverrides.global = _RealHttp();
      debugResetHtmlImageNetwork();
    });
    tearDown(() {
      debugResetHtmlImageNetwork();
      HttpOverrides.global = previous;
    });

    testWidgets('the loading builder gets the download progress and is '
        'replaced by the image', (tester) async {
      final bytes = await tester.runAsync(() => _png(40, 20));
      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          request.response
            ..headers.contentType = ContentType('image', 'png')
            ..contentLength = bytes!.length;
          final half = bytes.length ~/ 2;
          request.response.add(bytes.sublist(0, half));
          await request.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 150));
          request.response.add(bytes.sublist(half));
          await request.response.close();
        });
      });
      addTearDown(() => tester.runAsync(() => server.close(force: true)));
      final progress = <ImageChunkEvent?>[];
      await _pump(
        tester,
        '<img src="http://127.0.0.1:${server.port}/a.png" width="40" '
        'height="20">',
        HtmlRenderConfig(
          imageResolver: const DefaultHtmlImageResolver(
            remoteImages: HtmlRemoteImagePolicy(
              mode: HtmlRemoteImageMode.allow,
              blockPrivateNetworks: false,
            ),
          ),
          imageLoadingBuilder: (context, info, event) {
            progress.add(event);
            return const ColoredBox(
              key: ValueKey('loading'),
              color: Color(0xFF00FF00),
            );
          },
        ),
      );
      expect(find.byKey(const ValueKey('loading')), findsOneWidget);
      // The loading widget fills the image's declared box.
      expect(
        tester.getSize(find.byKey(const ValueKey('loading'))),
        const Size(40, 20),
      );
      await _settle(
        tester,
        () => find.byKey(const ValueKey('loading')).evaluate().isEmpty,
      );
      expect(find.byKey(const ValueKey('loading')), findsNothing);
      final partial = progress.whereType<ImageChunkEvent>().toList();
      expect(partial, isNotEmpty);
      expect(partial.first.expectedTotalBytes, bytes!.length);
      expect(partial.last.cumulativeBytesLoaded, bytes.length);
      final raw = tester.widget<RawImage>(find.byType(RawImage));
      expect(raw.image, isNotNull);
      // Close the shared client, whose idle connection holds a timer.
      debugResetHtmlImageNetwork();
    });
  });

  group('errors', () {
    testWidgets('onImageError fires once per failure', (tester) async {
      final errors = <(HtmlImageInfo, Object)>[];
      final provider = _FlakyImage(99);
      final resolver = _ProviderResolver(provider);
      HtmlRenderConfig config(Color color) => HtmlRenderConfig(
        imageResolver: resolver,
        linkColor: color,
        onImageError: (info, error) => errors.add((info, error)),
      );
      await _pump(tester, '<img src="cid:a" alt="A">', config(Colors.red));
      await tester.pump();
      expect(errors, hasLength(1));
      expect(errors.single.$1.alt, 'A');
      expect(errors.single.$2, isA<StateError>());
      // Rebuilds right after the failure report nothing new.
      await _pump(tester, '<img src="cid:a" alt="A">', config(Colors.blue));
      await tester.pump();
      expect(errors, hasLength(1));
      // A retry after the delay is a new failure.
      await tester.pump(const Duration(seconds: 3));
      await _pump(tester, '<img src="cid:a" alt="A">', config(Colors.green));
      await tester.pump();
      expect(provider.loads, 2);
      expect(errors, hasLength(2));
    });

    testWidgets('a sized failure shows the broken tile with its alt', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="cid:a" width="120" height="60" alt="Spring sale" '
        'style="display:block">'
        '<img src="cid:a" width="120" height="60" alt="" '
        'style="display:block">'
        '<img src="cid:a" width="2" height="2" alt="pixel" '
        'style="display:block">'
        '<p style="margin:0">After</p>',
        HtmlRenderConfig(imageResolver: _ProviderResolver(_FlakyImage(99))),
      );
      await tester.pump();
      final tiles = find.byType(HtmlImagePlaceholder);
      expect(tiles, findsOneWidget);
      // Chrome: the broken image keeps its 120x60 box with the alt inside;
      // alt="" keeps an empty 120x60 box; the 2x2 one shows nothing.
      expect(tester.getSize(tiles), const Size(120, 60));
      expect(
        tester.widget<HtmlImagePlaceholder>(tiles).glyph,
        HtmlImagePlaceholderGlyph.broken,
      );
      expect(tester.widget<HtmlImagePlaceholder>(tiles).alt, 'Spring sale');
      final origin = tester.getTopLeft(find.byType(HtmlEmailView));
      expect(tester.getTopLeft(find.text('After')).dy - origin.dy, 122);
    });

    testWidgets('an unsized failure shows its alt text inline', (tester) async {
      await _pump(
        tester,
        '<p>Logo: <img src="cid:a" alt="ACME"></p>',
        HtmlRenderConfig(imageResolver: _ProviderResolver(_FlakyImage(99))),
      );
      await tester.pump();
      expect(find.byType(HtmlImagePlaceholder), findsNothing);
      expect(find.text('ACME'), findsOneWidget);
    });

    testWidgets('retryFailedImages reloads without a message rebuild', (
      tester,
    ) async {
      final image = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(await _png(40, 20));
        return (await codec.getNextFrame()).image;
      });
      final provider = _FlakyImage(1, image);
      final errors = <Object>[];
      await _pump(
        tester,
        '<img src="cid:a" width="40" height="20" alt="A">',
        HtmlRenderConfig(
          imageResolver: _ProviderResolver(provider),
          onImageError: (_, error) => errors.add(error),
        ),
      );
      await tester.pump();
      expect(provider.loads, 1);
      expect(errors, hasLength(1));
      expect(find.byType(HtmlImagePlaceholder), findsOneWidget);
      final builds = HtmlEmailView.debugDocumentBuildCount;
      final state = tester.state(find.byType(HtmlEmailView)) as dynamic;
      expect(state.retryFailedImages(), 1);
      await tester.pump();
      await tester.pump();
      expect(provider.loads, 2);
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      expect(find.byType(HtmlImagePlaceholder), findsNothing);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      // Nothing failed any more: a second retry does nothing.
      expect(state.retryFailedImages(), 0);
    });
  });
}

/// Real sockets for the loopback server (the test binding answers every
/// request with 400).
class _RealHttp extends HttpOverrides {}

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/html_image_providers.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> _pngBase64(int width, int height) async {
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
  return base64Encode(bytes!.buffer.asUint8List());
}

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: HtmlEmailView(html: html, config: config),
    ),
  ),
);

ImageCache get _cache => PaintingBinding.instance.imageCache;

/// Image cache entries, decoded or still loading.
int get _cacheEntries => _cache.currentSize + _cache.pendingImageCount;

/// Lets pending image loads finish (decoding runs outside the fake clock).
Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 200 && _cache.pendingImageCount > 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pump();
}

ui.Image? _shownImage(WidgetTester tester) =>
    tester.widget<RawImage>(find.byType(RawImage)).image;

void main() {
  late String png;
  setUpAll(() async {
    png = await _pngBase64(64, 32);
  });
  setUp(() {
    _cache.clear();
    _cache.clearLiveImages();
  });

  testWidgets('rebuilding with a new config reuses the decoded image', (
    tester,
  ) async {
    final html =
        '<p>Logo <img src="data:image/png;base64,$png" alt="Logo"></p>';
    HtmlRenderConfig config(int i) => HtmlRenderConfig(
      // A different config forces a new document build every time.
      linkColor: Color(0xFF000000 + i),
      enableTextSelection: false,
    );
    await tester.pumpWidget(_host(html, config(0)));
    await _settleImages(tester);
    expect(_shownImage(tester), isNotNull);
    expect(_cacheEntries, 1);

    for (var i = 1; i <= 50; i++) {
      await tester.pumpWidget(_host(html, config(i)));
      // The image is on screen in the very frame of the rebuild: no flash.
      expect(_shownImage(tester), isNotNull, reason: 'rebuild $i');
    }
    expect(_cacheEntries, 1);
    expect(_cache.pendingImageCount, 0);
  });

  testWidgets('re-opening a message shows the cached image immediately', (
    tester,
  ) async {
    final html =
        '<img src="data:image/png;base64,$png" width="64" height="32">';
    const config = HtmlRenderConfig(enableTextSelection: false);
    await tester.pumpWidget(_host(html, config));
    await _settleImages(tester);
    expect(_cacheEntries, 1);

    for (var i = 0; i < 10; i++) {
      await tester.pumpWidget(const SizedBox());
      // A fresh parse of the same message.
      await tester.pumpWidget(_host(html, config));
      expect(_shownImage(tester), isNotNull, reason: 'reopen $i');
    }
    expect(_cacheEntries, 1);
  });

  testWidgets('the same payload in different messages shares one entry', (
    tester,
  ) async {
    const config = HtmlRenderConfig(enableTextSelection: false);
    await tester.pumpWidget(
      _host('<p>A <img src="data:image/png;base64,$png"></p>', config),
    );
    await _settleImages(tester);
    await tester.pumpWidget(
      _host(
        '<div>B</div><img alt="x" src="data:image/png;base64,$png">',
        config,
      ),
    );
    expect(_shownImage(tester), isNotNull);
    expect(_cacheEntries, 1);
  });

  testWidgets('a large inline image decodes off the UI thread', (tester) async {
    // Whitespace is allowed in base64 and pushes the URI past the threshold
    // for decoding on a background isolate.
    final padded = '$png${' ' * (600 * 1024)}';
    await tester.pumpWidget(
      _host(
        '<img src="data:image/png;base64,$padded">',
        const HtmlRenderConfig(enableTextSelection: false),
      ),
    );
    await _settleImages(tester);
    expect(_shownImage(tester)?.width, 64);
  });

  test('data URI providers compare by their text across documents', () {
    final uri = 'data:image/png;base64,$png';
    final first = const DefaultHtmlImageResolver()
        .forDocument()
        .resolve(uri, const {})
        .provider;
    final second = const DefaultHtmlImageResolver()
        .forDocument()
        .resolve(' $uri ', const {})
        .provider;
    expect(first, isNotNull);
    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(
      HtmlDataUriImage(uri, maxBytes: 10),
      isNot(HtmlDataUriImage('$uri=', maxBytes: 10)),
    );
  });

  group('forgiving base64', () {
    test('decodes unpadded and whitespace-separated payloads', () {
      expect(decodeHtmlDataUri('data:text/plain;base64,QUI', 16), [65, 66]);
      expect(decodeHtmlDataUri('data:text/plain;base64,QQ', 16), [65]);
      expect(decodeHtmlDataUri('data:text/plain;base64,QU I=', 16), [65, 66]);
      expect(decodeHtmlDataUri('data:text/plain;base64,QUJD', 16), [
        65,
        66,
        67,
      ]);
      expect(htmlDataUriFits('data:text/plain;base64,QUI', 16), isTrue);
    });

    test('rejects malformed payloads', () {
      expect(decodeHtmlDataUri('data:text/plain;base64,Q', 16), isNull);
      expect(decodeHtmlDataUri('data:text/plain;base64,QUI==', 16), isNull);
      expect(decodeHtmlDataUri('data:text/plain;base64,Q=UI', 16), isNull);
      expect(htmlDataUriFits('data:text/plain;base64,Q', 16), isFalse);
      expect(htmlDataUriFits('data:text/plain;base64,QUJD', 2), isFalse);
    });

    testWidgets('an unpadded inline image renders', (tester) async {
      final unpadded = png.replaceAll('=', '');
      expect(unpadded.length % 4, isNot(0));
      await tester.pumpWidget(
        _host(
          '<img src="data:image/png;base64,$unpadded">',
          const HtmlRenderConfig(enableTextSelection: false),
        ),
      );
      await _settleImages(tester);
      expect(_shownImage(tester)?.width, 64);
    });
  });
}

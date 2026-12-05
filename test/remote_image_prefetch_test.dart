import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_native_html/src/rendering/builder/root_chunks.dart'
    show HtmlRootChunkBuilder;
import 'package:flutter_test/flutter_test.dart';

/// Real sockets (the test binding answers HTTP with errors otherwise).
class _RealHttp extends HttpOverrides {}

/// A 1x1 PNG.
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, //
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0xDA, 0x63, 0x64, 0x60, 0xF8, 0x5F, //
  0x0F, 0x00, 0x02, 0x87, 0x01, 0x80, 0xEB, 0x47, 0xBA, 0x92, 0x00, 0x00, //
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// A loopback image server that records the paths requested.
class _Server {
  _Server._(this.server) {
    server.listen((request) async {
      paths.add(request.uri.path);
      request.response.headers.contentType = ContentType('image', 'png');
      request.response.add(_png);
      await request.response.close();
    });
  }

  static Future<_Server> start() async =>
      _Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer server;
  final paths = <String>[];

  int get port => server.port;

  Future<void> close() => server.close(force: true);
}

/// A host resolver that has no image for any source.
class _NoImages extends HtmlImageResolver {
  const _NoImages();

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      const HtmlImageResolution.unavailable();
}

const _allowed = HtmlRenderConfig(
  imageResolver: DefaultHtmlImageResolver(
    remoteImages: HtmlRemoteImagePolicy(
      mode: HtmlRemoteImageMode.allow,
      blockPrivateNetworks: false,
    ),
  ),
);

/// 200 paragraphs with an image at the top, in the middle, at the end and
/// in a hidden block (never requested), plus a CSS background and a list
/// marker image deep down.
String _message(int port) {
  String img(String name) =>
      '<p><img src="http://127.0.0.1:$port/$name.png" width="20" '
      'height="20" alt=""></p>';
  final parts = <String>[img('top')];
  for (var i = 0; i < 200; i++) {
    parts.add('<p>Paragraph $i with some words.</p>');
    if (i == 100) parts.add(img('middle'));
    if (i == 150) {
      parts.add(
        '<div style="display:none">${img('hidden')}</div>'
        '<div style="background:url(http://127.0.0.1:$port/bg.png);'
        'height:30px">Banner</div>'
        '<ul style="list-style-image:url(http://127.0.0.1:$port/marker.png)">'
        '<li>Marked item</li></ul>',
      );
    }
  }
  parts.add(img('end'));
  return parts.join();
}

Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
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

  testWidgets('a plan walks the message for images only when it may fetch '
      'one ahead', (tester) async {
    final text = [
      for (var i = 0; i < 200; i++) '<p>Paragraph $i with some words.</p>',
    ].join();
    Future<int> walks(String html, HtmlRenderConfig config) async {
      final before = HtmlRootChunkBuilder.debugPrefetchWalks;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: CustomScrollView(
              slivers: [SliverHtmlEmail(html: html, config: config)],
            ),
          ),
        ),
      );
      expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(100));
      return HtmlRootChunkBuilder.debugPrefetchWalks - before;
    }

    // A host resolver (it fetches nothing here) may fetch ahead.
    const host = HtmlRenderConfig(imageResolver: _NoImages());
    const image = '<img src="https://example.com/a.png" width=20 height=20>';
    // The walk resolves every element's style: not for a message without
    // images, nor when every remote image is blocked (the default).
    expect(await walks(text, host), 0);
    expect(await walks('$image$text', const HtmlRenderConfig()), 0);
    expect(await walks('$image$text', host), 1);
    expect(
      await walks(
        '<div style="background:url(https://example.com/b.png)">x</div>$text',
        host,
      ),
      1,
    );
    expect(
      await walks(
        text,
        const HtmlRenderConfig(
          imageResolver: _NoImages(),
          userStyleSheet:
              'p { background-image: url(https://example.com/c.png) }',
        ),
      ),
      1,
    );
  });

  testWidgets('a planned message requests each of its remote images once, '
      'wherever they are; scrolling requests nothing more', (tester) async {
    late _Server server;
    await tester.runAsync(() async => server = await _Server.start());
    addTearDown(() => tester.runAsync(server.close));
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CustomScrollView(
            controller: controller,
            slivers: [
              SliverHtmlEmail(html: _message(server.port), config: _allowed),
            ],
          ),
        ),
      ),
    );
    expect(SliverHtmlEmail.debugLastPlanChunks, greaterThan(100));
    // The images of chunks far below are not built...
    expect(find.textContaining('Paragraph 150 '), findsNothing);
    await _settle(tester, () => server.paths.length >= 5);
    // ...but every image the whole message shows was requested, once.
    expect(server.paths.toSet(), {
      '/top.png',
      '/middle.png',
      '/end.png',
      '/bg.png',
      '/marker.png',
    });
    expect(server.paths, hasLength(5));

    // Scrolling through builds the chunks; their images use the bytes
    // already fetched.
    for (var i = 0; i < 40; i++) {
      controller.jumpTo(controller.offset + 300);
      await tester.pump();
    }
    for (var i = 0; i < 3; i++) {
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
    }
    await _settle(tester, () => false);
    // The end of the message is built and its image decoded from the bytes
    // fetched at plan time.
    final images = find.byType(RawImage).evaluate().toList();
    expect(images, isNotEmpty);
    expect((images.last.widget as RawImage).image, isNotNull);
    expect(server.paths, hasLength(5));
    // Closes the shared client and its idle connections.
    debugResetHtmlImageNetwork();
  });

  testWidgets('an unreached message requests nothing', (tester) async {
    late _Server server;
    await tester.runAsync(() async => server = await _Server.start());
    addTearDown(() => tester.runAsync(server.close));
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 5000)),
              SliverHtmlEmail(html: _message(server.port), config: _allowed),
            ],
          ),
        ),
      ),
    );
    await _settle(tester, () => false);
    expect(server.paths, isEmpty);
    expect(debugHtmlImageFetches, isEmpty);
  });
}

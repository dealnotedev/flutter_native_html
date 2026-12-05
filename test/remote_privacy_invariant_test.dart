import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts the HTTP clients the code under test creates.
class _CountingHttp extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    return super.createHttpClient(context);
  }
}

/// Every way a message can name a remote resource, none of them allowed to
/// reach the network by default.
String _everything(String host) =>
    '<head><link rel="stylesheet" href="http://$host/sheet.css">'
    '<style>@import url(http://$host/import.css); '
    '.hero { background-image: url(http://$host/css-bg.png); } '
    '@font-face { font-family: X; src: url(http://$host/font.woff2); }'
    '</style></head>'
    '<body background="http://$host/body-bg.png">'
    '<img src="http://$host/img.png" width="100" height="50">'
    '<img src="http://$host/pixel.gif" width="1" height="1">'
    '<img src="http://$host/fallback.png" '
    'srcset="http://$host/srcset-1x.png 1x, http://$host/srcset-2x.png 2x">'
    '<picture><source srcset="http://$host/picture.webp" type="image/webp">'
    '<img src="http://$host/picture.png"></picture>'
    '<table><tr><td background="http://$host/td-bg.png">Cell</td></tr></table>'
    '<div class="hero" style="font-family:X">Hero</div>'
    '<ul style="list-style-image:url(http://$host/marker.png)"><li>Item</li>'
    '</ul>'
    '<svg width="20" height="20"><image href="http://$host/svg-image.png"/>'
    '<use href="http://$host/sprite.svg#icon"/>'
    '<rect fill="url(http://$host/fill)" width="5" height="5"/></svg>'
    '<video poster="http://$host/poster.png"></video>'
    '<div style="display:none"><img src="http://$host/hidden.png"></div>'
    '</body>';

Future<void> _pump(WidgetTester tester, String html, HtmlRenderConfig config) =>
    tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    );

void main() {
  HttpOverrides? previous;
  final lookups = <String>[];
  setUp(() {
    previous = HttpOverrides.current;
    lookups.clear();
    debugHtmlImageLookup = (host) async {
      lookups.add(host);
      return [InternetAddress('93.184.216.34')];
    };
    debugResetHtmlImageNetwork();
  });
  tearDown(() {
    debugResetHtmlImageNetwork();
    debugHtmlImageLookup = InternetAddress.lookup;
    HttpOverrides.global = previous;
  });

  testWidgets('the default configuration makes no request and no lookup', (
    tester,
  ) async {
    final http = _CountingHttp();
    HttpOverrides.global = http;
    final reports = <HtmlImageReport>[];
    await _pump(
      tester,
      _everything('tracker.example.com'),
      HtmlRenderConfig(onImageReport: reports.add),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(http.clients, 0);
    expect(lookups, isEmpty);
    // The view knows what it did not load.
    expect(reports.last.hasBlockedRemoteContent, isTrue);
    expect(reports.last.blockedHosts, {'tracker.example.com'});
  });

  testWidgets('allowed, the pixel and display:none images still are not '
      'requested', (tester) async {
    HttpOverrides.global = _RealHttp();
    // At 1x the srcset picks its 1x candidate.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final requested = <String>{};
    late HttpServer server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requested.add(request.uri.path);
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });
    });
    addTearDown(() => tester.runAsync(() => server.close(force: true)));
    await _pump(
      tester,
      _everything('127.0.0.1:${server.port}'),
      const HtmlRenderConfig(
        imageResolver: DefaultHtmlImageResolver(
          remoteImages: HtmlRemoteImagePolicy(
            mode: HtmlRemoteImageMode.allow,
            blockPrivateNetworks: false,
          ),
        ),
      ),
    );
    for (var i = 0; i < 100 && requested.length < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(requested, isNot(contains('/pixel.gif')));
    expect(requested, isNot(contains('/hidden.png')));
    // Nothing a browser would not load either: no stylesheet, import or
    // font, and nothing referenced from inside the SVG.
    for (final path in [
      '/sheet.css',
      '/import.css',
      '/font.woff2',
      '/svg-image.png',
      '/sprite.svg',
      '/fill',
    ]) {
      expect(requested, isNot(contains(path)), reason: path);
    }
    // One request per image: the chosen candidates only.
    expect(requested, contains('/img.png'));
    expect(requested, contains('/srcset-1x.png'));
    expect(requested, isNot(contains('/fallback.png')));
    expect(requested, contains('/picture.webp'));
    expect(requested, isNot(contains('/picture.png')));
    expect(requested, contains('/td-bg.png'));
    expect(requested, contains('/css-bg.png'));
    expect(requested, contains('/marker.png'));
    expect(requested, contains('/poster.png'));
    debugResetHtmlImageNetwork();
  });
}

/// Real sockets for the loopback server.
class _RealHttp extends HttpOverrides {}

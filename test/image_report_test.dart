import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_test/flutter_test.dart';

/// Real sockets for the loopback server (the test binding answers every
/// request with 400).
class _RealHttp extends HttpOverrides {}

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

class _Failing extends ImageProvider<_Failing> {
  @override
  Future<_Failing> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Failing key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        Future<ImageInfo>.error(StateError('broken')),
      );
}

class _FailingResolver extends HtmlImageResolver {
  final provider = _Failing();

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(provider);
}

Widget _view(String html, HtmlRenderConfig config) => MaterialApp(
  home: Material(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(html: html, config: config),
      ),
    ),
  ),
);

const _mixed =
    '<p>Hello</p>'
    '<img src="https://a.example/1.png" width="100" height="50" alt="A">'
    '<img src="https://b.example/2.png" alt="B">'
    '<img src="//a.example/3.png" width="10" height="10" alt="C">'
    '<img src="https://t.example/p.gif" width="1" height="1" alt="">'
    '<table><tr><td background="https://bg.example/td.png">Cell</td></tr>'
    '</table>'
    '<div style="background-image:url(https://bg.example/div.png)">'
    '<img src="https://b.example/inside.png" width="20" height="20"></div>'
    '<ul style="list-style-image:url(https://m.example/dot.png)">'
    '<li>Item</li></ul>'
    '<img src="cid:missing@example.com" alt="M">';

void main() {
  testWidgets('the default policy reports what it refused', (tester) async {
    final reports = <HtmlImageReport>[];
    await tester.pumpWidget(
      _view(_mixed, HtmlRenderConfig(onImageReport: reports.add)),
    );
    await tester.pump();
    expect(reports, hasLength(1));
    final report = reports.single;
    expect(report.blockedImages, 4);
    // The legacy background attribute, the CSS background and the list
    // marker (which shows for each item, but is one element's request).
    expect(report.blockedBackgrounds, 3);
    expect(report.blockedTrackers, 1);
    expect(report.hasBlockedRemoteContent, isTrue);
    expect(report.blockedHosts, {
      'a.example',
      'b.example',
      'bg.example',
      'm.example',
    });
    expect(report.missingAttachments, {'missing@example.com'});
    // Document order, trackers excluded.
    expect(report.blockedRequests.map((r) => r.src), [
      'https://a.example/1.png',
      'https://b.example/2.png',
      'https://a.example/3.png',
      'https://bg.example/td.png',
      'https://bg.example/div.png',
      'https://b.example/inside.png',
      'https://m.example/dot.png',
    ]);
    expect(report.blockedRequests[3].kind, HtmlImageKind.background);
    expect(report.blockedRequests.last.kind, HtmlImageKind.listMarker);
    expect(report.loadedImages + report.pendingImages, 0);
  });

  testWidgets('a message without images reports once, empty', (tester) async {
    final reports = <HtmlImageReport>[];
    await tester.pumpWidget(
      _view('<p>Plain</p>', HtmlRenderConfig(onImageReport: reports.add)),
    );
    await tester.pump();
    await tester.pump();
    expect(reports, [HtmlImageReport.empty]);
    expect(reports.single.hasBlockedRemoteContent, isFalse);
  });

  testWidgets('a failure shows up in failedImages', (tester) async {
    final reports = <HtmlImageReport>[];
    await tester.pumpWidget(
      _view(
        '<img src="cid:a" width="20" height="20"><img src="cid:b">',
        HtmlRenderConfig(
          imageResolver: _FailingResolver(),
          onImageReport: reports.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(reports.last.failedImages, 2);
    expect(reports.last.pendingImages, 0);
    // At most one report per frame, never two equal ones in a row.
    for (var i = 1; i < reports.length; i++) {
      expect(reports[i], isNot(reports[i - 1]));
    }
  });

  testWidgets('an equal rebuild sends nothing; a new message always reports', (
    tester,
  ) async {
    final reports = <HtmlImageReport>[];
    HtmlRenderConfig config() => HtmlRenderConfig(onImageReport: reports.add);
    await tester.pumpWidget(_view('<p>One</p>', config()));
    await tester.pump();
    expect(reports, hasLength(1));
    // An equal configuration (a new closure) keeps the message.
    await tester.pumpWidget(_view('<p>One</p>', config()));
    await tester.pump();
    expect(reports, hasLength(1));
    // A rebuild for another reason reports nothing new either.
    await tester.pumpWidget(
      _view(
        '<p>One</p>',
        HtmlRenderConfig(onImageReport: reports.add, linkColor: Colors.red),
      ),
    );
    await tester.pump();
    expect(reports, hasLength(1));
    // A new message reports, although its report is equal.
    await tester.pumpWidget(_view('<p>Two</p>', config()));
    await tester.pump();
    expect(reports, [HtmlImageReport.empty, HtmlImageReport.empty]);
  });

  testWidgets('the dark-mode probe does not count backgrounds twice', (
    tester,
  ) async {
    final reports = <HtmlImageReport>[];
    await tester.pumpWidget(
      _view(
        '<div style="background:#fff url(https://bg.example/a.png)">'
        '<p>Text on a picture</p></div>',
        HtmlRenderConfig(
          colorMode: HtmlEmailColorMode.dark,
          onImageReport: reports.add,
        ),
      ),
    );
    await tester.pump();
    expect(reports.single.blockedBackgrounds, 1);
    expect(reports.single.blockedRequests, hasLength(1));
  });

  testWidgets('setState inside the callback is safe', (tester) async {
    late StateSetter setOuter;
    var shown = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return Column(
                children: [
                  Text('reports: $shown'),
                  HtmlEmailView(
                    html: _mixed,
                    config: HtmlRenderConfig(
                      onImageReport: (_) => setOuter(() => shown++),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('reports: 1'), findsOneWidget);
  });

  group('allowed remote images', () {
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

    testWidgets('report pending, then loaded; the tracker is never fetched', (
      tester,
    ) async {
      final bytes = await tester.runAsync(() => _png(30, 15));
      final requested = <String>[];
      final release = Completer<void>();
      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          requested.add(request.uri.path);
          await release.future;
          request.response
            ..headers.contentType = ContentType('image', 'png')
            ..add(bytes!);
          await request.response.close();
        });
      });
      addTearDown(() => tester.runAsync(() => server.close(force: true)));
      final base = 'http://127.0.0.1:${server.port}';
      final reports = <HtmlImageReport>[];
      await tester.pumpWidget(
        _view(
          '<img src="$base/a.png" width="30" height="15">'
          '<img src="$base/b.png">'
          '<img src="$base/pixel.gif" width="1" height="1">',
          HtmlRenderConfig(
            imageResolver: const DefaultHtmlImageResolver(
              remoteImages: HtmlRemoteImagePolicy(
                mode: HtmlRemoteImageMode.allow,
                blockPrivateNetworks: false,
              ),
            ),
            onImageReport: reports.add,
          ),
        ),
      );
      await tester.pump();
      expect(reports.last.blockedImages, 0);
      expect(reports.last.blockedTrackers, 1);
      expect(reports.last.pendingImages, 2);
      expect(reports.last.hasBlockedRemoteContent, isFalse);
      for (var i = 0; i < 100 && requested.length < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      release.complete();
      for (var i = 0; i < 200 && reports.last.loadedImages < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(reports.last.loadedImages, 2);
      expect(reports.last.pendingImages, 0);
      expect(reports.last.decodedBytes, greaterThan(0));
      expect(requested.toSet(), {'/a.png', '/b.png'});
      debugResetHtmlImageNetwork();
    });
  });
}

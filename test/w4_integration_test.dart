import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_size_memory.dart';
import 'package:flutter_test/flutter_test.dart';

// Wave 4 cross-lane contracts: the render report carries the image report,
// the view, the analysis and the images share one document base and one
// link description, and the image policy and the analysis share one
// tracking-pixel rule.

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

/// Lets real image decoding progress between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 200; i++) {
    if (_cache.pendingImageCount == 0 && i > 2) break;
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

/// Taps the glyphs of [text] and returns the link reported to `onTap`.
Future<HtmlLinkInfo> _tapText(
  WidgetTester tester,
  List<HtmlLinkInfo> taps,
  String text,
) async {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + text.length),
        )
        .first;
    taps.clear();
    await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
    await tester.pump(const Duration(milliseconds: 500));
    return taps.single;
  }
  throw StateError('no $text');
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

  group('render report images', () {
    testWidgets('a rendered message reports its images', (tester) async {
      final reports = <HtmlRenderReport>[];
      final imageReports = <HtmlImageReport>[];
      await _pump(
        tester,
        '<p>Hello</p>'
        '<img src="https://images.example.com/hero.png" width="40" '
        'height="20" alt="Hero">',
        HtmlRenderConfig(
          onRenderReport: reports.add,
          onImageReport: imageReports.add,
        ),
      );
      await tester.pump();
      final images = reports.single.images!;
      expect(images.blockedImages, 1);
      expect(images.blockedHosts, {'images.example.com'});
      expect(images.hasBlockedRemoteContent, isTrue);
      expect(images, imageReports.last);
      expect(reports.single.toString(), contains('HtmlImageReport('));
    });

    testWidgets('a rejected message reports no images', (tester) async {
      final reports = <HtmlRenderReport>[];
      await _pump(
        tester,
        '<p>${'x' * 200}</p><img src="https://images.example.com/a.png">',
        HtmlRenderConfig(onRenderReport: reports.add, maxHtmlCharacters: 50),
      );
      await tester.pump();
      expect(reports.single.outcome, HtmlRenderOutcome.rejected);
      expect(reports.single.images, isNull);
    });

    test('images take part in equality', () {
      const plain = HtmlRenderReport(outcome: HtmlRenderOutcome.rendered);
      const withImages = HtmlRenderReport(
        outcome: HtmlRenderOutcome.rendered,
        images: HtmlImageReport(blockedImages: 2),
      );
      expect(plain == withImages, isFalse);
      expect(
        withImages,
        const HtmlRenderReport(
          outcome: HtmlRenderOutcome.rendered,
          images: HtmlImageReport(blockedImages: 2),
        ),
      );
      expect(
        withImages.hashCode,
        const HtmlRenderReport(
          outcome: HtmlRenderOutcome.rendered,
          images: HtmlImageReport(blockedImages: 2),
        ).hashCode,
      );
    });
  });

  group('one document base', () {
    const html =
        '<p><a href="issue.html">link</a> <a href="#notes">notes</a></p>'
        '<p id="notes">Notes</p>';
    final base = Uri.parse('https://news.example/2026/');

    testWidgets('the analysis describes links as the view reports them', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      final config = HtmlRenderConfig(
        baseUri: base,
        links: HtmlLinkCallbacks(onTap: taps.add),
      );
      await _pump(tester, html, config);
      final tapped = await _tapText(tester, taps, 'link');
      final analysis = analyzeHtmlEmail(html, config: config);
      final link = analysis.links.first;
      expect(link.info.url, 'https://news.example/2026/issue.html');
      expect(link.info.url, tapped.url);
      expect(link.info.uri, tapped.uri);
      expect(link.info.rawHref, tapped.rawHref);
      expect(link.info.isDeceptive, tapped.isDeceptive);
      expect(link.resolvedUri, Uri.parse(tapped.url));
      expect(
        analysis.warnings.map((w) => w.kind),
        isNot(contains(HtmlAnalysisWarningKind.relativeUrlsWithoutBase)),
      );

      final fragment = analysis.links[1].info;
      expect(fragment.fragment, 'notes');
      expect(fragment.hasFragmentTarget, isTrue);
      expect(analysis.links[1].resolvedUri, isNull);
    });

    test('the analysis without a base keeps relative links', () {
      final analysis = analyzeHtmlEmail(html);
      expect(analysis.links.first.info.url, 'issue.html');
      expect(analysis.links.first.resolvedUri, isNull);
      expect(
        analysis.warnings.map((w) => w.kind),
        contains(HtmlAnalysisWarningKind.relativeUrlsWithoutBase),
      );
    });

    testWidgets('a <base> in the body resolves links, as in Chrome', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<base href="https://news.example/2026/">'
        '<p><a href="issue.html">link</a></p>',
        HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
      );
      final tapped = await _tapText(tester, taps, 'link');
      expect(tapped.url, 'https://news.example/2026/issue.html');
    });

    testWidgets('image requests carry the base the links resolve against', (
      tester,
    ) async {
      final requests = <HtmlImageRequest>[];
      await _pump(
        tester,
        '<img src="logo.png" width="10" height="10">'
        '<div style="background-image:url(bg.png)">x</div>',
        HtmlRenderConfig(
          baseUri: Uri.parse('https://mail.example.com/m/1'),
          imageResolver: _RecordingResolver(requests),
        ),
      );
      expect(requests, isNotEmpty);
      expect(requests.map((r) => r.documentBaseUri).toSet(), {
        Uri.parse('https://mail.example.com/m/1'),
      });
    });

    testWidgets('a linked image reports the link resolved like the anchor', (
      tester,
    ) async {
      final pressed = <HtmlImageInfo>[];
      await _pump(
        tester,
        '<a href="sale"><img src="$pngUri" width="40" height="20"></a>',
        HtmlRenderConfig(
          baseUri: Uri.parse('https://shop.example.com/'),
          onImageLongPress: pressed.add,
          links: HtmlLinkCallbacks(onTap: (_) {}),
        ),
      );
      await _settle(tester);
      await tester.longPress(find.byType(RawImage));
      final info = pressed.single;
      expect(info.link!.url, 'https://shop.example.com/sale');
      expect(info.link!.rawHref, 'sale');
      expect(info.linkHref, info.link!.url);
    });

    testWidgets('image map areas resolve against the base', (tester) async {
      final taps = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<img src="$pngUri" width="40" height="20" usemap="#m">'
        '<map name="m"><area shape="rect" coords="0,0,40,20" '
        'href="offer" alt="Offer"></map>',
        HtmlRenderConfig(
          baseUri: Uri.parse('https://shop.example.com/'),
          links: HtmlLinkCallbacks(onTap: taps.add),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byType(RawImage));
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps.single.url, 'https://shop.example.com/offer');
      expect(taps.single.text, 'Offer');
    });
  });

  group('one tracking-pixel rule', () {
    HtmlImageRequest request(double? width, double? height) => HtmlImageRequest(
      src: 'https://pixel.example.com/p.gif',
      declaredWidth: width,
      declaredHeight: height,
    );

    test('the image policy and the analysis agree on sizes', () {
      for (final (width, height) in <(double?, double?)>[
        (1, 1),
        (0, 0),
        (1, null),
        (null, 2),
        (2, 40),
        (600, 1),
        (1, 20),
        (null, null),
        (3, 3),
      ]) {
        final tracker = request(width, height).looksLikeTracker;
        final signals = HtmlTrackerHeuristics.classify(
          Uri.parse('https://pixel.example.com/p.gif'),
          declaredWidth: width,
          declaredHeight: height,
        );
        expect(
          signals.contains(HtmlTrackerSignal.tinyImage),
          tracker,
          reason: '$width x $height',
        );
        expect(
          HtmlTrackerHeuristics.isTrackerSize(
            declaredWidth: width,
            declaredHeight: height,
          ),
          tracker,
          reason: '$width x $height',
        );
      }
    });

    test('the analysis counts the trackers the policy skips', () {
      final analysis = analyzeHtmlEmail(
        '<img src="https://pixel.example.com/a.gif" width="1" height="1">'
        '<img src="https://images.example.com/rule.png" width="600" '
        'height="1">',
      );
      expect(analysis.likelyTrackerCount, 1);
    });
  });

  test('the sanitizer reports removed and replaced media elements', () {
    final parsed =
        HtmlEmailParser(
          sanitizer: const HtmlSanitizer(allowDataUriImages: false),
        ).parse(
          '<canvas><p>Chart</p></canvas><audio>Listen</audio>'
          '<svg width="10" height="10"></svg><span><source src="a.mp4"></span>',
        );
    expect(parsed.root.text, 'ChartListen');
    expect(parsed.facts.removedElements, {
      'canvas': 1,
      'audio': 1,
      'svg': 1,
      'source': 1,
    });
  });
}

class _RecordingResolver extends HtmlImageResolver {
  _RecordingResolver(this.requests);

  final List<HtmlImageRequest> requests;

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    requests.add(request);
    return const HtmlImageResolution.blocked();
  }

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      const HtmlImageResolution.blocked();
}

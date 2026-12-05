import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 1x1 transparent PNG (synthetic test content).
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

/// Records every request and paints a memory image for each.
class _RecordingResolver extends HtmlImageResolver {
  final requests = <HtmlImageRequest>[];

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      const HtmlImageResolution.unavailable();

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    requests.add(request);
    return HtmlImageResolution.image(MemoryImage(_png));
  }
}

/// Allows every remote image and records the sources it gives a provider.
class _CountingAllowAll extends DefaultHtmlImageResolver {
  _CountingAllowAll() : super(allowRemoteImages: true);

  final loaded = <String>[];

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final resolution = super.resolveRequest(request);
    if (resolution.provider != null) loaded.add(request.src);
    return resolution;
  }
}

/// A resolver written before requests existed: it overrides resolve() only.
class _LegacyResolver extends HtmlImageResolver {
  final sources = <String>[];

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    sources.add(src);
    return HtmlImageResolution.image(MemoryImage(_png));
  }
}

/// Counts what reaches the default resolver's resolve().
class _CountingResolver extends DefaultHtmlImageResolver {
  _CountingResolver();

  int calls = 0;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    calls++;
    return super.resolve(src, attributes);
  }
}

Future<void> _pump(WidgetTester tester, String html, HtmlRenderConfig config) =>
    tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    );

void main() {
  group('HtmlImageRequest', () {
    test('compares by value, attributes by content', () {
      final a = HtmlImageRequest(
        src: 'https://example.com/a.png',
        tag: 'img',
        attributes: {'alt': 'A', 'width': '10'},
        declaredWidth: 10,
      );
      final b = HtmlImageRequest(
        src: 'https://example.com/a.png',
        tag: 'img',
        attributes: Map.of({'width': '10', 'alt': 'A'}),
        declaredWidth: 10,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == b.copyWith(kind: HtmlImageKind.background), isFalse);
      expect(a == b.copyWith(isHidden: true), isFalse);
      expect(a == b.copyWith(declaredHeight: 4), isFalse);
      expect(
        a == b.copyWith(documentBaseUri: Uri.parse('https://example.com/')),
        isFalse,
      );
      expect(a.declaredSize, isNull);
      expect(a.copyWith(declaredHeight: 5).declaredSize, const Size(10, 5));
    });

    test('reports its scheme and whether it is remote', () {
      expect(
        const HtmlImageRequest(src: 'HTTPS://x.example/a').scheme,
        'https',
      );
      expect(
        const HtmlImageRequest(src: 'https://x.example/a').isRemote,
        isTrue,
      );
      expect(const HtmlImageRequest(src: 'cid:logo').isRemote, isFalse);
      expect(const HtmlImageRequest(src: 'images/a.png').scheme, isNull);
      expect(const HtmlImageRequest(src: 'a/b:c').scheme, isNull);
      expect(
        const HtmlImageRequest(src: 'https://x.example/a?b').uri?.host,
        'x.example',
      );
    });

    test('toString shortens data URIs to their length', () {
      final data = 'data:image/png;base64,${'A' * 5000}';
      final text = HtmlImageRequest(src: data).toString();
      expect(text, contains('${data.length} chars'));
      expect(text.length, lessThan(100));
    });

    test('the tracker rule', () {
      bool tracker(
        double? width,
        double? height, {
        bool hidden = false,
        HtmlImageKind kind = HtmlImageKind.image,
      }) => HtmlImageRequest(
        src: 'https://t.example/p.gif',
        kind: kind,
        declaredWidth: width,
        declaredHeight: height,
        isHidden: hidden,
      ).looksLikeTracker;

      expect(tracker(1, 1), isTrue, reason: '1x1');
      expect(tracker(0, 0), isTrue, reason: '0x0');
      expect(tracker(2, 2), isTrue, reason: '2x2');
      expect(tracker(1, null), isTrue, reason: 'a lone width=1');
      expect(tracker(null, 1), isTrue, reason: 'a lone height=1');
      expect(tracker(1, 20), isFalse, reason: 'a 1x20 spacer');
      expect(tracker(600, 1), isFalse, reason: 'a 600x1 rule');
      expect(tracker(null, null), isFalse, reason: 'an unsized image');
      expect(tracker(300, 200, hidden: true), isTrue, reason: 'hidden');
      expect(
        tracker(1, 1, kind: HtmlImageKind.background),
        isFalse,
        reason: 'backgrounds never are',
      );
      expect(tracker(1, 1, kind: HtmlImageKind.listMarker), isFalse);
    });

    test('a side declared as a percentage is no tracking pixel', () {
      bool tracker(double? width, double? height) => HtmlImageRequest(
        src: 'https://t.example/rule.gif',
        declaredWidth: width,
        declaredHeight: height,
        relativeSize: true,
      ).looksLikeTracker;

      expect(tracker(null, 1), isFalse, reason: 'width=100% height=1');
      expect(tracker(null, 2), isFalse, reason: 'width:100%;height:2px');
      expect(tracker(null, null), isFalse);
      expect(tracker(null, 0), isTrue, reason: 'a 0px side cannot show');
      expect(
        HtmlTrackerHeuristics.classify(
          Uri.parse('https://cdn.example/rule.gif'),
          declaredHeight: 1,
          relativeSize: true,
        ),
        isEmpty,
      );
    });
  });

  testWidgets('full-width rule images load; tracking pixels do not', (
    tester,
  ) async {
    final resolver = _CountingAllowAll();
    await _pump(
      tester,
      '<img src="https://cdn.example/rule1.gif" width="100%" height="1">'
      '<img src="https://cdn.example/rule2.gif" style="width:100%;height:2px">'
      '<img src="https://cdn.example/rule3.gif" width="600" height="1">'
      '<img src="https://cdn.example/pixel.gif" width="1" height="1">',
      HtmlRenderConfig(imageResolver: resolver),
    );
    expect(resolver.loaded, [
      'https://cdn.example/rule1.gif',
      'https://cdn.example/rule2.gif',
      'https://cdn.example/rule3.gif',
    ]);
    final analysis = analyzeHtmlEmail(
      '<img src="https://cdn.example/rule1.gif" width="100%" height="1">'
      '<img src="https://cdn.example/rule2.gif" style="width:100%;height:2px">'
      '<img src="https://cdn.example/pixel.gif" width="1" height="1">',
    );
    expect(analysis.likelyTrackerCount, 1);
  });

  group('HtmlImageResolution', () {
    test('value equality and block reasons', () {
      expect(
        const HtmlImageResolution.blocked(),
        const HtmlImageResolution.blocked(HtmlImageBlockReason.remoteContent),
      );
      expect(
        const HtmlImageResolution.blocked().blockReason,
        HtmlImageBlockReason.remoteContent,
      );
      expect(
        const HtmlImageResolution.blocked(HtmlImageBlockReason.tracker) ==
            const HtmlImageResolution.blocked(),
        isFalse,
      );
      expect(const HtmlImageResolution.unavailable().blockReason, isNull);
      final provider = MemoryImage(_png);
      expect(
        HtmlImageResolution.image(provider, intrinsicSize: const Size(4, 2)),
        HtmlImageResolution.image(provider, intrinsicSize: const Size(4, 2)),
      );
      expect(HtmlImageResolution.image(provider).blockReason, isNull);
    });
  });

  testWidgets('a resolver that only overrides resolve() still works', (
    tester,
  ) async {
    final resolver = _LegacyResolver();
    await _pump(
      tester,
      '<img src="https://example.com/logo.png" width="20" height="10">',
      HtmlRenderConfig(imageResolver: resolver),
    );
    expect(resolver.sources, ['https://example.com/logo.png']);
    expect(
      find.byType(RawImage).evaluate().isNotEmpty ||
          find.byType(Image).evaluate().isNotEmpty,
      isTrue,
    );
  });

  testWidgets('requests describe backgrounds and list markers', (tester) async {
    final resolver = _RecordingResolver();
    await _pump(
      tester,
      '<table><tr><td background="https://example.com/bg.png" width="120" '
      'height="40" class="hero">Hi</td></tr></table>'
      '<div id="box" style="width:80px;height:30px;'
      'background-image:url(https://example.com/div.png)">Box</div>'
      '<ul style="list-style-image:url(https://example.com/dot.png)">'
      '<li>One</li></ul>'
      '<img src="https://example.com/i.png" width="16" height="8" alt="I">',
      HtmlRenderConfig(
        imageResolver: resolver,
        colorMode: HtmlEmailColorMode.original,
      ),
    );
    HtmlImageRequest find(String src) =>
        resolver.requests.firstWhere((r) => r.src == src);

    final cell = find('https://example.com/bg.png');
    expect(cell.kind, HtmlImageKind.background);
    expect(cell.tag, 'td');
    expect(cell.attributes['class'], 'hero');

    final div = find('https://example.com/div.png');
    expect(div.kind, HtmlImageKind.background);
    expect(div.tag, 'div');
    expect(div.attributes['id'], 'box');
    expect(div.declaredSize, const Size(80, 30));
    expect(div.looksLikeTracker, isFalse);

    final marker = find('https://example.com/dot.png');
    expect(marker.kind, HtmlImageKind.listMarker);
    expect(marker.tag, 'li');

    final image = find('https://example.com/i.png');
    expect(image.kind, HtmlImageKind.image);
    expect(image.tag, 'img');
    expect(image.attributes['alt'], 'I');
    expect(image.declaredSize, const Size(16, 8));
  });

  testWidgets('the dark-mode probe asks the same request as the painter', (
    tester,
  ) async {
    final resolver = _RecordingResolver();
    await _pump(
      tester,
      '<div id="panel" style="width:200px;height:50px;background:#fff '
      'url(https://example.com/panel.png)">Panel text</div>'
      '<table><tr><td background="https://example.com/cell.png" '
      'style="width:120px;height:40px">Cell text</td></tr></table>',
      HtmlRenderConfig(
        imageResolver: resolver,
        colorMode: HtmlEmailColorMode.dark,
      ),
    );
    final asked = resolver.requests
        .where((r) => r.src == 'https://example.com/panel.png')
        .toList();
    // Once for the colour decision (the probe), once for painting.
    expect(asked.length, greaterThanOrEqualTo(2));
    expect(asked.toSet(), hasLength(1));
    expect(asked.first.tag, 'div');
    expect(asked.first.declaredSize, const Size(200, 50));
    // A table cell paints a box style copied from its computed style; its
    // request still names the cell.
    final cell = resolver.requests
        .where((r) => r.src == 'https://example.com/cell.png')
        .toList();
    expect(cell.length, greaterThanOrEqualTo(2));
    expect(cell.toSet(), hasLength(1));
    expect(cell.first.tag, 'td');
  });

  test('a DefaultHtmlImageResolver subclass gets the per-document cache', () {
    final resolver = _CountingResolver();
    final document = resolver.forDocument();
    expect(identical(document, resolver), isFalse);
    const request = HtmlImageRequest(src: 'data:image/png;base64,AQID');
    final first = document.resolveRequest(request);
    final second = document.resolveRequest(request);
    expect(identical(first, second), isTrue);
    expect(resolver.calls, 1);
  });

  test('kinds do not share cache entries', () {
    final resolver = _CountingResolver();
    final document = resolver.forDocument();
    const src = 'data:image/png;base64,AQID';
    document.resolveRequest(const HtmlImageRequest(src: src));
    document.resolveRequest(
      const HtmlImageRequest(src: src, kind: HtmlImageKind.background),
    );
    document.resolveRequest(
      const HtmlImageRequest(src: src, kind: HtmlImageKind.listMarker),
    );
    expect(resolver.calls, 3);
  });

  test('a custom resolver is not cached unless it opts in', () {
    final resolver = _LegacyResolver();
    expect(resolver.cachesResolutions, isFalse);
    expect(identical(resolver.forDocument(), resolver), isTrue);
  });

  test('decodeHtmlDataUri and htmlDataUriFits are public', () {
    const uri = 'data:image/png;base64,AQID';
    expect(htmlDataUriFits(uri, 3), isTrue);
    expect(htmlDataUriFits(uri, 2), isFalse);
    expect(decodeHtmlDataUri(uri, 3), [1, 2, 3]);
  });

  testWidgets('the document base reaches image and background requests', (
    tester,
  ) async {
    final resolver = _RecordingResolver();
    final base = Uri.parse('https://news.example/issue/7/');
    late Widget built;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Builder(
            builder: (context) {
              final parsed = HtmlEmailParser().parse(
                '<img src="logo.png" width="10" height="10">'
                '<div style="background-image:url(bg.png)">x</div>',
              );
              final config = HtmlRenderConfig(imageResolver: resolver);
              final rootStyle = HtmlStyle(fontSize: config.baseFontSize);
              built = HtmlTreeBuilder(
                config: config,
                buildContext: context,
                rootStyle: rootStyle,
                resolver: StyleResolver(
                  stylesheet: parsed.stylesheet,
                  rootStyle: rootStyle,
                  availableWidth: 400,
                ),
                baseUri: base,
              ).buildRoot(parsed.root);
              return built;
            },
          ),
        ),
      ),
    );
    final requests = resolver.requests;
    expect(requests.map((r) => r.src), containsAll(['logo.png', 'bg.png']));
    expect(requests.every((r) => r.documentBaseUri == base), isTrue);
    // The default resolver loads them from the document base.
    final resolved = DefaultHtmlImageResolver(
      remoteImages: HtmlRemoteImagePolicy.allowAll,
    ).resolveRequest(requests.firstWhere((r) => r.src == 'logo.png'));
    expect(resolved.hasImage, isTrue);
  });
}

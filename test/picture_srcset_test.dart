import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/srcset.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 1x1 PNG (synthetic test content).
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

class _Recording extends HtmlImageResolver {
  final requests = <HtmlImageRequest>[];

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      const HtmlImageResolution.unavailable();

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    requests.add(request);
    return HtmlImageResolution.image(MemoryImage(_pixel));
  }

  List<String> get sources => [
    for (final request in requests)
      if (request.kind == HtmlImageKind.image) request.src,
  ];
}

Future<_Recording> _pump(
  WidgetTester tester,
  String html, {
  double ratio = 1,
  double width = 400,
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) async {
  tester.view.devicePixelRatio = ratio;
  tester.view.physicalSize = Size(width * ratio, 800 * ratio);
  addTearDown(tester.view.reset);
  final resolver = _Recording();
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: HtmlEmailView(
          html: html,
          config: config.copyWith(imageResolver: resolver),
        ),
      ),
    ),
  );
  return resolver;
}

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF884422),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

void main() {
  group('srcset parsing', () {
    test('follows the HTML algorithm', () {
      final candidates = htmlParseSrcset(
        ' a.png, b.png 2x,c.png 1.5x , d.png 300w, e,f.png 3x, '
        'bad.png 2q, bad2.png 2x 3x, h.png 100w 50h, i.png 10h',
      );
      expect(candidates.map((c) => c.text), [
        'a.png',
        'b.png 2x',
        'c.png 1.5x',
        'd.png 300w',
        'e,f.png 3x',
        'h.png 100w',
      ]);
    });
  });

  group('x descriptors', () {
    const html =
        '<img src="https://img.example/a1.png" '
        'srcset="https://img.example/a2.png 2x, https://img.example/a3.png 3x">';

    for (final (ratio, expected) in [
      (1.0, 'a1'),
      (1.5, 'a2'),
      (2.0, 'a2'),
      (3.0, 'a3'),
      (4.0, 'a3'),
    ]) {
      testWidgets('at a pixel ratio of $ratio the $expected candidate', (
        tester,
      ) async {
        final resolver = await _pump(tester, html, ratio: ratio);
        expect(resolver.sources, ['https://img.example/$expected.png']);
      });
    }
  });

  group('w descriptors and sizes', () {
    const html =
        '<img srcset="https://img.example/s.png 300w, '
        'https://img.example/m.png 600w, https://img.example/l.png 1200w" '
        'sizes="(max-width: 500px) 100vw, 50vw">';

    testWidgets('a 400 px slot at 1x takes the 600w candidate', (tester) async {
      final resolver = await _pump(tester, html);
      expect(resolver.sources, ['https://img.example/m.png']);
    });

    testWidgets('a 400 px slot at 2x takes the 1200w candidate', (
      tester,
    ) async {
      final resolver = await _pump(tester, html, ratio: 2);
      expect(resolver.sources, ['https://img.example/l.png']);
    });

    testWidgets('a wide view uses the 50vw slot', (tester) async {
      // 1000 px wide: 50vw is 500 px, the 600w candidate is 1.2x.
      final resolver = await _pump(tester, html, width: 1000);
      expect(resolver.sources, ['https://img.example/m.png']);
    });
  });

  group('picture', () {
    const logo =
        '<picture>'
        '<source srcset="https://img.example/dark.png" '
        'media="(prefers-color-scheme: dark)">'
        '<img src="https://img.example/light.png" alt="Logo">'
        '</picture>';

    testWidgets('the dark logo in an adapted dark message', (tester) async {
      final resolver = await _pump(
        tester,
        logo,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
      );
      expect(resolver.sources, ['https://img.example/dark.png']);
    });

    testWidgets('the dark logo in an author-dark message', (tester) async {
      final resolver = await _pump(
        tester,
        '<style>@media (prefers-color-scheme: dark) '
        '{ body { background: #111111; color: #eeeeee; } }</style>$logo',
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
      );
      expect(resolver.sources, ['https://img.example/dark.png']);
    });

    testWidgets('the light logo in the original colours', (tester) async {
      final resolver = await _pump(
        tester,
        logo,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.original),
      );
      expect(resolver.sources, ['https://img.example/light.png']);
    });

    testWidgets('an unsupported type is skipped', (tester) async {
      final resolver = await _pump(
        tester,
        '<picture>'
        '<source srcset="https://img.example/a.avif" type="image/avif">'
        '<source srcset="https://img.example/a.webp" type="image/webp">'
        '<img src="https://img.example/a.png"></picture>',
      );
      expect(resolver.sources, ['https://img.example/a.webp']);
    });

    testWidgets('an SVG source needs an SVG builder', (tester) async {
      const html =
          '<picture>'
          '<source srcset="https://img.example/a.svg" type="image/svg+xml">'
          '<img src="https://img.example/a.png"></picture>';
      expect((await _pump(tester, html)).sources, [
        'https://img.example/a.png',
      ]);
      expect(
        (await _pump(
          tester,
          html,
          config: HtmlRenderConfig(svgBuilder: (_, _) => null),
        )).sources,
        ['https://img.example/a.svg'],
      );
    });

    testWidgets('a width breakpoint is chosen again after a resize', (
      tester,
    ) async {
      // No @media rule in the stylesheet: only the source reads the width.
      const html =
          '<picture>'
          '<source srcset="https://img.example/narrow.png" '
          'media="(max-width: 500px)">'
          '<img src="https://img.example/wide.png"></picture>';
      tester.view.physicalSize = const Size(800, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final resolver = _Recording();
      Widget view(double width) => MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: HtmlEmailView(
                html: html,
                config: HtmlRenderConfig(imageResolver: resolver),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(view(400));
      expect(resolver.sources.last, 'https://img.example/narrow.png');
      await tester.pumpWidget(view(600));
      expect(resolver.sources.last, 'https://img.example/wide.png');
    });
  });

  testWidgets('exactly one request per image', (tester) async {
    final resolver = await _pump(
      tester,
      '<picture><source srcset="https://img.example/a.webp 1x, '
      'https://img.example/b.webp 2x" type="image/webp">'
      '<img src="https://img.example/c.png" '
      'srcset="https://img.example/d.png 2x"></picture>'
      '<img src="https://img.example/e.png" srcset="https://img.example/f.png 2x">',
    );
    expect(resolver.sources, [
      'https://img.example/a.webp',
      'https://img.example/e.png',
    ]);
  });

  testWidgets('an unsized 2x image lays out at half its pixel size', (
    tester,
  ) async {
    final uri = await tester.runAsync(() => _pngDataUri(40, 20));
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: HtmlEmailView(
            html: '<img srcset="$uri 2x" alt="Logo">',
            config: const HtmlRenderConfig(
              pauseOffscreenImageAnimations: false,
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
      if (tester.widget<RawImage>(find.byType(RawImage)).image != null) break;
    }
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    // Chrome: a 40x20 bitmap at 2x is 20x10 CSS px.
    expect(tester.getSize(find.byType(RawImage)), const Size(20, 10));
  });

  group('sanitizer', () {
    test('cleans srcset and keeps sources in pictures only', () {
      final root = HtmlEmailParser()
          .parse(
            '<picture><source srcset="javascript:alert(1) 1x, '
            'https://img.example/a.webp 2x" media="(min-width: 1px)" '
            'type="image/webp" sizes="100vw">'
            '<img src="https://img.example/a.png" '
            'srcset="https://img.example/b.png 2x, vbscript:x 3x"></picture>'
            '<div><source srcset="https://img.example/stray.png"></div>'
            '<img src="https://img.example/c.png" srcset="javascript:alert(1) 2x">',
          )
          .root;
      final sources = root.querySelectorAll('source');
      expect(sources, hasLength(1));
      final source = sources.single;
      expect(source.attributes['srcset'], 'https://img.example/a.webp 2x');
      expect(source.attributes['media'], '(min-width: 1px)');
      expect(source.attributes['type'], 'image/webp');
      expect(source.attributes['sizes'], '100vw');
      final images = root.querySelectorAll('img');
      expect(images[0].attributes['srcset'], 'https://img.example/b.png 2x');
      expect(images[1].attributes.containsKey('srcset'), isFalse);
    });
  });
}

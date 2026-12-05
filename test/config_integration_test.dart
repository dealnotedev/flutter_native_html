import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/html_image_providers.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// Counts document builds: the view builds every `<x-count>` once per
/// message build.
class _CountingHandler extends HtmlElementHandler {
  int builds = 0;

  @override
  Set<String> get tags => const {'x-count'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    builds++;
    return const [];
  }
}

/// Blocks every image except `broken.png`, which resolves to [failing], an
/// image whose bytes cannot be decoded.
class _FailingFor extends HtmlImageResolver {
  const _FailingFor(this.failing);

  final ImageProvider failing;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      src.contains('broken')
      ? HtmlImageResolution.image(failing)
      : const HtmlImageResolution.blocked();
}

class _Host extends StatefulWidget {
  const _Host({required this.html, required this.configFor});

  final String html;
  final HtmlRenderConfig Function(int generation) configFor;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int generation = 0;

  void rebuild() => setState(() => generation++);

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: HtmlEmailView(
          html: widget.html,
          config: widget.configFor(generation),
        ),
      ),
    ),
  );
}

void main() {
  group('HtmlRenderConfig fields from every lane', () {
    test('limits, placeholders, detectors and policies compare by value', () {
      const base = HtmlRenderConfig();
      final variants = <HtmlRenderConfig Function()>[
        () => const HtmlRenderConfig(maxLayoutNesting: 8),
        () => const HtmlRenderConfig(maxDomDepth: 64),
        () => const HtmlRenderConfig(maxBoxNesting: 8),
        () => const HtmlRenderConfig(maxDataUriCharacters: 1024),
        () => const HtmlRenderConfig(
          blockedImagePlaceholder: HtmlBlockedImagePlaceholder.compact,
        ),
        () => const HtmlRenderConfig(
          linkDetector: DefaultHtmlLinkDetector(phones: true),
        ),
        () => const HtmlRenderConfig(
          sanitizer: HtmlSanitizer(allowUnknownLinkSchemes: true),
        ),
        () => const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(decodeAtLayoutSize: false),
        ),
      ];
      for (final variant in variants) {
        // Separately created configs with the same values are equal.
        expect(variant(), variant());
        expect(variant().hashCode, variant().hashCode);
        expect(variant(), isNot(base));
      }
      // The default detector equals an explicit default one.
      expect(
        const HtmlRenderConfig(linkDetector: DefaultHtmlLinkDetector()),
        const HtmlRenderConfig(linkDetector: DefaultHtmlLinkDetector()),
      );
    });

    test('link and image callbacks compare by presence', () {
      HtmlRenderConfig tapping() =>
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {}));
      expect(tapping(), tapping());
      expect(tapping().hashCode, tapping().hashCode);
      expect(tapping(), isNot(const HtmlRenderConfig()));
      // Which link handlers exist decides what is built.
      expect(
        tapping(),
        isNot(HtmlRenderConfig(links: HtmlLinkCallbacks(onHover: (_) {}))),
      );
      // Links without any handler render like no links config at all.
      expect(
        const HtmlRenderConfig(links: HtmlLinkCallbacks()),
        const HtmlRenderConfig(),
      );

      HtmlRenderConfig images() => HtmlRenderConfig(
        onImageInfoTap: (_) {},
        blockedImageInfoBuilder: (_, _) => const SizedBox(),
        imageErrorBuilder: (_, _, _) => const SizedBox(),
      );
      expect(images(), images());
      expect(images().hashCode, images().hashCode);
      expect(images(), isNot(images().copyWith(clearOnImageInfoTap: true)));
      expect(
        images(),
        isNot(images().copyWith(clearBlockedImageInfoBuilder: true)),
      );
      expect(images(), isNot(images().copyWith(clearImageErrorBuilder: true)));
    });

    test('typed copyWith keeps, replaces and clears every lane field', () {
      void onTap(HtmlLinkInfo link) {}
      final links = HtmlLinkCallbacks(onTap: onTap);
      const detector = DefaultHtmlLinkDetector(emails: false);
      final config = HtmlRenderConfig(
        links: links,
        linkDetector: detector,
        onImageInfoTap: (_) {},
        blockedImagePlaceholder: HtmlBlockedImagePlaceholder.hidden,
        blockedImageInfoBuilder: (_, _) => const SizedBox(),
        imageErrorBuilder: (_, _, _) => const SizedBox(),
        maxLayoutNesting: 12,
        maxDomDepth: 100,
        maxBoxNesting: 20,
        maxDataUriCharacters: 4096,
      );

      final kept = config.copyWith(baseFontSize: 16);
      expect(kept.links, same(links));
      expect(kept.linkDetector, detector);
      expect(kept.onImageInfoTap, same(config.onImageInfoTap));
      expect(kept.blockedImagePlaceholder, HtmlBlockedImagePlaceholder.hidden);
      expect(
        kept.blockedImageInfoBuilder,
        same(config.blockedImageInfoBuilder),
      );
      expect(kept.imageErrorBuilder, same(config.imageErrorBuilder));
      expect(kept.maxLayoutNesting, 12);
      expect(kept.maxDomDepth, 100);
      expect(kept.maxBoxNesting, 20);
      expect(kept.maxDataUriCharacters, 4096);
      // A null argument keeps the value.
      expect(config.copyWith(links: null).links, same(links));

      final replaced = config.copyWith(
        maxLayoutNesting: 4,
        maxDomDepth: 50,
        maxBoxNesting: 0,
        maxDataUriCharacters: 0,
        blockedImagePlaceholder: HtmlBlockedImagePlaceholder.compact,
      );
      expect(replaced.maxLayoutNesting, 4);
      expect(replaced.maxDomDepth, 50);
      expect(replaced.maxBoxNesting, 0);
      expect(replaced.maxDataUriCharacters, 0);
      expect(
        replaced.blockedImagePlaceholder,
        HtmlBlockedImagePlaceholder.compact,
      );

      final cleared = config.copyWith(
        clearLinks: true,
        clearLinkDetector: true,
        clearOnImageInfoTap: true,
        clearBlockedImageInfoBuilder: true,
        clearImageErrorBuilder: true,
      );
      expect(cleared.links, isNull);
      expect(cleared.linkDetector, isNull);
      expect(cleared.onImageInfoTap, isNull);
      expect(cleared.blockedImageInfoBuilder, isNull);
      expect(cleared.imageErrorBuilder, isNull);
    });
  });

  group('HtmlEmailView forwards lane callbacks', () {
    testWidgets('new link and image closures take effect without a rebuild', (
      tester,
    ) async {
      final counter = _CountingHandler();
      final linkTaps = <String>[];
      final imageTaps = <String>[];
      await tester.pumpWidget(
        _Host(
          html:
              '<x-count></x-count><p><a href="https://example.com/a">Link</a>'
              '</p><p><img src="//cdn.example.com/logo.png" width="100" '
              'height="50" alt="Logo"></p>',
          configFor: (generation) => HtmlRenderConfig(
            handlers: [counter],
            links: HtmlLinkCallbacks(
              onTap: (link) => linkTaps.add('$generation:${link.url}'),
            ),
            onImageInfoTap: (info) => imageTaps.add('$generation:${info.src}'),
            blockedImageInfoBuilder: (context, info) =>
                SizedBox(width: 100, height: 50, child: Text('G$generation')),
            enableTextSelection: false,
          ),
        ),
      );
      expect(counter.builds, 1);
      expect(find.text('G0'), findsOneWidget);

      final host = tester.state<_HostState>(find.byType(_Host));
      for (var i = 0; i < 3; i++) {
        host.rebuild();
        await tester.pump();
      }
      expect(counter.builds, 1);
      // A new builder closure rebuilds the placeholder, not the message.
      expect(find.text('G0'), findsNothing);
      expect(find.text('G3'), findsOneWidget);

      // The paragraph spans the view; tap the link text at its start.
      await tester.tapAt(
        tester.getTopLeft(find.textContaining('Link')) + const Offset(8, 8),
      );
      expect(linkTaps, ['3:https://example.com/a']);
      await tester.tap(find.text('G3'));
      // The protocol-relative source is normalized like a link.
      expect(imageTaps, ['3:https://cdn.example.com/logo.png']);
      expect(counter.builds, 1);
    });

    testWidgets('placeholder and error builders follow a new closure', (
      tester,
    ) async {
      // A host that keeps an equal config but changes what its builders
      // return: only the widgets built by them follow, the message is not
      // rebuilt, and an unchanged (identical) builder builds nothing again.
      final counter = _CountingHandler();
      var label = 'first';
      var infoBuilds = 0;
      var errorBuilds = 0;
      final resolver = _FailingFor(
        MemoryImage(Uint8List.fromList(const [0, 1, 2, 3])),
      );
      Widget errorWidget(BuildContext context, HtmlImageInfo info, Object _) {
        errorBuilds++;
        return Text('error $label');
      }

      await tester.pumpWidget(
        _Host(
          html:
              '<x-count></x-count>'
              '<p><img src="https://example.com/a.png" width="80" height="40">'
              '</p><p><img src="https://example.com/b.png" width="80" '
              'height="40"></p>'
              '<p><img src="https://example.com/broken.png" width="80" '
              'height="40"></p>',
          configFor: (generation) => HtmlRenderConfig(
            handlers: [counter],
            imageResolver: resolver,
            blockedImageInfoBuilder: (context, info) {
              infoBuilds++;
              return Text('info $label');
            },
            // The same function every build.
            imageErrorBuilder: errorWidget,
            enableTextSelection: false,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.text('info first'), findsNWidgets(2));
      expect(find.text('error first'), findsOneWidget);
      final errorsBefore = errorBuilds;

      label = 'second';
      tester.state<_HostState>(find.byType(_Host)).rebuild();
      await tester.pump();
      expect(counter.builds, 1);
      expect(find.text('info first'), findsNothing);
      expect(find.text('info second'), findsNWidgets(2));
      // The error builder is the same function: nothing asked it again.
      expect(errorBuilds, errorsBefore);
      expect(infoBuilds, 4);
    });

    testWidgets('the deprecated blockedImageBuilder follows a new closure', (
      tester,
    ) async {
      final counter = _CountingHandler();
      var label = 'first';
      await tester.pumpWidget(
        _Host(
          html:
              '<x-count></x-count><img src="https://example.com/a.png" '
              'width="80" height="40">',
          configFor: (generation) => HtmlRenderConfig(
            handlers: [counter],
            // ignore: deprecated_member_use_from_same_package
            blockedImageBuilder: (context, src, attributes) =>
                Text('blocked $label'),
            enableTextSelection: false,
          ),
        ),
      );
      expect(find.text('blocked first'), findsOneWidget);
      label = 'second';
      tester.state<_HostState>(find.byType(_Host)).rebuild();
      await tester.pump();
      expect(find.text('blocked second'), findsOneWidget);
      expect(counter.builds, 1);
    });

    testWidgets('a new image error builder replaces a failed image', (
      tester,
    ) async {
      final counter = _CountingHandler();
      final resolver = _FailingFor(
        MemoryImage(Uint8List.fromList(const [0, 1, 2, 3])),
      );
      await tester.pumpWidget(
        _Host(
          html:
              '<x-count></x-count><img src="https://example.com/broken.png" '
              'width="80" height="40">',
          configFor: (generation) => HtmlRenderConfig(
            handlers: [counter],
            imageResolver: resolver,
            imageErrorBuilder: (context, info, error) => Text('G$generation'),
            enableTextSelection: false,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.text('G0'), findsOneWidget);
      tester.state<_HostState>(find.byType(_Host)).rebuild();
      await tester.pump();
      expect(find.text('G1'), findsOneWidget);
      expect(counter.builds, 1);
    });

    testWidgets('the default placeholder reports taps to the newest closure', (
      tester,
    ) async {
      final imageTaps = <String>[];
      await tester.pumpWidget(
        _Host(
          html:
              '<img src="https://cdn.example.com/a.png" width="80" '
              'height="40" alt="A">',
          configFor: (generation) => HtmlRenderConfig(
            onImageInfoTap: (info) => imageTaps.add('$generation'),
            enableTextSelection: false,
          ),
        ),
      );
      tester.state<_HostState>(find.byType(_Host)).rebuild();
      await tester.pump();
      await tester.tap(find.byType(HtmlImagePlaceholder));
      expect(imageTaps, ['1']);
    });

    testWidgets('a rejected message reaches contentLimitBuilder typed', (
      tester,
    ) async {
      HtmlContentLimitException? limit;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html: '<p>${'x' * 200}</p>',
              config: HtmlRenderConfig(
                maxHtmlCharacters: 50,
                maxDataUriCharacters: 10,
                contentLimitBuilder: (context, exception) {
                  limit = exception;
                  return const Text('Too large');
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('Too large'), findsOneWidget);
      expect(limit?.limit, HtmlContentLimit.htmlCharacters);
      expect(limit?.allowed, 50);
      expect(limit!.observed, greaterThan(50));
    });

    testWidgets('inline data images use their own allowance in the view', (
      tester,
    ) async {
      final payload = 'A' * 400;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html: '<p>Hello</p><img src="data:image/png;base64,$payload">',
              config: const HtmlRenderConfig(
                maxHtmlCharacters: 200,
                maxDataUriCharacters: 1000,
                enableTextSelection: false,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Email content is too large to render.'), findsNothing);
      expect(find.textContaining('Hello'), findsOneWidget);
    });
  });

  group('image sources use the URL normalizer', () {
    test('like links, with data URLs left untouched', () {
      expect(
        htmlImageSourceForLoading(' //cdn.example.com/a.png '),
        'https://cdn.example.com/a.png',
      );
      expect(
        htmlImageSourceForLoading('HTTPS:\\\\Bücher.example\\img/a\n.png'),
        'https://xn--bcher-kva.example/img/a.png',
      );
      expect(
        htmlImageSourceForLoading('https://cdn.example.com/a.png'),
        HtmlLinkInfo.fromHref('https://cdn.example.com/a.png', text: '').url,
      );
      expect(htmlImageSourceForLoading('cid:logo@x'), 'cid:logo@x');
      const data = 'data:image/png;base64,iVBO\nRw0K';
      expect(htmlImageSourceForLoading(' $data '), data);
    });
  });
}

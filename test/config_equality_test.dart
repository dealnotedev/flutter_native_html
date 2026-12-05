import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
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
          // Deliberately a new, non-const config on every build.
          config: widget.configFor(generation),
        ),
      ),
    ),
  );
}

void main() {
  group('HtmlRenderConfig equality', () {
    test('equal fields are equal; callbacks compare by presence', () {
      final a = HtmlRenderConfig(
        onLinkTap: (_, _) {},
        baseFontSize: 16,
        handlers: const [],
        selection: HtmlSelectionConfig(onSelectionChanged: (_) {}),
      );
      final b = HtmlRenderConfig(
        onLinkTap: (_, _) {},
        baseFontSize: 16,
        handlers: const [],
        selection: HtmlSelectionConfig(onSelectionChanged: (_) {}),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const HtmlRenderConfig(baseFontSize: 16)));
      expect(a, isNot(b.copyWith(baseFontSize: 17)));
      expect(a, isNot(b.copyWith(clearOnLinkTap: true)));
      expect(
        const HtmlRenderConfig(linkColor: Color(0xff112233)),
        isNot(const HtmlRenderConfig(linkColor: Color(0xff112234))),
      );
    });

    test('handlers compare element-wise', () {
      final handler = _CountingHandler();
      expect(
        HtmlRenderConfig(handlers: [handler]),
        HtmlRenderConfig(handlers: [handler]),
      );
      expect(
        HtmlRenderConfig(handlers: [handler]),
        isNot(HtmlRenderConfig(handlers: [_CountingHandler()])),
      );
    });

    test('fitToWidth and the overflow strategy are one setting', () {
      const fit = HtmlRenderConfig(fitToWidth: true);
      expect(fit.overflow, HtmlOverflowStrategy.fitToWidth);
      expect(
        fit,
        const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
      );
      expect(const HtmlRenderConfig().overflow, HtmlOverflowStrategy.clip);
      expect(
        fit.copyWith(fitToWidth: false).overflow,
        HtmlOverflowStrategy.clip,
      );
      expect(
        const HtmlRenderConfig().copyWith(fitToWidth: true).fitToWidth,
        isTrue,
      );
      expect(
        fit
            .copyWith(overflow: HtmlOverflowStrategy.horizontalScroll)
            .fitToWidth,
        isFalse,
      );
    });
  });

  group('typed copyWith', () {
    test('null keeps a value and clear flags reset nullable fields', () {
      final config = HtmlRenderConfig(
        onLinkTap: (_, _) {},
        onImageTap: (_, _) {},
        blockedImageBuilder: (_, _, _) => const SizedBox(),
        defaultColor: const Color(0xff123456),
        defaultFontFamily: 'Example Sans',
        linkColor: const Color(0xff654321),
        brightness: Brightness.dark,
        autoLinkColor: const Color(0xff0000ff),
        maxImageWidth: 300,
        maxImageHeight: 200,
        zoom: const HtmlZoomConfig(),
        selection: const HtmlSelectionConfig(enabled: false),
        documentDirection: TextDirection.rtl,
        onError: (_, _) {},
        errorBuilder: (_, _, _) => const SizedBox(),
        contentLimitBuilder: (_, _) => const SizedBox(),
      );
      final kept = config.copyWith();
      expect(kept, config);
      expect(kept.defaultFontFamily, 'Example Sans');
      expect(kept.maxImageHeight, 200);

      final cleared = config.copyWith(
        clearOnLinkTap: true,
        clearOnImageTap: true,
        clearBlockedImageBuilder: true,
        clearDefaultColor: true,
        clearDefaultFontFamily: true,
        clearLinkColor: true,
        clearBrightness: true,
        clearAutoLinkColor: true,
        clearMaxImageWidth: true,
        clearMaxImageHeight: true,
        clearZoom: true,
        clearSelection: true,
        clearDocumentDirection: true,
        clearOnError: true,
        clearErrorBuilder: true,
        clearContentLimitBuilder: true,
      );
      expect(cleared.onLinkTap, isNull);
      expect(cleared.onImageTap, isNull);
      expect(cleared.blockedImageBuilder, isNull);
      expect(cleared.defaultColor, isNull);
      expect(cleared.defaultFontFamily, isNull);
      expect(cleared.linkColor, isNull);
      expect(cleared.brightness, isNull);
      expect(cleared.autoLinkColor, isNull);
      expect(cleared.maxImageWidth, isNull);
      expect(cleared.maxImageHeight, isNull);
      expect(cleared.zoom, isNull);
      expect(cleared.selection, isNull);
      expect(cleared.documentDirection, isNull);
      expect(cleared.onError, isNull);
      expect(cleared.errorBuilder, isNull);
      expect(cleared.contentLimitBuilder, isNull);
      expect(cleared, const HtmlRenderConfig());
    });

    test('onRenderReport compares by presence and can be cleared', () {
      final config = HtmlRenderConfig(onRenderReport: (_) {});
      expect(config, HtmlRenderConfig(onRenderReport: (_) {}));
      expect(
        config.hashCode,
        HtmlRenderConfig(onRenderReport: (_) {}).hashCode,
      );
      expect(config, isNot(const HtmlRenderConfig()));
      void callback(HtmlRenderReport report) {}
      expect(
        const HtmlRenderConfig()
            .copyWith(onRenderReport: callback)
            .onRenderReport,
        same(callback),
      );
      expect(config.copyWith().onRenderReport, same(config.onRenderReport));
      final cleared = config.copyWith(clearOnRenderReport: true);
      expect(cleared.onRenderReport, isNull);
      expect(cleared, const HtmlRenderConfig());
    });

    test('font loaders compare by presence and can be cleared', () {
      const base = HtmlRenderConfig();
      final a = base.copyWith(fontLoader: HtmlFontRequest.loadWithPolicy);
      final b = base.copyWith(fontLoader: (_) async => null);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(base));
      expect(a.copyWith(clearFontLoader: true), base);
    });

    test('image callbacks and builders compare by presence', () {
      HtmlRenderConfig withImageHooks() => HtmlRenderConfig(
        onImageLongPress: (_) {},
        onImageSecondaryTap: (_) {},
        onImageError: (_, _) {},
        imageLoadingBuilder: (_, _, _) => const SizedBox(),
        onImageReport: (_) {},
        svgBuilder: (_, _) => null,
      );
      final a = withImageHooks();
      final b = withImageHooks();
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == const HtmlRenderConfig(), isFalse);
      for (final cleared in [
        a.copyWith(clearOnImageLongPress: true),
        a.copyWith(clearOnImageSecondaryTap: true),
        a.copyWith(clearOnImageError: true),
        a.copyWith(clearImageLoadingBuilder: true),
        a.copyWith(clearOnImageReport: true),
        a.copyWith(clearSvgBuilder: true),
      ]) {
        expect(cleared == a, isFalse);
      }
      final none = a.copyWith(
        clearOnImageLongPress: true,
        clearOnImageSecondaryTap: true,
        clearOnImageError: true,
        clearImageLoadingBuilder: true,
        clearOnImageReport: true,
        clearSvgBuilder: true,
      );
      expect(none.onImageLongPress, isNull);
      expect(none.onImageSecondaryTap, isNull);
      expect(none.onImageError, isNull);
      expect(none.imageLoadingBuilder, isNull);
      expect(none.onImageReport, isNull);
      expect(none.svgBuilder, isNull);
      expect(none, const HtmlRenderConfig());
      expect(a.copyWith().svgBuilder, isNotNull);
    });

    test('imageLoading compares by value', () {
      const config = HtmlRenderConfig(
        imageLoading: HtmlImageLoading(decodeDistance: 800),
      );
      expect(
        config,
        const HtmlRenderConfig(
          imageLoading: HtmlImageLoading(decodeDistance: 800),
        ),
      );
      expect(config == const HtmlRenderConfig(), isFalse);
      expect(
        config.copyWith(imageLoading: const HtmlImageLoading()),
        const HtmlRenderConfig(),
      );
      expect(const HtmlRenderConfig().imageLoading, const HtmlImageLoading());
      expect(
        HtmlImageLoading.eager,
        const HtmlImageLoading(
          deferDecoding: false,
          releaseDistance: double.infinity,
        ),
      );
    });

    test('link, base URL and host style fields copy, clear and compare', () {
      Map<String, String>? styles(dom.Element element) => null;
      final config = HtmlRenderConfig(
        linkHitArea: HtmlLinkHitArea.buttonCells,
        baseUri: Uri.parse('https://mail.example.com/m/1'),
        userStyleSheet: 'p { margin: 0 }',
        customStylesBuilder: styles,
        fontFamilyFallback: const ['AppEmoji'],
      );
      final kept = config.copyWith();
      expect(kept, config);
      expect(kept.hashCode, config.hashCode);
      expect(kept.linkHitArea, HtmlLinkHitArea.buttonCells);
      expect(kept.baseUri, Uri.parse('https://mail.example.com/m/1'));
      expect(kept.customStylesBuilder, styles);

      // Value equality for the URL, the sheet text and the family list.
      expect(
        config,
        HtmlRenderConfig(
          linkHitArea: HtmlLinkHitArea.buttonCells,
          baseUri: Uri.parse('https://mail.example.com/m/1'),
          userStyleSheet: ['p { margin:', ' 0 }'].join(),
          customStylesBuilder: styles,
          fontFamilyFallback: ['App', 'Emoji'].join().split(','),
        ),
      );
      expect(
        config,
        isNot(config.copyWith(linkHitArea: HtmlLinkHitArea.borderBox)),
      );
      expect(
        config,
        isNot(config.copyWith(baseUri: Uri.parse('https://other.example.com'))),
      );
      expect(config, isNot(config.copyWith(userStyleSheet: 'p {}')));
      expect(config, isNot(config.copyWith(fontFamilyFallback: const [])));
      expect(
        config,
        isNot(config.copyWith(customStylesBuilder: (element) => null)),
      );

      final cleared = config.copyWith(
        linkHitArea: HtmlLinkHitArea.borderBox,
        clearBaseUri: true,
        clearUserStyleSheet: true,
        clearCustomStylesBuilder: true,
        fontFamilyFallback: const [],
      );
      expect(cleared.baseUri, isNull);
      expect(cleared.userStyleSheet, isNull);
      expect(cleared.customStylesBuilder, isNull);
      expect(cleared, const HtmlRenderConfig());
    });

    test('controller fields: content size, fragments, scrollable blocks', () {
      // onContentSizeChanged compares by presence and can be cleared.
      final sized = HtmlRenderConfig(onContentSizeChanged: (_) {});
      expect(sized, HtmlRenderConfig(onContentSizeChanged: (_) {}));
      expect(
        sized.hashCode,
        HtmlRenderConfig(onContentSizeChanged: (_) {}).hashCode,
      );
      expect(sized, isNot(const HtmlRenderConfig()));
      void callback(Size size) {}
      expect(
        const HtmlRenderConfig()
            .copyWith(onContentSizeChanged: callback)
            .onContentSizeChanged,
        same(callback),
      );
      expect(
        sized.copyWith().onContentSizeChanged,
        same(sized.onContentSizeChanged),
      );
      final cleared = sized.copyWith(clearOnContentSizeChanged: true);
      expect(cleared.onContentSizeChanged, isNull);
      expect(cleared, const HtmlRenderConfig());

      // followFragmentLinks compares by value (true by default).
      expect(const HtmlRenderConfig().followFragmentLinks, isTrue);
      const unfollowed = HtmlRenderConfig(followFragmentLinks: false);
      expect(unfollowed, const HtmlRenderConfig(followFragmentLinks: false));
      expect(unfollowed, isNot(const HtmlRenderConfig()));
      expect(unfollowed.hashCode, isNot(const HtmlRenderConfig().hashCode));
      expect(unfollowed.copyWith().followFragmentLinks, isFalse);
      expect(
        unfollowed.copyWith(followFragmentLinks: true),
        const HtmlRenderConfig(),
      );

      // scrollableBlocks is an overflow strategy of its own.
      const blocks = HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.scrollableBlocks,
      );
      expect(blocks.fitToWidth, isFalse);
      expect(blocks, isNot(const HtmlRenderConfig()));
      expect(
        blocks.copyWith(),
        const HtmlRenderConfig(overflow: HtmlOverflowStrategy.scrollableBlocks),
      );
      expect(
        blocks.copyWith(overflow: HtmlOverflowStrategy.clip),
        const HtmlRenderConfig(),
      );
    });

    test('imageMaxHeight is a deprecated alias of maxImageHeight', () {
      // ignore: deprecated_member_use_from_same_package
      const legacy = HtmlRenderConfig(imageMaxHeight: 120);
      expect(legacy.maxImageHeight, 120);
      // ignore: deprecated_member_use_from_same_package
      expect(legacy.imageMaxHeight, 120);
      expect(legacy, const HtmlRenderConfig(maxImageHeight: 120));
      expect(
        // ignore: deprecated_member_use_from_same_package
        const HtmlRenderConfig().copyWith(imageMaxHeight: 80).maxImageHeight,
        80,
      );
    });
  });

  group('HtmlEmailView render cache', () {
    testWidgets('an equal non-const config causes zero document rebuilds', (
      tester,
    ) async {
      final counter = _CountingHandler();
      final handlers = [counter];
      final taps = <String>[];
      await tester.pumpWidget(
        _Host(
          html:
              '<x-count></x-count><p><a href="https://example.com/a">Link</a></p>',
          configFor: (generation) => HtmlRenderConfig(
            // A fresh list and closure every build.
            handlers: List.of(handlers),
            onLinkTap: (url, _) => taps.add('$generation:$url'),
            enableTextSelection: false,
          ),
        ),
      );
      expect(counter.builds, 1);
      final documentBuilds = HtmlEmailView.debugDocumentBuildCount;

      final host = tester.state<_HostState>(find.byType(_Host));
      for (var i = 0; i < 5; i++) {
        host.rebuild();
        await tester.pump();
      }
      expect(counter.builds, 1);
      expect(HtmlEmailView.debugDocumentBuildCount, documentBuilds);

      // The callback is read at tap time: the newest closure handles it.
      await tester.tap(find.textContaining('Link'));
      expect(taps, ['5:https://example.com/a']);
      expect(counter.builds, 1);
    });

    testWidgets('a config that changes rendering rebuilds once', (
      tester,
    ) async {
      final counter = _CountingHandler();
      await tester.pumpWidget(
        _Host(
          html: '<x-count></x-count><p>Body</p>',
          configFor: (generation) => HtmlRenderConfig(
            handlers: [counter],
            baseFontSize: generation == 0 ? 14 : 18,
          ),
        ),
      );
      expect(counter.builds, 1);
      final host = tester.state<_HostState>(find.byType(_Host));
      host.rebuild();
      await tester.pump();
      expect(counter.builds, 2);
      host.rebuild();
      await tester.pump();
      expect(counter.builds, 2);
    });
  });
}

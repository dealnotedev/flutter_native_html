import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/network_sentinel.dart';

typedef PrivacyEntryPoint =
    Future<void> Function(WidgetTester, String, HtmlRenderConfig);

Future<void> _view(WidgetTester tester, Widget child) =>
    tester.pumpWidget(htmlEmailTestHost(child, width: 375));

Future<void> _sliver(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: CustomScrollView(slivers: [child])));

Future<PreparedHtmlEmail> _prepare(
  WidgetTester tester,
  String html,
  HtmlRenderConfig config,
) async => (await tester.runAsync(
  () => prepareHtmlEmail(html, config: config, analyze: true),
))!;

final kPrivacyEntryPoints = <String, PrivacyEntryPoint>{
  'HTML view': (tester, html, config) =>
      _view(tester, HtmlEmailView(html: html, config: config)),
  'background view': (tester, html, config) => _view(
    tester,
    HtmlEmailView(
      html: html,
      config: config.copyWith(
        preparation: const HtmlPreparationConfig(minCharacters: 0),
      ),
    ),
  ),
  'document view': (tester, html, config) => _view(
    tester,
    HtmlEmailView.document(
      document: HtmlEmailParser.fromConfig(config).parse(html),
      config: config,
    ),
  ),
  'prepared view': (tester, html, config) async => _view(
    tester,
    HtmlEmailView.prepared(
      prepared: await _prepare(tester, html, config),
      config: config,
    ),
  ),
  'future view': (tester, html, config) async {
    final prepared = await _prepare(tester, html, config);
    await _view(
      tester,
      HtmlEmailView.future(future: Future.value(prepared), config: config),
    );
  },
  'plain text view': (tester, html, config) => _view(
    tester,
    HtmlEmailView.plainText(
      'Visible synthetic https://example.test/a http://img.example.test/x\n$html',
      config: config,
    ),
  ),
  'HTML sliver': (tester, html, config) =>
      _sliver(tester, SliverHtmlEmail(html: html, config: config)),
  'prepared sliver': (tester, html, config) async => _sliver(
    tester,
    SliverHtmlEmail.prepared(
      prepared: await _prepare(tester, html, config),
      config: config,
    ),
  ),
  'future sliver': (tester, html, config) async {
    final prepared = await _prepare(tester, html, config);
    await _sliver(
      tester,
      SliverHtmlEmail.future(future: Future.value(prepared), config: config),
    );
  },
  'self-scrolling email': (tester, html, config) async {
    final scroll = ScrollController();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailScrollView(
            html: '$html${'<p>Scroll content</p>' * 80}',
            config: config,
            scrollController: scroll,
          ),
        ),
      );
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
    } finally {
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
    }
  },
  'synchronous analysis': (tester, html, config) async =>
      analyzeHtmlEmail(html, config: config),
  'background analysis': (tester, html, config) async {
    await tester.runAsync(
      () => analyzeHtmlEmailInIsolate(html, config: config),
    );
  },
  'parsed analysis': (tester, html, config) async => analyzeParsedEmail(
    HtmlEmailParser.fromConfig(config).parse(html),
    config: config,
  ),
  'plain text extraction': (tester, html, config) async =>
      extractHtmlPlainText(HtmlEmailParser.fromConfig(config).parse(html)),
  'background preparation alone': (tester, html, config) async {
    await _prepare(tester, html, config);
  },
  'sanitized serialization and render': (tester, html, config) async {
    final parsed = HtmlEmailParser(
      sanitizer: const HtmlSanitizer.forSerialization(),
    ).parse(html);
    final safe = parsed.root.outerHtml;
    final noLinks = safe.replaceAll(
      RegExp(r'''<a\b[^>]*\bhref="https?://[^"]+"[^>]*>'''),
      '<a>',
    );
    expect(noLinks, isNot(contains('img.example.test')));
    expect(noLinks, isNot(contains('127.0.0.1')));
    await _view(tester, HtmlEmailView(html: safe, config: config));
  },
  'controller commands and capture': (tester, html, config) async {
    final controller = HtmlEmailController();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    try {
      await _view(
        tester,
        HtmlEmailView(html: html, config: config, controller: controller),
      );
      expect(controller.plainText, contains('Visible synthetic'));
      controller.find('Visible');
      controller.selectAll();
      await tester.pump();
      await controller.copySelection();
      await tester.pumpAndSettle();
      final images = await tester.runAsync(
        () => controller
            .captureImages(pixelRatio: 1)
            .timeout(const Duration(seconds: 3)),
      );
      expect(images, isNotEmpty);
      for (final image in images ?? const []) {
        image.dispose();
      }
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  },
  'dark view': (tester, html, config) => tester.pumpWidget(
    htmlEmailTestHost(
      HtmlEmailView(
        html: html,
        config: config.copyWith(colorMode: HtmlEmailColorMode.auto),
      ),
      brightness: Brightness.dark,
    ),
  ),
  for (final strategy in [
    HtmlOverflowStrategy.fitToWidth,
    HtmlOverflowStrategy.horizontalScroll,
    HtmlOverflowStrategy.scrollableBlocks,
  ])
    strategy.name: (tester, html, config) => _view(
      tester,
      HtmlEmailView(
        html: html,
        config: config.copyWith(overflow: strategy),
      ),
    ),
  'zoomed view': (tester, html, config) async {
    final controller = HtmlZoomController();
    try {
      await _view(
        tester,
        HtmlEmailView(
          html: html,
          config: config.copyWith(zoom: const HtmlZoomConfig()),
          zoomController: controller,
        ),
      );
      final zoomed = controller.zoomTo(2);
      await tester.pumpAndSettle();
      await zoomed;
    } finally {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  },
  'quote folding': (tester, html, config) async {
    final controller = HtmlQuotedTextController();
    try {
      await _view(
        tester,
        HtmlEmailView(
          html: html,
          config: config.copyWith(quotedText: const HtmlQuotedTextConfig()),
          quotedTextController: controller,
        ),
      );
      controller.expandAll();
      await tester.pump();
    } finally {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  },
  'content limit fallback': (tester, html, config) => _view(
    tester,
    HtmlEmailView(html: html, config: config.copyWith(maxDomNodes: 1)),
  ),
  'error boundary': (tester, html, config) async {
    await _view(
      tester,
      HtmlEmailView(
        html: '<x-error>Fallback</x-error>$html',
        config: config.copyWith(handlers: const [_ThrowingHandler()]),
      ),
    );
    expect(tester.takeException(), isA<StateError>());
    expect(renderedText(tester), contains('Fallback'));
    expect(find.byType(ErrorWidget), findsNothing);
  },
};

class _ThrowingHandler extends HtmlElementHandler {
  const _ThrowingHandler();

  @override
  Set<String> get tags => const {'x-error'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      throw StateError('Synthetic renderer failure');
}

void main() {
  for (final entry in kPrivacyEntryPoints.entries) {
    testWidgets('${entry.key} stays offline under every blocked policy', (
      tester,
    ) async {
      final sentinel = await NetworkSentinel.start(tester);
      try {
        final proxy = HtmlImageProxy(
          Uri.parse('http://${sentinel.loopbackHost}/proxy'),
        );
        final policies = <String, HtmlRemoteImagePolicy?>{
          'default': null,
          'block local': const HtmlRemoteImagePolicy(
            mode: HtmlRemoteImageMode.block,
            blockPrivateNetworks: false,
          ),
          'allowlist': const HtmlRemoteImagePolicy(
            mode: HtmlRemoteImageMode.allowListed,
            allowedHosts: {'allowed.example.com'},
          ),
          'blocked proxy': HtmlRemoteImagePolicy(
            mode: HtmlRemoteImageMode.block,
            urlRewriter: proxy,
          ),
        };
        for (final host in ['img.example.test', sentinel.loopbackHost]) {
          final html = readSyntheticFixture(
            'privacy_everything.html',
            host: host,
          );
          for (final policy in policies.entries) {
            final attached = <String>[];
            final reports = <HtmlImageReport>[];
            final config = policy.value == null
                ? HtmlRenderConfig(onImageReport: reports.add)
                : HtmlRenderConfig(
                    onImageReport: reports.add,
                    imageResolver: DefaultHtmlImageResolver(
                      remoteImages: policy.value,
                      attachmentLoader: (id) async {
                        attached.add(id);
                        return null;
                      },
                    ),
                  );
            await entry.value(tester, html, config);
            await sentinel.settle(tester, frames: 4);
            sentinel.expectNoNetwork(
              reason: '${entry.key}, $host, ${policy.key}',
            );
            expect(attached, everyElement('fixture@example.test'));
            if (const {
              'HTML view',
              'document view',
              'prepared view',
              'future view',
            }.contains(entry.key)) {
              expect(reports, isNotEmpty);
              expect(reports.last.hasBlockedRemoteContent, isTrue);
              expect(
                reports.last.blockedHosts,
                contains(Uri.parse('http://$host').host),
              );
            }
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          }
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        await sentinel.stop(tester);
      }
    });
  }
}

@Tags(['leak'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

import '../support/fake_images.dart';
import '../support/hosts.dart';
import '../support/leak_testing.dart';
import '../support/network_sentinel.dart';
import '../support/resource_sentinel.dart';
import '../support/synthetic_emails.dart';

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  await expectNoLiveResources(tester);
}

void main() {
  testWidgets('routed messages release their document work and views', (
    tester,
  ) async {
    final pagination = PageController();
    try {
      await tester.runAsync(FakeImages.init);
      await tester.pumpWidget(
        MaterialApp(
          home: PageView.builder(
            controller: pagination,
            itemCount: 8,
            itemBuilder: (context, index) => SingleChildScrollView(
              child: HtmlEmailView(
                html:
                    '<h2>Message $index</h2>'
                    '<img src="https://img.example.test/$index" width="20" height="20">'
                    '${syntheticThread(20)}',
                config: const HtmlRenderConfig(
                  imageResolver: FakeRemoteResolver(allowed: true),
                  quotedText: HtmlQuotedTextConfig(),
                ),
              ),
            ),
          ),
        ),
      );
      for (final index in [1, 3, 5, 7, 0]) {
        pagination.jumpToPage(index);
        await tester.pump();
      }
    } finally {
      await _dispose(tester);
      pagination.dispose();
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
      FakeImages.dispose();
      await tester.pump();
    }
  }, experimentalLeakTesting: leakTracked());

  testWidgets('rebuilds recycle images and document state', (tester) async {
    final html = syntheticNewsletter(6);
    final controller = HtmlEmailController();
    final zoom = HtmlZoomController();
    try {
      for (var index = 0; index < 20; index++) {
        await tester.pumpWidget(
          htmlEmailTestHost(
            HtmlEmailView(
              html: html,
              controller: controller,
              zoomController: zoom,
              config: const HtmlRenderConfig(
                colorMode: HtmlEmailColorMode.auto,
                zoom: HtmlZoomConfig(),
              ),
            ),
            width: index.isOdd ? 680 : 375,
            brightness: index.isOdd ? Brightness.dark : Brightness.light,
            textScale: index.isOdd ? 1.3 : 1,
          ),
        );
        controller.find('field');
        controller.clearFind();
      }
    } finally {
      await _dispose(tester);
      zoom.dispose();
      controller.dispose();
    }
  }, experimentalLeakTesting: leakTracked());

  testWidgets('detach and reattach releases document controller resources', (
    tester,
  ) async {
    final email = HtmlEmailController();
    final quote = HtmlQuotedTextController();
    final zoom = HtmlZoomController();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    try {
      for (final word in ['First', 'Second']) {
        await tester.pumpWidget(
          htmlEmailTestHost(
            HtmlEmailView(
              html:
                  '<p>$word message</p><blockquote type="cite">Past text</blockquote>',
              controller: email,
              quotedTextController: word == 'First' ? quote : null,
              zoomController: word == 'First' ? zoom : null,
              config: const HtmlRenderConfig(
                zoom: HtmlZoomConfig(),
                quotedText: HtmlQuotedTextConfig(
                  collapse: HtmlQuoteCollapse.all,
                ),
                imageResolver: FakeRemoteResolver(),
              ),
            ),
          ),
        );
        expect((await email.find(word)).matchCount, 1);
        email.clearFind();
        expect(email.selectAll(), isTrue);
        await tester.pump();
        expect(await email.copySelection(), isTrue);
        email.loadRemoteImages();
        email.quotedText.expandAll();
        await tester.pumpAndSettle();
        final images = (await tester.runAsync(
          () => email
              .captureImages(pixelRatio: 1)
              .timeout(const Duration(seconds: 3)),
        ))!;
        try {
          expect(images, isNotEmpty);
        } finally {
          for (final image in images) {
            image.dispose();
          }
        }
        await _dispose(tester);
        expect(email.isAttached, isFalse);
      }
    } finally {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await _dispose(tester);
      email.dispose();
      quote.dispose();
      zoom.dispose();
    }
  }, experimentalLeakTesting: leakTracked());

  testWidgets('disposing a view cancels a live loopback image request', (
    tester,
  ) async {
    final sentinel = await NetworkSentinel.start(tester, holdResponses: true);
    try {
      await pumpHtmlEmail(
        tester,
        '<img src="http://${sentinel.loopbackHost}/pending" width="40" height="20">',
        config: const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(
            remoteImages: HtmlRemoteImagePolicy(
              mode: HtmlRemoteImageMode.allow,
              blockPrivateNetworks: false,
            ),
          ),
        ),
      );
      await sentinel.settle(tester);
      expect(sentinel.requestedPaths, {'/pending'});
      expect(debugHtmlImageFetches.any((fetch) => fetch.scopes > 0), isTrue);
      await _dispose(tester);
      expect(debugHtmlImageFetches, isEmpty);
    } finally {
      try {
        await _dispose(tester);
      } finally {
        await sentinel.stop(tester);
      }
    }
  }, experimentalLeakTesting: leakTracked());

  testWidgets(
    'late completion of a disposed future and cancelled preparation',
    (tester) async {
      final promise = Completer<PreparedHtmlEmail>();
      await tester.pumpWidget(
        htmlEmailTestHost(HtmlEmailView.future(future: promise.future)),
      );
      await tester.pumpWidget(const SizedBox());
      promise.complete(prepareHtmlEmailSync('<p>Late completion</p>'));
      final token = HtmlPreparationCancelToken();
      await tester.runAsync(() async {
        final pending = expectLater(
          prepareHtmlEmail(syntheticThread(400), cancelToken: token),
          throwsA(isA<HtmlPreparationCancelledException>()),
        );
        token.cancel();
        await pending;
      });
      await _dispose(tester);
    },
    experimentalLeakTesting: leakTracked(),
  );

  testWidgets('a lazy viewport recycles a long thread', (tester) async {
    final scroll = ScrollController();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailScrollView(
            html: syntheticThread(3000),
            scrollController: scroll,
            config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
          ),
        ),
      );
      for (final fraction in [0.3, 0.7, 0.2, 0.0]) {
        scroll.jumpTo(scroll.position.maxScrollExtent * fraction);
        await tester.pump();
      }
      final state = tester.state<State<SliverHtmlEmail>>(
        find.byType(SliverHtmlEmail),
      );
      expect(SliverHtmlEmail.debugRecognizerCount(state), greaterThan(0));
      await _dispose(tester);
      expect(SliverHtmlEmail.debugRecognizerCount(state), 0);
    } finally {
      await _dispose(tester);
      scroll.dispose();
    }
  }, experimentalLeakTesting: leakTracked());

  testWidgets('plain text and both HTML fallbacks release all resources', (
    tester,
  ) async {
    await tester.pumpWidget(
      htmlEmailTestHost(HtmlEmailView.plainText(syntheticPlainText(3))),
    );
    await pumpHtmlEmail(
      tester,
      syntheticThread(20),
      config: const HtmlRenderConfig(maxDomNodes: 5),
    );
    await pumpHtmlEmail(
      tester,
      '<p>Fallback message</p><x-error></x-error>',
      config: const HtmlRenderConfig(handlers: [_ThrowingHandler()]),
    );
    expect(tester.takeException(), isA<StateError>());
    expect(renderedText(tester), contains('Fallback message'));
    await _dispose(tester);
  }, experimentalLeakTesting: leakTracked());
}

class _ThrowingHandler extends HtmlElementHandler {
  const _ThrowingHandler();

  @override
  Set<String> get tags => const {'x-error'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      throw StateError('Synthetic renderer failure');
}

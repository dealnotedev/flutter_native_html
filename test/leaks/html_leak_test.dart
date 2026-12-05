@Tags(['leak'])
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_images.dart';
import '../support/hosts.dart';
import '../support/leak_testing.dart';
import '../support/resource_sentinel.dart';
import '../support/synthetic_emails.dart';

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  await expectNoLiveResources(tester);
}

void main() {
  testWidgets(
    'routed messages release their document work and views',
    (tester) async {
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
    },
    experimentalLeakTesting: leakTracked(
      knownNotDisposed: {for (final type in kKnownHtmlLeaks.keys) type: 6},
    ),
  );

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
          ),
        ),
      );
      for (final fraction in [0.3, 0.7, 0.2, 0.0]) {
        scroll.jumpTo(scroll.position.maxScrollExtent * fraction);
        await tester.pump();
      }
    } finally {
      await _dispose(tester);
      scroll.dispose();
    }
  }, experimentalLeakTesting: leakTracked());

  testWidgets('plain text and rejected HTML release all resources', (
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
    await _dispose(tester);
  }, experimentalLeakTesting: leakTracked());
}

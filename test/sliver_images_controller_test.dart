import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

class _DefaultCountingResolver extends DefaultHtmlImageResolver {
  const _DefaultCountingResolver();

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    if (!request.src.startsWith('https://example.test/')) {
      return super.resolveRequest(request);
    }
    if (effectiveRemoteImages.mode == HtmlRemoteImageMode.block) {
      return const HtmlImageResolution.blocked();
    }
    return HtmlImageResolution.image(CountingImageProvider(request.src));
  }
}

void main() {
  setUpAll(FakeImages.init);
  setUp(() {
    CountingImageProvider.reset();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  testWidgets('consent replans a dark message with an unbuilt background', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const pattern = 'https://example.test/dark-frame.png';
    final paragraphs = List.generate(100, (i) => '<p>Paragraph $i</p>').join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: scroll,
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              SliverHtmlEmail(
                controller: controller,
                config: const HtmlRenderConfig(
                  imageResolver: _DefaultCountingResolver(),
                  colorMode: HtmlEmailColorMode.dark,
                ),
                html:
                    '<body style="background:#fff">$paragraphs'
                    '<div style="background:#fff url($pattern)">'
                    '<p>Offscreen frame</p></div></body>',
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Offscreen frame', findRichText: true), findsNothing);
    expect(CountingImageProvider.loads[pattern], isNull);
    final plans = SliverHtmlEmail.debugPlanCount;

    expect(controller.loadRemoteImages(), isTrue);
    await tester.pumpAndSettle();

    expect(SliverHtmlEmail.debugPlanCount, plans + 1);
    expect(find.text('Offscreen frame', findRichText: true), findsNothing);
    for (var i = 0; i < 3; i++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
    }
    expect(CountingImageProvider.loads[pattern], 1);
    expect(SliverHtmlEmail.debugPlanCount, plans + 1);
  });

  testWidgets('consent changes mounted image slots without rebuilding chunks', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    const first = 'https://example.test/sliver-first.png';
    const last = 'https://example.test/sliver-last.png';
    final tail = List.generate(100, (i) => '<p>Paragraph $i</p>').join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: scroll,
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              SliverHtmlEmail(
                controller: controller,
                config: const HtmlRenderConfig(
                  imageResolver: FakeRemoteResolver(),
                ),
                html:
                    '<p><img src="$first" width="40" height="20"></p>'
                    '$tail<p><img src="$last" width="40" height="20"></p>',
              ),
            ],
          ),
        ),
      ),
    );
    final plans = SliverHtmlEmail.debugPlanCount;
    final chunks = SliverHtmlEmail.debugChunkBuildCount;
    expect(CountingImageProvider.totalLoads, 0);
    expect(controller.loadRemoteImages(), isTrue);
    await tester.pumpAndSettle();
    expect(CountingImageProvider.loads[first], 1);
    expect(CountingImageProvider.loads[last], isNull);
    expect(SliverHtmlEmail.debugPlanCount, plans);
    expect(SliverHtmlEmail.debugChunkBuildCount, chunks);

    for (var i = 0; i < 3; i++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
    }
    expect(CountingImageProvider.loads[last], 1);
    expect(SliverHtmlEmail.debugPlanCount, plans);
  });
}

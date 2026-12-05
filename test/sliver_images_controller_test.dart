import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

void main() {
  setUpAll(FakeImages.init);
  setUp(() {
    CountingImageProvider.reset();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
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
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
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

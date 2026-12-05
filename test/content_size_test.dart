import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

void main() {
  setUpAll(FakeImages.init);

  Widget host(
    String html, {
    required double width,
    HtmlRenderConfig config = const HtmlRenderConfig(),
    HtmlEmailController? controller,
  }) => MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(
          child: HtmlEmailView(
            html: html,
            config: config,
            controller: controller,
          ),
        ),
      ),
    ),
  );

  testWidgets('reported after the first layout and on changes', (tester) async {
    final sizes = <Size>[];
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final config = HtmlRenderConfig(onContentSizeChanged: sizes.add);
    const html = '<p>alpha beta gamma delta epsilon zeta eta theta</p>';
    await tester.pumpWidget(
      host(html, width: 300, config: config, controller: controller),
    );
    await tester.pump();
    expect(sizes, hasLength(1));
    expect(sizes.single.width, 300);
    expect(sizes.single.height, greaterThan(0));
    expect(sizes.single.runtimeType, Size);
    expect(controller.contentSize.value, sizes.single);
    expect(tester.getSize(find.byType(HtmlEmailView)), sizes.single);

    // The same size is not reported again.
    await tester.pumpWidget(
      host(html, width: 300, config: config, controller: controller),
    );
    await tester.pump();
    expect(sizes, hasLength(1));

    // A narrower width wraps the text: another size.
    await tester.pumpWidget(
      host(html, width: 120, config: config, controller: controller),
    );
    await tester.pump();
    expect(sizes, hasLength(2));
    expect(sizes.last.width, 120);
    expect(sizes.last.height, greaterThan(sizes.first.height));
    expect(controller.contentSize.value, sizes.last);
  });

  testWidgets('an image that loads resizes the content', (tester) async {
    final sizes = <Size>[];
    final gate = Completer<void>();
    await tester.pumpWidget(
      host(
        '<p><img src="https://example.com/a.png"></p><p>text</p>',
        width: 300,
        config: HtmlRenderConfig(
          imageResolver: _GatedResolver(gate),
          onContentSizeChanged: sizes.add,
        ),
      ),
    );
    await tester.pump();
    expect(sizes, hasLength(1));
    gate.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(sizes, hasLength(2));
    expect(sizes.last.height, greaterThan(sizes.first.height));
  });

  testWidgets('pinch zoom does not change it', (tester) async {
    final sizes = <Size>[];
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      host(
        '<p>alpha</p>',
        width: 300,
        controller: controller,
        config: HtmlRenderConfig(
          zoom: const HtmlZoomConfig(maxScale: 3),
          onContentSizeChanged: sizes.add,
        ),
      ),
    );
    await tester.pump();
    expect(sizes, hasLength(1));
    controller.zoom.zoomTo(2);
    await tester.pump();
    await tester.pump();
    expect(sizes, hasLength(1));
    expect(controller.contentSize.value, sizes.single);
  });

  testWidgets('a new closure does not rebuild the message', (tester) async {
    final first = <Size>[];
    final second = <Size>[];
    await tester.pumpWidget(
      host(
        '<p>alpha</p>',
        width: 300,
        config: HtmlRenderConfig(onContentSizeChanged: first.add),
      ),
    );
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await tester.pumpWidget(
      host(
        '<p>alpha</p>',
        width: 200,
        config: HtmlRenderConfig(onContentSizeChanged: second.add),
      ),
    );
    await tester.pump();
    // The width change reuses the build; the new closure gets the size.
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    expect(first, hasLength(1));
    expect(second.single.width, 200);
  });

  testWidgets('a rejected message reports the fallback size', (tester) async {
    final sizes = <Size>[];
    await tester.pumpWidget(
      host(
        '<p>${'word ' * 50}</p>',
        width: 300,
        config: HtmlRenderConfig(
          maxHtmlCharacters: 20,
          onContentSizeChanged: sizes.add,
        ),
      ),
    );
    await tester.pump();
    expect(sizes, hasLength(1));
    expect(sizes.single, tester.getSize(find.byType(HtmlEmailView)));
  });

  test('compared by presence, cleared by copyWith', () {
    void a(Size _) {}
    void b(Size _) {}
    expect(
      HtmlRenderConfig(onContentSizeChanged: a),
      HtmlRenderConfig(onContentSizeChanged: b),
    );
    expect(
      HtmlRenderConfig(onContentSizeChanged: a).hashCode,
      HtmlRenderConfig(onContentSizeChanged: b).hashCode,
    );
    expect(
      HtmlRenderConfig(onContentSizeChanged: a),
      isNot(const HtmlRenderConfig()),
    );
    final config = HtmlRenderConfig(onContentSizeChanged: a);
    expect(config.copyWith().onContentSizeChanged, same(a));
    expect(config.copyWith(onContentSizeChanged: b).onContentSizeChanged, b);
    expect(
      config.copyWith(clearOnContentSizeChanged: true).onContentSizeChanged,
      isNull,
    );
  });
}

class _GatedResolver extends HtmlImageResolver {
  const _GatedResolver(this.gate);

  final Completer<void> gate;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(CountingImageProvider(src, gate: gate));
}

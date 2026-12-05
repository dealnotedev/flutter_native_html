import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, HtmlEmailController? controller) => MaterialApp(
  home: Scaffold(
    body: CustomScrollView(
      slivers: [SliverHtmlEmail(html: html, controller: controller)],
    ),
  ),
);

void main() {
  testWidgets(
    'attaching a controller preserves laid-out chunks and supports find',
    (tester) async {
      const html = '<p>First needle</p><p>Second needle</p>';
      await tester.pumpWidget(_host(html, null));
      final plans = SliverHtmlEmail.debugPlanCount;
      final chunks = SliverHtmlEmail.debugChunkBuildCount;
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(html, controller));
      expect(SliverHtmlEmail.debugPlanCount, plans);
      expect(SliverHtmlEmail.debugChunkBuildCount, chunks);
      final result = await controller.find('needle');
      expect(result.matchCount, 2);
      expect(controller.plainText, contains('First needle'));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(await controller.find('needle'), HtmlFindResult.none);
    },
  );

  testWidgets('a new source resets the controller state', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host('<p>Repeating word</p>', controller));
    expect((await controller.find('word')).matchCount, 1);
    await tester.pumpWidget(_host('<p>A second message</p>', controller));
    expect(controller.findResult, HtmlFindResult.none);
    expect(controller.plainText, 'A second message');
  });

  testWidgets('an unreached message can be searched without mounting chunks', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 8000)),
              SliverHtmlEmail(
                controller: controller,
                html: List<String>.generate(
                  200,
                  (i) => '<p>Paragraph $i needle</p>',
                ).join(),
              ),
            ],
          ),
        ),
      ),
    );
    final before = SliverHtmlEmail.debugChunkBuildCount;
    final searching = controller.find('needle');
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect((await searching).matchCount, 200);
    expect(SliverHtmlEmail.debugChunkBuildCount, before);
    expect(controller.debugHighlightRects.matches, isEmpty);
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('fragment goes to its target and skips a hidden duplicate', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    final paragraphs = List.generate(
      100,
      (index) => '<p>Paragraph $index</p>',
    ).join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            controller: scroll,
            scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
            slivers: [
              SliverHtmlEmail(
                controller: controller,
                html:
                    '<p style="display:none" id="target">Hidden</p>'
                    '<p style="display:none" id="missing">Hidden only</p>'
                    '$paragraphs'
                    '<section aria-label="Group"><p>Chunk start</p>'
                    '<p id="target">Destination</p></section>$paragraphs',
                config: const HtmlRenderConfig(followFragmentLinks: false),
              ),
            ],
          ),
        ),
      ),
    );

    expect(await controller.scrollToFragment('missing'), isFalse);
    expect(scroll.offset, 0);

    final revealing = controller.scrollToFragment('target');
    await tester.pumpAndSettle();
    expect(await revealing, isTrue);
    final destination = find.text('Destination', findRichText: true);
    expect(tester.getTopLeft(destination).dy, closeTo(0, 1));
  });
}

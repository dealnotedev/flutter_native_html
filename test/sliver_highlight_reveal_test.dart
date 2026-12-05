import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sliver_parity.dart';

void main() {
  testWidgets('find-next lays out the lazy target and converts its highlight', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    final paragraphs = List.generate(150, (i) => '<p>Paragraph $i</p>').join();
    await pumpSliverParity(
      tester,
      html:
          '<p>needle first</p>$paragraphs'
          '<p>needle last</p>$paragraphs',
      controller: controller,
      asSliver: true,
      scrollController: scroll,
    );
    expect(find.text('needle last', findRichText: true), findsNothing);
    expect((await controller.find('needle')).matchCount, 2);
    await tester.pump();
    final original = controller.debugHighlightRects.current.single;
    final before = SliverHtmlEmail.debugChunkBuildCount;

    final next = controller.findNext();
    await tester.pumpAndSettle();
    expect((await next).currentIndex, 1);
    expect(scroll.offset, greaterThan(1000));
    expect(find.text('needle last', findRichText: true), findsOneWidget);
    final current = controller.debugHighlightRects.current.single;
    expect(current.width, closeTo(original.width, 0.5));
    expect(current.height, closeTo(original.height, 0.5));
    expect(current.top, greaterThanOrEqualTo(0));
    expect(current.bottom, lessThanOrEqualTo(150));
    expect(SliverHtmlEmail.debugChunkBuildCount - before, lessThan(40));
  });
}

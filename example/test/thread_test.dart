import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('one sliver thread expands old messages in place', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Workshop plan');
    expect(find.byType(SelectionArea), findsOneWidget);
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(find.byType(SliverHtmlEmail), findsOneWidget);
    await tester.tap(find.byTooltip('Find in this message'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'east room');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Close find'));
    await tester.pumpAndSettle();
    final headers = find.byType(ListTile);
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(find.byType(SliverHtmlEmail), findsNWidgets(2));
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(find.byType(SliverHtmlEmail), findsOneWidget);
  });

  demoWidgetTest('thread image consent applies to one message at a time', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Workshop plan');
    final slivers = find.byType(SliverHtmlEmail);
    final newest = tester.widget<SliverHtmlEmail>(slivers).controller!;
    expect(newest.remoteImagesLoaded, isFalse);
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    final oldest = tester.widget<SliverHtmlEmail>(slivers.first).controller!;
    expect(oldest.remoteImagesLoaded, isFalse);
    await tester.tap(find.text('Show images').first);
    await tester.pumpAndSettle();
    expect(oldest.remoteImagesLoaded, isTrue);
    expect(newest.remoteImagesLoaded, isFalse);
    expect(find.text('Show images'), findsOneWidget);
  });
  demoWidgetTest('thread reuses the prepared flowed plain-text body', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Workshop plan');
    final header = find.ancestor(
      of: find.textContaining('I can bring the projector adapter.'),
      matching: find.byType(ListTile),
    );
    final preparedSliver = find.byWidgetPredicate(
      (widget) => widget is SliverHtmlEmail && widget.prepared != null,
    );
    await tester.tap(header);
    await tester.pumpAndSettle();
    final prepared = tester.widget<SliverHtmlEmail>(preparedSliver).prepared;
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(preparedSliver, findsNothing);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SliverHtmlEmail>(preparedSliver).prepared,
      same(prepared),
    );
  });
  demoWidgetTest('long digest has a lazy scroll-view entry point', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Long reading digest');
    await menuAction(tester, 'Open in scroll view');
    final digest = find.byType(HtmlEmailScrollView);
    expect(digest, findsOneWidget);
    final controller = tester.widget<HtmlEmailScrollView>(digest).controller!;
    expect(controller.remoteImagesLoaded, isFalse);
    await tester.tap(find.byTooltip('Show images in digest'));
    await tester.pumpAndSettle();
    expect(controller.remoteImagesLoaded, isTrue);
    expect(find.byTooltip('Show images in digest'), findsNothing);
    await tester.tap(find.byTooltip('Find in digest'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Section 297');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
  });
}

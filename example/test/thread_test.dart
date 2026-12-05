import 'package:flutter/material.dart';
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
    final headers = find.byType(ListTile);
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(find.byType(SliverHtmlEmail), findsNWidgets(2));
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(find.byType(SliverHtmlEmail), findsOneWidget);
  });

  demoWidgetTest('long digest has a lazy scroll-view entry point', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Long reading digest');
    await menuAction(tester, 'Open in scroll view');
    expect(find.byType(HtmlEmailScrollView), findsOneWidget);
  });
}

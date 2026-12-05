import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('Ctrl+F opens live results and Escape clears the find', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Welcome aboard');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).focusNode?.hasFocus, isTrue);
    await tester.enterText(field, 'aboard');
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    final live = find.ancestor(
      of: find.text('1 of 1'),
      matching: find.byType(Semantics),
    );
    expect(
      tester
          .widgetList<Semantics>(live)
          .any((node) => node.properties.liveRegion == true),
      isTrue,
    );
    await tester.tap(find.byTooltip('Match case'));
    await tester.enterText(field, 'ABOARD');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    final controller = tester
        .widget<HtmlEmailView>(find.byType(HtmlEmailView))
        .controller!;
    expect(controller.findResult.query, isEmpty);
  });

  demoWidgetTest('searching quotes reveals folded history and finds it', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Gmail-style reply');
    await tester.tap(find.byTooltip('Find in message'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'lantern');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await tester.tap(find.text('Search quoted text'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
  });
}

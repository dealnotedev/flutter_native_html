import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('quoted history folds and the reader menu expands it', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Gmail-style reply');
    final view = tester.widget<HtmlEmailView>(find.byType(HtmlEmailView));
    expect(view.controller!.quotedText.hasCollapsedSections, isTrue);
    await menuAction(tester, 'Show quoted text');
    expect(view.controller!.quotedText.hasCollapsedSections, isFalse);
    await menuAction(tester, 'Hide quoted text');
    expect(view.controller!.quotedText.hasCollapsedSections, isTrue);
  });

  demoWidgetTest('plain-text alternative uses the same mounted message view', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Welcome aboard');
    final view = find.byType(HtmlEmailView);
    final state = tester.state(view);
    await tester.tap(find.widgetWithText(FilterChip, 'Plain text'));
    await tester.pumpAndSettle();
    final updated = tester.widget<HtmlEmailView>(view);
    expect(tester.state(view), same(state));
    expect(updated.plainText, contains('Explore our documentation'));
    expect(updated.controller!.plainText, updated.plainText);
  });
}

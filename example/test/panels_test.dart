import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('analysis and render reports are available from the reader', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'December newsletter');
    await menuAction(tester, 'About this message');
    expect(find.textContaining('Likely trackers 1'), findsOneWidget);
    expect(find.textContaining('Preheader'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('MIME part tree'),
      170,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('MIME part tree'), findsOneWidget);
    Navigator.of(tester.element(find.text('MIME part tree'))).pop();
    await tester.pumpAndSettle();
    await menuAction(tester, 'Render report');
    expect(find.textContaining('Outcome rendered'), findsOneWidget);
    expect(find.textContaining('Blocked images'), findsOneWidget);
  });
}

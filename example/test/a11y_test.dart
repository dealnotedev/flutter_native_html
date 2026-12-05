import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html_example/demo/demo_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('large text, high contrast and RTL remain usable at 390 px', (
    tester,
  ) async {
    await pumpMailbox(tester);
    final semantics = tester.ensureSemantics();
    try {
      final context = tester.element(find.byType(ListTile).first);
      final settings = DemoSettings.of(context);
      settings.change(() {
        settings.textSize = 2;
        settings.highContrast = true;
        settings.rightToLeft = true;
      });
      await tester.pumpAndSettle();
      expect(Directionality.of(context), TextDirection.rtl);
      expect(MediaQuery.highContrastOf(context), isTrue);
      expect(tester.takeException(), isNull);

      await openMessage(tester, 'Welcome aboard');
      await tester.tap(find.byTooltip('Find in message'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}

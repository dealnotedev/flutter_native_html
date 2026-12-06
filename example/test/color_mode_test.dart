import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest(
    'app and message themes switch separately on a narrow screen',
    (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await pumpMailbox(tester);
      await openMessage(tester, 'Welcome aboard');
      HtmlRenderConfig messageConfig() =>
          tester.widget<HtmlEmailView>(find.byType(HtmlEmailView)).config;

      expect(messageConfig().colorMode, HtmlEmailColorMode.auto);
      expect(messageConfig().brightness, Brightness.light);
      await tester.tap(find.byTooltip('Toggle app theme'));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(Scaffold).last)).brightness,
        Brightness.dark,
      );
      expect(messageConfig().colorMode, HtmlEmailColorMode.auto);
      expect(messageConfig().brightness, Brightness.dark);
      await tester.tap(find.byKey(const ValueKey('message-color-mode')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Original').last);
      await tester.pumpAndSettle();
      expect(find.text('Original'), findsOneWidget);
      expect(messageConfig().colorMode, HtmlEmailColorMode.original);
      expect(
        Theme.of(tester.element(find.byType(Scaffold).last)).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

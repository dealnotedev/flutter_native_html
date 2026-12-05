import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html_example/demo/message_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('narrow inbox pushes the reader and isolates sender text', (
    tester,
  ) async {
    await pumpMailbox(tester);
    expect(find.byType(MessagePage), findsNothing);
    expect(find.textContaining('\u2068Welcome aboard\u2069'), findsOneWidget);
    expect(find.byType(MergeSemantics), findsWidgets);
    await openMessage(tester, 'Welcome aboard');
    expect(find.byType(HtmlEmailView), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  demoWidgetTest('wide inbox preserves the reader state on message switch', (
    tester,
  ) async {
    await pumpMailbox(tester, size: const Size(1280, 800));
    final view = find.byType(HtmlEmailView);
    final first = tester.state(view);
    final firstView = tester.widget<HtmlEmailView>(view);
    await firstView.controller!.zoom.zoomTo(2);
    await tester.pumpAndSettle();
    await openMessage(tester, 'December newsletter');
    final second = tester.widget<HtmlEmailView>(view);
    expect(identical(first, tester.state(view)), isTrue);
    expect(identical(firstView.controller, second.controller), isTrue);
    expect(second.controller!.zoom.scale, 1);
    expect(second.html, contains('December newsletter'));
    expect(find.byType(VerticalDivider), findsOneWidget);
  });
}

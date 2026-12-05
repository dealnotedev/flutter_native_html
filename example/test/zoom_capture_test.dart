import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('zoom buttons work and capture releases dialog tiles', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Welcome aboard');
    final controller = tester
        .widget<HtmlEmailView>(find.byType(HtmlEmailView))
        .controller!;
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(controller.zoom.scale, 1.25);
    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    expect(controller.zoom.scale, 1);

    await tester.tap(find.byTooltip('Message actions'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Capture as images'));
      await tester.pumpAndSettle();
    });
    await tester.pumpAndSettle();
    expect(find.text('Captured images'), findsOneWidget);
    final tile = tester.widgetList<RawImage>(find.byType(RawImage)).last.image!;
    expect(tile.width, greaterThanOrEqualTo(350));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tile.debugDisposed, isTrue);
  });
}

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void sizePager(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a drag away from the zoom at its edge reaches the pager', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    final pages = PageController(initialPage: 1);
    sizePager(tester);
    addTearDown(zoom.dispose);
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PageView(
          controller: pages,
          children: [
            const Center(child: Text('Previous page')),
            SingleChildScrollView(
              child: HtmlEmailView(
                html: zoomMessage,
                zoomController: zoom,
                config: const HtmlRenderConfig(
                  zoom: HtmlZoomConfig(),
                  enableTextSelection: false,
                ),
              ),
            ),
            const Center(child: Text('Next page')),
          ],
        ),
      ),
    );
    await zoom.zoomTo(2);
    await tester.pumpAndSettle();
    await tester.dragFrom(
      const Offset(80, 300),
      const Offset(300, 0),
      kind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();
    expect(pages.page, 0);
    expect(zoom.offsetX, 0);
  });

  testWidgets('a diagonal drag pans the zoom and scrolls the host', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final scroll = await pumpZoom(tester, zoom);
    await zoom.zoomTo(2);
    await tester.pump();
    final gesture = await tester.startGesture(
      const Offset(300, 300),
      kind: PointerDeviceKind.touch,
    );
    await gesture.moveBy(const Offset(-60, -60));
    await tester.pump();
    await gesture.moveBy(const Offset(-60, -60));
    await tester.pump();
    expect(scroll.offset, closeTo(120, 18));
    expect(zoom.offsetX, closeTo(120, 18));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a block scroller hands its leading edge to a pager', (
    tester,
  ) async {
    final pages = PageController(initialPage: 1);
    sizePager(tester);
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PageView(
          controller: pages,
          children: [
            const Center(child: Text('Previous page')),
            SingleChildScrollView(
              child: HtmlEmailView(
                html: '<pre>${List.filled(200, 'long word').join(' ')}</pre>',
                config: const HtmlRenderConfig(
                  overflow: HtmlOverflowStrategy.scrollableBlocks,
                  enableTextSelection: false,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final area = tester.getTopLeft(find.byType(HtmlEmailView));
    await tester.dragFrom(
      area + const Offset(70, 18),
      const Offset(300, 0),
      kind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();
    expect(pages.page, 0);
  });
}

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> doubleTap(WidgetTester tester, Offset offset) async {
  await tester.tapAt(offset, kind: PointerDeviceKind.touch);
  await tester.pump(kDoubleTapMinTime);
  await tester.tapAt(offset, kind: PointerDeviceKind.touch);
}

void main() {
  const left = ValueKey('left block');

  Future<void> pump(
    WidgetTester tester,
    HtmlZoomController controller, {
    bool smart = true,
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(disableAnimations: reduceMotion),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: HtmlEmailZoom(
                  controller: controller,
                  config: HtmlZoomConfig(smartDoubleTap: smart),
                  child: const Row(
                    children: [
                      SizedBox(width: 20),
                      SizedBox(
                        width: 180,
                        height: 200,
                        child: ColoredBox(key: left, color: Colors.blue),
                      ),
                      SizedBox(width: 200, height: 200),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a double tap animates to the fitted block', (tester) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pump(tester, zoom);
    final at = tester.getCenter(find.byKey(left));
    await doubleTap(tester, at);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(zoom.scale, inExclusiveRange(1, 384 / 180));
    await tester.pumpAndSettle();
    expect(zoom.scale, closeTo(384 / 180, 0.001));
    expect(tester.getTopLeft(find.byKey(left)).dx, closeTo(8, 0.1));
    await doubleTap(tester, at);
    await tester.pumpAndSettle();
    expect(zoom.scale, 1);
  });

  testWidgets(
    'fixed double tap uses its configured scale and honours reduced motion',
    (tester) async {
      final zoom = HtmlZoomController();
      addTearDown(zoom.dispose);
      await pump(tester, zoom, smart: false, reduceMotion: true);
      await doubleTap(tester, tester.getCenter(find.byKey(left)));
      expect(zoom.scale, 2);
      expect(zoom.isAnimating, isFalse);
      await tester.pump(kDoubleTapTimeout);
    },
  );
}

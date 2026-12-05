import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  const at = Offset(120, 140);

  testWidgets('Ctrl+wheel zooms by the browser ratio and consumes the limit', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final scroll = await pumpZoom(tester, zoom);
    await ctrlWheel(tester, at, -100);
    await tester.pump();
    expect(zoom.scale, closeTo(math.exp(0.5), 1e-6));
    expect(zoom.offsetX, closeTo(at.dx * (zoom.scale - 1), 0.01));
    expect(scroll.offset, closeTo(at.dy * (zoom.scale - 1), 0.01));
    await zoom.zoomTo(3);
    await tester.pump();
    final before = scroll.offset;
    var notified = 0;
    zoom.addListener(() => notified++);
    await ctrlWheel(tester, at, -100);
    await tester.pump();
    expect(scroll.offset, before);
    expect(notified, 0);
  });

  testWidgets(
    'scale signals in one frame compose even when email disables page zoom',
    (tester) async {
      final zoom = HtmlZoomController();
      addTearDown(zoom.dispose);
      await pumpZoom(
        tester,
        zoom,
        html:
            '<meta name="viewport" content="maximum-scale=1,user-scalable=no">'
            '<body style="touch-action:none">$zoomMessage</body>',
      );
      var notified = 0;
      zoom.addListener(() => notified++);
      for (var sample = 0; sample < 5; sample++) {
        await scaleSignal(tester, at, 1.1);
      }
      await tester.pump();
      expect(zoom.scale, closeTo(math.pow(1.1, 5), 1e-6));
      expect(notified, 1);
    },
  );

  testWidgets('disabled wheel zoom leaves Ctrl+wheel to the host', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final scroll = await pumpZoom(
      tester,
      zoom,
      config: const HtmlZoomConfig(wheelZoom: false),
    );
    await ctrlWheel(tester, at, 100);
    await scaleSignal(tester, at, 1.5);
    await tester.pump();
    expect(zoom.scale, 1);
    expect(scroll.offset, 100);
  });

  testWidgets('trackpad pinches apply cumulative scale and follow the pan', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pumpZoom(
      tester,
      zoom,
      config: const HtmlZoomConfig(wheelZoom: false),
    );
    await trackpadPinch(tester, at, [1.2, 1.6, 2], const Offset(-10, 0));
    expect(zoom.scale, closeTo(2, 1e-6));
    expect(zoom.offsetX, closeTo(at.dx + 10, 0.01));
  });

  testWidgets('a pan-only trackpad sequence stays with the host', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final scroll = await pumpZoom(tester, zoom);
    await trackpadPinch(tester, at, [1, 1, 1.8], const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(zoom.scale, 1);
    expect(scroll.offset, greaterThan(100));
  });

  testWidgets('horizontal wheel pans without consuming vertical mouse wheel', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final scroll = await pumpZoom(tester, zoom);
    await zoom.zoomTo(2);
    await tester.pump();
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: at,
        scrollDelta: Offset(100, 0),
      ),
    );
    expect(zoom.offsetX, 100);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: at,
        scrollDelta: Offset(0, 100),
      ),
    );
    await tester.pump();
    expect(zoom.offsetX, 100);
    expect(scroll.offset, 100);
  });
}

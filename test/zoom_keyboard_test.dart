import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  testWidgets(
    'focused desktop shortcuts step and reset zoom',
    (tester) async {
      final zoom = HtmlZoomController();
      addTearDown(zoom.dispose);
      await pumpZoom(tester, zoom);
      await tester.tapAt(const Offset(120, 140), kind: PointerDeviceKind.mouse);
      await tester.pump();
      final apple = defaultTargetPlatform == TargetPlatform.macOS;
      Future<void> press(LogicalKeyboardKey key) async {
        await keyChord(tester, key, control: !apple, meta: apple);
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.equal);
      expect(zoom.scale, 1.1);
      await press(LogicalKeyboardKey.numpadAdd);
      expect(zoom.scale, 1.25);
      await press(LogicalKeyboardKey.minus);
      expect(zoom.scale, 1.1);
      await press(LogicalKeyboardKey.digit0);
      expect(zoom.scale, 1);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );

  testWidgets('plain arrows pan a focused zoomed message', (tester) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pumpZoom(tester, zoom);
    await zoom.zoomTo(2);
    await tester.pump();
    await tester.tapAt(const Offset(120, 140), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(zoom.offsetX, 50);
  });

  testWidgets('arrow keys follow link focus inside a zoomed message', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    final opened = <String>[];
    addTearDown(zoom.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: HtmlEmailView(
            html:
                '<a href="https://example.test/first">First</a> '
                '<a href="https://example.test/second">Second</a>',
            zoomController: zoom,
            config: HtmlRenderConfig(
              zoom: const HtmlZoomConfig(),
              links: HtmlLinkCallbacks(
                onActivate: (link) {
                  opened.add(link.uri!.path);
                  return true;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await zoom.zoomTo(2);
    await tester.pump();
    for (final key in [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    expect(opened, ['/first', '/second']);
    expect(zoom.offsetX, 0);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

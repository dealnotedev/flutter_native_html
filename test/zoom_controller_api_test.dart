import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  test('config copy, equality and immutable value include zoom settings', () {
    const config = HtmlZoomConfig(semanticsLabel: 'Zoom');
    expect(config.copyWith(), config);
    expect(config.copyWith().hashCode, config.hashCode);
    expect(config.copyWith(wheelZoom: false), isNot(config));
    expect(config.copyWith(clearSemanticsLabel: true).semanticsLabel, isNull);
    expect(config.copyWith(clearDoubleTapScale: true).doubleTapScale, isNull);
    expect(config.copyWith(zoomLevels: [...config.zoomLevels]), config);
    expect(config.copyWith(zoomLevels: const [1, 1.5]), isNot(config));
    expect(const HtmlZoomValue().hashCode, const HtmlZoomValue().hashCode);
    expect(const HtmlZoomValue(scale: 1.1).isZoomed, isTrue);
  });

  test(
    'a detached controller jumps and validates input synchronously',
    () async {
      final zoom = HtmlZoomController();
      addTearDown(zoom.dispose);
      await zoom.zoomTo(2, duration: const Duration(seconds: 1));
      expect(zoom.value, const HtmlZoomValue(scale: 2));
      expect(() => zoom.zoomTo(double.nan), throwsArgumentError);
      expect(
        () => zoom.zoomTo(2, focalPoint: const Offset(double.infinity, 0)),
        throwsArgumentError,
      );
    },
  );

  testWidgets('bound changes notify once after build', (tester) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final notifications = <HtmlZoomValue>[];
    zoom.addListener(() => notifications.add(zoom.value));
    await pumpZoom(tester, zoom);
    expect(notifications.single.maxScale, 3);
    notifications.clear();
    await pumpZoom(tester, zoom, config: const HtmlZoomConfig(maxScale: 4));
    expect(notifications.single.maxScale, 4);
    expect(notifications.single.scale, 1);
  });

  testWidgets('zoom steps follow the target of a running animation', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pumpZoom(tester, zoom);
    final first = zoom.zoomIn();
    final second = zoom.zoomIn();
    expect(zoom.isAnimating, isTrue);
    await tester.pumpAndSettle();
    await first;
    await second;
    expect(zoom.scale, 1.25);
    final out = zoom.zoomOut();
    await tester.pumpAndSettle();
    await out;
    expect(zoom.scale, 1.1);
  });

  testWidgets(
    'touch interrupts geometric interpolation and settles its future',
    (tester) async {
      final zoom = HtmlZoomController();
      addTearDown(zoom.dispose);
      await pumpZoom(tester, zoom);
      final moving = zoom.zoomTo(
        2,
        duration: const Duration(milliseconds: 300),
        curve: Curves.linear,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(zoom.scale, closeTo(1.414214, 0.00001));
      final gesture = await tester.startGesture(
        const Offset(120, 130),
        kind: PointerDeviceKind.touch,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      await moving;
      expect(zoom.scale, closeTo(1.414214, 0.00001));
      expect(zoom.isAnimating, isFalse);
    },
  );

  testWidgets('reduce motion jumps only for a default duration', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    await pumpZoom(tester, zoom, reduceMotion: true);
    await zoom.zoomIn();
    expect(zoom.scale, 1.1);
    final animating = zoom.zoomIn(duration: const Duration(milliseconds: 200));
    expect(zoom.isAnimating, isTrue);
    await tester.pumpWidget(const SizedBox());
    await animating;
  });

  testWidgets('zoomTo without a focal point keeps the RTL start edge', (
    tester,
  ) async {
    final zoom = HtmlZoomController();
    addTearDown(zoom.dispose);
    final scroll = await pumpZoom(tester, zoom, direction: TextDirection.rtl);
    await zoom.zoomTo(2);
    expect(zoom.offsetX, 400);
    expect(scroll.offset, 0);
    await tester.pumpAndSettle();
  });
}

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

final zoomMessage = [
  '<p>First line with enough words to select</p>',
  for (var row = 0; row < 50; row++) '<p>Paragraph $row of the message</p>',
].join();

Future<ScrollController> pumpZoom(
  WidgetTester tester,
  HtmlZoomController zoom, {
  HtmlZoomConfig config = const HtmlZoomConfig(),
  bool reduceMotion = false,
  String? html,
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view.physicalSize = const Size(400, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(disableAnimations: reduceMotion),
          child: SingleChildScrollView(
            controller: scroll,
            child: HtmlEmailView(
              html: html ?? zoomMessage,
              zoomController: zoom,
              config: HtmlRenderConfig(
                zoom: config,
                enableTextSelection: false,
                documentDirection: direction,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return scroll;
}

Future<void> ctrlWheel(WidgetTester tester, Offset at, double dy) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendEventToBinding(
    PointerScrollEvent(
      position: at,
      scrollDelta: Offset(0, dy),
      kind: PointerDeviceKind.mouse,
    ),
  );
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

Future<void> scaleSignal(WidgetTester tester, Offset at, double scale) =>
    tester.sendEventToBinding(PointerScaleEvent(position: at, scale: scale));

Future<void> trackpadPinch(
  WidgetTester tester,
  Offset at,
  List<double> scales,
  Offset pan,
) async {
  final pointer = TestPointer(11, PointerDeviceKind.trackpad);
  await tester.sendEventToBinding(pointer.panZoomStart(at));
  for (var step = 0; step < scales.length; step++) {
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(
        at,
        scale: scales[step],
        pan: pan * ((step + 1) / scales.length),
      ),
    );
    await tester.pump();
  }
  await tester.sendEventToBinding(pointer.panZoomEnd());
}

Future<void> keyChord(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool control = false,
  bool meta = false,
  bool shift = false,
}) async {
  final modifiers = [
    if (control) LogicalKeyboardKey.controlLeft,
    if (meta) LogicalKeyboardKey.metaLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
  ];
  for (final modifier in modifiers) {
    await tester.sendKeyDownEvent(modifier);
  }
  await tester.sendKeyEvent(key);
  for (final modifier in modifiers.reversed) {
    await tester.sendKeyUpEvent(modifier);
  }
}

Future<MouseCursor?> mouseCursorAt(WidgetTester tester, Offset at) async {
  const device = 41;
  await tester.sendEventToBinding(
    PointerHoverEvent(
      kind: PointerDeviceKind.mouse,
      position: at,
      device: device,
    ),
  );
  await tester.pump();
  return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(device);
}

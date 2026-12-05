import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String> _dataUrl(int value) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 400, 400),
    Paint()..color = Color(value),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(400, 400);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return 'data:image/png;base64,${base64Encode(png!.buffer.asUint8List())}';
  } finally {
    image.dispose();
    picture.dispose();
  }
}

Future<void> _drain(WidgetTester tester) async {
  for (var frame = 0; frame < 40; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
}

void main() {
  late String html;
  setUpAll(() async {
    final one = await _dataUrl(0xfffedcba);
    final two = await _dataUrl(0xffabcdef);
    html =
        '<div style="height:100px;background-image:url($one)">first</div>'
        '<div style="height:3000px"></div>'
        '<div style="height:100px;background-image:url($two)">second</div>';
  });

  for (final eager in [false, true]) {
    testWidgets('backgrounds follow ${eager ? 'eager' : 'deferred'} decoding', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      HtmlImageReport? report;
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            controller: controller,
            child: HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(
                imageLoading: eager
                    ? HtmlImageLoading.eager
                    : const HtmlImageLoading(
                        decodeDistance: 0,
                        releaseDistance: 10,
                        maxDecodedBytes: 700000,
                      ),
                onImageReport: (value) => report = value,
              ),
            ),
          ),
        ),
      );
      final initialHeight = controller.position.maxScrollExtent;
      await _drain(tester);
      expect(report?.decodedBytes, eager ? 1280000 : 640000);
      controller.jumpTo(controller.position.maxScrollExtent);
      await _drain(tester);
      expect(report?.decodedBytes, eager ? 1280000 : 640000);
      expect(controller.position.maxScrollExtent, initialHeight);
    });
  }
}

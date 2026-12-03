import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dots', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: Colors.white,
              child: SizedBox(
                width: 200,
                height: 200,
                child: HtmlEmailView(
                  html:
                      '<div style="margin:0;width:98px;height:38px;border:1px dotted #000"></div>',
                  config: const HtmlRenderConfig(enableTextSelection: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final image =
        (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImageSync();
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    String row(int y) => List.generate(
      12,
      (x) => bytes.getUint8((y * image.width + x) * 4),
    ).join(',');
    String col(int x) => List.generate(
      8,
      (y) => bytes.getUint8((y * image.width + x) * 4),
    ).join(',');
    print('row0 ${row(0)}  col0 ${col(0)} row1 ${row(1)}');
    print(
      'right ${List.generate(6, (i) => bytes.getUint8((0 * image.width + 94 + i) * 4)).join(',')}',
    );
  });
}

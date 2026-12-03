import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpHtml(
  WidgetTester tester,
  String html, {
  double width = 400,
  HtmlRenderConfig? config,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: HtmlEmailView(
            html: html,
            config: config ?? const HtmlRenderConfig(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Rect? glyph(WidgetTester tester, String s) {
  for (final p in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = p.text.toPlainText(includeSemanticsLabels: false);
    final i = text.indexOf(s);
    if (i < 0) continue;
    final boxes = p.getBoxesForSelection(
      TextSelection(baseOffset: i, extentOffset: i + s.length),
    );
    if (boxes.isEmpty) continue;
    final b = boxes.first;
    final o = p.localToGlobal(Offset(b.left, b.top));
    return Rect.fromLTWH(o.dx, o.dy, b.right - b.left, b.bottom - b.top);
  }
  return null;
}

double viewHeight(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

String dump(WidgetTester tester, List<String> words) {
  return words
          .map((w) {
            final r = glyph(tester, w);
            return r == null
                ? '$w:none'
                : '$w@${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)}';
          })
          .join(' ') +
      ' h=${viewHeight(tester)}';
}

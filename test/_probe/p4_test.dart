import 'package:flutter/material.dart';
import 'dart:ui' show BoxHeightStyle;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('sup', (t) async {
    await pumpHtml(t, '<p>x<sup>2</sup>y<sub>3</sub></p>');
    for (final r in t.renderObjectList<RenderBox>(find.byType(RichText))) {
      final p = r as RenderParagraph;
      final n = p.text.toPlainText(includeSemanticsLabels: false).length;
      for (var i = 0; i < n; i++) {
        debugPrint(
          '"${p.text.toPlainText()}" $i max=${p.getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
            boxHeightStyle: BoxHeightStyle.max,
          )} tight=${p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1))} size=${p.size}',
        );
      }
    }
  });
}

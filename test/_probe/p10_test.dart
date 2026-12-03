import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'probe_util.dart';

void main() {
  testWidgets('btn', (t) async {
    await pumpHtml(
      t,
      '<a style="display:inline-block;background:#735aff;border-radius:8px;color:#fff;text-decoration:none;font-size:15px;font-weight:bold"><span style="padding:0 24px;line-height:44px">Review Document</span></a>',
    );
    for (final p in t.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      final txt = p.text.toPlainText();
      print(
        'btn "${txt.codeUnits}" size=${p.size} maxIntr=${p.getMaxIntrinsicWidth(double.infinity)} boxes=${p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: txt.length))}',
      );
    }
  });
}

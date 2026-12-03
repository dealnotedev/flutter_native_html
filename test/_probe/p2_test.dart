import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_vertical_align.dart';
import 'probe_util.dart';

void main() {
  testWidgets('suplh0', (t) async {
    await pumpHtml(
      t,
      '<p style="margin:0">x<sup style="line-height:0">2</sup></p>',
    );
    for (final r in t.renderObjectList<RenderBox>(find.byType(RichText))) {
      final p = r as RenderParagraph;
      debugPrint(
        'para "${p.text.toPlainText()}" size=${p.size} style=${(p.text as TextSpan).style?.height} strut=${p.strutStyle}',
      );
      p.text.visitChildren((s) {
        debugPrint(
          '  span ${s.runtimeType} h=${s.style?.height} fs=${s.style?.fontSize}',
        );
        return true;
      });
    }
    for (final r in t.renderObjectList<RenderCssInlineBlockBaseline>(
      find.byType(CssInlineBlockBaseline),
    )) {
      debugPrint('ib size=${r.size}');
    }
  });
}

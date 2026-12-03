import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/float_text_wrap.dart';

void main() {
  for (final n in [300, 600, 1200]) {
    testWidgets('f$n', (t) async {
      final html =
          '<p><img align=left width=340 height=200 hspace=5>${List.generate(n, (i) => 'a').join(' ')}</p>';
      final sw = Stopwatch()..start();
      await t.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 390, child: HtmlEmailView(html: html)),
            ),
          ),
        ),
      );
      final r = t
          .renderObjectList<RenderFloatWrapText>(find.byType(FloatWrapText))
          .toList();
      print(
        'fw n=$n ${sw.elapsedMilliseconds} ms h=${t.getSize(find.byType(HtmlEmailView)).height} wraps=${r.length} runs=${r.isEmpty ? null : r.first.debugRuns?.map((e) => '${e.start}-${e.end}@${e.left}w${e.width}').toList()}',
      );
    });
  }
}

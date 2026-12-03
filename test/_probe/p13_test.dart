import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

String words(int n) =>
    List.generate(n, (i) => 'abcdefgh'.substring(0, 1 + i % 3)).join(' ');
void main() {
  final cases = {
    'one1200':
        '<p><img align=left width=340 height=200 hspace=5>${words(1200)}</p>',
    'one2000':
        '<p><img align=left width=340 height=200 hspace=5>${words(2000)}</p>',
    'eight1200':
        '<div>${List.generate(8, (i) => '<img align=${i.isEven ? 'left' : 'right'} width=120 height=100>${words(150)}').join()}</div>',
  };
  for (final e in cases.entries) {
    testWidgets(e.key, (t) async {
      final sw = Stopwatch()..start();
      await t.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 390, child: HtmlEmailView(html: e.value)),
            ),
          ),
        ),
      );
      print(
        'fperf ${e.key} ${sw.elapsedMilliseconds} ms h=${t.getSize(find.byType(HtmlEmailView)).height}',
      );
    });
  }
}

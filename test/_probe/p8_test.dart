import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

void main() {
  for (final n in [500, 1000, 2000]) {
    for (final st in [
      'background:#eee;padding:1px 3px;border-radius:3px',
      'border:1px solid #ccc',
    ]) {
      testWidgets('perf $n $st', (t) async {
        final html =
            '<p>${List.generate(n, (i) => '<code style="$st">code$i</code>').join(' ')}</p>';
        final sw = Stopwatch()..start();
        await t.pumpWidget(
          MaterialApp(
            home: SingleChildScrollView(
              child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
            ),
          ),
        );
        print('perf n=$n ${st.substring(0, 6)} ${sw.elapsedMilliseconds} ms');
      });
    }
  }
}

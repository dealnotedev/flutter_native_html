import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';

void main() {
  for (final n in [1000, 2000]) {
    testWidgets('build $n', (t) async {
      final html =
          '<p>${List.generate(n, (i) => '<code style="border:1px solid #ccc">code$i</code>').join(' ')}</p>';
      late Widget root;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final sw = Stopwatch()..start();
              final config = const HtmlRenderConfig();
              final parsed = HtmlEmailParser().parse(html);
              final rootStyle = HtmlStyle(fontSize: 14, lineHeight: 1.35);
              final builder = HtmlTreeBuilder(
                config: config,
                buildContext: context,
                rootStyle: rootStyle,
                resolver: StyleResolver(
                  stylesheet: parsed.stylesheet,
                  rootStyle: rootStyle,
                  availableWidth: 400,
                ),
              );
              root = builder.buildRoot(parsed.root);
              print('build n=$n ${sw.elapsedMilliseconds} ms');
              return const SizedBox();
            },
          ),
        ),
      );
      final sw = Stopwatch()..start();
      await t.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(child: SizedBox(width: 400, child: root)),
        ),
      );
      print('mount+layout n=$n ${sw.elapsedMilliseconds} ms');
    });
  }
}

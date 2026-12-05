import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// A block's background is painted once, by its box. Chrome composites a
// `background: rgba(0,0,0,.5)` block over white to rgb(128,128,128)
// everywhere in the block, behind the text included.

Future<Color Function(int x, int y)> _render(
  WidgetTester tester,
  String html,
) async {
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
              width: 300,
              height: 120,
              child: HtmlEmailView(
                html: html,
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = boundary.toImageSync();
  final bytes = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final stride = image.width;
  image.dispose();
  return (x, y) {
    final i = (y * stride + x) * 4;
    return Color.fromARGB(
      255,
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  };
}

int _red(Color color) => (color.r * 255).round();

void main() {
  for (final (name, tag) in [
    ('div', 'div'),
    ('paragraph', 'p'),
    ('inline-block', 'span'),
  ]) {
    testWidgets('a translucent $name background is painted once', (
      tester,
    ) async {
      final display = tag == 'span' ? 'display:inline-block;' : '';
      final pixel = await _render(
        tester,
        '<$tag style="${display}margin:0;padding:0 0 20px;font-size:20px;'
        'line-height:30px;background:rgba(0,0,0,.5)">'
        'a&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;b'
        '</$tag>',
      );
      final text = tester
          .getRect(find.textContaining('a ', findRichText: true).last)
          .shift(-tester.getTopLeft(find.byType(HtmlEmailView)));
      // Between the letters, inside the text run, and in the padding below
      // the text: the same single composite, rgb(128,128,128).
      final inRun = pixel(
        (text.left + text.width / 2).round(),
        text.center.dy.round(),
      );
      final inPadding = pixel(
        (text.left + text.width / 2).round(),
        (text.bottom + 10).round(),
      );
      expect(_red(inRun), closeTo(128, 2));
      expect(_red(inPadding), closeTo(128, 2));
    });
  }

  testWidgets('the paragraph base style carries no block background', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Material(
          child: HtmlEmailView(
            html: '<div style="background:rgba(0,0,0,.5)">Hello</div>',
          ),
        ),
      ),
    );
    final rich = tester.widget<RichText>(
      find.text('Hello', findRichText: true),
    );
    void visit(InlineSpan span) {
      expect(span.style?.backgroundColor, isNull);
      if (span is TextSpan) span.children?.forEach(visit);
    }

    visit(rich.text);
  });

  testWidgets('an inline element keeps its own text background', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Material(
          child: HtmlEmailView(
            html:
                '<div>Plain <span style="background:#ff0">marked</span></div>',
          ),
        ),
      ),
    );
    // The span's own background stays on its text run (the run or the
    // span around it).
    final rich = tester.widget<RichText>(
      find.textContaining('marked', findRichText: true),
    );
    final backgrounds = <Color>[];
    void visit(InlineSpan span) {
      final color = span.style?.backgroundColor;
      if (color != null) backgrounds.add(color);
      if (span is TextSpan) span.children?.forEach(visit);
    }

    visit(rich.text);
    expect(backgrounds, contains(const Color(0xffffff00)));
  });
}

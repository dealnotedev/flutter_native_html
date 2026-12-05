import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cases = <(String, String, double, double)>[
    ('height:100px', '', 14, 100),
    ('min-height:100px', '', 14, 100),
    ('height:20px', '', 42, 20),
    ('height:20px;overflow:hidden', '', 42, 20),
    ('height:100px', 'height:100%', 100, 100),
    ('height:100px', 'height:50%', 50, 100),
    ('height:100px;padding:10px', 'height:100%', 100, 120),
    ('height:100px;padding:10px;box-sizing:border-box', 'height:100%', 80, 100),
    ('height:100px', 'min-height:50%', 50, 100),
    ('height:100px', 'max-height:50%', 50, 100),
    ('', 'height:100%', 14, 14),
    ('height:100px', 'height:stretch;margin:10px 0', 80, 110),
  ];
  for (final (parent, child, height, after) in cases) {
    testWidgets('$parent with $child lays out independently', (tester) async {
      final text = parent.startsWith('height:20px')
          ? 'a<br>b<br>c'
          : child.startsWith('max-height')
          ? 'a<br>b<br>c<br>d<br>e'
          : 'a';
      final html =
          '<div style="$parent"><p style="margin:0;background:#00f;$child">'
          '$text</p></div><div>XX</div>';
      debugCheckIntrinsicSizes = true;
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: HtmlEmailView(html: html)),
            ),
          ),
        );
      } finally {
        debugCheckIntrinsicSizes = false;
      }
      final box = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xff0000ff),
      );
      expect(tester.getSize(box).height, height);
      expect(tester.getTopLeft(find.text('XX')).dy, after);
    });
  }

  for (final attribute in ['style="height:100px"', 'height="100"']) {
    testWidgets('a percentage child of a cell with $attribute', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<table cellpadding="0" cellspacing="0"><tr><td $attribute>'
                  '<div style="height:50%;background:#00f">x</div></td></tr></table>',
            ),
          ),
        ),
      );
      final box = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xff0000ff),
      );
      expect(tester.getSize(box).height, 50);
    });
  }
}

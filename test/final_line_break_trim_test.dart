import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/final_line_break_trim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cases = <(String, double)>[
    (
      '<div style="white-space:pre-wrap">a<span style="font-size:30px">'
          '<br></span></div>',
      30,
    ),
    ('<pre style="margin:0">a<span style="font-size:30px">\n</span></pre>', 30),
    (
      '<div style="white-space:pre-wrap"><span style="font-size:30px">a</span>'
          '<br></div>',
      30,
    ),
    ('<pre style="margin:0"><span style="font-size:30px">a</span>\n</pre>', 30),
    ('<div>a<span style="font-size:30px"><br></span></div>', 30),
    ('<div>a<span style="font-size:30px"><br></span>b</div>', 44),
    (
      '<div style="white-space:pre-wrap">a<br><span style="font-size:30px">'
          '<br></span>b</div>',
      58,
    ),
    ('<div>a<span style="font-size:8px"><br></span>b</div>', 28),
    ('<div style="white-space:pre-wrap">a<br></div>', 14),
    ('<div style="white-space:pre-wrap;font-size:30px">a<br></div>', 30),
    ('<div style="white-space:pre-wrap">a<br><br></div>', 28),
  ];
  for (final (first, height) in cases) {
    testWidgets('the break keeps its line height in $first', (tester) async {
      final cases = [
        first,
        '<table cellpadding="0" cellspacing="0"><tr><td>$first</td>'
            '<td valign="top">y</td></tr></table>',
        '<div style="float:left;width:50px;height:5px"></div>$first',
      ];
      for (final content in cases) {
        debugCheckIntrinsicSizes = true;
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 240,
                  child: SingleChildScrollView(
                    child: HtmlEmailView(html: '$content<div>XX</div>'),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        } finally {
          debugCheckIntrinsicSizes = false;
        }
        expect(tester.takeException(), isNull, reason: content);
        expect(tester.getTopLeft(find.text('XX')).dy, height, reason: content);
        for (final trim in tester.renderObjectList<RenderBox>(
          find.byType(FinalLineBreakTrim),
        )) {
          expect(trim.getDryLayout(trim.constraints).height, trim.size.height);
          expect(trim.getMaxIntrinsicHeight(trim.size.width), trim.size.height);
        }
      }
    });
  }
}

// "Bulletproof" email buttons: an inline-block link wrapping a one-cell
// table whose padded, coloured cell is the button. The line holding the
// link is exactly as tall as the button, as in Chrome (it used to add about
// 20px of line box around each button).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(
                enableTextSelection: false,
                links: HtmlLinkCallbacks(onTap: (_) {}),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

String _button(String label, {String lineHeight = ''}) =>
    '<a href="https://example.com/$label" style="display:inline-block;'
    'vertical-align:top;text-decoration:none">'
    '<table width="auto" cellpadding="0" cellspacing="0"><tr>'
    '<td style="height:min-content;padding:7px 16px;background:#0a66c2;'
    'color:#ffffff$lineHeight">$label</td></tr></table></a>';

void main() {
  testWidgets('a button line is as tall as the button', (tester) async {
    // Chrome: 7px + one 20px line + 7px = 34px, and the text after the
    // cell starts right below it.
    await _pump(
      tester,
      '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
      '<td valign="middle" style="line-height:20px">'
      '${_button('Confirm', lineHeight: ';line-height:20px')}'
      '</td></tr></table><div>After</div>',
    );
    final outer = tester.renderObjectList<RenderCssTable>(
      find.byType(CssTable),
    );
    expect(outer.first.size.height, 34);
    expect(tester.getTopLeft(find.text('After', findRichText: true)).dy, 34);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two buttons share one line of their own height', (tester) async {
    // With the normal line height (14px for the test font): 7 + 14 + 7.
    await _pump(
      tester,
      '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
      '<td valign="middle">${_button('Accept')} ${_button('Decline')}'
      '</td></tr></table><div>After</div>',
    );
    final accept = tester.getRect(find.text('Accept', findRichText: true));
    final decline = tester.getRect(find.text('Decline', findRichText: true));
    expect(decline.top, accept.top);
    expect(decline.left, greaterThan(accept.right));
    expect(tester.getTopLeft(find.text('After', findRichText: true)).dy, 28);
    // Each button is as wide as its label and padding.
    final buttons = tester
        .renderObjectList<RenderCssTable>(find.byType(CssTable))
        .skip(1)
        .map((table) => table.size)
        .toList();
    expect(buttons, [const Size(6 * 14 + 32, 28), const Size(7 * 14 + 32, 28)]);
  });
}

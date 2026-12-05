import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

/// [inner] in a list item inside two nested 600px tables, laid out in a
/// 1200px-wide host: the width the message takes.
Future<double> _messageWidth(WidgetTester tester, String inner) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: 1200,
          child: Align(
            alignment: Alignment.topLeft,
            child: HtmlEmailView(
              html:
                  '<table width="600" cellpadding="0" cellspacing="0"><tr><td>'
                  '<table width="600" cellpadding="0" cellspacing="0"><tr><td>'
                  '<ul><li>$inner</li></ul></td></tr></table></td></tr>'
                  '</table>',
            ),
          ),
        ),
      ),
    ),
  );
  return tester.getSize(find.byType(HtmlEmailView)).width;
}

void main() {
  // A command line of 81 characters: 1134px in the 14px test font.
  const line =
      'npm install --save-dev some-package-name@1.2.3 '
      '--registry=https://r.example.com/x';

  testWidgets('a long token widens the declared 600px table chain', (
    tester,
  ) async {
    // Chrome: the 700px token and the list's 40px padding: 740px.
    expect(await _messageWidth(tester, '<code>${'x' * 50}</code>'), 740);
  });

  testWidgets('a white-space:pre code line counts whole', (tester) async {
    // Chrome: the line cannot wrap, so both tables widen to 1134 + 40px.
    // Its spaces, hyphens and slashes used to be break opportunities.
    expect(
      await _messageWidth(tester, '<code style="white-space:pre">$line</code>'),
      1174,
    );
  });

  testWidgets('a nowrap code line counts whole', (tester) async {
    expect(
      await _messageWidth(
        tester,
        '<code style="white-space:nowrap">$line</code>',
      ),
      1174,
    );
  });

  testWidgets('a padded nowrap code span counts its padding', (tester) async {
    // Chrome: 4px of padding on each side of the unbreakable line:
    // 1142 + 40px.
    expect(
      await _messageWidth(
        tester,
        '<code style="white-space:nowrap;background:#eee;padding:2px 4px">'
        '$line</code>',
      ),
      1182,
    );
    // And it stays on one line.
    final paragraph = tester.renderObject<RenderBox>(
      find.textContaining('npm install', findRichText: true),
    );
    expect(paragraph.size.height, 14);
  });

  testWidgets('a wrapping code line does not widen the tables', (tester) async {
    // Chrome: the words wrap; the tables keep their 600px (the longest
    // word is narrower).
    expect(await _messageWidth(tester, '<code>$line</code>'), 600);
  });
}

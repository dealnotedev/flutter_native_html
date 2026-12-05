import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html, double scale) =>
    tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
          ),
        ),
      ),
    );

/// The top of the paragraph holding [text].
double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text, findRichText: true)).dy;

double _height(WidgetTester tester, String text) =>
    tester.getSize(find.text(text, findRichText: true)).height;

void main() {
  const gmail = '<div>Hello</div><div><br></div><div>Regards</div>';

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('a Gmail blank line is a text line at text scale $scale', (
      tester,
    ) async {
      // Chrome (and a browser zoomed for larger text): the empty
      // <div><br></div> is exactly as tall as the line of text above it.
      await _pump(tester, gmail, scale);
      final line = _height(tester, 'Hello');
      final gap = _top(tester, 'Regards') - _top(tester, 'Hello') - line;
      expect(gap, closeTo(line, 0.01));
    });
  }

  testWidgets('blank lines grow with the system text scale', (tester) async {
    await _pump(tester, '<div>a</div><div><br><br></div><div>b</div>', 1);
    final normal = _top(tester, 'b') - _top(tester, 'a');
    await _pump(tester, '<div>a</div><div><br><br></div><div>b</div>', 2);
    final large = _top(tester, 'b') - _top(tester, 'a');
    // Three lines (the text line and two blank ones), each twice as tall.
    expect(large, closeTo(normal * 2, 0.5));
  });
}

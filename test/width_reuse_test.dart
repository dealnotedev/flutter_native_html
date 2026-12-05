import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

const _responsive =
    '<style>@media (max-width: 600px) { .lead { font-size: 20px } }</style>'
    '<p class="lead">Hello from example.com</p><p>Second paragraph.</p>';

Future<void> _pumpAt(WidgetTester tester, String html, double width) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: HtmlEmailView(
                html: html,
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    );

Set<double?> _leadSizes(WidgetTester tester) {
  final sizes = <double?>{};
  for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
    text.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains('Hello')) {
        sizes.add(span.style?.fontSize);
      }
      return true;
    });
  }
  return sizes;
}

void main() {
  testWidgets('400 -> 401 px reuses the built tree', (tester) async {
    await _pumpAt(tester, _responsive, 400);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pumpAt(tester, _responsive, 401);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    // The reused tree still lays out at the new width.
    expect(tester.getSize(find.byType(HtmlEmailView)).width, 401);
    await _pumpAt(tester, _responsive, 560);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('crossing an @media breakpoint rebuilds', (tester) async {
    await _pumpAt(tester, _responsive, 400);
    expect(_leadSizes(tester), contains(20));
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pumpAt(tester, _responsive, 700);
    expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
    // Above 600px the responsive font size no longer applies.
    expect(_leadSizes(tester), isNot(contains(20)));
  });

  testWidgets('a width-dependent build is not reused', (tester) async {
    // A floated table's share of its float row is resolved against the
    // exact available width while building.
    const floated =
        '<table align="left"><tr><td width="200">Floated cell</td></tr>'
        '</table><p>Text beside the float.</p>';
    await _pumpAt(tester, floated, 400);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pumpAt(tester, floated, 401);
    expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
  });

  testWidgets('a table build is reused: its columns are sized in layout', (
    tester,
  ) async {
    const table =
        '<table width="100%"><tr><td width="700">Wide cell</td></tr></table>';
    await _pumpAt(tester, table, 400);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await _pumpAt(tester, table, 401);
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    // The cell still fills the new width (401 - 2px of cell padding).
    expect(tester.getSize(find.text('Wide cell')).width, closeTo(399, 0.5));
  });
}

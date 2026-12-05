// Dark mode across the wave 3 layouts: list markers drawn as shapes and
// numbers, and flex containers, take the adapted colours of the text and
// boxes they belong to. Synthetic content only.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/list_item.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpDark(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: HtmlEmailView(
            html: html,
            config: const HtmlRenderConfig(
              colorMode: HtmlEmailColorMode.dark,
              enableTextSelection: false,
            ),
          ),
        ),
      ),
    ),
  );
  expect(tester.takeException(), isNull);
}

Color? _firstColor(InlineSpan span) {
  Color? found;
  span.visitChildren((child) {
    found = child.style?.color;
    return found == null;
  });
  return found ?? span.style?.color;
}

Color _textColor(WidgetTester tester, String text) => _firstColor(
  tester.widget<RichText>(find.text(text, findRichText: true).first).text,
)!;

Iterable<Color?> _boxColors(WidgetTester tester) => tester
    .widgetList<Container>(
      find.descendant(
        of: find.byType(HtmlEmailView),
        matching: find.byType(Container),
      ),
    )
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .map((d) => d.color);

void main() {
  testWidgets('a bullet takes the adapted colour of its item', (tester) async {
    await _pumpDark(
      tester,
      '<body style="background:#ffffff;color:#222222">'
      '<ul><li>Alpha</li><li style="color:#333333">Bravo</li></ul></body>',
    );
    final bullets = tester
        .widgetList<CssListMarkerSymbol>(find.byType(CssListMarkerSymbol))
        .toList();
    expect(bullets, hasLength(2));
    expect(bullets[0].color, _textColor(tester, 'Alpha'));
    expect(bullets[1].color, _textColor(tester, 'Bravo'));
    for (final bullet in bullets) {
      expect(bullet.color.computeLuminance(), greaterThan(0.5));
    }
  });

  testWidgets('a number marker is drawn in the adapted text colour', (
    tester,
  ) async {
    await _pumpDark(
      tester,
      '<body style="background:#ffffff;color:#111111">'
      '<ol><li>Alpha</li></ol></body>',
    );
    expect(_textColor(tester, '1. ').computeLuminance(), greaterThan(0.5));
  });

  testWidgets('a flex card and its items are adapted', (tester) async {
    await _pumpDark(
      tester,
      '<body style="background:#ffffff;color:#222222">'
      '<div style="display:flex;background:#f4f4f4;padding:8px">'
      '<div style="flex:1;background:#ffffff;color:#333333">Left</div>'
      '<div style="flex:1">Right</div></div></body>',
    );
    final colors = _boxColors(tester).whereType<Color>().toList();
    expect(colors, isNotEmpty);
    for (final color in colors) {
      expect(color.computeLuminance(), lessThan(0.2));
    }
    expect(_textColor(tester, 'Left').computeLuminance(), greaterThan(0.5));
    expect(_textColor(tester, 'Right').computeLuminance(), greaterThan(0.5));
  });
}

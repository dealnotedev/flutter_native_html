import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Color _color(WidgetTester tester, String text) {
  for (final widget in tester.widgetList<RichText>(find.byType(RichText))) {
    Color? color;
    widget.text.visitChildren((span) {
      if (span is TextSpan && span.text == text) color = span.style?.color;
      return color == null;
    });
    if (color != null) return color!;
  }
  throw StateError('Missing text: $text');
}

void main() {
  testWidgets(
    'high contrast raises too-light text without revealing a preheader',
    (tester) async {
      Widget host(HtmlEmailColorMode mode) => MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(
            html:
                '<p style="color:#999">Normal</p>'
                '<p style="color:#999;font-size:26px">Large</p>'
                '<p style="color:white">Preheader</p>',
            config: HtmlRenderConfig(
              colorMode: mode,
              accessibility: const HtmlAccessibilityConfig(
                highContrast: HtmlHighContrastMode.always,
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(host(HtmlEmailColorMode.auto));
      final normal = _color(tester, 'Normal');
      final large = _color(tester, 'Large');
      const white = Color(0xffffffff);
      expect(
        HtmlOklabColorTransform.contrast(normal, white),
        greaterThanOrEqualTo(7),
      );
      expect(
        HtmlOklabColorTransform.contrast(large, white),
        greaterThanOrEqualTo(4.5),
      );
      expect(_color(tester, 'Preheader'), white);
      await tester.pumpWidget(host(HtmlEmailColorMode.original));
      expect(_color(tester, 'Normal'), const Color(0xff999999));
    },
  );
}

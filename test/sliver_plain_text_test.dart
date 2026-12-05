import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('plain text is rendered literally and returned as authored', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    const text = 'Orders <paid>\n\n> Earlier message';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailScrollView.plainText(text, controller: controller),
        ),
      ),
    );
    expect(
      find.textContaining('Orders <paid>', findRichText: true),
      findsWidgets,
    );
    expect(controller.plainText, text);
    expect((await controller.find('paid')).matchCount, 1);
  });

  testWidgets(
    'plain text keeps angle brackets when rejected by content limits',
    (tester) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailScrollView.plainText(
              '<tag>Long plain text',
              controller: controller,
              config: const HtmlRenderConfig(maxHtmlCharacters: 8),
            ),
          ),
        ),
      );
      expect(controller.plainText, '<tag>Lon');
    },
  );
}

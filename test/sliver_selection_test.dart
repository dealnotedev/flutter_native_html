import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('select-all reads structured text across chunks', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlEmailScrollView(
            controller: controller,
            html:
                '<p>One</p><p>Two</p>'
                '<table><tr><td>A</td><td>B</td></tr></table>'
                '<p>Three</p><p style="display:none">Hidden</p>',
          ),
        ),
      ),
    );
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    expect(controller.selectedText, 'One\n\nTwo\n\nA\tB\n\nThree');
    controller.clearSelection();
    await tester.pump();
    expect(controller.selectedText, isNull);
  });
}

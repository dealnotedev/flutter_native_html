import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: Column(
      children: [
        HtmlEmailView(
          html:
              '<p><a href="https://example.test/one">First</a></p>'
              '<a style="display:block" href="https://example.test/two">Second</a>',
          config: config,
        ),
        TextButton(onPressed: () {}, child: const Text('Outside')),
      ],
    ),
  ),
);

void main() {
  testWidgets('Tab visits text and block links and the host button', (
    tester,
  ) async {
    final activated = <String>[];
    await tester.pumpWidget(
      _host(
        HtmlRenderConfig(
          links: HtmlLinkCallbacks(
            onActivate: (link) {
              activated.add(link.uri!.path);
              return true;
            },
          ),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(activated, ['/one', '/two']);
  });

  testWidgets('keyboard navigation can be disabled', (tester) async {
    final activated = <HtmlLinkInfo>[];
    await tester.pumpWidget(
      _host(
        HtmlRenderConfig(
          accessibility: const HtmlAccessibilityConfig(
            keyboardNavigation: false,
          ),
          links: HtmlLinkCallbacks(onTap: activated.add),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(activated, isEmpty);
  });
}

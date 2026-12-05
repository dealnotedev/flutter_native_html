import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

void main() {
  testWidgets('plain-text quotes and automatic links use document semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final opened = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView.plainText(
              'Today https://example.test/work\n\n> Yesterday',
              config: HtmlRenderConfig(
                links: HtmlLinkCallbacks(onTap: opened.add),
              ),
            ),
          ),
        ),
      );
      expect(nodeLabelled('Quote').label, 'Quote');
      expect(nodeLabelled('Yesterday').label, 'Yesterday');
      expect(linkNodes().single.label, 'https://example.test/work');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(opened.single.url, 'https://example.test/work');
    } finally {
      handle.dispose();
    }
  });
}

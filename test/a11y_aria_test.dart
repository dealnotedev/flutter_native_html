import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

void main() {
  testWidgets(
    'a link hidden from semantics remains part of the message and keyboard order',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final opened = <HtmlLinkInfo>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: HtmlEmailView(
                html:
                    '<p>Message <span aria-hidden="true"><a href="https://example.test">'
                    'Hidden link</a></span> end</p>',
                config: HtmlRenderConfig(
                  links: HtmlLinkCallbacks(onTap: opened.add),
                ),
              ),
            ),
          ),
        );
        expect(
          find.textContaining('Hidden link', findRichText: true),
          findsWidgets,
        );
        expect(linkNodes(), isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(opened, hasLength(1));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('role img creates an inline image node with the accessible name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<p>Shipment <span role="img" aria-label="Delivered">✓</span> today</p>',
            ),
          ),
        ),
      );
      expect(
        nodeLabelled('Delivered').getSemanticsData().flagsCollection.isImage,
        isTrue,
      );
      expect(find.semantics.byLabel('✓').evaluate(), isEmpty);
    } finally {
      handle.dispose();
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

class _Strings extends DefaultHtmlEmailLocalizations {
  const _Strings();

  @override
  String get contentTooLarge => 'Die Nachricht ist zu gross.';

  @override
  String get quote => 'Zitat';

  @override
  String get imageBlocked => 'Bild blockiert';
}

void main() {
  testWidgets(
    'the message localizes rejection notices and honors custom text',
    (tester) async {
      Widget message(HtmlRenderConfig config) => MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(html: '<p>More than eight</p>', config: config),
        ),
      );
      const config = HtmlRenderConfig(
        maxHtmlCharacters: 8,
        localizations: _Strings(),
      );
      await tester.pumpWidget(message(config));
      expect(find.text('Die Nachricht ist zu gross.'), findsOneWidget);
      await tester.pumpWidget(
        message(config.copyWith(contentLimitMessage: 'Text unavailable')),
      );
      expect(find.text('Text unavailable'), findsOneWidget);
    },
  );

  testWidgets('quote and placeholder strings follow the message override', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<blockquote><p>Past reply</p></blockquote>'
                  '<img src="https://example.test/p.png" alt="Photo" width="200" height="80">',
              config: const HtmlRenderConfig(localizations: _Strings()),
            ),
          ),
        ),
      );
      expect(nodeLabelled('Zitat').getSemanticsData().label, 'Zitat');
      expect(nodeLabelled('Photo').getSemanticsData().hint, 'Bild blockiert');
    } finally {
      handle.dispose();
    }
  });
}

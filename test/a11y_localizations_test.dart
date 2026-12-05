import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart';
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

class _Delegate extends LocalizationsDelegate<HtmlEmailLocalizations> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<HtmlEmailLocalizations> load(Locale locale) => SynchronousFuture(
    locale.languageCode == 'de'
        ? const _Strings()
        : const DefaultHtmlEmailLocalizations(),
  );

  @override
  bool shouldReload(_Delegate old) => false;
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

  testWidgets(
    'an ambient locale change relabels without rebuilding the document',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        Widget host(Locale locale) => MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Localizations.override(
                context: context,
                locale: locale,
                delegates: const [_Delegate()],
                child: const HtmlEmailView(
                  html: '<blockquote>Previous message</blockquote>',
                  config: HtmlRenderConfig(enableTextSelection: false),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(host(const Locale('en')));
        expect(nodeLabelled('Quote').label, 'Quote');
        final builds = HtmlEmailView.debugDocumentBuildCount;
        await tester.pumpWidget(host(const Locale('de')));
        await tester.pump();
        expect(nodeLabelled('Zitat').label, 'Zitat');
        expect(HtmlEmailView.debugDocumentBuildCount, builds);
      } finally {
        handle.dispose();
      }
    },
  );
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: HtmlEmailView(html: html, config: config),
  ),
);

void main() {
  testWidgets('link action survives an unbreakable text box', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          '<p><nobr><a href="https://example.test/route">'
          'Find <b>route</b></a></nobr></p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
        ),
      );
      final link = linkNodes().single.getSemanticsData();
      expect(link.label, 'Find route');
      expect(link.hasAction(SemanticsAction.tap), isTrue);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('one styled text link exposes the URL, title and long press', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Look <a href="https://example.test/docs" title="Reference">Read <b>docs</b></a> now</p>',
          HtmlRenderConfig(
            links: HtmlLinkCallbacks(onTap: taps.add, onLongPress: taps.add),
          ),
        ),
      );
      final link = linkNodes().single.getSemanticsData();
      expect(link.label, 'Read docs');
      expect(link.linkUrl.toString(), 'https://example.test/docs');
      expect(link.tooltip, 'Reference');
      expect(link.customSemanticsActionIds, hasLength(1));
      expect(link.hasAction(SemanticsAction.longPress), isTrue);
      tester.semantics.tap(find.semantics.byLabel('Read docs'));
      await tester.pump();
      expect(taps.single.url, 'https://example.test/docs');
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'ARIA names replace block text and URL exposure can be disabled',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _host(
            '<span aria-hidden="true" id="caption">More information</span>'
            '<a style="display:block" aria-labelledby="caption" '
            'href="https://example.test">Click <b>here</b></a>',
            HtmlRenderConfig(
              accessibility: const HtmlAccessibilityConfig(
                exposeLinkUrls: false,
              ),
              links: HtmlLinkCallbacks(onTap: (_) {}),
            ),
          ),
        );
        final link = linkNodes().single.getSemanticsData();
        expect(link.label, 'More information');
        expect(link.linkUrl, isNull);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('image names and text combine into one link', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          '<a href="https://example.test"><img src="https://example.test/cart.png" '
          'width="20" height="20" alt="cart"> Checkout</a>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
        ),
      );
      expect(linkNodes().map((node) => node.label), ['cart Checkout']);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('stylized links retain the locale of their text runs', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _host(
          '<p><a lang="ja" href="https://example.test/ja"><b>日本語</b>を読む</a></p>',
          HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
        ),
      );
      final data = linkNodes().single.getSemanticsData();
      final locales = data.attributedLabel.attributes
          .whereType<LocaleStringAttribute>()
          .map((attribute) => attribute.locale.languageCode);
      expect(locales, contains('ja'));
    } finally {
      handle.dispose();
    }
  });
}

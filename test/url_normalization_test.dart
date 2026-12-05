import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: HtmlEmailView(html: html, config: config),
    ),
  ),
);

/// Taps the middle of [text] inside the paragraph that renders it.
Future<void> _tapText(WidgetTester tester, String text) async {
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + text.length),
    );
    await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
    await tester.pump();
    return;
  }
  fail("no paragraph renders '$text'");
}

void main() {
  group('HtmlNormalizedUrl', () {
    // (authored, normalized value, whether it parses)
    const table = <(String, String, bool)>[
      ('https://example.com/a', 'https://example.com/a', true),
      ('  https://example.com/x  ', 'https://example.com/x', true),
      ('\u0000\u001f https://example.com/\u0007', 'https://example.com/', true),
      (' https://lead.example/x\n/y', 'https://lead.example/x/y', true),
      ('https://exa\tmple.com/a\r\nb', 'https://example.com/ab', true),
      ('//cdn.example.com/a.png', 'https://cdn.example.com/a.png', true),
      ('HTTPS://Example.com/Path', 'https://Example.com/Path', true),
      (
        'https:\\\\example.com\\a\\b?q=\\x',
        'https://example.com/a/b?q=\\x',
        true,
      ),
      ('https:example.com/a', 'https://example.com/a', true),
      ('https:///example.com', 'https://example.com', true),
      ('https://bücher.example/a', 'https://xn--bcher-kva.example/a', true),
      (
        'https://user@münchen.example:8080/',
        'https://user@xn--mnchen-3ya.example:8080/',
        true,
      ),
      ('MAILTO:demo@example.com', 'mailto:demo@example.com', true),
      ('tel:+1 555 0100', 'tel:+1 555 0100', true),
      ('#top', '#top', true),
      ('page.html', 'page.html', true),
      ('   ', '', true),
      ('https://', 'https://', false),
      ('https://exa mple.com/', 'https://exa mple.com/', false),
      ('https://example.com:99999/', 'https://example.com:99999/', false),
    ];

    for (final (raw, value, parses) in table) {
      test('normalizes ${raw.replaceAll(RegExp(r'[\x00-\x1f]'), '·')}', () {
        final url = HtmlNormalizedUrl.parse(raw);
        expect(url.raw, raw);
        expect(url.value, value);
        expect(url.uri != null, parses);
        if (parses) {
          // The value always survives the README's Uri.parse.
          expect(() => Uri.parse(url.value), returnsNormally);
          expect(url.uri, Uri.parse(url.value));
        }
      });
    }

    test('reports fragments and relative values', () {
      expect(HtmlNormalizedUrl.parse(' #top').isFragment, isTrue);
      expect(HtmlNormalizedUrl.parse('page.html').isRelative, isTrue);
      expect(HtmlNormalizedUrl.parse('//example.com').isRelative, isFalse);
      expect(HtmlNormalizedUrl.parse(' ').isEmpty, isTrue);
    });

    test('converts hosts to punycode (RFC 3492 vectors)', () {
      expect(
        HtmlNormalizedUrl.hostToAscii('bücher.example'),
        'xn--bcher-kva.example',
      );
      expect(
        HtmlNormalizedUrl.hostToAscii('пример.рф'),
        'xn--e1afmkfd.xn--p1ai',
      );
      expect(HtmlNormalizedUrl.hostToAscii('例え.テスト'), 'xn--r8jz45g.xn--zckzah');
      expect(
        HtmlNormalizedUrl.hostToAscii('MÜNCHEN.example'),
        'xn--mnchen-3ya.example',
      );
      expect(HtmlNormalizedUrl.hostToAscii('example。com'), 'example.com');
      expect(HtmlNormalizedUrl.hostToAscii('Example.COM'), 'example.com');
    });
  });

  group('hrefs delivered to the host', () {
    testWidgets('are normalized before the deprecated onLinkTap', (
      tester,
    ) async {
      final urls = <String>[];
      await tester.pumpWidget(
        _host(
          '<p><a href="  https://example.com/x\n/y  ">first</a></p>'
          '<p><a href="//example.com/z">second</a></p>',
          HtmlRenderConfig(
            enableTextSelection: false,
            // ignore: deprecated_member_use_from_same_package
            onLinkTap: (url, _) => urls.add(url),
          ),
        ),
      );
      await _tapText(tester, 'first');
      await _tapText(tester, 'second');
      expect(urls, ['https://example.com/x/y', 'https://example.com/z']);
      // A legacy `Uri.parse(url)` handler does not throw on what it receives.
      for (final url in urls) {
        expect(() => Uri.parse(url), returnsNormally);
      }
    });

    testWidgets('keep the raw form and a parsed uri in HtmlLinkInfo', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p><a href=" https://bücher.example/a\tb ">shop</a> '
          '<a href="#section">jump</a></p>',
          HtmlRenderConfig(
            enableTextSelection: false,
            links: HtmlLinkCallbacks(onTap: taps.add),
          ),
        ),
      );
      await _tapText(tester, 'shop');
      final shop = taps.single;
      expect(shop.rawHref, ' https://bücher.example/a\tb ');
      expect(shop.url, 'https://xn--bcher-kva.example/ab');
      expect(shop.uri, Uri.parse('https://xn--bcher-kva.example/ab'));
      expect(shop.isFragment, isFalse);
      expect(shop.isRelative, isFalse);

      taps.clear();
      await _tapText(tester, 'jump');
      expect(taps.single.isFragment, isTrue);
      expect(taps.single.isRelative, isTrue);
      expect(taps.single.uri, Uri.parse('#section'));
    });

    testWidgets('an href that is not a URL reaches only the rich callback', (
      tester,
    ) async {
      final legacy = <String>[];
      final rich = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p><a href="https://exa mple.com/">broken</a></p>',
          HtmlRenderConfig(
            enableTextSelection: false,
            links: HtmlLinkCallbacks(onTap: rich.add),
          ),
        ),
      );
      await _tapText(tester, 'broken');
      expect(rich.single.uri, isNull);
      expect(rich.single.url, 'https://exa mple.com/');

      await tester.pumpWidget(
        _host(
          '<p><a href="http://[::1">broken</a></p>',
          HtmlRenderConfig(
            enableTextSelection: false,
            // ignore: deprecated_member_use_from_same_package
            onLinkTap: (url, _) => legacy.add(url),
          ),
        ),
      );
      await _tapText(tester, 'broken');
      expect(legacy, isEmpty);
    });
  });
}

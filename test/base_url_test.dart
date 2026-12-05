import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// The document base URL: the message's <base href> resolved against
// HtmlRenderConfig.baseUri (the message's own URL), or that URL alone.
// It applies to authored link hrefs only; resolving never fetches.

final _taps = <HtmlLinkInfo>[];

Future<HtmlLinkInfo> _tapLink(
  WidgetTester tester,
  String html, {
  Uri? baseUri,
  String text = 'link',
}) async {
  _taps.clear();
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          child: HtmlEmailView(
            html: html,
            config: HtmlRenderConfig(
              baseUri: baseUri,
              links: HtmlLinkCallbacks(onTap: _taps.add),
              // These tests read how links are described: links into the
              // message reach onTap instead of scrolling.
              followFragmentLinks: false,
            ),
          ),
        ),
      ),
    ),
  );
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + text.length),
        )
        .first;
    await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
    await tester.pump(const Duration(milliseconds: 500));
    return _taps.single;
  }
  throw StateError('no $text');
}

void main() {
  group('HtmlNormalizedUrl.resolveAgainst', () {
    final base = Uri.parse('https://news.example/2026/index.html?x=1');

    test('resolves relative paths, queries and network paths', () {
      String resolve(String href) =>
          HtmlNormalizedUrl.parse(href).resolveAgainst(base).value;
      expect(resolve('issue.html'), 'https://news.example/2026/issue.html');
      expect(resolve('../a b.html'), 'https://news.example/a%20b.html');
      expect(resolve('?page=2'), 'https://news.example/2026/index.html?page=2');
      expect(resolve('//cdn.example/x'), 'https://cdn.example/x');
      expect(resolve(r'\docs\a.html'), 'https://news.example/docs/a.html');
      expect(resolve('https://other.example/'), 'https://other.example/');
    });

    test('keeps the raw href, empty and fragment-only values', () {
      final resolved = HtmlNormalizedUrl.parse('a.html').resolveAgainst(base);
      expect(resolved.raw, 'a.html');
      expect(
        HtmlNormalizedUrl.parse('#top').resolveAgainst(base).value,
        '#top',
      );
      expect(HtmlNormalizedUrl.parse(' ').resolveAgainst(base).value, '');
    });
  });

  testWidgets('<base href> resolves relative links', (tester) async {
    // Chrome navigates to https://news.example/2026/issue.html.
    final link = await _tapLink(
      tester,
      '<html><head><base href="https://news.example/2026/"></head>'
      '<body><p><a href="issue.html">link</a></p></body></html>',
    );
    expect(link.uri, Uri.parse('https://news.example/2026/issue.html'));
    expect(link.url, 'https://news.example/2026/issue.html');
    expect(link.rawHref, 'issue.html');
    expect(link.isRelative, isTrue);
    expect(link.scheme, 'https');
  });

  testWidgets('config.baseUri alone resolves relative links', (tester) async {
    final link = await _tapLink(
      tester,
      '<p><a href="/help?q=1">link</a></p>',
      baseUri: Uri.parse('https://mail.example/messages/42'),
    );
    expect(link.url, 'https://mail.example/help?q=1');
    expect(link.rawHref, '/help?q=1');
  });

  testWidgets('a relative <base href> resolves against config.baseUri', (
    tester,
  ) async {
    final link = await _tapLink(
      tester,
      '<html><head><base href="sub/"></head>'
      '<body><p><a href="page.html">link</a></p></body></html>',
      baseUri: Uri.parse('https://mail.example/messages/42'),
    );
    expect(link.url, 'https://mail.example/messages/sub/page.html');

    // Without the message URL a relative base is ignored.
    final alone = await _tapLink(
      tester,
      '<html><head><base href="sub/"></head>'
      '<body><p><a href="page.html">link</a></p></body></html>',
    );
    expect(alone.url, 'page.html');
  });

  testWidgets('a javascript: or data: base is ignored', (tester) async {
    for (final base in [
      'javascript:alert(1)//',
      'data:text/html,x',
      'cid:part1',
      'file:///tmp/',
    ]) {
      final link = await _tapLink(
        tester,
        '<html><head><base href="$base"></head>'
        '<body><p><a href="page.html">link</a></p></body></html>',
      );
      expect(link.url, 'page.html', reason: base);
    }
  });

  testWidgets('fragment-only and empty hrefs are never resolved', (
    tester,
  ) async {
    // Deliberately unlike Chrome (which would leave the message for
    // base#top): a table of contents stays inside the message.
    const head = '<html><head><base href="https://news.example/"></head>';
    final top = await _tapLink(
      tester,
      '$head<body><p><a href="#top">link</a></p></body></html>',
    );
    expect(top.url, '#top');
    expect(top.fragment, 'top');
    final empty = await _tapLink(
      tester,
      '$head<body><p><a href="">link</a></p></body></html>',
    );
    expect(empty.url, '');
    expect(empty.fragment, isNull);
  });

  testWidgets('a link shown as another host than its resolved one deceives', (
    tester,
  ) async {
    final link = await _tapLink(
      tester,
      '<html><head><base href="https://phish.example.net/"></head>'
      '<body><p><a href="login">bank.example.com</a></p></body></html>',
      text: 'bank.example.com',
    );
    expect(link.url, 'https://phish.example.net/login');
    expect(link.isDeceptive, isTrue);
  });

  testWidgets('<base> is not rendered and auto-detected links stay as found', (
    tester,
  ) async {
    final parsed = HtmlEmailParser().parse(
      '<html><head><base href="https://news.example/"></head><body>'
      '<base href="https://other.example/"><p>Visit www.site.example or '
      '<a href="a.html">link</a></p></body></html>',
    );
    expect(parsed.root.querySelector('base'), isNull);
    _taps.clear();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 400,
          child: HtmlEmailView.document(
            document: parsed,
            config: HtmlRenderConfig(
              links: HtmlLinkCallbacks(onTap: _taps.add),
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText).first,
    );
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    for (final text in ['www.site.example', 'link']) {
      final index = plain.indexOf(text);
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: index, extentOffset: index + text.length),
          )
          .first;
      await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(_taps.map((link) => link.url), [
      'https://www.site.example',
      'https://news.example/a.html',
    ]);
  });
}

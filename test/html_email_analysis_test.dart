import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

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

Future<List<HtmlLinkInfo>> _tapped(
  WidgetTester tester,
  String html,
  List<String> texts,
) async {
  final tapped = <HtmlLinkInfo>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: HtmlEmailView(
            html: html,
            config: HtmlRenderConfig(
              links: HtmlLinkCallbacks(onTap: tapped.add),
            ),
          ),
        ),
      ),
    ),
  );
  for (final text in texts) {
    await _tapText(tester, text);
  }
  return [for (final link in tapped) link.withGlobalRect(null)];
}

void main() {
  group('resources', () {
    test('relative sources resolve against the document base', () {
      var analysis = analyzeHtmlEmail(
        '<html><head><base href="https://cdn.example.com/m/"></head><body>'
        '<img src="hero.png" width=300 height=100>'
        '<div style="background-image:url(bg.png)">x</div></body></html>',
      );
      expect(analysis.hasRemoteContent, isTrue);
      expect(analysis.remoteResourceCount, 2);
      expect(
        [for (final resource in analysis.resources) resource.url],
        [
          'https://cdn.example.com/m/hero.png',
          'https://cdn.example.com/m/bg.png',
        ],
      );
      expect(
        analysis.resources.every(
          (resource) => resource.origin == HtmlResourceOrigin.remote,
        ),
        isTrue,
      );
      // The host's base URL without a <base>.
      analysis = analyzeHtmlEmail(
        '<img src="hero.png" width=300 height=100>',
        config: HtmlRenderConfig(
          baseUri: Uri.parse('https://cdn.example.com/'),
        ),
      );
      expect(analysis.resources.single.url, 'https://cdn.example.com/hero.png');
      expect(analysis.hasRemoteContent, isTrue);
      // Without any base it stays relative.
      analysis = analyzeHtmlEmail('<img src="hero.png">');
      expect(analysis.resources.single.origin, HtmlResourceOrigin.relative);
      expect(analysis.hasRemoteContent, isFalse);
    });

    test('srcset and <picture> sources are the ones the view loads', () {
      var analysis = analyzeHtmlEmail(
        '<img srcset="https://img.example.com/a.png 1x, '
        'https://img.example.com/a2.png 2x" width=100 height=40>',
      );
      expect(analysis.resources.single.url, 'https://img.example.com/a.png');
      expect(analysis.hasRemoteContent, isTrue);
      analysis = analyzeHtmlEmail(
        '<picture><source srcset="https://img.example.com/b.webp" '
        'type="image/webp"><img src="cid:part1@example.com" width=20 '
        'height=20></picture>',
      );
      expect(analysis.resources.single.url, 'https://img.example.com/b.webp');
      expect(analysis.hasRemoteContent, isTrue);
      expect(analysis.referencedContentIds, isEmpty);
    });

    test('a linked image reports its link resolved like HtmlImageInfo', () {
      final analysis = analyzeHtmlEmail(
        '<base href="https://example.com/dir/"><a href="page.html">'
        '<img src="https://img.example.com/a.png"></a>',
      );
      expect(
        analysis.resources.single.linkHref,
        'https://example.com/dir/page.html',
      );
    });

    testWidgets('remote resources are what the view blocks', (tester) async {
      for (final (html, config) in [
        (
          '<html><head><base href="https://cdn.example.com/m/"></head><body>'
              '<img src="hero.png" width=300 height=100></body></html>',
          const HtmlRenderConfig(),
        ),
        (
          '<img src="hero.png" width=300 height=100>',
          HtmlRenderConfig(baseUri: Uri.parse('https://cdn.example.com/')),
        ),
        (
          '<img srcset="https://img.example.com/a.png 1x, '
              'https://img.example.com/a2.png 2x" width=100 height=40>',
          const HtmlRenderConfig(),
        ),
        (
          '<picture><source srcset="https://img.example.com/b.webp" '
              'type="image/webp"><img src="cid:part1@example.com" width=20 '
              'height=20></picture>',
          const HtmlRenderConfig(),
        ),
      ]) {
        HtmlRenderReport? report;
        await tester.pumpWidget(
          MaterialApp(
            home: SingleChildScrollView(
              child: HtmlEmailView(
                html: html,
                config: config.copyWith(onRenderReport: (r) => report = r),
              ),
            ),
          ),
        );
        await tester.pump();
        final images = report!.images!;
        final analysis = analyzeHtmlEmail(html, config: config);
        expect(analysis.hasRemoteContent, images.hasBlockedRemoteContent);
        expect(images.blockedHosts, {
          for (final resource in analysis.resources)
            if (resource.isRemote) resource.uri!.host,
        });
      }
    });

    test('kinds in document order, fonts first', () {
      final analysis = analyzeHtmlEmail(
        '<style>@font-face{font-family:X;src:url("https://example.com/x.woff2") '
        'format("woff2"),url(https://example.com/x.woff)}'
        '.hero{background-image:url(https://example.com/hero.png)}'
        '.unused{background:url(https://example.com/never.png)}</style>'
        '<img src="https://example.com/a.png">'
        '<table background="https://example.com/bg.png"><tr>'
        '<td class="hero">x</td>'
        '<td style="background:url(\'https://example.com/inline.png\')">y</td>'
        '</tr></table>'
        '<ul style="list-style-image:url(https://example.com/dot.png)">'
        '<li>one</li><li>two</li></ul>',
      );
      expect(
        [for (final r in analysis.resources) (r.kind, r.url)],
        [
          (HtmlResourceKind.font, 'https://example.com/x.woff2'),
          (HtmlResourceKind.font, 'https://example.com/x.woff'),
          (HtmlResourceKind.image, 'https://example.com/a.png'),
          (HtmlResourceKind.backgroundAttribute, 'https://example.com/bg.png'),
          (HtmlResourceKind.cssBackground, 'https://example.com/hero.png'),
          (HtmlResourceKind.cssBackground, 'https://example.com/inline.png'),
          (HtmlResourceKind.listStyleImage, 'https://example.com/dot.png'),
          (HtmlResourceKind.listStyleImage, 'https://example.com/dot.png'),
        ],
      );
      expect(analysis.resources.first.rendererLoads, isFalse);
      expect(analysis.remoteResourceCount, 7);
    });

    test('origins, cid ids and data: headers only', () {
      final payload = 'A' * 5000;
      final analysis = analyzeHtmlEmail(
        '<img src="https://example.com/a.png"><img src="//cdn.example.com/b.png">'
        '<img src="data:image/png;base64,$payload">'
        '<img src="cid:%3Cpart1.abc@example.com%3E"><img src="images/c.png">',
      );
      final [https, relativeScheme, data, cid, relative] = analysis.resources;
      expect(https.origin, HtmlResourceOrigin.remote);
      expect(relativeScheme.url, 'https://cdn.example.com/b.png');
      expect(relativeScheme.origin, HtmlResourceOrigin.remote);
      expect(data.origin, HtmlResourceOrigin.inline);
      expect(data.url, 'data:image/png;base64');
      expect(data.dataLength, 5000);
      expect(data.uri, isNull);
      expect(cid.origin, HtmlResourceOrigin.attachment);
      expect(cid.contentId, 'part1.abc@example.com');
      expect(relative.origin, HtmlResourceOrigin.relative);
      expect(analysis.referencedContentIds, {'part1.abc@example.com'});
      expect(analysis.toString(), isNot(contains(payload)));
    });

    test('visibility', () {
      final analysis = analyzeHtmlEmail(
        '<img src="https://example.com/1.png">'
        '<div style="display:none"><img src="https://example.com/2.png"></div>'
        '<img style="visibility:hidden" src="https://example.com/3.png">'
        '<div style="opacity:0"><img src="https://example.com/4.png"></div>'
        '<div style="max-height:0;overflow:hidden">'
        '<img src="https://example.com/5.png"></div>',
      );
      expect(
        [for (final r in analysis.resources) r.visibility],
        [
          HtmlResourceVisibility.visible,
          HtmlResourceVisibility.notRendered,
          HtmlResourceVisibility.hidden,
          HtmlResourceVisibility.hidden,
          HtmlResourceVisibility.hidden,
        ],
      );
      expect(analysis.resources[1].rendererLoads, isFalse);
      expect(analysis.resources[2].rendererLoads, isTrue);
    });

    test('declared sizes, alt and the enclosing link', () {
      final analysis = analyzeHtmlEmail(
        '<a href=" https://Example.com/shop "><img src="https://example.com/a.png" '
        'width="120" height="40px" alt="Shop"></a>'
        '<img src="https://example.com/b.png" style="width:2em;height:auto" '
        'width="300" height="90">'
        '<img src="https://example.com/c.png" width="100%">',
      );
      final [a, b, c] = analysis.resources;
      expect((a.declaredWidth, a.declaredHeight), (120, 40));
      expect(a.alt, 'Shop');
      // Normalized like HtmlLinkInfo.url: trimmed, host case kept.
      expect(a.linkHref, 'https://Example.com/shop');
      // CSS px first (2em at the 14 px base font), `auto` gives null.
      expect((b.declaredWidth, b.declaredHeight), (28, null));
      expect(c.declaredWidth, isNull);
      expect(b.linkHref, isNull);
    });

    test('the image policy does not change the result', () {
      const html =
          '<img src="https://example.com/a.png"><img src="cid:logo">'
          '<div style="background:url(https://example.com/bg.png)">x</div>';
      final blocking = analyzeHtmlEmail(html);
      final allowing = analyzeHtmlEmail(
        html,
        config: const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(allowRemoteImages: true),
        ),
      );
      expect(allowing, blocking);
      expect(blocking.hasRemoteContent, isTrue);
    });

    test('no remote content for cid and data images only', () {
      final analysis = analyzeHtmlEmail(
        '<img src="cid:logo@example.com"><img src="data:image/gif;base64,R0lG">',
      );
      expect(analysis.hasRemoteContent, isFalse);
      expect(analysis.remoteResources, isEmpty);
      // A hidden remote image the renderer does not build is no reason for
      // an images banner.
      expect(
        analyzeHtmlEmail(
          '<div style="display:none"><img src="https://example.com/a.png"></div>',
        ).hasRemoteContent,
        isFalse,
      );
    });

    test('tracker signals', () {
      final analysis = analyzeHtmlEmail(
        '<img src="https://example.com/logo.png" width="200" height="60">'
        '<img src="https://mail.example.com/wf/open?upn=1" width="1" height="1">'
        '<img src="https://example.com/p.gif" style="display:block;width:1px;'
        'height:1px;border:0">'
        '<img src="https://stats.tracker.example/x.png" width="20" height="20">'
        '<div style="display:none"><img src="https://example.com/h.png"></div>',
        options: const HtmlAnalysisOptions(trackerHosts: {'tracker.example'}),
      );
      expect(
        [for (final r in analysis.resources) r.trackerSignals],
        [
          isEmpty,
          {HtmlTrackerSignal.tinyImage, HtmlTrackerSignal.trackingUrl},
          {HtmlTrackerSignal.tinyImage},
          {HtmlTrackerSignal.trackerHost},
          {HtmlTrackerSignal.hiddenImage},
        ],
      );
      expect(analysis.likelyTrackerCount, 4);
    });
  });

  group('links', () {
    testWidgets('equal what links.onTap receives', (tester) async {
      const html =
          '<p><a href="https://example.com/x" class="cta">click <b>here</b></a>'
          ' and <a style="text-transform:uppercase" '
          'href="https://shop.example.com">buy now</a> and '
          '<a href="https://evil.example">https://bank.example</a></p>';
      final tapped = await _tapped(tester, html, [
        'click',
        'BUY NOW',
        'https://bank.example',
      ]);
      final analysis = analyzeHtmlEmail(html);
      expect([for (final link in analysis.links) link.info], tapped);
      expect(analysis.links.first.info.text, 'click here');
      expect(analysis.deceptiveLinks.single.info.url, 'https://evil.example');
    });

    testWidgets('equal what links.onTap receives for any content', (
      tester,
    ) async {
      for (final (html, tap, text) in [
        // An inline-block label: the view reported "" and missed the
        // deception.
        (
          '<p><a href="https://evil.example/x"><span style="display:'
              'inline-block;padding:6px">https://bank.example</span></a></p>',
          'https://bank.example',
          'https://bank.example',
        ),
        // Blocks, a table and a list are separated by a space.
        (
          '<a href="https://example.com/b"><div>Line1</div>'
              '<div>Line2</div></a>',
          'Line1',
          'Line1 Line2',
        ),
        (
          '<a href="https://example.com/t"><table><tr><td>Cell A</td>'
              '<td>Cell B</td></tr></table></a>',
          'Cell A',
          'Cell A Cell B',
        ),
        ('<a href="https://example.com/p"><p>a</p><p>b</p></a>', 'a', 'a b'),
        (
          '<a href="https://example.com/l"><ul><li>a</li><li>b</li></ul></a>',
          'a',
          'a b',
        ),
        // Fillers are dropped.
        (
          '<p><a href="https://example.com/r">Read&nbsp;&nbsp;more&zwnj;</a>'
              '</p>',
          'Read',
          'Read more',
        ),
        // Hidden text is not the link's text.
        (
          '<p><a href="https://evil.example.net/login"><span style="display:'
              'none">www.bank.example</span><span style="font-size:0">'
              'www.bank.example</span>Open</a></p>',
          'Open',
          'Open',
        ),
        (
          '<base href="https://example.com/dir/"><p><a href="page.html" '
              'style="text-transform:uppercase"><span>go</span> on</a></p>',
          'GO',
          'GO ON',
        ),
      ]) {
        final tapped = await _tapped(tester, html, [tap]);
        final analysis = analyzeHtmlEmail(html);
        expect([for (final link in analysis.links) link.info], tapped);
        expect(tapped.single.text, text);
        expect(
          analysis.deceptiveLinks.length,
          tapped.where((link) => link.isDeceptive).length,
        );
      }
    });

    testWidgets('auto-detected links equal the view\'s', (tester) async {
      const html =
          '<p>Visit www.example.com or write to ann@example.com today.</p>';
      final tapped = await _tapped(tester, html, [
        'www.example.com',
        'ann@example.com',
      ]);
      final analysis = analyzeHtmlEmail(html);
      expect([for (final link in analysis.links) link.info], tapped);
      expect(analysis.links.every((link) => link.info.isAutoDetected), isTrue);
    });

    test('auto-links follow the renderer rules', () {
      expect(
        analyzeHtmlEmail(
          '<p><code>see config.py and example.com</code></p>',
        ).links,
        isEmpty,
      );
      expect(
        analyzeHtmlEmail(
          '<p><a href="https://example.com">www.example.org</a></p>',
        ).links.single.info.isAutoDetected,
        isFalse,
      );
      expect(
        analyzeHtmlEmail(
          '<p style="visibility:hidden">www.example.com</p>',
        ).links,
        isEmpty,
      );
      expect(
        analyzeHtmlEmail(
          '<p>www.example.com</p>',
          config: const HtmlRenderConfig(autoLinkify: false),
        ).links,
        isEmpty,
      );
      // Text split by <wbr> is joined.
      expect(
        analyzeHtmlEmail(
          '<p>https://example.com/<wbr>long/<wbr>path</p>',
        ).links.single.info.url,
        'https://example.com/long/path',
      );
    });

    test('relative links resolve against the base href', () {
      final analysis = analyzeHtmlEmail(
        '<html><head><base href="https://example.com/dir/"></head><body>'
        '<a href="page.html">relative</a><a href="#top">fragment</a>'
        '<a href="https://other.example/x">absolute</a></body></html>',
      );
      expect(
        [for (final link in analysis.links) link.resolvedUri],
        [
          Uri.parse('https://example.com/dir/page.html'),
          null,
          Uri.parse('https://other.example/x'),
        ],
      );
      expect(
        analysis.warnings.map((w) => w.kind),
        isNot(contains(HtmlAnalysisWarningKind.relativeUrlsWithoutBase)),
      );
      final unresolved = analyzeHtmlEmail('<a href="page.html">x</a>');
      expect(unresolved.links.single.resolvedUri, isNull);
      expect(
        unresolved.warnings,
        contains(
          const HtmlAnalysisWarning(
            HtmlAnalysisWarningKind.relativeUrlsWithoutBase,
            1,
          ),
        ),
      );
    });

    test('hidden links, image links and links in quotes', () {
      final analysis = analyzeHtmlEmail(
        '<div style="display:none"><a href="https://example.com/h">h</a></div>'
        '<a href="https://example.com/logo"><img src="cid:logo" alt="Logo"></a>'
        '<blockquote type="cite"><a href="https://example.com/q">q</a>'
        '</blockquote>',
      );
      final [hidden, image, quoted] = analysis.links;
      expect(hidden.isHidden, isTrue);
      expect(image.wrapsImage, isTrue);
      expect(image.imageAlt, 'Logo');
      expect(image.info.text, '');
      expect(quoted.isInQuote, isTrue);
      expect(
        analysis.warnings,
        contains(
          const HtmlAnalysisWarning(HtmlAnalysisWarningKind.hiddenLinks, 1),
        ),
      );
    });
  });

  group('preheader and preview', () {
    final spam = List.filled(40, '&zwnj;&nbsp;').join();
    for (final (name, style) in [
      ('display:none', 'display:none'),
      ('display:none with mso-hide', 'display:none;mso-hide:all'),
      (
        'the classic combination',
        'display:none;font-size:1px;color:#ffffff;line-height:1px;'
            'max-height:0px;max-width:0px;opacity:0;overflow:hidden',
      ),
      ('max-height:0', 'max-height:0;overflow:hidden'),
      ('opacity:0', 'opacity:0'),
      ('visibility:hidden', 'visibility:hidden'),
      ('tiny transparent text', 'font-size:1px;color:transparent'),
    ]) {
      test(name, () {
        final analysis = analyzeHtmlEmail(
          '<img src="https://example.com/logo.png">'
          '<div style="$style">Your order has shipped$spam</div>'
          '<p>Hello reader</p>',
        );
        expect(analysis.preheader, 'Your order has shipped');
        expect(analysis.previewText, 'Your order has shipped');
        expect(analysis.plainText, 'Hello reader');
      });
    }

    test('a hidden element with only filler is skipped', () {
      final analysis = analyzeHtmlEmail(
        '<div style="display:none">$spam</div>'
        '<div style="display:none">Real preheader</div><p>Body</p>',
      );
      expect(analysis.preheader, 'Real preheader');
    });

    test('none: hidden text after the first visible text', () {
      final analysis = analyzeHtmlEmail(
        '<p>Visible first</p><div style="display:none">Too late</div>',
      );
      expect(analysis.preheader, isNull);
      expect(analysis.previewText, 'Visible first');
    });

    test('the preview is cut at a word boundary without an ellipsis', () {
      final analysis = analyzeHtmlEmail(
        '<p>The quick brown fox</p><p>jumps over the lazy dog</p>',
        options: const HtmlAnalysisOptions(previewLength: 30),
      );
      expect(analysis.previewText, 'The quick brown fox jumps over');
      expect(
        analyzeHtmlEmail(
          '<p>Reply</p><blockquote type="cite"><p>Quoted</p></blockquote>',
        ).previewText,
        'Reply',
      );
    });

    test('title, language and charset', () {
      final analysis = analyzeHtmlEmail(
        '<html lang="de"><head><meta charset="UTF-8"><title>  Your\n  '
        'receipt </title></head><body><p>Hallo</p></body></html>',
      );
      expect(analysis.title, 'Your receipt');
      expect(analysis.facts.language, 'de');
      expect(analysis.facts.declaredCharset, 'utf-8');
    });
  });

  group('author colour scheme', () {
    const fixtures = {
      'plain': '<p>Hello</p>',
      'light dark meta':
          '<meta name="color-scheme" content="light dark"><p>Hello</p>',
      'only light': '<style>:root{color-scheme:only light}</style><p>Hello</p>',
      'dark media rules':
          '<style>@media (prefers-color-scheme: dark){body{background:#000;'
          'color:#fff}}</style><p>Hello</p>',
      'Outlook.com selectors':
          '<style>[data-ogsc] .text{color:#ffffff}</style>'
          '<p class="text">Hello</p>',
      'body color-scheme dark':
          '<style>body{color-scheme:dark}</style><p>Hello</p>',
      'supported-color-schemes meta':
          '<meta name="supported-color-schemes" content="light">'
          '<p style="background:#336699;color:#fff">Hello</p>',
    };
    for (final MapEntry(key: name, value: html) in fixtures.entries) {
      testWidgets('matches onColorDecision: $name', (tester) async {
        HtmlEmailColorDecision? decision;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                child: HtmlEmailView(
                  html: html,
                  config: HtmlRenderConfig(
                    colorMode: HtmlEmailColorMode.dark,
                    onColorDecision: (value) => decision = value,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final scheme = analyzeHtmlEmail(html).colorScheme;
        expect(decision, isNotNull);
        expect(scheme.supportsDark, decision!.authorSupportsDark);
        expect(scheme.onlyLight, decision!.senderPrefersLight);
      });
    }

    test('reports what the author declares', () {
      expect(
        analyzeHtmlEmail(fixtures['light dark meta']!).colorScheme,
        const HtmlAuthorColorScheme(declared: 'light dark', supportsDark: true),
      );
      expect(
        analyzeHtmlEmail(fixtures['only light']!).colorScheme.onlyLight,
        isTrue,
      );
      final rules = analyzeHtmlEmail(fixtures['dark media rules']!).colorScheme;
      expect(rules.hasDarkMediaRules, isTrue);
      expect(rules.supportsDark, isTrue);
      final outlook = analyzeHtmlEmail(
        fixtures['Outlook.com selectors']!,
      ).colorScheme;
      expect(outlook.hasOutlookDarkSelectors, isTrue);
    });
  });

  group('warnings and limits', () {
    test('removed, ignored and suspicious content', () {
      final analysis = analyzeHtmlEmail(
        '<html><head><link rel="stylesheet" href="https://example.com/a.css">'
        '<style>@import url(https://example.com/b.css);'
        '@font-face{font-family:F;src:url(https://example.com/f.woff)}</style>'
        '</head><body><script>x()</script><iframe src="https://example.com">'
        '</iframe><p onclick="x()">Text</p><form><input name="q">'
        '<select><option>a</option></select><textarea></textarea></form>'
        '<a href="javascript:alert(1)">bad</a>'
        '<a href="https://evil.example">https://bank.example</a>'
        '<img src="images/a.png"></body></html>',
      );
      HtmlAnalysisWarning? warning(HtmlAnalysisWarningKind kind) => analysis
          .warnings
          .where((warning) => warning.kind == kind)
          .firstOrNull;
      expect(warning(HtmlAnalysisWarningKind.unsafeContentRemoved)?.count, 4);
      // The option inside the removed select is not counted on its own.
      expect(warning(HtmlAnalysisWarningKind.formControlsRemoved)?.count, 3);
      expect(
        warning(HtmlAnalysisWarningKind.remoteStylesheetIgnored)?.count,
        2,
      );
      expect(warning(HtmlAnalysisWarningKind.remoteFontIgnored)?.count, 1);
      expect(warning(HtmlAnalysisWarningKind.deceptiveLinks)?.count, 1);
      expect(
        warning(HtmlAnalysisWarningKind.relativeUrlsWithoutBase)?.count,
        1,
      );
      expect(analysis.warnings.map((w) => w.kind).toSet(), hasLength(6));
    });

    test('truncated lists', () {
      final analysis = analyzeHtmlEmail(
        '${'<img src="https://example.com/a.png">' * 5}'
        '${'<a href="https://example.com/x">x</a>' * 5}',
        options: const HtmlAnalysisOptions(maxResources: 2, maxLinks: 3),
      );
      expect(analysis.resources, hasLength(2));
      expect(analysis.links, hasLength(3));
      expect(
        analysis.warnings,
        contains(
          const HtmlAnalysisWarning(
            HtmlAnalysisWarningKind.truncated,
            5,
            detail: 'resources, links',
          ),
        ),
      );
    });

    test('a parse-limit rejection gives a bounded plain-text fallback', () {
      final analysis = analyzeHtmlEmail(
        '<html><head><style>p{color:red}</style><script>x</script></head>'
        '<body><p>Hello &amp; welcome</p>${'<p>more</p>' * 50}</body></html>',
        config: const HtmlRenderConfig(maxHtmlCharacters: 120),
      );
      expect(analysis.rejectedBy?.limit, HtmlContentLimit.htmlCharacters);
      expect(analysis.resources, isEmpty);
      expect(analysis.links, isEmpty);
      expect(analysis.preheader, isNull);
      expect(analysis.plainText, startsWith('Hello & welcome'));
      expect(analysis.plainText, isNot(contains('color:red')));
      expect(
        analyzeHtmlEmail(
          '<p>a</p><p>b</p><p>c</p>',
          config: const HtmlRenderConfig(maxDomNodes: 4),
        ).rejectedBy?.limit,
        HtmlContentLimit.domNodes,
      );
    });

    test('an exhausted selector budget degrades like the render pass', () {
      final rules = List.generate(40, (i) => 'div .c$i p{color:red}').join();
      final analysis = analyzeHtmlEmail(
        '<style>$rules</style>'
        '${'<div><span class="c1"><p>Text</p></span></div>' * 40}',
        config: const HtmlRenderConfig(maxCssMatchVisits: 50),
      );
      expect(analysis.limitsApplied, contains(HtmlContentLimit.selectorBudget));
      expect(analysis.plainText, contains('Text'));
    });

    test('flattened nesting is reported', () {
      final analysis = analyzeHtmlEmail(
        '${'<div>' * 20}deep${'</div>' * 20}',
        config: const HtmlRenderConfig(maxDomDepth: 8),
      );
      expect(analysis.limitsApplied, {HtmlContentLimit.domDepth});
      expect(analysis.plainText, 'deep');
    });

    test('inline style diagnostics', () {
      final analysis = analyzeHtmlEmail(
        '<p style="transition:all 1s;-webkit-transition:all 1s;'
        'mso-line-height-rule:exactly;--brand:red;color:notacolor">x</p>',
      );
      expect(
        analysis.unsupportedFeatures,
        contains(
          const HtmlUnsupportedFeature(
            HtmlUnsupportedFeatureKind.cssProperty,
            'transition',
            1,
          ),
        ),
      );
      expect(
        analysis.unsupportedFeatures.map((f) => f.name),
        isNot(anyOf(contains('-webkit-transition'), contains('--brand'))),
      );
      expect(
        analyzeHtmlEmail(
          '<p style="transition:all 1s">x</p>',
          options: const HtmlAnalysisOptions(inlineCssDiagnostics: false),
        ).unsupportedFeatures,
        isEmpty,
      );
    });
  });

  group('never throws', () {
    test('a throwing link detector is contained', () {
      final analysis = analyzeHtmlEmail(
        '<p>www.example.com</p><a href="https://example.com">x</a>',
        config: const HtmlRenderConfig(linkDetector: _ThrowingLinkDetector()),
      );
      expect(analysis.links, hasLength(1));
      expect(
        analysis.warnings,
        contains(
          const HtmlAnalysisWarning(
            HtmlAnalysisWarningKind.detectorFailed,
            1,
            detail: 'linkDetector',
          ),
        ),
      );
    });

    test('a throwing section detector is contained', () {
      final analysis = analyzeHtmlEmail(
        '<blockquote type="cite">x</blockquote>',
        options: const HtmlAnalysisOptions(
          quoteDetectors: [_ThrowingQuoteDetector()],
        ),
      );
      expect(analysis.failure, isNull);
      expect(
        analysis.warnings.single.kind,
        HtmlAnalysisWarningKind.detectorFailed,
      );
    });

    test('an unexpected error gives the fallback analysis', () {
      final reported = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = reported.add;
      try {
        final analysis = analyzeHtmlEmail(
          '<p>Readable <b>text</b></p>',
          config: const HtmlRenderConfig(sanitizer: _ExplodingSanitizer()),
        );
        expect(analysis.failure, contains('sanitizer exploded'));
        expect(analysis.plainText, 'Readable text');
        expect(analysis.resources, isEmpty);
      } finally {
        FlutterError.onError = previous;
      }
      expect(reported.single.library, 'flutter_native_html');
      expect(
        reported.single.context.toString(),
        contains('while analyzing an HTML email'),
      );
    });
  });

  group('results are plain data', () {
    const html =
        '<p>Hi <a href="https://example.com">there</a></p>'
        '<img src="https://example.com/a.png">'
        '<blockquote type="cite">Old</blockquote>';

    test('value equality and readable toString', () {
      final a = analyzeHtmlEmail(html);
      final b = analyzeHtmlEmail(html);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(analyzeHtmlEmail('$html<p>more</p>')));
      expect(a.toString(), contains('resources: 1'));
      expect(const HtmlAnalysisOptions(), const HtmlAnalysisOptions());
      expect(
        const HtmlAnalysisOptions().copyWith(width: 320),
        const HtmlAnalysisOptions(width: 320),
      );
    });

    test('collections are unmodifiable', () {
      final analysis = analyzeHtmlEmail(html);
      expect(() => analysis.resources.clear(), throwsUnsupportedError);
      expect(() => analysis.links.clear(), throwsUnsupportedError);
      expect(() => analysis.quotedSections.clear(), throwsUnsupportedError);
      expect(() => analysis.signatures.clear(), throwsUnsupportedError);
      expect(() => analysis.warnings.clear(), throwsUnsupportedError);
      expect(() => analysis.limitsApplied.clear(), throwsUnsupportedError);
      expect(() => analysis.remoteResources.clear(), throwsUnsupportedError);
      expect(
        () => analysis.links.first.info.attributes.clear(),
        throwsUnsupportedError,
      );
    });

    test('analyzeParsedEmail does not parse again', () {
      final config = const HtmlRenderConfig();
      final doc = HtmlEmailParser.fromConfig(config).parse(html);
      expect(analyzeParsedEmail(doc, config: config), analyzeHtmlEmail(html));
    });

    test('the DOM is not changed', () {
      final doc = HtmlEmailParser().parse(html);
      final before = doc.root.outerHtml;
      analyzeParsedEmail(doc);
      expect(doc.root.outerHtml, before);
    });
  });
}

class _ThrowingLinkDetector extends HtmlLinkDetector {
  const _ThrowingLinkDetector();

  @override
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) =>
      throw StateError('detector failed');
}

class _ThrowingQuoteDetector extends HtmlQuoteDetector {
  const _ThrowingQuoteDetector();

  @override
  String get id => 'throwingQuotes';

  @override
  HtmlSectionMatch? matchElement(dom.Element element) =>
      throw StateError('detector failed');
}

class _ExplodingSanitizer extends HtmlSanitizer {
  const _ExplodingSanitizer();

  @override
  dom.Element sanitize(dom.Element root) =>
      throw StateError('sanitizer exploded');
}

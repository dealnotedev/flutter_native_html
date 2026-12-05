import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

HtmlDocumentFacts _facts(String html, {HtmlSanitizer? sanitizer}) =>
    HtmlEmailParser(sanitizer: sanitizer).parse(html).facts;

void main() {
  group('head facts', () {
    test('title is the first <title>, collapsed and bounded', () {
      expect(
        _facts(
          '<html><head><title>  Weekly\n\t digest  </title>'
          '<title>Second</title></head><body>x</body></html>',
        ).title,
        'Weekly digest',
      );
      expect(_facts('<p>no title</p>').title, isNull);
      final long = _facts('<title>${'a' * 5000}</title>').title!;
      expect(long.length, HtmlDocumentFacts.maxTitleLength);
    });

    test('language comes from html, then body, then the meta', () {
      expect(
        _facts('<html lang="de"><body lang="fr">x</body></html>').language,
        'de',
      );
      expect(
        _facts('<html><body xml:lang="fr-CA">x</body></html>').language,
        'fr-CA',
      );
      expect(
        _facts(
          '<html><head><meta http-equiv="Content-Language" content="pt-BR">'
          '</head><body>x</body></html>',
        ).language,
        'pt-BR',
      );
      expect(_facts('<p>x</p>').language, isNull);
    });

    test('direction comes from dir on html or body; auto is null', () {
      expect(
        _facts('<html dir="rtl"><body>x</body></html>').direction,
        TextDirection.rtl,
      );
      expect(
        _facts('<html><body dir="LTR">x</body></html>').direction,
        TextDirection.ltr,
      );
      expect(
        _facts('<html dir="auto"><body>x</body></html>').direction,
        isNull,
      );
    });

    test('declared charset from meta charset or Content-Type', () {
      expect(
        _facts('<head><meta charset="UTF-8"></head><p>x</p>').declaredCharset,
        'utf-8',
      );
      expect(
        _facts(
          '<head><meta http-equiv="Content-Type" '
          'content="text/html; charset=&quot;Windows-1252&quot;"></head><p>x</p>',
        ).declaredCharset,
        'windows-1252',
      );
      expect(_facts('<p>x</p>').declaredCharset, isNull);
    });

    test('node count matches the limit walk', () {
      final facts = _facts('<p>a<b>b</b></p>');
      // document, html, head, body, p, "a", b, "b"
      expect(facts.nodeCount, 8);
      expect(
        () => HtmlEmailParser(maxDomNodes: 7).parse('<p>a<b>b</b></p>'),
        throwsA(isA<HtmlContentLimitException>()),
      );
    });
  });

  group('base href', () {
    test('keeps the first base, raw, and an absolute http(s) URI', () {
      final facts = _facts(
        '<head><base href=" https://Example.com/news/ ">'
        '<base href="https://example.org/"></head><a href="a.html">a</a>',
      );
      expect(facts.baseHref, ' https://Example.com/news/ ');
      expect(facts.baseUri, Uri.parse('https://example.com/news/'));
    });

    test('a base in the body counts too', () {
      expect(
        _facts('<p><base href="http://example.com/">x</p>').baseUri,
        Uri.parse('http://example.com/'),
      );
    });

    for (final href in [
      'javascript:alert(1)',
      'data:text/html,<p>x</p>',
      '/relative/path/',
      'news/',
      'https://exa mple.com:99999/',
      'ftp://example.com/',
      'mailto:a@example.com',
    ]) {
      test('$href gives no base URI', () {
        final facts = _facts('<head><base href="$href"></head><p>x</p>');
        expect(facts.baseHref, href);
        expect(facts.baseUri, isNull);
      });
    }

    test('protocol-relative bases resolve to https', () {
      expect(
        _facts('<head><base href="//example.com/a/"></head>x').baseUri,
        Uri.parse('https://example.com/a/'),
      );
    });

    test('the sanitizer still removes base, so links stay as authored', () {
      final parsed = HtmlEmailParser().parse(
        '<base href="https://example.com/"><a href="a.html">a</a>',
      );
      expect(parsed.root.querySelector('base'), isNull);
      expect(parsed.root.querySelector('a')!.attributes['href'], 'a.html');
    });
  });

  group('sanitizer counts', () {
    test('removed elements, handlers and URLs are counted', () {
      final facts = _facts(
        '<p onclick="x()" onmouseover="y()">Text</p>'
        '<script>a()</script><script>b()</script>'
        '<iframe src="https://example.com"></iframe>'
        '<form><input name="q"><select><option>1</option></select>'
        '<textarea></textarea></form>'
        '<a href="javascript:steal()">bad</a>'
        '<img src="vbscript:x" alt="">'
        '<object><p>fallback</p></object>'
        '<style>p{color:red}</style>',
      );
      expect(facts.removedElements, {
        'script': 2,
        'iframe': 1,
        'input': 1,
        'select': 1,
        'textarea': 1,
        'object': 1,
      });
      expect(facts.removedEventHandlers, 2);
      expect(facts.removedUrls, 2);
      expect(() => facts.removedElements['x'] = 1, throwsUnsupportedError);
    });

    test('stylesheet links are counted, not fetched', () {
      final facts = _facts(
        '<html><head><link rel="stylesheet" href="https://example.com/a.css">'
        '<link rel="alternate stylesheet" href="https://example.com/b.css">'
        '<link rel="icon" href="https://example.com/i.png"></head>'
        '<body><p>x</p></body></html>',
      );
      expect(facts.remoteStylesheetLinks, 2);
      expect(_facts('<p>x</p>').remoteStylesheetLinks, 0);
    });

    test('a sanitizer subclass that overrides sanitize is still called', () {
      final facts = _facts(
        '<p>x</p><script>y</script>',
        sanitizer: const _KeepEverything(),
      );
      expect(facts.removedElements, isEmpty);
    });
  });

  group('unsupported features', () {
    List<HtmlUnsupportedFeature> features(String html) =>
        _facts(html).unsupportedFeatures;

    test('lists unknown properties, rejected values, at-rules and tags', () {
      final list = features(
        '<style>'
        '@import url(https://example.com/a.css);'
        '@font-face { font-family: X; src: url(x.woff2) }'
        '@keyframes spin { from { opacity: 0 } }'
        '@page { margin: 1cm }'
        '@namespace svg url(http://www.w3.org/2000/svg);'
        '@container (min-width: 300px) { p { color: red } }'
        '@media (max-width: 600px) { p { transition: none } }'
        '@supports (display: flex) { p { color: blue } }'
        '@layer base { p { color: green } }'
        '@charset "utf-8";'
        'p { transition: all 1s; clip-path: none; transition: none; '
        'color: notacolor; width: banana }'
        '</style><p>x</p><script></script>',
      );
      expect(list, [
        const HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssProperty,
          'transition',
          3,
        ),
        const HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssProperty,
          'clip-path',
          1,
        ),
        const HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssValue,
          'color',
          1,
        ),
        const HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssValue,
          'width',
          1,
        ),
        for (final name in [
          'container',
          'font-face',
          'import',
          'keyframes',
          'namespace',
          'page',
        ])
          HtmlUnsupportedFeature(HtmlUnsupportedFeatureKind.atRule, name, 1),
        const HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.element,
          'script',
          1,
        ),
      ]);
    });

    test('never reports vendor-prefixed, mso- or custom properties', () {
      final list = features(
        '<style>p { -webkit-text-size-adjust: 100%; -ms-interpolation-mode: '
        'bicubic; -moz-osx-font-smoothing: grayscale; -o-foo: 1; '
        'mso-line-height-rule: exactly; mso-hide: all; --brand: #f00; '
        '-webkit-box-shadow: banana; }'
        '@-ms-viewport { width: device-width }</style><p>x</p>',
      );
      expect(list, isEmpty);
    });

    test('properties the renderer reads directly are not unknown', () {
      final list = features(
        '<style>p { position: relative; top: 2px; z-index: 3; '
        'text-indent: 1em; word-spacing: 2px; unicode-bidi: embed }</style>'
        '<p>x</p>',
      );
      expect(list, isEmpty);
    });

    test('inline styles are not part of the stylesheet facts', () {
      expect(features('<p style="transition: none">x</p>'), isEmpty);
    });

    test('the list is capped and sorted', () {
      final css = [
        for (var i = 0; i < 300; i++) 'p { x-prop-$i: 1 }',
        'p { x-common: 1 } p { x-common: 2 }',
      ].join();
      final list = features('<style>$css</style><p>x</p>');
      expect(list, hasLength(HtmlUnsupportedFeature.maxEntries));
      expect(list.first.name, 'x-common');
      expect(list.first.count, 2);
      expect(list[1].name, 'x-prop-0');
    });
  });

  group('fromConfig', () {
    test('takes the sanitizer and every parse limit of the config', () {
      const sanitizer = HtmlSanitizer(allowDataUriImages: false);
      const config = HtmlRenderConfig(
        sanitizer: sanitizer,
        maxHtmlCharacters: 1001,
        maxDataUriCharacters: 1002,
        maxDomNodes: 1003,
        maxDomDepth: 104,
        maxCssCharacters: 1005,
        maxCssRules: 1006,
      );
      final parser = HtmlEmailParser.fromConfig(config);
      expect(parser.sanitizer, sanitizer);
      expect(parser.maxHtmlCharacters, 1001);
      expect(parser.maxDataUriCharacters, 1002);
      expect(parser.maxDomNodes, 1003);
      expect(parser.maxDomDepth, 104);
      expect(parser.maxCssCharacters, 1005);
      expect(parser.maxCssRules, 1006);
    });

    testWidgets('a document parsed from the config renders like the view '
        'parses it', (tester) async {
      const html =
          '<style>.a { color: #0000ff; padding: 7px }</style>'
          '<div class="a">Hello <b>reader</b></div>'
          '<p>${'Line of text. '}</p>';
      const config = HtmlRenderConfig(
        maxDomDepth: 64,
        enableTextSelection: false,
      );
      Future<Size> pump(Widget view) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 300, child: view),
            ),
          ),
        );
        return tester.getSize(find.byType(HtmlEmailView));
      }

      final fromHtml = await pump(
        const HtmlEmailView(html: html, config: config),
      );
      final document = HtmlEmailParser.fromConfig(config).parse(html);
      final fromDocument = await pump(
        HtmlEmailView.document(document: document, config: config),
      );
      expect(fromDocument, fromHtml);
      expect(
        () => HtmlEmailParser.fromConfig(
          config.copyWith(maxHtmlCharacters: 10, maxDataUriCharacters: 0),
        ).parse(html),
        throwsA(
          isA<HtmlContentLimitException>().having(
            (e) => e.allowed,
            'allowed',
            10,
          ),
        ),
      );
    });
  });

  test('a ParsedEmail built by a host has no facts', () {
    final email = ParsedEmail(
      root: dom.Element.tag('body'),
      stylesheet: HtmlEmailParser().parse('').stylesheet,
    );
    expect(email.facts, HtmlDocumentFacts.none);
    expect(HtmlDocumentFacts.none.nodeCount, 0);
    expect(HtmlDocumentFacts.none.unsupportedFeatures, isEmpty);
  });

  test('facts compare by value', () {
    const html = '<title>T</title><p onclick="x">a</p><script></script>';
    expect(_facts(html), _facts(html));
    expect(_facts(html).hashCode, _facts(html).hashCode);
    expect(_facts(html), isNot(_facts('<p>a</p>')));
    expect(_facts(html).toString(), contains('title: "T"'));
  });
}

/// A sanitizer whose own [sanitize] keeps everything.
class _KeepEverything extends HtmlSanitizer {
  const _KeepEverything();

  @override
  dom.Element sanitize(dom.Element root) => root;
}

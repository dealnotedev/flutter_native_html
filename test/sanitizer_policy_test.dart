import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, {HtmlRenderConfig? config}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 320,
      child: SingleChildScrollView(
        child: HtmlEmailView(
          html: html,
          config: config ?? const HtmlRenderConfig(),
        ),
      ),
    ),
  ),
);

ParsedEmail _parse(String html, {HtmlSanitizer? sanitizer}) =>
    HtmlEmailParser(sanitizer: sanitizer).parse(html);

void main() {
  group('link schemes', () {
    const appLinks = [
      'webcal://example.com/calendar.ics',
      'msteams:/l/meetup-join/example',
      'zoommtg://example.com/join?confno=1',
      'geo:37.78,-122.4',
      'sip:someone@example.com',
      'facetime:someone@example.com',
    ];

    test('the default keeps calendar, maps and meeting links', () {
      final parsed = _parse(
        [for (final url in appLinks) '<a href="$url">join</a>'].join(),
      );
      expect([
        for (final link in parsed.root.querySelectorAll('a'))
          link.attributes['href'],
      ], appLinks);
    });

    test('unknown schemes need an explicit opt-in', () {
      const html = '<a href="exampleapp://open/item/1">open in app</a>';
      expect(_parse(html).root.querySelector('a')!.attributes['href'], isNull);
      final relaxed = _parse(
        html,
        sanitizer: const HtmlSanitizer(allowUnknownLinkSchemes: true),
      );
      expect(
        relaxed.root.querySelector('a')!.attributes['href'],
        'exampleapp://open/item/1',
      );
      // A narrower allow-list is still honored.
      final strict = _parse(
        '<a href="webcal://example.com/c.ics">x</a>',
        sanitizer: const HtmlSanitizer(allowedLinkSchemes: {'https'}),
      );
      expect(strict.root.querySelector('a')!.attributes['href'], isNull);
    });

    test('dangerous schemes stay blocked when unknown schemes are allowed', () {
      final parsed = _parse(
        '<a href="javascript:alert(1)">a</a>'
        '<a href="java&#9;script:alert(1)">b</a>'
        '<a href="vbscript:x">c</a>'
        '<a href="data:text/html,x">d</a>'
        '<a href="file:///etc/passwd">e</a>'
        '<a href="intent://scan/#Intent;scheme=x;end">f</a>'
        '<a href="ms-msdt:/id x">g</a>',
        sanitizer: const HtmlSanitizer(allowUnknownLinkSchemes: true),
      );
      for (final link in parsed.root.querySelectorAll('a')) {
        expect(link.attributes['href'], isNull, reason: link.text);
      }
      // Even when a host lists them, script and data links are removed.
      final listed = _parse(
        '<a href="javascript:alert(1)">a</a><a href="data:text/html,x">b</a>',
        sanitizer: const HtmlSanitizer(
          allowedLinkSchemes: {'javascript', 'data'},
        ),
      );
      for (final link in listed.root.querySelectorAll('a')) {
        expect(link.attributes['href'], isNull);
      }
    });
  });

  group('image URL policy', () {
    test('legacy background attribute follows the image policy', () {
      final parsed = _parse(
        '<table background="cid:pattern"><tr>'
        '<td background="data:image/png;base64,AAAA">a</td>'
        '<td background="https://example.com/bg.png">b</td>'
        '<td background="javascript:alert(1)">c</td>'
        '<td background="ftp://example.com/bg.png">d</td>'
        '</tr></table>',
      );
      expect(
        parsed.root.querySelector('table')!.attributes['background'],
        'cid:pattern',
      );
      final cells = parsed.root.querySelectorAll('td');
      expect(cells[0].attributes['background'], startsWith('data:image/png'));
      expect(cells[1].attributes['background'], 'https://example.com/bg.png');
      expect(cells[2].attributes['background'], isNull);
      expect(cells[3].attributes['background'], isNull);
    });

    test('data: backgrounds are removed when data images are not allowed', () {
      final parsed = _parse(
        '<td background="data:image/png;base64,AAAA">a</td>',
        sanitizer: const HtmlSanitizer(allowDataUriImages: false),
      );
      expect(parsed.root.querySelector('td')?.attributes['background'], isNull);
    });

    testWidgets('a cid: cell background reaches the image resolver', (
      tester,
    ) async {
      final requested = <String>[];
      await tester.pumpWidget(
        _host(
          '<table><tr><td background="cid:pattern" width="100" height="40">'
          'text</td></tr></table>',
          config: HtmlRenderConfig(
            imageResolver: _RecordingResolver(requested),
          ),
        ),
      );
      expect(requested, contains('cid:pattern'));
    });
  });

  group('value equality', () {
    test('equal policies compare equal', () {
      expect(
        const HtmlSanitizer(),
        HtmlSanitizer(forbiddenTags: {...HtmlSanitizer.defaultForbiddenTags}),
      );
      expect(
        const HtmlSanitizer().hashCode,
        HtmlSanitizer(
          forbiddenTags: {...HtmlSanitizer.defaultForbiddenTags},
        ).hashCode,
      );
      expect(
        HtmlSanitizer(allowedLinkSchemes: {'https', 'mailto'}),
        HtmlSanitizer(allowedLinkSchemes: {'mailto', 'https'}),
      );
      expect(
        const HtmlSanitizer(),
        isNot(const HtmlSanitizer(allowDataUriImages: false)),
      );
      expect(
        const HtmlSanitizer(),
        isNot(const HtmlSanitizer(allowUnknownLinkSchemes: true)),
      );
      expect(
        const HtmlSanitizer(),
        isNot(const HtmlSanitizer(blockedLinkSchemes: {'file'})),
      );
    });

    testWidgets('an equal sanitizer does not re-parse the message', (
      tester,
    ) async {
      final seen = <Object>[];
      Widget view(HtmlSanitizer sanitizer) => MaterialApp(
        home: HtmlEmailView(
          html: '<x-probe>Hello</x-probe>',
          config: HtmlRenderConfig(
            sanitizer: sanitizer,
            handlers: [_ElementProbe(seen)],
          ),
        ),
      );
      await tester.pumpWidget(
        view(HtmlSanitizer(allowedLinkSchemes: {'https'})),
      );
      await tester.pumpWidget(
        view(HtmlSanitizer(allowedLinkSchemes: {'https'})),
      );
      // Rebuilt for the new config, from the same parsed DOM element.
      expect(seen, hasLength(2));
      expect(identical(seen[0], seen[1]), isTrue);
      await tester.pumpWidget(
        view(HtmlSanitizer(allowedLinkSchemes: {'http'})),
      );
      expect(seen, hasLength(3));
      expect(identical(seen[1], seen[2]), isFalse);
    });
  });

  group('fallback content of unsupported elements', () {
    test('a form keeps its text and links but loses its controls', () {
      final parsed = _parse(
        '<form action="https://example.com/subscribe" method="post">'
        '<p>Update your <a href="https://example.com/prefs">preferences</a></p>'
        '<fieldset><legend>Topics</legend>Weekly digest</fieldset>'
        '<input type="email" value="someone@example.com">'
        '<select><option>Daily</option></select>'
        '<textarea>secret</textarea>'
        '<button type="submit">Save choices</button>'
        '</form>',
      );
      final text = parsed.root.text;
      expect(text, contains('Update your preferences'));
      expect(text, contains('Topics'));
      expect(text, contains('Weekly digest'));
      expect(text, contains('Save choices'));
      expect(text, isNot(contains('Daily')));
      expect(text, isNot(contains('secret')));
      expect(parsed.root.querySelector('input'), isNull);
      expect(
        parsed.root.querySelector('a')!.attributes['href'],
        'https://example.com/prefs',
      );
    });

    testWidgets('form text, links and button labels render', (tester) async {
      final taps = <String>[];
      await tester.pumpWidget(
        _host(
          '<form><p>Read the <a href="https://example.com/terms">terms</a></p>'
          '<button>Confirm</button> after</form>',
          config: HtmlRenderConfig(onLinkTap: (url, _) => taps.add(url)),
        ),
      );
      expect(find.textContaining('Read the terms'), findsOneWidget);
      expect(find.textContaining('Confirm'), findsOneWidget);
    });

    test('noscript content is parsed as HTML', () {
      final parsed = _parse(
        '<p>before</p><noscript><p>Enable images to see '
        '<a href="https://example.com/web">the web version</a></p>'
        '<img src="https://example.com/pixel.png" alt="pixel"></noscript>',
      );
      final noscript = parsed.root.querySelector('noscript')!;
      expect(noscript.querySelector('p'), isNotNull);
      expect(
        noscript.querySelector('a')!.attributes['href'],
        'https://example.com/web',
      );
      expect(noscript.querySelector('img')!.attributes['alt'], 'pixel');
      expect(
        parsed.root.text,
        contains('Enable images to see the web version'),
      );
    });

    test('a leading noscript breaks out of the head like a script-less '
        'browser', () {
      final parsed = _parse(
        '<noscript><style>.x{color:red}</style><p class="x">first</p>'
        '</noscript><p>second</p>',
      );
      // <style> stays in the head (and applies); the rest starts the body.
      expect(parsed.stylesheet.rules, isNotEmpty);
      expect(parsed.root.querySelectorAll('p').map((p) => p.text), [
        'first',
        'second',
      ]);
    });

    test('noscript content is sanitized and depth-limited', () {
      final parsed = HtmlEmailParser(maxDomDepth: 30).parse(
        '<noscript><a href="javascript:alert(1)" onclick="x()">x</a>'
        '<script>alert(1)</script>${'<div>' * 200}deep</noscript>',
      );
      final link = parsed.root.querySelector('a')!;
      expect(link.attributes, isEmpty);
      expect(parsed.root.querySelector('script'), isNull);
      expect(parsed.root.text, contains('deep'));
      expect(parsed.limits.flattenedDepth, isTrue);
    });

    test('a host can still forbid noscript content', () {
      final parsed = _parse(
        '<p>a</p><noscript><p>fallback</p></noscript>',
        sanitizer: HtmlSanitizer(
          forbiddenTags: {...HtmlSanitizer.defaultForbiddenTags, 'noscript'},
        ),
      );
      expect(parsed.root.text, 'a');
    });

    testWidgets('noscript content renders', (tester) async {
      await tester.pumpWidget(
        _host('<noscript><p>Shown without scripts</p></noscript>'),
      );
      expect(find.textContaining('Shown without scripts'), findsOneWidget);
    });

    test('object shows its fallback children', () {
      final parsed = _parse(
        '<object data="https://example.com/movie.swf">'
        '<param name="movie" value="movie.swf">'
        '<embed src="https://example.com/movie.swf">'
        '<p>Watch <a href="https://example.com/watch">online</a></p>'
        '</object>',
      );
      expect(parsed.root.querySelector('object'), isNull);
      expect(parsed.root.querySelector('param'), isNull);
      expect(parsed.root.querySelector('embed'), isNull);
      expect(parsed.root.querySelector('p')?.text, 'Watch online');
    });

    test('video becomes its poster image under the image policy', () {
      final parsed = _parse(
        '<a href="https://example.com/play">'
        '<video poster="https://example.com/poster.jpg" width="320" '
        'height="180" title="Product tour" style="border:0" controls>'
        '<source src="https://example.com/tour.mp4">'
        'Your client does not support video.</video></a>'
        '<video poster="javascript:alert(1)"></video>'
        '<video><source src="https://example.com/a.mp4">no poster</video>',
      );
      final images = parsed.root.querySelectorAll('img');
      expect(images, hasLength(1));
      final poster = images.single;
      expect(poster.attributes['src'], 'https://example.com/poster.jpg');
      expect(poster.attributes['width'], '320');
      expect(poster.attributes['height'], '180');
      expect(poster.attributes['alt'], 'Product tour');
      expect(poster.attributes.containsKey('controls'), isFalse);
      expect(poster.parent?.localName, 'a');
      expect(parsed.root.querySelector('video'), isNull);
      expect(parsed.root.text, isNot(contains('does not support')));

      final noData = _parse(
        '<video poster="data:image/png;base64,AAAA"></video>',
        sanitizer: const HtmlSanitizer(allowDataUriImages: false),
      );
      expect(noData.root.querySelector('img'), isNull);
    });

    test('a video with element fallback content shows it, not the poster', () {
      final parsed = _parse(
        '<video poster="https://example.com/poster.jpg" autoplay controls '
        'src="https://example.com/a.mp4">'
        '<source src="https://example.com/a.mp4" type="video/mp4">'
        '<track src="https://example.com/a.vtt">'
        '<a href="https://example.com/watch"><img alt="Play video" '
        'src="https://example.com/play.png"></a></video>',
      );
      expect(parsed.root.querySelector('video'), isNull);
      expect(parsed.root.querySelector('source'), isNull);
      expect(parsed.root.querySelector('track'), isNull);
      final image = parsed.root.querySelector('img')!;
      expect(image.attributes['alt'], 'Play video');
      expect(image.parent?.localName, 'a');
      expect(parsed.root.outerHtml, isNot(contains('poster.jpg')));
      expect(parsed.root.outerHtml, isNot(contains('a.mp4')));
    });

    test('audio and canvas become their fallback content', () {
      final parsed = _parse(
        '<audio src="https://example.com/a.mp3" autoplay>'
        '<source src="https://example.com/a.ogg">'
        'Listen <a href="https://example.com/listen">online</a></audio>'
        '<canvas width="300" height="150"><p>Chart: sales doubled</p></canvas>'
        '<audio src="https://example.com/b.mp3"></audio>',
      );
      expect(parsed.root.querySelector('audio'), isNull);
      expect(parsed.root.querySelector('canvas'), isNull);
      expect(parsed.root.querySelector('source'), isNull);
      expect(parsed.root.text, contains('Listen online'));
      expect(
        parsed.root.querySelector('a')?.attributes['href'],
        'https://example.com/listen',
      );
      expect(parsed.root.querySelector('p')?.text, 'Chart: sales doubled');
      expect(parsed.root.outerHtml, isNot(contains('.mp3')));
    });

    test('forbidding audio or canvas drops them with their content', () {
      final parsed = _parse(
        '<audio>Listen</audio><canvas><p>Chart</p></canvas><p>Kept</p>',
        sanitizer: HtmlSanitizer(
          forbiddenTags: {
            ...HtmlSanitizer.defaultForbiddenTags,
            'audio',
            'canvas',
          },
        ),
      );
      expect(parsed.root.text, 'Kept');
      expect(HtmlSanitizer.defaultForbiddenTags, isNot(contains('audio')));
      expect(HtmlSanitizer.defaultForbiddenTags, isNot(contains('canvas')));
      // `<source>` is kept under picture, video and audio (and dropped with
      // a video or audio replaced by its fallback), not forbidden.
      expect(HtmlSanitizer.defaultForbiddenTags, isNot(contains('source')));
      expect(HtmlSanitizer.defaultForbiddenTags, contains('track'));
    });

    testWidgets('a video poster goes through the image resolver', (
      tester,
    ) async {
      final requested = <String>[];
      await tester.pumpWidget(
        _host(
          '<video poster="cid:poster" width="100" height="50"></video>',
          config: HtmlRenderConfig(
            imageResolver: _RecordingResolver(requested),
          ),
        ),
      );
      expect(requested, ['cid:poster']);
    });
  });

  group('details', () {
    testWidgets('a closed details shows only its summary', (tester) async {
      await tester.pumpWidget(
        _host(
          '<details><summary>Order summary</summary>'
          '<p>Hidden line items</p></details><p>after</p>',
        ),
      );
      expect(find.textContaining('Order summary'), findsOneWidget);
      expect(find.textContaining('▸'), findsOneWidget);
      expect(find.textContaining('Hidden line items'), findsNothing);
      expect(find.textContaining('after'), findsOneWidget);
    });

    testWidgets('an open details shows summary and content', (tester) async {
      await tester.pumpWidget(
        _host(
          '<details open><summary>Order summary</summary>'
          '<p>Visible line items</p></details>',
        ),
      );
      expect(find.textContaining('Order summary'), findsOneWidget);
      expect(find.textContaining('▾'), findsOneWidget);
      expect(find.textContaining('Visible line items'), findsOneWidget);
      // The summary comes first.
      expect(
        tester.getTopLeft(find.textContaining('Order summary')).dy,
        lessThan(tester.getTopLeft(find.textContaining('Visible')).dy),
      );
    });

    testWidgets('details without a summary gets the browser label', (
      tester,
    ) async {
      await tester.pumpWidget(_host('<details><p>Hidden</p></details>'));
      expect(find.textContaining('Details'), findsOneWidget);
      expect(find.textContaining('Hidden'), findsNothing);
    });

    testWidgets('a summary styled without a marker has none', (tester) async {
      await tester.pumpWidget(
        _host(
          '<style>summary{list-style:none}</style>'
          '<details><summary>Plain</summary>x</details>',
        ),
      );
      expect(find.textContaining('Plain'), findsOneWidget);
      expect(find.textContaining('▸'), findsNothing);
    });

    testWidgets('a host handler can take over details', (tester) async {
      await tester.pumpWidget(
        _host(
          '<details><summary>S</summary><p>body</p></details>',
          config: const HtmlRenderConfig(handlers: [_ExpandedDetails()]),
        ),
      );
      expect(find.textContaining('body'), findsOneWidget);
    });
  });

  group('serialize-safe sanitizing', () {
    test(
      'strips substituted image sources and URL-valued custom properties',
      () {
        const source =
            "<div style=\"--u:'https://example.test/x';"
            "--v:'//example.test/y';--label:'Hello';--safe:'cid:logo'\">"
            "<p style=\"background-image:image-set(var(--u) 1x);"
            "color:red\">first</p>"
            "<p style=\"background:-webkit-image-set(env(icon) 1x);"
            "border-image:src(attr(data-image))\">second</p></div>";
        final sanitized = _parse(
          source,
          sanitizer: const HtmlSanitizer.forSerialization(),
        ).root.outerHtml;
        expect(sanitized, isNot(contains('example.test')));
        expect(sanitized, contains("--label:'Hello';--safe:'cid:logo'"));
        expect(sanitized, contains('background-image:none;color:red'));
        expect(sanitized, contains('background:none;border-image:none'));
        expect(
          _parse(source).root.outerHtml,
          contains('image-set(var(--u) 1x)'),
        );
      },
    );

    const tracked =
        '<p data-id="7" aria-label="Intro" foo="bar" ping="https://t.example/p" '
        'style="color:red;background:url(https://t.example/bg.png)">Hi '
        '<a href="https://example.com/" ping="https://t.example/click">x</a>'
        '<img src="cid:logo" style="background-image:url(cid:bg)" '
        'xlink:href="https://t.example/x" longdesc="https://t.example/l">'
        '<span style="background:url(data:image/png;base64,AAAA)">d</span>'
        '</p><template><img src="https://t.example/tpl.png"></template>';

    test('keeps known attributes and harmless urls only', () {
      final root = _parse(
        tracked,
        sanitizer: const HtmlSanitizer.forSerialization(),
      ).root;
      final html = root.outerHtml;
      expect(html, isNot(contains('ping=')));
      expect(html, isNot(contains('xlink:href')));
      expect(html, isNot(contains('longdesc')));
      expect(html, isNot(contains('foo=')));
      expect(html, isNot(contains('t.example')));
      expect(html, isNot(contains('<template')));
      final paragraph = root.querySelector('p')!;
      expect(paragraph.attributes['data-id'], '7');
      expect(paragraph.attributes['aria-label'], 'Intro');
      expect(paragraph.attributes['style'], contains('color:red'));
      final image = root.querySelector('img')!;
      expect(image.attributes['src'], 'cid:logo');
      expect(image.attributes['style'], contains('url(cid:bg)'));
      expect(
        root.querySelector('span')!.attributes['style'],
        contains('url(data:image/png;base64,AAAA)'),
      );
      expect(
        root.querySelector('a')!.attributes['href'],
        'https://example.com/',
      );
    });

    test('image-set and escaped url() references are removed too', () {
      String? styleOf(String style) => _parse(
        '<div style="$style">x</div>',
        sanitizer: const HtmlSanitizer.forSerialization(),
      ).root.querySelector('div')!.attributes['style'];

      for (final style in [
        "background-image:image-set('https://t.example/b.gif' 1x)",
        "background-image:-webkit-image-set('https://t.example/c.gif' 1x)",
        r'background-image:\75 rl(https://t.example/d.gif)',
        r'background:u\rl(https://t.example/e.gif)',
        r'background:\000075rl(https://t.example/f.gif)',
        "background:cross-fade('https://t.example/g.gif', red 50%)",
        "background-image:image-set(url('https://t.example/h.gif') 1x)",
      ]) {
        expect(
          styleOf(style) ?? '',
          isNot(contains('t.example')),
          reason: style,
        );
      }
      // The rest of the style stays; harmless images stay.
      expect(
        styleOf(
          "color:red;background-image:image-set('https://t.example/b.gif' 1x)",
        ),
        startsWith('color:red'),
      );
      expect(
        styleOf(r'color:red;background:u\rl(https://t.example/e.gif)'),
        'color:red',
      );
      expect(
        styleOf(
          "background-image:image-set('cid:a' 1x, 'data:image/png;x' 2x)",
        ),
        "background-image:image-set('cid:a' 1x, 'data:image/png;x' 2x)",
      );
      expect(
        styleOf(r'font-family:\66 oo;color:red'),
        r'font-family:\66 oo;color:red',
      );
    });

    test('a ; inside an escaped url() or an unclosed url() hides nothing', () {
      String? styleOf(String style) => _parse(
        '<div style="$style">x</div>',
        sanitizer: const HtmlSanitizer.forSerialization(),
      ).root.querySelector('div')!.attributes['style'];

      for (final style in [
        r'background:u\rl(&quot;https://t.example/a.gif?x=1;y&quot;)',
        r"background:u\rl('https://t.example/a.gif?x=1;y')",
        r'color:red;background:\75 rl(&quot;https://t.example/b.gif;z&quot;)',
        "background:url('https://t.example/q.gif'",
        'background:url(&quot;https://t.example/r.gif',
        'background:url(https://t.example/s.gif',
        "background:url('https://t.example/t.gif;u'",
        'color:red;background-image:image-set(&quot;https://t.example/v.gif',
        "background:url('https://t.example/w.gif;x');color:red",
        "background:/*'*/url('https://t.example/y.gif')",
        "background:src('https://t.example/z.gif')",
      ]) {
        expect(
          styleOf(style) ?? '',
          isNot(contains('t.example')),
          reason: style,
        );
      }
      expect(
        styleOf(r"color:red;background:u\rl('https://t.example/a.gif;b')"),
        'color:red',
      );
      expect(
        styleOf(r"background:u\rl('https://t.example/a.gif;b');color:red"),
        'color:red',
      );
      expect(
        styleOf("background:url('https://t.example/w.gif;x');color:red"),
        'background:none;color:red',
      );
      expect(
        styleOf("color:red;background:url('https://t.example/q.gif'"),
        'color:red;background:none',
      );
      // A string that only looks like a reference loads nothing.
      expect(
        styleOf("font-family:'url(x)';color:red"),
        "font-family:'url(x)';color:red",
      );
      expect(
        styleOf(
          "background-image:image-set(url('cid:a') type('image/png') 1x)",
        ),
        "background-image:image-set(url('cid:a') type('image/png') 1x)",
      );
    });

    test('the default sanitizer stays render-safe only', () {
      final root = _parse(tracked).root;
      expect(root.querySelector('p')!.attributes['ping'], isNotNull);
    });

    test('compares by value', () {
      expect(
        const HtmlSanitizer.forSerialization(),
        const HtmlSanitizer(serializeSafe: true),
      );
      expect(
        const HtmlSanitizer.forSerialization() == const HtmlSanitizer(),
        isFalse,
      );
      expect(
        const HtmlSanitizer(maxInlineSvgCharacters: 10) ==
            const HtmlSanitizer(),
        isFalse,
      );
    });
  });

  group('image elements', () {
    test('picture sources, maps and areas are kept', () {
      final root = _parse(
        '<picture><source srcset="https://img.example/a.webp" '
        'type="image/webp"><img src="https://img.example/a.png"></picture>'
        '<img src="https://img.example/m.png" usemap="#nav">'
        '<map name="nav"><area shape="rect" coords="0,0,10,10" '
        'href="https://example.com/" alt="Home">'
        '<area shape="rect" coords="10,0,20,10" href="javascript:alert(1)" '
        'alt="Bad"></map>',
      ).root;
      expect(root.querySelectorAll('source'), hasLength(1));
      expect(root.querySelector('map'), isNotNull);
      final areas = root.querySelectorAll('area');
      expect(areas, hasLength(2));
      expect(areas[0].attributes['href'], 'https://example.com/');
      expect(areas[1].attributes.containsKey('href'), isFalse);
    });
  });
}

class _RecordingResolver extends HtmlImageResolver {
  _RecordingResolver(this.requested);

  final List<String> requested;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    requested.add(src);
    return const HtmlImageResolution.unavailable();
  }
}

class _ElementProbe extends HtmlElementHandler {
  const _ElementProbe(this.seen);

  final List<Object> seen;

  @override
  Set<String> get tags => const {'x-probe'};

  @override
  List<HtmlBuildResult> build(element, context) {
    seen.add(element);
    return context.buildChildren(element);
  }
}

class _ExpandedDetails extends HtmlElementHandler {
  const _ExpandedDetails();

  @override
  Set<String> get tags => const {'details'};

  @override
  List<HtmlBuildResult> build(element, context) => [
    BlockResult(context.builder.buildBlock(element, context)),
  ];
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

const _detector = DefaultHtmlLinkDetector();

/// The linked substrings and their targets.
List<(String, String)> _links(
  String text, [
  HtmlLinkDetector detector = _detector,
]) => [
  for (final link in detector.detect(text))
    (text.substring(link.start, link.end), link.url),
];

Widget _host(String html, {HtmlRenderConfig? config}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: HtmlEmailView(
        html: html,
        config: config ?? const HtmlRenderConfig(),
      ),
    ),
  ),
);

/// Leaf spans that carry a link recognizer, with their text.
List<(String, GestureRecognizerLike)> _linkSpans(WidgetTester tester) {
  final found = <(String, GestureRecognizerLike)>[];
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.recognizer != null) {
        found.add((span.text ?? '', GestureRecognizerLike(span.recognizer!)));
      }
      return true;
    });
  }
  return found;
}

/// Lets a test invoke `onTap` without depending on the recognizer type.
class GestureRecognizerLike {
  GestureRecognizerLike(this.recognizer);
  final Object recognizer;
  void tap() => (recognizer as dynamic).onTap();
}

void main() {
  group('DefaultHtmlLinkDetector', () {
    test('finds scheme, www, bare-domain and email addresses', () {
      expect(
        _links(
          'See https://example.com/a?b=1#c, www.example.org and '
          'example.co.uk/path. Mail demo.reader@example.com.',
        ),
        [
          ('https://example.com/a?b=1#c', 'https://example.com/a?b=1#c'),
          ('www.example.org', 'https://www.example.org'),
          ('example.co.uk/path', 'https://example.co.uk/path'),
          ('demo.reader@example.com', 'mailto:demo.reader@example.com'),
        ],
      );
    });

    test('an @ in a URL path keeps the link a web link', () {
      expect(_links('Follow youtube.com/@channel and medium.com/@writer'), [
        ('youtube.com/@channel', 'https://youtube.com/@channel'),
        ('medium.com/@writer', 'https://medium.com/@writer'),
      ]);
      expect(_links('www.example.com/@user'), [
        ('www.example.com/@user', 'https://www.example.com/@user'),
      ]);
      expect(_links('https://example.com/@name/post'), [
        ('https://example.com/@name/post', 'https://example.com/@name/post'),
      ]);
    });

    test('file names are not domains', () {
      for (final text in [
        'README.md',
        'Node.js',
        'app.js',
        'notes.md',
        'lib.rs',
        'file.so',
        'main.py',
        'build.sh',
        'image.png',
        'e.g. this',
        'version 1.2.3',
        'end.It was late',
      ]) {
        expect(_links(text), isEmpty, reason: text);
      }
      // A path or subdomain makes an ambiguous suffix a domain again.
      expect(_links('docs.example.md and example.sh/install'), [
        ('docs.example.md', 'https://docs.example.md'),
        ('example.sh/install', 'https://example.sh/install'),
      ]);
      // Real country codes still work.
      expect(_links('example.de, example.io'), [
        ('example.de', 'https://example.de'),
        ('example.io', 'https://example.io'),
      ]);
    });

    test('emails accept any top-level domain but not file names', () {
      expect(_links('demo@example.test and icon@2x.png or a@b.md'), [
        ('demo@example.test', 'mailto:demo@example.test'),
        ('a@b.md', 'mailto:a@b.md'),
      ]);
    });

    test('balanced parentheses stay in the URL, unbalanced ones do not', () {
      expect(_links('See https://en.wikipedia.org/wiki/Mercury_(planet).'), [
        (
          'https://en.wikipedia.org/wiki/Mercury_(planet)',
          'https://en.wikipedia.org/wiki/Mercury_(planet)',
        ),
      ]);
      expect(_links('(see https://example.com/a)'), [
        ('https://example.com/a', 'https://example.com/a'),
      ]);
      expect(_links('[link](https://example.com/b)'), [
        ('https://example.com/b', 'https://example.com/b'),
      ]);
    });

    test('CJK text, guillemets and quotes end an address', () {
      expect(_links('詳細はhttps://example.com/path。次へ'), [
        ('https://example.com/path', 'https://example.com/path'),
      ]);
      expect(_links('请访问example.com获取'), [
        ('example.com', 'https://example.com'),
      ]);
      expect(_links('«https://example.com/x» и „https://example.org"'), [
        ('https://example.com/x', 'https://example.com/x'),
        ('https://example.org', 'https://example.org'),
      ]);
      expect(_links('（https://example.com/a）'), [
        ('https://example.com/a', 'https://example.com/a'),
      ]);
    });

    test('IDN hosts are linked whole or not at all', () {
      expect(_links('bücher.de und пример.рф'), [
        ('bücher.de', 'https://bücher.de'),
        ('пример.рф', 'https://пример.рф'),
      ]);
      const ascii = DefaultHtmlLinkDetector(idn: false);
      // Never cut down to the ASCII tail (`cher.de`, `ample.com`).
      expect(_links('bücher.de exämple.com', ascii), isEmpty);
      expect(_links('https://bücher.de/x', ascii), isEmpty);
      // A host glued to CJK text by a dot is not cut to its ASCII tail.
      expect(_links('日本語.example.com'), isEmpty);
    });

    test('<wbr> breaks inside an address are not part of the target', () {
      const zwsp = '​';
      expect(_links('https://example.com/very${zwsp}long/path'), [
        (
          'https://example.com/very${zwsp}long/path',
          'https://example.com/verylong/path',
        ),
      ]);
      expect(_links('www.exam${zwsp}ple.com'), [
        ('www.exam${zwsp}ple.com', 'https://www.example.com'),
      ]);
    });

    test('options switch kinds off and phones on', () {
      const none = DefaultHtmlLinkDetector(bareDomains: false, emails: false);
      expect(_links('example.com a@example.com www.example.com', none), [
        ('www.example.com', 'https://www.example.com'),
      ]);
      const phones = DefaultHtmlLinkDetector(phones: true);
      expect(
        _links('Call +1 555 0100 or (555) 010-0199 on 2024-01-02', phones),
        [
          ('+1 555 0100', 'tel:+15550100'),
          ('(555) 010-0199', 'tel:5550100199'),
        ],
      );
    });

    test('tokens over maxTokenLength are skipped', () {
      final long = 'https://example.com/${'a' * 3000}';
      expect(_links(long), isEmpty);
      const roomy = DefaultHtmlLinkDetector(maxTokenLength: 4000);
      expect(_links(long, roomy), hasLength(1));
    });

    test('a 50,000-character token is scanned in under 50 ms', () {
      final inputs = {
        'letters': 'a' * 50000,
        'dotted labels': 'ab.' * 16666,
        'emails': 'aaaa@' * 10000,
        'url': 'https://example.com/${'a.b/' * 12495}',
        'scheme repeats': 'http://' * 7142,
        'unknown suffix paths': 'aa.bc/' * 8333,
        'ambiguous suffix': 'a.md/${'.' * 49995}',
        'parentheses': 'https://example.com/${'(' * 49980}',
        'cjk': '例' * 50000,
      };
      for (final MapEntry(:key, :value) in inputs.entries) {
        // Also split into many maximal-length tokens, which are scanned.
        final tokens = [
          for (var i = 0; i < value.length; i += 2000)
            value.substring(i, (i + 2000).clamp(0, value.length)),
        ].join(' ');
        for (final text in [value, tokens]) {
          _detector.detect(text); // Warm up the character caches.
          final watch = Stopwatch()..start();
          _detector.detect(text);
          watch.stop();
          expect(
            watch.elapsedMilliseconds,
            lessThan(
              perfBudget(const Duration(milliseconds: 50)).inMilliseconds,
            ),
            reason: '$key (${text.length} chars)',
          );
        }
      }
    }, tags: [perfTag]);

    test('detectors compare by value', () {
      expect(
        const DefaultHtmlLinkDetector(phones: true),
        DefaultHtmlLinkDetector(phones: true, idn: [true].first),
      );
      expect(
        const DefaultHtmlLinkDetector(),
        isNot(const DefaultHtmlLinkDetector(emails: false)),
      );
    });
  });

  group('auto-linking in the view', () {
    testWidgets('a long unbroken token renders quickly', (tester) async {
      final html = '<p>${'a' * 50000} ${'ab.' * 10000}</p>';
      final watch = Stopwatch()..start();
      await tester.pumpWidget(_host(html));
      watch.stop();
      expect(tester.takeException(), isNull);
      // The former regex took tens of seconds on this input.
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 3000)).inMilliseconds),
      );
    }, tags: [perfTag]);

    testWidgets('a <wbr>-broken URL is one link and copies without ZWSP', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Open https://example.com/very<wbr>long<wbr>/path today</p>',
          config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      final links = _linkSpans(tester);
      expect(links, hasLength(1));
      expect(links.single.$1, 'https://example.com/very​long​/path');
      links.single.$2.tap();
      expect(taps.single.url, 'https://example.com/verylong/path');
      expect(taps.single.text, 'https://example.com/verylong/path');

      // Select everything and copy: the clipboard has no U+200B.
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpAndSettle();
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      Actions.invoke(
        tester.element(find.byType(RichText).last),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
      expect(copied, 'Open https://example.com/verylong/path today');
    });

    testWidgets('file names and code are not linked', (tester) async {
      await tester.pumpWidget(
        _host(
          '<p>Edit README.md and main.py, see Node.js docs.</p>'
          '<pre>host = example.com</pre><code>www.example.com</code>',
        ),
      );
      // Only the www. address in <code> is a link; bare domains in code and
      // file names in prose are text.
      expect(_linkSpansAll(tester), ['www.example.com']);
    });

    testWidgets('auto-links default to the link blue; autoLinkColor wins', (
      tester,
    ) async {
      const html =
          '<html><head><style>a {color: inherit; text-decoration: none}'
          '</style></head><body><p style="color:#333333">Visit example.com '
          '<span>or a@example.com</span></p></body></html>';
      await tester.pumpWidget(_host('<p>Visit example.com</p>'));
      // Unstyled: the default link appearance, not the surrounding text.
      expect(_linkSpansAll(tester), ['example.com']);

      // The email's own link reset blends auto-links into the text...
      await tester.pumpWidget(_host(html));
      expect(_linkSpansAll(tester), isEmpty);

      // ...unless the host asks for a color, which also brings the underline.
      await tester.pumpWidget(
        _host(
          html,
          config: const HtmlRenderConfig(autoLinkColor: Color(0xFF1155CC)),
        ),
      );
      expect(_linkSpansAll(tester), ['example.com', 'a@example.com']);
    });

    testWidgets('auto-links report an @ path as a web link', (tester) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Subscribe at youtube.com/@channel</p>',
          config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      _linkSpans(tester).single.$2.tap();
      expect(taps.single.url, 'https://youtube.com/@channel');
      expect(taps.single.uri!.scheme, 'https');
    });

    testWidgets('an IDN host is linked whole and normalized to punycode', (
      tester,
    ) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Visit bücher.de today</p>',
          config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
        ),
      );
      final link = _linkSpans(tester).single;
      expect(link.$1, 'bücher.de');
      link.$2.tap();
      expect(taps.single.url, 'https://xn--bcher-kva.de');
      expect(taps.single.text, 'bücher.de');
    });

    testWidgets('a custom detector replaces the default one', (tester) async {
      final taps = <HtmlLinkInfo>[];
      await tester.pumpWidget(
        _host(
          '<p>Ticket ABC-123 and example.com</p>',
          config: HtmlRenderConfig(
            linkDetector: const _TicketDetector(),
            links: HtmlLinkCallbacks(onTap: taps.add),
          ),
        ),
      );
      final links = _linkSpans(tester);
      expect(links.map((l) => l.$1), ['ABC-123']);
      links.single.$2.tap();
      expect(taps.single.url, 'https://tickets.example.com/ABC-123');
      expect(taps.single.isAutoDetected, isTrue);
    });

    testWidgets('detected targets with unsafe schemes are dropped', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          '<p>Ticket ABC-123</p>',
          config: HtmlRenderConfig(
            linkDetector: const _TicketDetector(
              scheme: 'javascript:alert(1)//',
            ),
            links: HtmlLinkCallbacks(onTap: (_) {}),
          ),
        ),
      );
      expect(_linkSpans(tester), isEmpty);
    });
  });
}

List<String> _linkSpansAll(WidgetTester tester) {
  final found = <String>[];
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan &&
          span.style?.decoration == TextDecoration.underline &&
          span.style?.color == const Color(0xFF1155CC)) {
        found.add(span.text ?? '');
      }
      return true;
    });
  }
  return found;
}

class _TicketDetector extends HtmlLinkDetector {
  const _TicketDetector({this.scheme = 'https://tickets.example.com/'});

  final String scheme;

  @override
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) sync* {
    for (final match in RegExp(r'\b[A-Z]+-\d+\b').allMatches(text)) {
      yield HtmlDetectedLink(
        start: match.start,
        end: match.end,
        url: '$scheme${match[0]}',
      );
    }
  }
}

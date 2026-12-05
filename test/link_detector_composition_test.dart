import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// Combining link detectors (HtmlLinkDetector.combine) and the scheme
// policy detected links follow (HtmlSanitizer.allowsLinkUrl).

/// A host detector: order numbers become tracking links.
class _OrderDetector extends HtmlLinkDetector {
  const _OrderDetector();

  static final _order = RegExp(r'\bORDER-\d+\b');

  @override
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) => [
    for (final match in _order.allMatches(text))
      HtmlDetectedLink(
        start: match.start,
        end: match.end,
        url: 'https://shop.example.com/track/${match[0]}',
      ),
  ];
}

/// Links the fixed [pattern] to [url].
class _FixedDetector extends HtmlLinkDetector {
  const _FixedDetector(this.pattern, this.url);

  final String pattern;
  final String url;

  @override
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) sync* {
    var at = text.indexOf(pattern);
    while (at >= 0) {
      yield HtmlDetectedLink(start: at, end: at + pattern.length, url: url);
      at = text.indexOf(pattern, at + pattern.length);
    }
  }
}

class _ThrowingDetector extends HtmlLinkDetector {
  const _ThrowingDetector();

  @override
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) =>
      throw StateError('detector failed');
}

/// The plain texts of the link spans the view rendered, with their urls.
Future<List<String>> _detected(
  WidgetTester tester,
  String html,
  HtmlRenderConfig config,
) async {
  final taps = <HtmlLinkInfo>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          child: HtmlEmailView(
            html: html,
            config: config.copyWith(
              enableTextSelection: false,
              links: HtmlLinkCallbacks(onTap: taps.add),
            ),
          ),
        ),
      ),
    ),
  );
  final found = <String>[];
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    paragraph.text.visitChildren((span) {
      if (span is TextSpan && span.recognizer != null && span.text != null) {
        found.add(span.text!);
      }
      return true;
    });
  }
  return found;
}

void main() {
  group('HtmlCompositeLinkDetector', () {
    test('runs every detector and sorts the links by start', () {
      final detector = HtmlLinkDetector.combine(const [
        DefaultHtmlLinkDetector(phones: true),
        _OrderDetector(),
      ]);
      final links = detector
          .detect('Track ORDER-123 at www.example.com or call +1 202 555 0100')
          .toList();
      expect(links.map((link) => link.url), [
        'https://shop.example.com/track/ORDER-123',
        'https://www.example.com',
        'tel:+12025550100',
      ]);
    });

    test('overlaps keep the earlier start, then the longer link', () {
      const text = 'see abcdef here';
      final links = HtmlLinkDetector.combine(const [
        _FixedDetector('cdef', 'https://x.example.com/cdef'),
        _FixedDetector('abc', 'https://x.example.com/abc'),
        _FixedDetector('abcde', 'https://x.example.com/abcde'),
      ]).detect(text).toList();
      // 'abcde' starts with 'abc' and is longer; 'cdef' overlaps it.
      expect(links.map((link) => link.url), ['https://x.example.com/abcde']);
    });

    test('equal links keep the earlier detector', () {
      final links = HtmlLinkDetector.combine(const [
        _FixedDetector('abc', 'https://first.example.com'),
        _FixedDetector('abc', 'https://second.example.com'),
      ]).detect('x abc y').toList();
      expect(links.single.url, 'https://first.example.com');
    });

    test('drops links outside the text', () {
      final links = const HtmlCompositeLinkDetector([
        _FixedDetector('abc', 'https://x.example.com'),
      ]).detect('ab').toList();
      expect(links, isEmpty);
    });

    test('compares its detectors by value', () {
      expect(
        HtmlLinkDetector.combine(const [
          DefaultHtmlLinkDetector(),
          _OrderDetector(),
        ]),
        const HtmlCompositeLinkDetector([
          DefaultHtmlLinkDetector(),
          _OrderDetector(),
        ]),
      );
      expect(
        HtmlLinkDetector.combine(const [DefaultHtmlLinkDetector()]).hashCode,
        const HtmlCompositeLinkDetector([DefaultHtmlLinkDetector()]).hashCode,
      );
      expect(
        HtmlLinkDetector.combine(const [DefaultHtmlLinkDetector()]),
        isNot(
          HtmlLinkDetector.combine(const [
            DefaultHtmlLinkDetector(phones: true),
          ]),
        ),
      );
      expect(
        const HtmlRenderConfig(
          linkDetector: HtmlCompositeLinkDetector([_OrderDetector()]),
        ),
        HtmlRenderConfig(
          linkDetector: HtmlLinkDetector.combine(const [_OrderDetector()]),
        ),
      );
    });
  });

  testWidgets('the view links what every combined detector finds', (
    tester,
  ) async {
    final found = await _detected(
      tester,
      '<p>Order ORDER-42 ships to www.example.com; call +1 202 555 0100.</p>',
      HtmlRenderConfig(
        linkDetector: HtmlLinkDetector.combine(const [
          DefaultHtmlLinkDetector(phones: true),
          _OrderDetector(),
        ]),
      ),
    );
    expect(found, ['ORDER-42', 'www.example.com', '+1 202 555 0100']);
  });

  testWidgets('in code, bare domains stay text but other detectors run', (
    tester,
  ) async {
    final found = await _detected(
      tester,
      '<p><code>config.py example.com ORDER-7 https://x.example.com</code></p>',
      HtmlRenderConfig(
        linkDetector: HtmlLinkDetector.combine(const [
          DefaultHtmlLinkDetector(),
          _OrderDetector(),
        ]),
      ),
    );
    expect(found, ['ORDER-7', 'https://x.example.com']);
  });

  testWidgets('detected links follow the sanitizer link policy', (
    tester,
  ) async {
    const html = '<p>Open myapp://inbox or intent://scan now</p>';
    const detector = HtmlCompositeLinkDetector([
      _FixedDetector('myapp://inbox', 'myapp://inbox'),
      _FixedDetector('intent://scan', 'intent://scan'),
    ]);
    // The default policy allows only well-known schemes.
    expect(
      await _detected(
        tester,
        html,
        const HtmlRenderConfig(linkDetector: detector),
      ),
      isEmpty,
    );
    // allowUnknownLinkSchemes lets myapp: through; intent: stays blocked.
    expect(
      await _detected(
        tester,
        html,
        const HtmlRenderConfig(
          linkDetector: detector,
          sanitizer: HtmlSanitizer(allowUnknownLinkSchemes: true),
        ),
      ),
      ['myapp://inbox'],
    );
    const sanitizer = HtmlSanitizer(allowUnknownLinkSchemes: true);
    expect(sanitizer.allowsLinkUrl('myapp://inbox'), isTrue);
    expect(sanitizer.allowsLinkUrl('intent://scan'), isFalse);
    expect(sanitizer.allowsLinkUrl('java\tscript:alert(1)'), isFalse);
    expect(sanitizer.allowsLinkUrl('data:text/html,x'), isFalse);
    expect(const HtmlSanitizer().allowsLinkUrl('myapp://inbox'), isFalse);
    expect(
      const HtmlSanitizer().allowsLinkUrl('https://x.example.com'),
      isTrue,
    );
  });

  testWidgets('a throwing detector is reported and the text stays plain', (
    tester,
  ) async {
    final errors = <Object>[];
    final found = await _detected(
      tester,
      '<p>Visit www.example.com today</p>',
      HtmlRenderConfig(
        linkDetector: const _ThrowingDetector(),
        onError: (error, _) => errors.add(error),
      ),
    );
    expect(tester.takeException(), isA<StateError>());
    expect(found, isEmpty);
    expect(errors.single, isA<StateError>());
    expect(
      find.textContaining('www.example.com', findRichText: true),
      findsOne,
    );
  });
}

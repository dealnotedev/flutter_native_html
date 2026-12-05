// Yellow highlights keep dark text on a dimmed light highlight in forced
// dark mode, links keep their hue, and the host's link colour is made
// readable on dark backgrounds (adapted messages and author dark themes).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/email_color_transform.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

const _canvas = Color(0xff181818);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

/// Styles of every element with an id, resolved in forced dark mode.
Map<String, HtmlStyle> _forcedDark(String html) {
  final document = HtmlEmailParser().parse(html);
  final resolver = StyleResolver(
    stylesheet: document.stylesheet,
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)),
    availableWidth: 600,
    brightness: Brightness.dark,
    canvasColor: _canvas,
    colorTransform: EmailColorTransform(),
  );
  final found = <String, HtmlStyle>{};
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    final id = element.id;
    if (id.isNotEmpty) found[id] = style;
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(document.root, const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)));
  return found;
}

Widget _host(String html, HtmlRenderConfig config) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 400,
      child: HtmlEmailView(html: html, config: config),
    ),
  ),
);

Color _textColor(WidgetTester tester, String text) {
  Color? found;
  void visit(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (span is TextSpan) {
      if (span.text?.contains(text) ?? false) found = style.color;
      for (final child in span.children ?? <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final rich in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(RichText),
    ),
  )) {
    visit(rich.text, const TextStyle());
  }
  expect(found, isNotNull, reason: text);
  return found!;
}

void main() {
  group('yellow highlights', () {
    test('mark keeps dark text on a dimmed light highlight', () {
      final styles = _forcedDark(
        '<body style="background:#fff;color:#333">'
        '<p id="p">Paragraph with <mark id="m">highlighted words</mark> '
        'and <mark><a id="a" href="https://example.com">a link</a></mark>'
        '</p></body>',
      );
      final mark = styles['m']!;
      final highlight = mark.backgroundColor!;
      // Chrome light: yellow (luminance 0.93) behind black text. Dimmed,
      // still light.
      expect(highlight.computeLuminance(), inInclusiveRange(0.3, 0.8));
      expect(highlight.r, greaterThan(highlight.b + 0.3));
      expect(highlight.g, greaterThan(highlight.b + 0.3));
      // Dark text, not flipped to light.
      expect(mark.color!.computeLuminance(), lessThan(0.05));
      expect(_contrast(mark.color!, highlight), greaterThanOrEqualTo(7));
      // The paragraph around it is light text on the canvas.
      expect(styles['p']!.color!.computeLuminance(), greaterThan(0.4));
      // A link in a highlight stays blue and readable on it.
      final link = styles['a']!.color!;
      expect(link.b, greaterThan(link.r + 0.2));
      expect(_contrast(link, highlight), greaterThanOrEqualTo(4.5));
    });

    test('yellow spans and buttons keep their dark text', () {
      for (final background in ['#ffff00', '#ffeb3b', '#ffd54f']) {
        final styles = _forcedDark(
          '<body style="background:#fff">'
          '<span id="s" style="background:$background;color:#000">'
          'Highlighted</span>'
          '<a id="b" href="https://example.com" style="display:inline-block;'
          'padding:8px;background:$background;color:#212121">Button</a>'
          '</body>',
        );
        for (final id in ['s', 'b']) {
          final style = styles[id]!;
          expect(
            style.color!.computeLuminance(),
            lessThan(0.06),
            reason: '$background $id',
          );
          expect(
            style.backgroundColor!.computeLuminance(),
            greaterThan(0.25),
            reason: '$background $id',
          );
          expect(
            _contrast(style.color!, style.backgroundColor!),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    });

    test('pale yellow notice panels are surfaces, not highlights', () {
      final styles = _forcedDark(
        '<body style="background:#fff">'
        '<div id="n" style="background:#fff9c4;color:#5d4037">Notice</div>'
        '</body>',
      );
      final panel = styles['n']!;
      expect(panel.backgroundColor!.computeLuminance(), lessThan(0.05));
      expect(panel.color!.computeLuminance(), greaterThan(0.2));
    });
  });

  group('links', () {
    test('the default link keeps its hue when adapted', () {
      final styles = _forcedDark(
        '<body style="background:#fff">'
        '<p><a id="a" href="https://example.com">Read more</a></p></body>',
      );
      final link = styles['a']!.color!;
      expect(link.b, greaterThan(link.r + 0.15));
      expect(_contrast(link, _canvas), greaterThanOrEqualTo(4.5));
    });

    testWidgets('the host link colour is adapted in forced dark mode', (
      tester,
    ) async {
      // A typical light-theme link blue: 1.9:1 on #181818 as it is.
      const hostBlue = Color(0xff0b57d0);
      expect(_contrast(hostBlue, _canvas), lessThan(3));
      await tester.pumpWidget(
        _host(
          '<p>Text and <a href="https://example.com">a host link</a></p>',
          const HtmlRenderConfig(
            colorMode: HtmlEmailColorMode.dark,
            linkColor: hostBlue,
            enableTextSelection: false,
          ),
        ),
      );
      final link = _textColor(tester, 'a host link');
      expect(_contrast(link, _canvas), greaterThanOrEqualTo(4.5));
      expect(link.b, greaterThan(link.r + 0.15));
    });

    testWidgets('the host link colour is readable in an author dark theme', (
      tester,
    ) async {
      const hostBlue = Color(0xff0b57d0);
      await tester.pumpWidget(
        _host(
          '<meta name="color-scheme" content="light dark">'
          '<p>Text and <a href="https://example.com">a host link</a> and '
          '<a href="https://example.com" style="color:#ff00ff">an author '
          'link</a></p>',
          const HtmlRenderConfig(
            brightness: Brightness.dark,
            linkColor: hostBlue,
            enableTextSelection: false,
          ),
        ),
      );
      final link = _textColor(tester, 'a host link');
      expect(_contrast(link, _canvas), greaterThanOrEqualTo(4.5));
      expect(link.b, greaterThan(link.r + 0.15));
      // The author's own colour is the author's.
      expect(_textColor(tester, 'an author link'), const Color(0xffff00ff));
    });

    testWidgets('a readable host link colour is kept as it is', (tester) async {
      const lightBlue = Color(0xff8ab4f8);
      await tester.pumpWidget(
        _host(
          '<meta name="color-scheme" content="dark">'
          '<p><a href="https://example.com">a host link</a></p>',
          const HtmlRenderConfig(
            brightness: Brightness.dark,
            linkColor: lightBlue,
            enableTextSelection: false,
          ),
        ),
      );
      expect(_textColor(tester, 'a host link'), lightBlue);
    });

    testWidgets('light mode keeps the host link colour untouched', (
      tester,
    ) async {
      const pale = Color(0xffaaccff);
      await tester.pumpWidget(
        _host(
          '<p><a href="https://example.com">a host link</a></p>',
          const HtmlRenderConfig(
            colorMode: HtmlEmailColorMode.original,
            linkColor: pale,
            enableTextSelection: false,
          ),
        ),
      );
      expect(_textColor(tester, 'a host link'), pale);
    });
  });
}

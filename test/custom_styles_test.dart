import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

// The host's styles: HtmlRenderConfig.customStylesBuilder (declarations
// appended to an element's style attribute) and userStyleSheet (the CSS
// cascade's user origin), and the app's fallback font families. Expected
// values follow Chrome's cascade (CSS Cascade 4).

/// A 1×1 PNG.
const _pixel =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0l'
    'EQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

/// Resolves every image to the 1×1 PNG.
class _Pixels extends HtmlImageResolver {
  const _Pixels();

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(
        MemoryImage(base64Decode(_pixel.substring(_pixel.indexOf(',') + 1))),
      );
}

/// Resolves every image to the 1×1 PNG and records the sources asked for.
class _RecordingPixels extends _Pixels {
  const _RecordingPixels(this.requests);

  final List<String> requests;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    requests.add(src);
    return super.resolve(src, attributes);
  }
}

Future<void> _pump(
  WidgetTester tester,
  String html, [
  HtmlRenderConfig config = const HtmlRenderConfig(),
]) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: config.copyWith(
            enableTextSelection: false,
            pauseOffscreenImageAnimations: false,
          ),
        ),
      ),
    ),
  ),
);

/// The style the first run of [text] is painted with (span styles merged
/// from the root down) and its global top.
({TextStyle style, double top}) _run(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    TextStyle? found;
    void visit(InlineSpan span, TextStyle inherited) {
      if (found != null) return;
      final style = span.style == null
          ? inherited
          : inherited.merge(span.style);
      if (span is TextSpan) {
        if (span.text?.contains(text) ?? false) {
          found = style;
          return;
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child, style);
        }
      }
    }

    visit(paragraph.text, const TextStyle());
    if (found == null) continue;
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + text.length),
        )
        .first;
    return (style: found!, top: paragraph.localToGlobal(Offset(0, box.top)).dy);
  }
  throw StateError('no $text');
}

Color? _color(WidgetTester tester, String text) =>
    _run(tester, text).style.color;

const _red = Color(0xffcc0000);
const _green = Color(0xff00aa00);
const _blue = Color(0xff0000ff);

Map<String, String>? _redParagraphs(dom.Element element) =>
    element.localName == 'p' ? const {'color': '#c00'} : null;

Map<String, String>? _importantRed(dom.Element element) =>
    element.localName == 'p' ? const {'color': '#c00 !important'} : null;

Map<String, String>? _nothing(dom.Element element) => null;

Map<String, String>? _hideAside(dom.Element element) =>
    element.classes.contains('aside') ? const {'display': 'none'} : null;

Map<String, String>? _throwing(dom.Element element) =>
    element.localName == 'p' ? throw StateError('styles failed') : null;

Map<String, String>? _darkText(dom.Element element) =>
    element.classes.contains('custom') ? const {'color': '#123456'} : null;

void main() {
  group('customStylesBuilder', () {
    testWidgets('beats a class rule and the inline style', (tester) async {
      await _pump(
        tester,
        '<style>.c { color: #00f }</style>'
        '<p class="c" style="color:#0a0">Styled</p>',
        const HtmlRenderConfig(customStylesBuilder: _redParagraphs),
      );
      expect(_color(tester, 'Styled'), _red);
    });

    testWidgets('its !important beats an inline !important', (tester) async {
      const html = '<p style="color:#0a0 !important">Styled</p>';
      await _pump(
        tester,
        html,
        const HtmlRenderConfig(customStylesBuilder: _importantRed),
      );
      expect(_color(tester, 'Styled'), _red);
      // A normal custom declaration loses to an important inline one.
      await _pump(
        tester,
        html,
        const HtmlRenderConfig(customStylesBuilder: _redParagraphs),
      );
      expect(_color(tester, 'Styled'), _green);
    });

    testWidgets('returning null changes nothing', (tester) async {
      await _pump(tester, '<p style="color:#0a0">Styled</p>');
      final before = _run(tester, 'Styled');
      await _pump(
        tester,
        '<p style="color:#0a0">Styled</p>',
        const HtmlRenderConfig(customStylesBuilder: _nothing),
      );
      expect(_run(tester, 'Styled').style.color, before.style.color);
      expect(_run(tester, 'Styled').top, before.top);
    });

    testWidgets('display:none hides an element', (tester) async {
      await _pump(
        tester,
        '<p>Kept</p><p class="aside">Hidden</p><p>After</p>',
        const HtmlRenderConfig(customStylesBuilder: _hideAside),
      );
      expect(find.textContaining('Hidden', findRichText: true), findsNothing);
      // Chrome: 'After' follows 'Kept' one 14px margin and 14px line apart.
      expect(_run(tester, 'After').top - _run(tester, 'Kept').top, 28);
    });

    testWidgets('a ; inside url() or a string is part of the value', (
      tester,
    ) async {
      final requests = <String>[];
      await _pump(
        tester,
        '<div class="bg" style="height:20px"></div><p class="brand">Brand</p>'
        '<p class="evil">Evil</p><p class="evil2">Evil2</p>',
        HtmlRenderConfig(
          imageResolver: _RecordingPixels(requests),
          customStylesBuilder: (element) => switch (element.className) {
            'bg' => {'background-image': 'url($_pixel)'},
            'brand' => {'font-family': '"Brand;Font", serif'},
            // A value cannot add declarations.
            'evil' => {'color': 'red; display: none'},
            'evil2' => {'color': 'url(x) ; display: none'},
            _ => null,
          },
        ),
      );
      await tester.pump();
      expect(requests, contains(_pixel));
      expect(_run(tester, 'Brand').style.fontFamily, 'Brand;Font');
      expect(find.textContaining('Evil', findRichText: true), findsWidgets);
      expect(find.textContaining('Evil2', findRichText: true), findsOneWidget);
    });

    testWidgets('a comment cannot hide a value\'s ; from the guard', (
      tester,
    ) async {
      const payloads = [
        'red /*"*/; display:none',
        "red /*'*/; display:none",
        'red /*(*/; display:none',
        'red /*[*/; display:none',
        'red /*\\*/; display:none',
        'red; display:none',
        'red ); display:none',
        'red }; display:none',
        'url(x; display:none',
      ];
      await _pump(
        tester,
        [
          for (var i = 0; i < payloads.length; i++)
            '<p class="t$i">Visible$i</p>',
        ].join(),
        HtmlRenderConfig(
          customStylesBuilder: (element) {
            final match = RegExp(r'^t(\d+)$').firstMatch(element.className);
            if (match == null) return null;
            return {'color': payloads[int.parse(match[1]!)]};
          },
        ),
      );
      for (var i = 0; i < payloads.length; i++) {
        expect(
          find.textContaining('Visible$i', findRichText: true),
          findsOneWidget,
          reason: payloads[i],
        );
      }
      // A comment without such characters still leaves a valid value.
      await _pump(
        tester,
        '<p class="c">Comment</p>',
        HtmlRenderConfig(
          customStylesBuilder: (element) => element.className == 'c'
              ? {'color': 'rgb(0, /* g */ 128, 0)'}
              : null,
        ),
      );
      expect(_color(tester, 'Comment'), const Color(0xff008000));
    });

    testWidgets('a throwing builder is reported and the message renders', (
      tester,
    ) async {
      final errors = <Object>[];
      await _pump(
        tester,
        '<p>One</p><p>Two</p>',
        HtmlRenderConfig(
          customStylesBuilder: _throwing,
          onError: (error, _) => errors.add(error),
        ),
      );
      expect(tester.takeException(), isA<StateError>());
      expect(errors, isNotEmpty);
      expect(errors.first, isA<StateError>());
      expect(_run(tester, 'One').style.color, isNotNull);
      expect(_run(tester, 'Two').top, greaterThan(_run(tester, 'One').top));
    });

    test('configs compare the builder with ==', () {
      expect(
        const HtmlRenderConfig(customStylesBuilder: _redParagraphs),
        const HtmlRenderConfig(customStylesBuilder: _redParagraphs),
      );
      expect(
        const HtmlRenderConfig(customStylesBuilder: _redParagraphs).hashCode,
        const HtmlRenderConfig(customStylesBuilder: _redParagraphs).hashCode,
      );
      expect(
        HtmlRenderConfig(customStylesBuilder: (element) => null),
        isNot(HtmlRenderConfig(customStylesBuilder: (element) => null)),
      );
      final config = const HtmlRenderConfig().copyWith(
        customStylesBuilder: _redParagraphs,
      );
      expect(config.customStylesBuilder, _redParagraphs);
      expect(
        config.copyWith(clearCustomStylesBuilder: true).customStylesBuilder,
        isNull,
      );
    });

    testWidgets('adapted dark mode transforms its colours like author ones', (
      tester,
    ) async {
      const dark = HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark);
      await _pump(
        tester,
        '<p style="color:#123456">Author</p><p class="custom">Custom</p>',
        dark.copyWith(customStylesBuilder: _darkText),
      );
      final author = _color(tester, 'Author');
      expect(author, isNot(const Color(0xff123456)));
      expect(_color(tester, 'Custom'), author);
    });
  });

  group('userStyleSheet', () {
    testWidgets('a user max-width limits images the author leaves alone', (
      tester,
    ) async {
      // The renderer already caps images at their container, as mail
      // clients do (`img { max-width: 100% }`), so the user rule here is a
      // tighter 200px.
      const config = HtmlRenderConfig(
        imageResolver: _Pixels(),
        userStyleSheet: 'img { max-width: 200px }',
      );
      await _pump(
        tester,
        '<p><img src="https://example.com/a.png" width="300" height="10"></p>',
        config,
      );
      // Chrome: the user rule clamps the 300px width hint to 200px.
      expect(tester.getSize(find.byType(RawImage)).width, 200);
      await _pump(
        tester,
        '<p><img src="https://example.com/a.png" width="300" height="10" '
        'style="max-width:250px"></p>',
        config,
      );
      // The author's max-width wins over the user's: 250px.
      expect(tester.getSize(find.byType(RawImage)).width, 250);
      await _pump(
        tester,
        '<p><img src="https://example.com/a.png" width="300" height="10"></p>',
        config.copyWith(clearUserStyleSheet: true),
      );
      expect(tester.getSize(find.byType(RawImage)).width, 300);
    });

    testWidgets('a user !important beats an author !important', (tester) async {
      await _pump(
        tester,
        '<style>a { color: blue !important }</style>'
        '<p><a href="https://example.com">Link</a> and www.example.com</p>',
        const HtmlRenderConfig(userStyleSheet: 'a { color: #c00 !important }'),
      );
      expect(_color(tester, 'Link'), _red);
      // Auto-detected links read the a rules of both origins.
      expect(_color(tester, 'www.example.com'), _red);
    });

    testWidgets('a user p margin beats the UA, not the author', (tester) async {
      const html = '<p>First</p><p>Second</p>';
      const user = HtmlRenderConfig(userStyleSheet: 'p { margin: 0 }');
      await _pump(tester, html, user);
      // Chrome: no margin between the 14px lines.
      expect(_run(tester, 'Second').top - _run(tester, 'First').top, 14);
      await _pump(tester, '<style>p { margin: 10px 0 }</style>$html', user);
      expect(_run(tester, 'Second').top - _run(tester, 'First').top, 24);
      await _pump(
        tester,
        '<p>First</p><p style="margin-top:20px">Second</p>',
        user,
      );
      expect(_run(tester, 'Second').top - _run(tester, 'First').top, 34);
    });

    testWidgets('<font color> beats a normal user colour', (tester) async {
      await _pump(
        tester,
        '<p><font color="#cc0000">Hinted</font> <font>Plain</font></p>',
        const HtmlRenderConfig(userStyleSheet: 'font { color: #00aa00 }'),
      );
      expect(_color(tester, 'Hinted'), _red);
      expect(_color(tester, 'Plain'), _green);
    });

    testWidgets('an author revert gives the user colour', (tester) async {
      await _pump(
        tester,
        '<style>p { color: #0000ff }</style>'
        '<p style="color:revert">Reverted</p><p>Author</p>',
        const HtmlRenderConfig(userStyleSheet: 'p { color: #00aa00 }'),
      );
      expect(_color(tester, 'Reverted'), _green);
      expect(_color(tester, 'Author'), _blue);
    });

    testWidgets('a sheet over a limit is ignored and reported', (tester) async {
      final errors = <Object>[];
      await _pump(
        tester,
        '<p>Text</p>',
        HtmlRenderConfig(
          maxCssCharacters: 40,
          userStyleSheet: 'p { color: #c00 } /* ${'x' * 40} */',
          onError: (error, _) => errors.add(error),
        ),
      );
      expect(_color(tester, 'Text'), isNot(_red));
      expect(
        errors.single,
        isA<HtmlContentLimitException>().having(
          (e) => e.limit,
          'limit',
          HtmlContentLimit.cssCharacters,
        ),
      );
    });

    testWidgets('an equal sheet text rebuilds nothing', (tester) async {
      String sheet() => ['p { color: ', '#c00 }'].join();
      await _pump(
        tester,
        '<p>Text</p>',
        HtmlRenderConfig(userStyleSheet: sheet()),
      );
      expect(_color(tester, 'Text'), _red);
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await _pump(
        tester,
        '<p>Text</p>',
        HtmlRenderConfig(userStyleSheet: sheet()),
      );
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      await _pump(
        tester,
        '<p>Text</p>',
        const HtmlRenderConfig(userStyleSheet: 'p { color: #0a0 }'),
      );
      expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
      expect(_color(tester, 'Text'), _green);
    });

    testWidgets('dark-scheme user rules apply in the dark scheme', (
      tester,
    ) async {
      const sheet =
          'p { color: #00aa00 } '
          '@media (prefers-color-scheme: dark) { p { color: #00ff00 } }';
      await _pump(
        tester,
        '<p>Text</p>',
        const HtmlRenderConfig(
          userStyleSheet: sheet,
          colorMode: HtmlEmailColorMode.original,
        ),
      );
      expect(_color(tester, 'Text'), _green);
      await _pump(
        tester,
        '<p>Text</p>',
        const HtmlRenderConfig(
          userStyleSheet: sheet,
          colorMode: HtmlEmailColorMode.dark,
        ),
      );
      // The user's dark colour is kept in the adapted message.
      expect(_color(tester, 'Text'), const Color(0xff00ff00));
    });
  });

  testWidgets('fontFamilyFallback follows the CSS families', (tester) async {
    await _pump(
      tester,
      '<p style="font-family: Georgia, serif">Styled</p><p>Plain</p>',
      const HtmlRenderConfig(fontFamilyFallback: ['AppEmoji', 'AppCjk']),
    );
    final styled = _run(tester, 'Styled').style;
    expect(styled.fontFamily, 'Georgia');
    final fallback = styled.fontFamilyFallback!;
    expect(fallback, containsAllInOrder(['AppEmoji', 'AppCjk']));
    final emoji = fallback.indexOf('Noto Color Emoji');
    expect(fallback.indexOf('AppCjk'), lessThan(emoji));
    expect(fallback.indexOf('AppEmoji'), greaterThan(0));
    expect(
      _run(tester, 'Plain').style.fontFamilyFallback,
      containsAllInOrder(['AppEmoji', 'AppCjk']),
    );
    expect(
      const HtmlRenderConfig(fontFamilyFallback: ['A']),
      HtmlRenderConfig(fontFamilyFallback: ['A'].toList()),
    );
    expect(
      const HtmlRenderConfig(fontFamilyFallback: ['A']),
      isNot(const HtmlRenderConfig(fontFamilyFallback: ['B'])),
    );
  });
}

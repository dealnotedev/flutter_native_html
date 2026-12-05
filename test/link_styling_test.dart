import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// The colour and underline of links follow the cascade, as in Chrome: the
// user-agent `:link` style (blue, underlined) applies only to `a[href]`,
// sits below every author colour and is inherited by the link's content
// like any colour.

const _uaBlue = Color(0xff1a0dab);

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: SingleChildScrollView(
        child: HtmlEmailView(html: html, config: config),
      ),
    ),
  ),
);

TextStyle _style(WidgetTester tester, String text) {
  TextSpan? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) found = span;
      return true;
    });
  }
  return found!.style!;
}

void main() {
  testWidgets('a[href] is blue and underlined', (tester) async {
    await _pump(
      tester,
      '<p style="color:#333333"><a href="https://example.com">Link</a></p>',
    );
    final style = _style(tester, 'Link');
    expect(style.color, _uaBlue);
    expect(style.decoration, TextDecoration.underline);
    expect(style.decorationColor, _uaBlue);
  });

  testWidgets('a bookmark without href is plain text', (tester) async {
    // Outlook and Word wrap ordinary text in `<a name>` bookmarks; Chrome
    // styles only `:link`, so they keep the surrounding colour and no line.
    await _pump(
      tester,
      '<p style="color:#333333"><a name="_MailEndCompose"><span>Reply text'
      '</span></a> and <a id="_Hlk1">more text</a></p>',
    );
    for (final text in ['Reply text', 'more text']) {
      final style = _style(tester, text);
      expect(style.color, const Color(0xff333333), reason: text);
      expect(style.decoration, TextDecoration.none, reason: text);
    }
  });

  testWidgets('<font color> inside a link wins', (tester) async {
    // Chrome: red text, with the link's blue underline running under it.
    await _pump(
      tester,
      '<a href="https://example.com"><font color="#ff0000">Red button</font></a>',
    );
    final style = _style(tester, 'Red button');
    expect(style.color, const Color(0xffff0000));
    expect(style.decoration, TextDecoration.underline);
    expect(style.decorationColor, _uaBlue);
  });

  testWidgets('an author colour on a descendant of a link wins', (
    tester,
  ) async {
    await _pump(
      tester,
      '<style>.w{color:#ff0000}</style>'
      '<a href="https://example.com" style="color:#0000ff">'
      '<span class="w">Styled</span></a>',
    );
    expect(_style(tester, 'Styled').color, const Color(0xffff0000));
  });

  testWidgets('the link colour beats an inherited colour', (tester) async {
    // `a:link` is a rule on the link itself, so a `<font color>` around the
    // link does not colour it.
    await _pump(
      tester,
      '<font color="#ff0000"><a href="https://example.com">Blue</a></font>',
    );
    expect(_style(tester, 'Blue').color, _uaBlue);
  });

  testWidgets('a{color:inherit} takes the parent colour', (tester) async {
    await _pump(
      tester,
      '<style>a{color:inherit}</style>'
      '<p style="color:#228822"><a href="https://example.com">Green</a></p>',
    );
    expect(_style(tester, 'Green').color, const Color(0xff228822));
  });

  group('HtmlRenderConfig.linkColor', () {
    const config = HtmlRenderConfig(
      enableTextSelection: false,
      linkColor: Color(0xff00aa00),
    );

    testWidgets('replaces the user-agent link colour', (tester) async {
      await _pump(
        tester,
        '<p style="color:#333333"><a href="https://example.com">Host</a></p>',
        config: config,
      );
      final style = _style(tester, 'Host');
      expect(style.color, const Color(0xff00aa00));
      expect(style.decorationColor, const Color(0xff00aa00));
    });

    testWidgets('stays below author colours', (tester) async {
      await _pump(
        tester,
        '<a href="https://example.com" style="color:#123456">Author</a>'
        '<a href="https://example.com"><font color="#ff0000">Font</font></a>',
        config: config,
      );
      expect(_style(tester, 'Author').color, const Color(0xff123456));
      expect(_style(tester, 'Font').color, const Color(0xffff0000));
    });

    testWidgets('does not colour a bookmark', (tester) async {
      await _pump(
        tester,
        '<p style="color:#333333"><a name="top">Anchor</a></p>',
        config: config,
      );
      expect(_style(tester, 'Anchor').color, const Color(0xff333333));
    });
  });

  group('<body> link colours', () {
    testWidgets('link colours links, text colours text', (tester) async {
      await _pump(
        tester,
        '<html><body text="#336699" link="#cc0000" vlink="#00cc00">'
        '<p>Body text <a href="https://example.com">Body link</a></p>'
        '</body></html>',
      );
      expect(_style(tester, 'Body text').color, const Color(0xff336699));
      // Chrome: the `link` hint colours `:link`; a message never has
      // visited links, so `vlink` does not apply.
      expect(_style(tester, 'Body link').color, const Color(0xffcc0000));
    });

    testWidgets('author CSS beats the link hint', (tester) async {
      await _pump(
        tester,
        '<html><head><style>a{color:#0000cc}</style></head>'
        '<body link="#cc0000"><a href="https://example.com">Styled link</a>'
        '</body></html>',
      );
      expect(_style(tester, 'Styled link').color, const Color(0xff0000cc));
    });
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_box_fragments.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

// `text-decoration` is propagated, not inherited (CSS Text Decoration 3
// §2.1): a decorating box draws its lines, in its own colour, across its
// in-flow descendants' text; descendants can add lines but not remove
// them; atomic inlines, floats and absolutely positioned boxes start
// afresh. Expected values are what Chrome draws.

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Material(
      child: SingleChildScrollView(
        child: HtmlEmailView(
          html: '<div style="font-size:16px">$html</div>',
          config: const HtmlRenderConfig(enableTextSelection: false),
        ),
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

bool _has(TextDecoration? decoration, TextDecoration line) =>
    decoration != null && decoration.contains(line);

void main() {
  testWidgets('nested decorations combine', (tester) async {
    await _pump(tester, '<u><s>both lines</s></u>');
    // Chrome: underlined and struck through.
    final decoration = _style(tester, 'both lines').decoration;
    expect(_has(decoration, TextDecoration.underline), isTrue);
    expect(_has(decoration, TextDecoration.lineThrough), isTrue);
  });

  testWidgets('a descendant cannot remove an ancestor line', (tester) async {
    await _pump(
      tester,
      '<u>kept <span style="text-decoration:none">still underlined</span></u>'
      '<p><a href="https://example.com">Link <b style="text-decoration:none">'
      'bold part</b></a></p>',
    );
    expect(
      _style(tester, 'still underlined').decoration,
      TextDecoration.underline,
    );
    expect(_style(tester, 'bold part').decoration, TextDecoration.underline);
  });

  testWidgets('a line keeps the colour of the box that declares it', (
    tester,
  ) async {
    await _pump(
      tester,
      '<a href="https://example.com" style="color:#0000ff">'
      '<span style="color:#ff0000">red text</span></a>',
    );
    // Chrome: red glyphs over a blue underline.
    final style = _style(tester, 'red text');
    expect(style.color, const Color(0xffff0000));
    expect(style.decoration, TextDecoration.underline);
    expect(style.decorationColor, const Color(0xff0000ff));
  });

  testWidgets('a block propagates its decoration to its content', (
    tester,
  ) async {
    await _pump(
      tester,
      '<div style="text-decoration:underline;color:#008000">'
      '<p style="color:#000000">paragraph text</p></div>',
    );
    final style = _style(tester, 'paragraph text');
    expect(style.decoration, TextDecoration.underline);
    expect(style.decorationColor, const Color(0xff008000));
  });

  testWidgets('inline-blocks and floats start afresh', (tester) async {
    await _pump(
      tester,
      '<u>outer <span style="display:inline-block">boxed</span> '
      '<span style="float:right">floated</span>'
      '<span style="display:inline-block;text-decoration:line-through">'
      'own line</span></u>',
    );
    expect(_style(tester, 'outer').decoration, TextDecoration.underline);
    expect(_style(tester, 'boxed').decoration, TextDecoration.none);
    expect(_style(tester, 'floated').decoration, TextDecoration.none);
    // An inline-block still draws its own decoration.
    expect(_style(tester, 'own line').decoration, TextDecoration.lineThrough);
  });

  testWidgets('style, colour and thickness are honoured', (tester) async {
    await _pump(
      tester,
      '<span style="text-decoration:underline wavy #ff0000 2px">wavy</span> '
      '<span style="text-decoration-line:underline;'
      'text-decoration-style:dashed;text-decoration-color:#0000ff">dashed</span> '
      '<span style="text-decoration:underline double">double</span>',
    );
    // An authored thickness is drawn in exact px by the paragraph (Chrome
    // draws 2px whatever the font); Flutter's own decoration would scale
    // the font's stroke. The text run itself draws no decoration.
    expect(_style(tester, 'wavy').decoration, TextDecoration.none);
    InlineDecorationLine? wavy;
    void collect(InlineSpan span) {
      if (span is InlineBoxSpan &&
          span.box.lines.isNotEmpty &&
          span.toPlainText().contains('wavy')) {
        wavy = span.box.lines.single;
      }
      if (span is TextSpan) span.children?.forEach(collect);
    }

    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      collect(paragraph.text);
    }
    expect(wavy!.line, TextDecoration.underline);
    expect(wavy!.style, TextDecorationStyle.wavy);
    expect(wavy!.color, const Color(0xffff0000));
    expect(wavy!.thickness, 2);
    final dashed = _style(tester, 'dashed');
    expect(dashed.decorationStyle, TextDecorationStyle.dashed);
    expect(dashed.decorationColor, const Color(0xff0000ff));
    expect(
      _style(tester, 'double').decorationStyle,
      TextDecorationStyle.double,
    );
  });

  testWidgets('the shorthand resets the user-agent style', (tester) async {
    await _pump(
      tester,
      '<abbr title="T" style="text-decoration:underline">solid</abbr>',
    );
    // `abbr[title]` is dotted until the author's shorthand sets `solid`.
    expect(_style(tester, 'solid').decorationStyle, TextDecorationStyle.solid);
  });

  test('a later longhand refines an earlier shorthand', () {
    final sheet = CssParser.parseStylesheet(
      '.a{text-decoration:underline} .a.b{text-decoration-color:#ff0000;'
      'text-underline-offset:3px}',
    );
    final element = html_parser
        .parse('<span class="a b">x</span>')
        .querySelector('span')!;
    final style = StyleResolver(
      stylesheet: sheet,
      rootStyle: const HtmlStyle(fontSize: 16),
    ).resolve(element, const HtmlStyle(fontSize: 16));
    expect(style.textDecoration, TextDecoration.underline);
    expect(style.textDecorationColor, const Color(0xffff0000));
    expect(style.textUnderlineOffset, 3);
  });

  test('decorations fold into what children inherit', () {
    final document = html_parser.parse(
      '<u style="color:#0000ff"><s style="color:#ff0000">x</s></u>',
    );
    final resolver = StyleResolver(
      stylesheet: CssParser.parseStylesheet(''),
      rootStyle: const HtmlStyle(fontSize: 16),
    );
    final u = resolver.resolve(
      document.querySelector('u')!,
      const HtmlStyle(fontSize: 16),
    );
    final s = resolver.resolve(document.querySelector('s')!, u.inheritedOnly());
    expect(s.propagatedDecorations, [
      const HtmlTextDecoration(
        line: TextDecoration.underline,
        color: Color(0xff0000ff),
      ),
    ]);
    // The text inside `<s>` receives both, outermost first.
    expect(s.inheritedOnly().propagatedDecorations, [
      const HtmlTextDecoration(
        line: TextDecoration.underline,
        color: Color(0xff0000ff),
      ),
      const HtmlTextDecoration(
        line: TextDecoration.lineThrough,
        color: Color(0xffff0000),
      ),
    ]);
    // The own decoration is not inherited.
    expect(s.inheritedOnly().textDecoration, isNull);
  });
}

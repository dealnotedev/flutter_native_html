import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, child: HtmlEmailView(html: html)),
    ),
  ),
);

/// The effective style of the run with [text]: unset fields come from the
/// enclosing runs, as the text engine applies them.
TextStyle _style(WidgetTester tester, String text) {
  TextStyle? found;
  void visit(InlineSpan span, TextStyle inherited) {
    if (span is! TextSpan) return;
    final own = span.style;
    final style = own == null
        ? inherited
        : inherited.merge(own.copyWith(inherit: true));
    if (span.text == text) found = style;
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    visit(paragraph.text, const TextStyle());
  }
  return found!;
}

void main() {
  testWidgets('weight, style and decoration tags', (tester) async {
    await _pump(
      tester,
      '<p>a <b>bold</b> <strong>strong</strong> <i>italic</i> <em>em</em> '
      '<cite>cite</cite> <u>under</u> <s>struck</s> <del>deleted</del> '
      '<ins>inserted</ins></p>',
    );
    expect(_style(tester, 'bold').fontWeight, FontWeight.bold);
    expect(_style(tester, 'strong').fontWeight, FontWeight.bold);
    for (final text in ['italic', 'em', 'cite']) {
      expect(_style(tester, text).fontStyle, FontStyle.italic, reason: text);
    }
    expect(_style(tester, 'under').decoration, TextDecoration.underline);
    expect(_style(tester, 'inserted').decoration, TextDecoration.underline);
    expect(_style(tester, 'struck').decoration, TextDecoration.lineThrough);
    expect(_style(tester, 'deleted').decoration, TextDecoration.lineThrough);
  });

  testWidgets('size, highlight and monospace tags', (tester) async {
    // Chrome (14px text): small is 11.67px, big 16.8px; mark is yellow;
    // code and kbd use the monospace family.
    await _pump(
      tester,
      '<p>a <small>small</small> <big>big</big> <mark>marked</mark> '
      '<code>code</code> <kbd>kbd</kbd></p>',
    );
    expect(_style(tester, 'small').fontSize, closeTo(14 / 1.2, 0.01));
    expect(_style(tester, 'big').fontSize, closeTo(14 * 1.2, 0.01));
    expect(_style(tester, 'marked').backgroundColor, const Color(0xffffff00));
    expect(_style(tester, 'code').fontFamily, 'monospace');
    expect(_style(tester, 'kbd').fontFamily, _style(tester, 'code').fontFamily);
  });

  testWidgets('abbr with a title is dotted; q adds quotation marks', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p><abbr title="As soon as possible">ASAP</abbr> '
      '<q>quoted</q></p>',
    );
    final abbr = _style(tester, 'ASAP');
    expect(abbr.decoration, TextDecoration.underline);
    expect(abbr.decorationStyle, TextDecorationStyle.dotted);
    final text = tester
        .renderObject<RenderParagraph>(find.byType(RichText))
        .text
        .toPlainText();
    expect(text, contains('“quoted”'));
  });

  testWidgets('sub and sup are smaller and shifted, in the same line', (
    tester,
  ) async {
    await _pump(tester, '<p>H<sub>2</sub>O and x<sup>2</sup></p>');
    final paragraphs = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .toList();
    // One line: the shifted boxes are inline boxes of the paragraph.
    final outer = paragraphs.first;
    expect(outer.text.toPlainText(), contains('H'));
    expect(outer.childCount, 2);
    for (final digit in paragraphs.skip(1)) {
      expect((digit.text as TextSpan).style!.fontSize, closeTo(14 / 1.2, 0.01));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('nested formatting composes', (tester) async {
    await _pump(tester, '<p><b><i><u>all three</u></i></b></p>');
    final style = _style(tester, 'all three');
    expect(style.fontWeight, FontWeight.bold);
    expect(style.fontStyle, FontStyle.italic);
    expect(style.decoration, TextDecoration.underline);
  });
}

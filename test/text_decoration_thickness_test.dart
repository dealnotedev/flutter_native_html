import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_box_fragments.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
    ),
  ),
);

/// The rectangles drawn by the paragraph's decorations.
List<Rect> _strokes(WidgetTester tester, Color color) {
  final rects = <Rect>[];
  final object = tester.renderObject(find.byType(InlineBoxDecorations));
  expect(
    object,
    paints..everything((method, arguments) {
      if (method == #drawRect &&
          (arguments[1] as Paint).color.toARGB32() == color.toARGB32()) {
        rects.add(arguments[0] as Rect);
      }
      return true;
    }),
  );
  return rects;
}

/// The glyph box of the first [char] and the paragraph's offset.
TextBox _glyph(WidgetTester tester, String char) {
  final paragraph = tester.renderObject<RenderParagraph>(find.byType(RichText));
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final index = text.indexOf(char);
  return paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .first;
}

double _ascent(double fontSize) {
  final painter = TextPainter(
    text: TextSpan(
      text: 'x',
      style: TextStyle(fontSize: fontSize),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final ascent = painter.computeDistanceToActualBaseline(
    TextBaseline.alphabetic,
  );
  painter.dispose();
  return ascent;
}

void main() {
  testWidgets('an 8px thickness draws an 8px underline', (tester) async {
    // Chrome draws exactly 8px whatever the font; Flutter's own
    // decorationThickness scales the font's stroke (5px in one font, 7px in
    // another).
    await _pump(
      tester,
      '<p style="color:#000"><span style="text-decoration:underline;'
      'text-decoration-thickness:8px">Thick</span></p>',
    );
    final strokes = _strokes(tester, const Color(0xff000000));
    expect(strokes, hasLength(1));
    expect(strokes.single.height, closeTo(8, 1e-6));
    // Across the whole word (5 letters of 14px).
    expect(strokes.single.width, closeTo(70, 1e-6));
  });

  testWidgets('a thick overline sits above the text; a double line has a '
      '1px gap', (tester) async {
    // Chrome (Ahem 14px): a 4px overline covers the 4 rows above the
    // content area; a 3px double underline's second stroke starts 1px
    // below the first.
    await _pump(
      tester,
      '<p style="margin:0;text-decoration:overline;'
      'text-decoration-thickness:4px;text-decoration-color:#f00">x</p>',
    );
    final glyph = _glyph(tester, 'x');
    final over = _strokes(tester, const Color(0xffff0000)).single;
    expect(over.bottom, closeTo(glyph.top, 0.01));
    expect(over.height, 4);
    await _pump(
      tester,
      '<p style="margin:0;text-decoration:underline double;'
      'text-decoration-thickness:3px;text-decoration-color:#f00">x</p>',
    );
    final strokes = _strokes(tester, const Color(0xffff0000));
    expect(strokes, hasLength(2));
    expect(strokes[1].top - strokes[0].top, closeTo(4, 0.01));
  });

  testWidgets('em and percentage thickness resolve against the font', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p style="color:#000;font-size:20px"><span style="text-decoration:'
      'underline;text-decoration-thickness:0.25em">a</span></p>',
    );
    expect(
      _strokes(tester, const Color(0xff000000)).single.height,
      closeTo(5, 1e-6),
    );
  });

  testWidgets('text-underline-offset moves the underline from the baseline', (
    tester,
  ) async {
    // Chrome: the underline's top is 6px below the alphabetic baseline.
    await _pump(
      tester,
      '<p style="color:#000"><span style="text-decoration:underline;'
      'text-underline-offset:6px;text-decoration-thickness:2px">x</span></p>',
    );
    final glyph = _glyph(tester, 'x');
    final stroke = _strokes(tester, const Color(0xff000000)).single;
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText),
    );
    final decorations = tester.renderObject<RenderBox>(
      find.byType(InlineBoxDecorations),
    );
    final top =
        paragraph.localToGlobal(Offset(0, glyph.top)).dy -
        decorations.localToGlobal(Offset.zero).dy;
    expect(stroke.top, closeTo(top + _ascent(14) + 6, 0.01));
    expect(stroke.height, closeTo(2, 1e-6));
  });

  testWidgets('the decoration colour and a line-through over the text', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p><span style="text-decoration:line-through #ff0000 3px">x</span></p>',
    );
    final strokes = _strokes(tester, const Color(0xffff0000));
    expect(strokes.single.height, closeTo(3, 1e-6));
  });

  testWidgets('a propagated thick underline covers nested runs', (
    tester,
  ) async {
    // Chrome: the <u>'s 3px underline runs under "a " and the bold "b".
    await _pump(
      tester,
      '<p style="color:#000"><u style="text-decoration-thickness:3px">a '
      '<b>b</b></u></p>',
    );
    final strokes = _strokes(tester, const Color(0xff000000));
    expect(strokes, hasLength(2));
    for (final stroke in strokes) {
      expect(stroke.height, closeTo(3, 1e-6));
    }
  });

  testWidgets('without an authored thickness Flutter draws the line', (
    tester,
  ) async {
    await _pump(tester, '<p><u>plain</u></p>');
    expect(find.byType(InlineBoxDecorations), findsNothing);
  });
}

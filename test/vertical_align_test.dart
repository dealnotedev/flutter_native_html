import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_vertical_align.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, child: HtmlEmailView(html: html)),
    ),
  ),
);

/// The paragraph whose own text contains [char], and its glyph box.
(RenderParagraph, TextBox) _glyph(WidgetTester tester, String char) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = text.indexOf(char);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + 1),
        )
        .first;
    return (paragraph, box);
  }
  throw StateError('no $char');
}

/// The ascent of the test font at [fontSize].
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

/// The global y of the baseline of [char] drawn at [fontSize].
double _baseline(WidgetTester tester, String char, double fontSize) {
  final (paragraph, box) = _glyph(tester, char);
  return paragraph.localToGlobal(Offset(box.left, box.top)).dy +
      _ascent(fontSize);
}

double _top(WidgetTester tester, String char) {
  final (paragraph, box) = _glyph(tester, char);
  return paragraph.localToGlobal(Offset(box.left, box.top)).dy;
}

void main() {
  group('inline-blocks', () {
    testWidgets('sit on the baseline by default', (tester) async {
      // Chrome: the 28px "Y" of the inline-block and the 14px "x" share
      // the line's baseline (they used to be middle-aligned).
      await _pump(
        tester,
        '<p>x<span style="display:inline-block;font-size:28px">Y</span></p>',
      );
      expect(
        _baseline(tester, 'Y', 28),
        closeTo(_baseline(tester, 'x', 14), 0.01),
      );
    });

    testWidgets('use the baseline of their last line', (tester) async {
      // Chrome: a 20px inline-block wraps "a b c" onto three lines; the
      // baseline of "c", its last line, is on the outer line's baseline.
      await _pump(
        tester,
        '<p>x<span style="display:inline-block;width:20px">a b c</span></p>',
      );
      expect(
        _baseline(tester, 'c', 14),
        closeTo(_baseline(tester, 'x', 14), 0.01),
      );
      expect(_top(tester, 'a'), lessThan(_top(tester, 'x')));
    });

    testWidgets('a row of inline-blocks around images is as tall as the '
        'images plus the descent', (tester) async {
      // Chrome (Ahem 14px): the 32px images sit on the baseline, so the row
      // is 32px plus the font's descent (35px), not taller.
      await _pump(
        tester,
        '<div style="text-align:center">'
        '<div style="display:inline-block"><img width="32" height="32"></div> '
        '<div style="display:inline-block"><img width="32" height="32"></div>'
        '</div><p style="margin:0">after</p>',
      );
      final descent = 14 - _ascent(14);
      expect(_top(tester, 'after'), closeTo(32 + descent, 0.6));
    });

    testWidgets('whose last line holds a taller inline box sit on that '
        "line's baseline", (tester) async {
      // Chrome: "x" and "Go" share the baseline, which is at the bottom of
      // the 20px image (x top 9, paragraph 23 in Ahem).
      await _pump(
        tester,
        '<p style="margin:0">x<span style="display:inline-block">Go '
        '<img width="20" height="20"></span></p>',
      );
      expect(_baseline(tester, 'x', 14), closeTo(20, 0.6));
      expect(
        _baseline(tester, 'G', 14),
        closeTo(_baseline(tester, 'x', 14), 0.01),
      );
      // A 30px inline-block in the last line instead of the image.
      await _pump(
        tester,
        '<p style="margin:0">x<span style="display:inline-block">Go'
        '<span style="display:inline-block;width:10px;height:30px"></span>'
        '</span></p>',
      );
      expect(_baseline(tester, 'x', 14), closeTo(30, 0.6));
      final (paragraph, _) = _glyph(tester, 'x');
      expect(paragraph.size.height, closeTo(30 + 14 - _ascent(14), 0.6));
    });

    testWidgets('that clip their overflow sit on their bottom edge', (
      tester,
    ) async {
      // CSS 2.1 10.8.1: the baseline of an inline-block with overflow other
      // than visible is its bottom margin edge.
      await _pump(
        tester,
        '<p>x<span style="display:inline-block;overflow:hidden;height:30px">'
        'Y</span></p>',
      );
      final box = tester
          .renderObjectList<RenderBox>(find.byType(CssInlineBlockBaseline))
          .single;
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      expect(_baseline(tester, 'x', 14), closeTo(bottom, 0.01));
    });

    testWidgets('vertical-align:top hangs the box from the line top', (
      tester,
    ) async {
      // Chrome: the 40px box starts at the top of the line box, and the
      // line's text sits on the baseline below it.
      await _pump(
        tester,
        '<p>x<span style="display:inline-block;vertical-align:top;'
        'height:40px;width:10px;background:red"></span></p>',
      );
      final (paragraph, _) = _glyph(tester, 'x');
      final lineTop = paragraph.localToGlobal(Offset.zero).dy;
      expect(paragraph.size.height, closeTo(40, 0.5));
      expect(_top(tester, 'x'), closeTo(lineTop, 0.5));
    });

    testWidgets('vertical-align:top is the top of a line a taller box '
        'makes taller than the text', (tester) async {
      // Chrome: the 50px box sits on the baseline (the line is 50 + 3.5px
      // descent tall) and the top-aligned 20px box starts at y=0, not at
      // the top of the text.
      await _pump(
        tester,
        '<p style="margin:0">x<span style="display:inline-block;height:50px;'
        'width:10px"></span><span style="display:inline-block;'
        'vertical-align:top;height:20px;width:10px">T</span></p>',
      );
      final (paragraph, _) = _glyph(tester, 'x');
      final lineTop = paragraph.localToGlobal(Offset.zero).dy;
      expect(_baseline(tester, 'x', 14) - lineTop, closeTo(50, 0.6));
      expect(_top(tester, 'T') - lineTop, closeTo(0, 0.6));
      expect(paragraph.size.height, closeTo(53.5, 0.6));
    });

    testWidgets('vertical-align:bottom is the bottom of that line', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p style="margin:0">x<span style="display:inline-block;height:50px;'
        'width:10px"></span><span style="display:inline-block;'
        'vertical-align:bottom;height:20px;width:10px"></span></p>',
      );
      final (paragraph, _) = _glyph(tester, 'x');
      final lineTop = paragraph.localToGlobal(Offset.zero).dy;
      final bottomBox = tester
          .renderObjectList<RenderBox>(find.byType(CssInlineBlockBaseline))
          .last;
      final top = bottomBox.localToGlobal(Offset.zero).dy - lineTop;
      expect(paragraph.size.height, closeTo(53.5, 0.6));
      expect(top + bottomBox.size.height, closeTo(53.5, 0.6));
    });

    testWidgets('a span with vertical-align:top starts at the line top', (
      tester,
    ) async {
      // Chrome: "Lab" at y=0 beside a 50px inline-block.
      await _pump(
        tester,
        '<p style="margin:0"><span style="display:inline-block;height:50px;'
        'width:10px"></span><span style="vertical-align:top">Lab</span></p>',
      );
      final (paragraph, _) = _glyph(tester, 'L');
      final outer = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .first;
      expect(
        _top(tester, 'L') - outer.localToGlobal(Offset.zero).dy,
        closeTo(0, 0.6),
      );
      expect(paragraph, isNot(same(outer)));
    });

    testWidgets('stacked columns holding a paragraph add no height', (
      tester,
    ) async {
      // Chrome (and 2681559): the 280px columns stack at 400px, one 14px
      // line each, with nothing between them.
      await _pump(
        tester,
        '<div style="max-width:600px">'
        '<div style="display:inline-block;max-width:280px;width:100%;'
        'vertical-align:top"><p style="margin:0">Alpha</p></div>'
        '<div style="display:inline-block;max-width:280px;width:100%;'
        'vertical-align:top"><p style="margin:0">Bravo</p></div></div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_top(tester, 'A'), closeTo(0, 0.01));
      expect(_top(tester, 'B'), closeTo(14, 0.01));
      expect(_top(tester, 'C'), closeTo(28, 0.01));
    });

    testWidgets('vertical-align:middle and bottom', (tester) async {
      await _pump(
        tester,
        '<p>x<span style="display:inline-block;vertical-align:bottom;'
        'height:40px;width:10px"></span></p>',
      );
      final (paragraph, box) = _glyph(tester, 'x');
      // The text sits at the bottom of the 40px line.
      expect(paragraph.size.height, closeTo(40, 0.5));
      expect(box.bottom, closeTo(40, 0.5));
    });

    testWidgets('hybrid columns share a 640px row and stack at 390px', (
      tester,
    ) async {
      // The hybrid ("spongy") layout: two width:100%;max-width:300px
      // inline-blocks in a centred font-size:0 wrapper. Chrome at 640px: two
      // 300px columns side by side from x=20; at 390px: stacked, each 300px
      // wide and centred at x=45.
      const html =
          '<div style="text-align:center;font-size:0">'
          '<div style="display:inline-block;width:100%;max-width:300px;'
          'vertical-align:top;font-size:14px">Alpha</div>'
          '<div style="display:inline-block;width:100%;max-width:300px;'
          'vertical-align:top;font-size:14px">Bravo</div></div>';
      for (final (width, alphaLeft, bravoLeft, sameRow) in [
        (640.0, 20.0, 320.0, true),
        (390.0, 45.0, 45.0, false),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: HtmlEmailView(html: html),
              ),
            ),
          ),
        );
        // The text is centred in each 300px column: its paragraph is the
        // column's width.
        final (alpha, _) = _glyph(tester, 'Alpha');
        final (bravo, _) = _glyph(tester, 'Bravo');
        expect(alpha.size.width, 300, reason: '$width');
        expect(
          alpha.localToGlobal(Offset.zero).dx,
          closeTo(alphaLeft, 0.01),
          reason: '$width',
        );
        expect(
          bravo.localToGlobal(Offset.zero).dx,
          closeTo(bravoLeft, 0.01),
          reason: '$width',
        );
        final sameLine =
            (alpha.localToGlobal(Offset.zero).dy -
                    bravo.localToGlobal(Offset.zero).dy)
                .abs() <
            0.5;
        expect(sameLine, sameRow, reason: '$width');
      }
    });

    testWidgets('percentage columns follow vertical-align middle and '
        'bottom', (tester) async {
      // Chrome at 600px: the 40px column B beside the 100px column A is at
      // y=30 (middle) and y=60 (bottom), also in the MJML media-query form.
      String columns(String verticalAlign, {bool mjml = false}) {
        final width = mjml ? 'width:100%' : 'width:50%';
        final css = mjml
            ? '<style>@media only screen and (min-width:480px){'
                  '.col{width:50% !important;max-width:50%}}</style>'
            : '';
        return '$css<div style="font-size:0">'
            '<div class="col" style="display:inline-block;$width;'
            'vertical-align:$verticalAlign;font-size:14px">'
            '<div style="height:100px">A</div></div>'
            '<div class="col" style="display:inline-block;$width;'
            'vertical-align:$verticalAlign;font-size:14px">'
            '<div style="height:40px">B</div></div></div>';
      }

      for (final (verticalAlign, top) in [
        ('top', 0.0),
        ('middle', 30.0),
        ('bottom', 60.0),
      ]) {
        for (final mjml in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 600,
                  child: HtmlEmailView(
                    html: columns(verticalAlign, mjml: mjml),
                  ),
                ),
              ),
            ),
          );
          expect(_top(tester, 'A'), closeTo(0, 0.01));
          expect(
            _top(tester, 'B'),
            closeTo(top, 0.01),
            reason: '$verticalAlign mjml=$mjml',
          );
          expect(
            tester.getTopLeft(find.text('B', findRichText: true)).dx,
            closeTo(300, 0.01),
          );
        }
      }
      // Mixed alignments in one row.
      await _pump(
        tester,
        '<div style="font-size:0">'
        '<div style="display:inline-block;width:30%;font-size:14px">'
        '<div style="height:100px">A</div></div>'
        '<div style="display:inline-block;width:30%;vertical-align:middle;'
        'font-size:14px"><div style="height:40px">B</div></div>'
        '<div style="display:inline-block;width:30%;vertical-align:bottom;'
        'font-size:14px"><div style="height:20px">C</div></div></div>',
      );
      expect(_top(tester, 'B'), closeTo(30, 0.01));
      expect(_top(tester, 'C'), closeTo(80, 0.01));
    });

    testWidgets('a hybrid column keeps its min-width in a narrower line', (
      tester,
    ) async {
      // Chrome: in a 150px container both columns are 200px wide (they
      // overflow it), one per line.
      await _pump(
        tester,
        '<div style="width:150px">'
        '<div style="display:inline-block;width:100%;min-width:200px;'
        'max-width:300px">Alpha</div>'
        '<div style="display:inline-block;width:100%;min-width:200px;'
        'max-width:300px">Bravo</div></div>',
      );
      final (alpha, _) = _glyph(tester, 'Alpha');
      final (bravo, _) = _glyph(tester, 'Bravo');
      expect(alpha.size.width, 200);
      expect(bravo.size.width, 200);
      expect(bravo.localToGlobal(Offset.zero), const Offset(0, 14));
    });

    testWidgets('width:min(100%, 300px) behaves like the hybrid column', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="font-size:0">'
        '<div style="display:inline-block;width:min(100%, 150px);'
        'font-size:14px">A</div>'
        '<div style="display:inline-block;width:min(100%, 150px);'
        'font-size:14px">B</div></div>',
      );
      final (a, _) = _glyph(tester, 'A');
      final (b, _) = _glyph(tester, 'B');
      expect(a.size.width, 150);
      expect(b.localToGlobal(Offset.zero).dx, closeTo(150, 0.01));
    });
  });

  group('baseline shifts', () {
    testWidgets('<sup> and <sub> shift the baseline like Chrome', (
      tester,
    ) async {
      // Chrome: super raises by a third of the parent's 14px plus 1px
      // (5.67px), sub lowers by a fifth plus 1px (3.8px).
      await _pump(tester, '<p>x<sup>2</sup>y<sub>3</sub></p>');
      final base = _baseline(tester, 'x', 14);
      final small = 14 / 1.2;
      expect(_baseline(tester, '2', small), closeTo(base - 14 / 3 - 1, 0.01));
      expect(_baseline(tester, '3', small), closeTo(base + 14 / 5 + 1, 0.01));
    });

    testWidgets('the shift makes room in the line', (tester) async {
      // Chrome: a superscript raises the line box; it is not only drawn
      // higher.
      await _pump(tester, '<p>x2</p>');
      final plain = _glyph(tester, 'x').$1.size.height;
      await _pump(tester, '<p>x<sup>2</sup></p>');
      expect(_glyph(tester, 'x').$1.size.height, greaterThan(plain));
    });

    testWidgets('a line-height:0 reset keeps the line as tall as without '
        'the superscript', (tester) async {
      // Chrome: the sup's zero-height inline box adds nothing to the line,
      // and its glyphs are still raised by the super shift.
      await _pump(tester, '<p style="margin:0">x2</p>');
      final plain = _glyph(tester, 'x').$1.size.height;
      await _pump(
        tester,
        '<p style="margin:0">x<sup style="line-height:0">2</sup></p>',
      );
      expect(_glyph(tester, 'x').$1.size.height, closeTo(plain, 0.01));
      expect(
        _baseline(tester, '2', 14 / 1.2),
        closeTo(_baseline(tester, 'x', 14) - 14 / 3 - 1, 0.6),
      );
    });

    testWidgets('an author vertical-align:baseline keeps sup in the line', (
      tester,
    ) async {
      await _pump(
        tester,
        '<style>sup{vertical-align:baseline}</style><p>x<sup>2</sup></p>',
      );
      final (paragraph, _) = _glyph(tester, 'x');
      // Plain text of the same paragraph, on its baseline.
      expect(paragraph.text.toPlainText(), 'x2');
      expect(
        _baseline(tester, '2', 14 / 1.2),
        closeTo(_baseline(tester, 'x', 14), 0.01),
      );
    });

    testWidgets('spans: super, sub, lengths and percentages', (tester) async {
      await _pump(
        tester,
        '<p>x<span style="vertical-align:super">a</span>'
        '<span style="vertical-align:sub">b</span>'
        '<span style="vertical-align:4px">c</span>'
        '<span style="vertical-align:-50%;line-height:20px">d</span></p>',
      );
      final base = _baseline(tester, 'x', 14);
      expect(_baseline(tester, 'a', 14), closeTo(base - 14 / 3 - 1, 0.01));
      expect(_baseline(tester, 'b', 14), closeTo(base + 14 / 5 + 1, 0.01));
      expect(_baseline(tester, 'c', 14), closeTo(base - 4, 0.01));
      // 50% of the span's 20px line height, lowered.
      expect(_baseline(tester, 'd', 14), closeTo(base + 10, 0.01));
    });

    testWidgets('spans: text-top, text-bottom and middle', (tester) async {
      // Chrome: a 7px span with text-top starts at the top of the 14px
      // parent text ("x"), with text-bottom ends at its bottom, beside a
      // 28px "Y" that makes the line taller; a 28px middle-aligned "M"
      // sits lower than on the baseline (its middle on the middle of the
      // parent text). They stayed on the baseline.
      Future<void> pump(String verticalAlign, String size, String text) =>
          _pump(
            tester,
            '<p style="margin:0">x<span style="vertical-align:$verticalAlign;'
            'font-size:$size">$text</span><span style="font-size:28px">Y'
            '</span></p>',
          );
      double bottom(String char) {
        final (paragraph, box) = _glyph(tester, char);
        return paragraph.localToGlobal(Offset(box.left, box.bottom)).dy;
      }

      await pump('text-top', '7px', 'Lab');
      expect(_top(tester, 'L'), closeTo(_top(tester, 'x'), 0.5));
      await pump('text-bottom', '7px', 'Lab');
      expect(bottom('L'), closeTo(bottom('x'), 0.5));
      await pump('baseline', '7px', 'Lab');
      expect(_top(tester, 'L') - _top(tester, 'x'), greaterThan(4));
      await pump('middle', '28px', 'M');
      final middle = _baseline(tester, 'M', 28) - _baseline(tester, 'x', 14);
      expect(middle, greaterThan(2));
      expect(middle, lessThan(5));
      // A middle-aligned span of the parent's font is not moved: it stays
      // text of the paragraph.
      await _pump(
        tester,
        '<p style="margin:0">x<span style="vertical-align:middle">M</span>'
        '</p>',
      );
      final (paragraph, _) = _glyph(tester, 'x');
      expect(paragraph.text.toPlainText(), 'xM');
      // The span's own inline box is aligned, not what it holds: a 20px
      // image in a font-size:0 middle-aligned span sits on the span's
      // baseline, raised to the middle of the parent text (3.5px above
      // its baseline), as in Chrome; it is not centred there.
      await _pump(
        tester,
        '<p style="margin:0">x<span style="vertical-align:middle;'
        'font-size:0"><img width="20" height="20"></span></p>',
      );
      // The span's box, as tall as the image, is the line's second
      // placeholder after "x".
      final (outer, _) = _glyph(tester, 'x');
      final span = outer
          .getBoxesForSelection(
            const TextSelection(baseOffset: 1, extentOffset: 2),
          )
          .single;
      expect(span.bottom - span.top, closeTo(20, 0.01));
      final imageBottom = outer.localToGlobal(Offset(0, span.bottom)).dy;
      expect(imageBottom, closeTo(_baseline(tester, 'x', 14) - 3.5, 0.6));
    });

    testWidgets('inline images: lengths, percentages, sub and super', (
      tester,
    ) async {
      // Chrome: the image's bottom edge is its baseline, moved by the
      // shift; a lowered image makes the line taller below the baseline.
      Future<Rect> image(String verticalAlign) async {
        await _pump(
          tester,
          '<p style="margin:0">x<img width="10" height="10" '
          'style="vertical-align:$verticalAlign"></p>',
        );
        final box = tester
            .renderObjectList<RenderBox>(find.byType(CssInlineBlockBaseline))
            .single;
        final top = box.localToGlobal(Offset.zero);
        final (paragraph, _) = _glyph(tester, 'x');
        final origin = paragraph.localToGlobal(Offset.zero);
        return (top - origin) & box.size;
      }

      var box = await image('-4px');
      var base = _baseline(tester, 'x', 14);
      final (paragraph, _) = _glyph(tester, 'x');
      final top = paragraph.localToGlobal(Offset.zero).dy;
      expect(top + box.bottom, closeTo(base + 4, 0.01));
      expect(paragraph.size.height, closeTo(base - top + 4, 0.01));
      box = await image('sub');
      base = _baseline(tester, 'x', 14);
      expect(top + box.bottom, closeTo(base + 14 / 5 + 1, 0.01));
      box = await image('super');
      base = _baseline(tester, 'x', 14);
      expect(top + box.bottom, closeTo(base - 14 / 3 - 1, 0.01));
      // 50% of the 14px font's 1.2 line height.
      box = await image('50%');
      base = _baseline(tester, 'x', 14);
      expect(top + box.bottom, closeTo(base - 8.4, 0.01));
    });

    testWidgets('a top-aligned inline image hangs from the line top', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p style="margin:0">x<span style="display:inline-block;height:50px;'
        'width:10px"></span><img width="10" height="10" '
        'style="vertical-align:top"></p>',
      );
      final image = tester
          .renderObjectList<RenderBox>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is CssInlineBlockBaseline &&
                  widget.lineAlign == CssLineAlign.top,
            ),
          )
          .single;
      final (paragraph, _) = _glyph(tester, 'x');
      expect(image.size, const Size(10, 10));
      expect(
        image.localToGlobal(Offset.zero).dy -
            paragraph.localToGlobal(Offset.zero).dy,
        closeTo(0, 0.6),
      );
    });

    testWidgets('a superscript price keeps its digits on one line', (
      tester,
    ) async {
      // The "superscript cents" pattern.
      await _pump(
        tester,
        '<p style="font-size:28px">\$19<span style="font-size:14px;'
        'vertical-align:super">99</span></p>',
      );
      expect(_baseline(tester, '9', 14), lessThan(_baseline(tester, '\$', 28)));
    });
  });

  group('dry layout', () {
    testWidgets('inline-blocks and inline-flex boxes pass the intrinsic size '
        'checks', (tester) async {
      // Their dry baselines are those of their line boxes, of both kinds:
      // a float in the box or padding below its last line used to put the
      // dry baseline below the real one.
      for (final html in [
        '<div style="display:inline-block;width:300px"><div style="float:'
            'left;width:100px;height:60px"></div>Alpha</div><div>Bravo</div>',
        '<p style="margin:0">Hi <span style="display:inline-flex;'
            'align-items:center;padding:0 10px;height:40px">Btn</span> End</p>',
        '<p style="margin:0">Hi <span style="display:inline-flex;'
            'flex-direction:column"><span>Aa</span><span>Bb</span></span> '
            'End</p>',
        '<p style="margin:0">Hi <span style="display:inline-flex;width:40px;'
            'height:40px"></span> End</p>',
        '<p style="margin:0">Hi <sup style="display:inline-flex">Aa</sup> '
            'End</p>',
      ]) {
        debugCheckIntrinsicSizes = true;
        try {
          await _pump(tester, html);
        } finally {
          debugCheckIntrinsicSizes = false;
        }
        expect(tester.takeException(), isNull, reason: html);
      }
    });

    testWidgets('paragraphs with top and bottom boxes pass the intrinsic '
        'size checks', (tester) async {
      // The line box is measured with the top and bottom boxes taking no
      // height; their dry layout follows, and the paragraph's dry layout
      // is its real one (a top-aligned icon chip: real 19px, dry 32px).
      for (final html in [
        '<table><tr><td style="padding:6px 8px;border:1px solid #ccc">'
            '<img width="18" height="18" style="vertical-align:top"> Label'
            '</td></tr></table>',
        '<p>x<span style="display:inline-block;height:50px;width:10px">'
            '</span><span style="display:inline-block;vertical-align:top;'
            'height:20px;width:10px"></span></p>',
        '<p>Text <img width="18" height="30" style="vertical-align:bottom">'
            ' more</p>',
        '<p>Text <span style="vertical-align:bottom">low</span> more<span '
            'style="display:inline-block;height:40px;width:5px"></span></p>',
      ]) {
        debugCheckIntrinsicSizes = true;
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 400,
                  child: HtmlEmailView(
                    html: html,
                    config: const HtmlRenderConfig(defaultLineHeight: 1.35),
                  ),
                ),
              ),
            ),
          );
        } finally {
          debugCheckIntrinsicSizes = false;
        }
        expect(tester.takeException(), isNull, reason: html);
        final box = tester.renderObject<RenderBox>(
          find.byType(CssLineRelativeBoxes),
        );
        RenderObject.debugCheckingIntrinsics = true;
        try {
          expect(box.getDryLayout(box.constraints), box.size, reason: html);
          expect(
            box.getMinIntrinsicHeight(box.size.width),
            closeTo(box.size.height, 0.01),
            reason: html,
          );
        } finally {
          RenderObject.debugCheckingIntrinsics = false;
        }
      }
    });
  });

  group('top and bottom boxes beside a float', () {
    testWidgets('the paragraph starts beside a float shorter than its first '
        'line', (tester) async {
      // 27fb902 and Chrome: "Alpha" starts beside the 30px float, as with a
      // middle-aligned icon, whatever the float's height (the paragraph was
      // pushed below a 5 or 20px float).
      for (final height in [5, 20, 40, 60]) {
        for (final align in ['top', 'middle']) {
          await _pump(
            tester,
            '<img align="left" width="30" height="$height"><p style="margin:0">'
            'Alpha <img width="20" height="40"> Bravo <img width="18" '
            'height="18" style="vertical-align:$align"> Charlie Delta Echo '
            'Foxtrot Golf Hotel India Juliet</p>',
          );
          final reason = '$height $align';
          final (paragraph, box) = _glyph(tester, 'A');
          final alpha = paragraph.localToGlobal(Offset(box.left, box.top));
          expect(alpha.dx, closeTo(30, 0.5), reason: reason);
          expect(alpha.dy, closeTo(30, 0.5), reason: reason);
        }
      }
      await _pump(
        tester,
        '<div style="float:left;width:30px;height:5px"></div><p '
        'style="margin:0">x<span style="display:inline-block;height:50px;'
        'width:10px"></span><span style="display:inline-block;'
        'vertical-align:top;height:20px;width:10px"></span></p>',
      );
      final (paragraph, box) = _glyph(tester, 'x');
      expect(
        paragraph.localToGlobal(Offset(box.left, box.top)).dx,
        closeTo(30, 0.5),
      );
    });
  });
}

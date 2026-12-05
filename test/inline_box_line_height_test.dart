import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// A line holding an inline box (an image, an inline-block) keeps the CSS
// half-leading of its strut: the leading of the line height is split
// evenly above and below the text, so below an image on the baseline
// there is the strut's descent plus half the leading (the gap under an
// inline image). The text engine spread the leading in proportion to the
// font's ascent and descent instead, which left 1.2px less below a 20px
// image at line-height 1.35 and 4px less at 30px.
//
// The test font has an ascent of 0.75em and a descent of 0.25em; the
// expected values follow CSS for those metrics. Chrome's values with Ahem
// (0.8em and 0.2em, rounded to whole px) are in the comments.

/// A 20 x 20 grey PNG.
const _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABQAAAAUCAAAAACo4kLRAAAAEUlE'
    'QVR4nGNowAIYRgUHkyAAG0DIAW4ajBwAAAAASUVORK5CYII=';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double? defaultLineHeight,
}) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 390,
            child: HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(defaultLineHeight: defaultLineHeight),
            ),
          ),
        ),
      ),
    );
    // Data URIs decode asynchronously.
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

double _imageTop(WidgetTester tester) => tester
    .renderObject<RenderImage>(find.byType(RawImage).first)
    .localToGlobal(Offset.zero)
    .dy;

void main() {
  group('a line holding an inline image', () {
    testWidgets('alone, at line-height 1.35', (tester) async {
      // CSS: 20 + 3.5 + 2.45 = 25.95 (Chrome, Ahem: 25.9). It was 25.
      await _pump(
        tester,
        '<div><img src="$_png"></div>',
        defaultLineHeight: 1.35,
      );
      expect(_height(tester), closeTo(25.95, 0.1));
      expect(_imageTop(tester), closeTo(0, 0.1));
    });

    testWidgets('beside text, at line-height 1.35', (tester) async {
      // The same line: the image is taller than the strut's ascent.
      await _pump(
        tester,
        '<div>x<img src="$_png"></div>',
        defaultLineHeight: 1.35,
      );
      expect(_height(tester), closeTo(25.95, 0.1));
    });

    testWidgets('at line-height 30px', (tester) async {
      // CSS: the strut's descent is 3.5 + 8 = 11.5px below the baseline:
      // 20 + 11.5 = 31.5, and 40 + 11.5 = 51.5 for a 40px image (Chrome,
      // Ahem: 31 and 51). They were 30 and 48.
      await _pump(
        tester,
        '<div style="line-height:30px"><img src="$_png"></div>',
      );
      expect(_height(tester), closeTo(31.5, 0.6));
      await _pump(
        tester,
        '<div style="line-height:30px">x<img src="$_png" width="40" '
        'height="40"></div>',
      );
      expect(_height(tester), closeTo(51.5, 0.6));
    });

    testWidgets('smaller than the text keeps the line height', (tester) async {
      // Chrome: 18.9 (the strut), the 10px image 3px below the line top.
      await _pump(
        tester,
        '<div>x<img src="$_png" width="10" height="10"></div>',
        defaultLineHeight: 1.35,
      );
      expect(_height(tester), closeTo(18.9, 0.2));
    });

    testWidgets('in a font-size:0 block is as tall as the image', (
      tester,
    ) async {
      // Chrome: 20 (no strut).
      await _pump(
        tester,
        '<div style="font-size:0;line-height:0"><img src="$_png"></div>',
      );
      expect(_height(tester), closeTo(20, 0.1));
    });
  });

  testWidgets('text glued after an inline box may wrap below it', (
    tester,
  ) async {
    // Chrome breaks between an image (or inline-block) and a word glued to
    // it: 'bbbbb' starts the second 24px line, not a third. The first line
    // is the 20px box over the strut's 8.5px below the baseline (CSS:
    // 28.5 + 24; Chrome with Ahem: 27.8 + 24).
    for (final box in [
      '<img src="$_png" width="60" height="20">',
      '<span style="display:inline-block;width:60px;height:20px"></span>',
    ]) {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 100,
                child: HtmlEmailView(
                  html: '<div style="line-height:24px">${box}bbbbb</div>',
                ),
              ),
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(_height(tester), closeTo(52.5, 0.6), reason: box);
    }
  });

  testWidgets('a row of image cells keeps the gap under the images', (
    tester,
  ) async {
    // Each row: an inline 20px image beside a link, at line-height 1.35:
    // the image line is 25.95px tall plus 1px cell padding above and
    // below (Chrome, Ahem: rows 25.9 + 2 apart with no border spacing).
    String row(int i) =>
        '<tr><td><img src="$_png"></td><td><a href="https://example.com/$i">'
        'Link $i</a></td></tr>';
    await _pump(
      tester,
      '<table style="width:100%"><tbody>${[0, 1, 2, 3].map(row).join()}'
      '</tbody></table>',
      defaultLineHeight: 1.35,
    );
    final tops = [
      for (final image in tester.renderObjectList<RenderImage>(
        find.byType(RawImage),
      ))
        image.localToGlobal(Offset.zero).dy,
    ];
    expect(tops, hasLength(4));
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i] - tops[i - 1], closeTo(27.95, 0.2));
    }
  });
}

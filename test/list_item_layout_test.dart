// The box of a list item (`display: list-item`) and its outside marker,
// against Chrome: where the marker sits (on the first line's baseline,
// outside the content, at the inline start), the content filling the
// item's width, right-to-left items, which `display` values make an item,
// and the line an empty item keeps for its marker.
//
// Every line of text is 20px tall (`font: 16px/20px`) in a 400px view. The
// test font draws every glyph one em wide with an ascent of 0.75em (12px);
// Chrome's numbers for vertical geometry do not depend on the font. A
// bullet is drawn as Chrome draws it, from the font's ascent a (12px):
// (a*2/3 + 1)/2 = 4px square, 3*(a - a*2/3)/2 = 6px below the top of the
// ascent, starting a*2/3 + 5.5 = 13.5px before the content.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/list_counter_styles.dart';
import 'package:flutter_native_html/src/rendering/layout/list_item.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<div style="font-size:16px;line-height:20px">$html</div>',
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

RenderParagraph _paragraph(WidgetTester tester, String text) => tester
    .renderObjectList<RenderParagraph>(
      find.textContaining(text, findRichText: true),
    )
    .last;

Rect _rect(WidgetTester tester, String text) {
  final paragraph = _paragraph(tester, text);
  return paragraph.localToGlobal(Offset.zero) & paragraph.size;
}

/// The rectangle of the glyphs of [text] in its paragraph.
Rect _glyphs(WidgetTester tester, String text) {
  final paragraph = _paragraph(tester, text);
  final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final start = plain.indexOf(text);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + text.length),
  );
  final origin = paragraph.localToGlobal(Offset.zero);
  return boxes
      .map((box) => box.toRect().shift(origin))
      .reduce((a, b) => a.expandToInclude(b));
}

/// The y of the first baseline of the paragraph holding [text].
double _baseline(WidgetTester tester, String text) {
  final paragraph = _paragraph(tester, text);
  // Outside layout, a laid-out box answers baseline queries only while
  // intrinsics are being checked.
  RenderObject.debugCheckingIntrinsics = true;
  try {
    return paragraph.localToGlobal(Offset.zero).dy +
        paragraph.getDistanceToBaseline(TextBaseline.alphabetic)!;
  } finally {
    RenderObject.debugCheckingIntrinsics = false;
  }
}

List<RenderCssListMarkerSymbol> _bullets(WidgetTester tester) => tester
    .renderObjectList<RenderCssListMarkerSymbol>(
      find.byType(CssListMarkerSymbol),
    )
    .toList();

/// The drawn shape of the [index]th bullet.
Rect _bullet(WidgetTester tester, [int index = 0]) {
  final bullet = _bullets(tester)[index];
  return bullet.shapeRect.shift(bullet.localToGlobal(Offset.zero));
}

/// The y of the baseline of the [index]th bullet.
double _bulletBaseline(WidgetTester tester, [int index = 0]) {
  final bullet = _bullets(tester)[index];
  return bullet.localToGlobal(Offset.zero).dy + bullet.ascent;
}

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

Future<void> _settleImages(WidgetTester tester) async {
  final cache = PaintingBinding.instance.imageCache;
  for (var i = 0; i < 200 && cache.pendingImageCount > 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pump();
}

void main() {
  late String tallImage; // 10x50
  setUpAll(() async {
    tallImage = await _pngDataUri(10, 50);
  });

  group('the outside marker', () {
    testWidgets('a bullet hangs before the content, on its first line', (
      tester,
    ) async {
      await _pump(tester, '<ul style="margin:0"><li>Alpha</li></ul>');
      // Chrome: the text starts at the 40px indent; the bullet ends left
      // of it, sized and placed from the font's ascent (see the header):
      // x 26.5 to 30.5, y 8 to 12 on the 14px baseline.
      expect(_rect(tester, 'Alpha').left, 40);
      expect(_bullet(tester), const Rect.fromLTRB(26.5, 8, 30.5, 12));
      expect(_bulletBaseline(tester), _baseline(tester, 'Alpha'));
    });

    testWidgets('a number ends where the content starts', (tester) async {
      await _pump(tester, '<ol style="margin:0"><li>Alpha</li></ol>');
      // Chrome: the marker text "1. " (its suffix included) ends at the
      // content edge: 3 glyphs of 16px from x -8 to 40.
      final marker = _rect(tester, '1. ');
      expect(marker.right, 40);
      expect(marker.width, 48);
      expect(_baseline(tester, '1. '), _baseline(tester, 'Alpha'));
    });

    testWidgets('the marker sits on the baseline of a taller first line', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li><p style="margin:0;font-size:32px;'
        'line-height:40px">Alpha</p></li></ul>',
      );
      // Chrome aligns the marker with the first line box's baseline, not
      // with the top of the item: 4px of half-leading plus a 24px ascent.
      expect(_baseline(tester, 'Alpha'), 28);
      expect(_bulletBaseline(tester), 28);
    });

    testWidgets('an item starting with a paragraph keeps one gap per item', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li><p>Alpha</p></li><li><p>Bravo</p></li>'
        '</ul>',
      );
      // Chrome: the paragraphs' margins collapse with the items', so the
      // items are 16px apart, and each bullet is on its paragraph's line
      // (not one paragraph margin above it).
      expect(_rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom, 16);
      expect(_bulletBaseline(tester), _baseline(tester, 'Alpha'));
      expect(_bulletBaseline(tester, 1), _baseline(tester, 'Bravo'));
    });

    testWidgets('the marker follows the text into a padded nested block', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ol style="margin:0"><li><div style="padding:10px;'
        'border:2px solid #000">Alpha</div></li></ol>',
      );
      // Chrome: the first line box is 12px down (border and padding), its
      // baseline at 26; the number sits on it.
      expect(_baseline(tester, 'Alpha'), 26);
      expect(_baseline(tester, '1. '), 26);
    });

    testWidgets('the marker sits on the baseline of a line with an image', (
      tester,
    ) async {
      final png = tallImage;
      await _pump(
        tester,
        '<ul style="margin:0"><li><img src="$png" width="10" height="50">'
        'Alpha</li></ul>',
      );
      await _settleImages(tester);
      // Chrome: the image stands on the line's baseline, which moves down
      // to its bottom; the bullet is on that baseline, beside the text.
      final baseline = _baseline(tester, 'Alpha');
      expect(baseline, greaterThan(40));
      expect(_bulletBaseline(tester), closeTo(baseline, 0.01));
    });

    testWidgets('the marker sits on the baseline of a table first cell', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li><table cellpadding="6" cellspacing="0">'
        '<tr><td>Alpha</td></tr></table></li></ul>',
      );
      // Chrome: a table's first baseline is its first row's, inside the
      // cell padding: 6 + 14.
      expect(_baseline(tester, 'Alpha'), 20);
      expect(_bulletBaseline(tester), 20);
    });

    testWidgets('an item without a line box puts the marker on top', (
      tester,
    ) async {
      final png = tallImage;
      await _pump(
        tester,
        '<div>Before</div><ul style="margin:0"><li><img src="$png" '
        'style="display:block" width="10" height="50"></li></ul>'
        '<div>After</div>',
      );
      await _settleImages(tester);
      // Chrome: a block image has no baseline; the marker takes a line at
      // the item's top (baseline 20 + 14) and the item is the image's 50px.
      expect(_bulletBaseline(tester), 34);
      expect(_rect(tester, 'After').top, 70);
    });
  });

  group('the content fills the item', () {
    testWidgets('text-align centres and right-aligns an item\'s text', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="text-align:center">Mid</li>'
        '<li style="text-align:right">End</li></ul>'
        '<div style="text-align:right"><ol style="margin:0"><li>Far</li>'
        '</ol></div>',
      );
      // Chrome: the content box runs from 40 to 400; "Mid" (48px) is
      // centred at 220, "End" and the inherited right alignment end at 400.
      expect(_glyphs(tester, 'Mid').left, 196);
      expect(_glyphs(tester, 'End').right, 400);
      expect(_glyphs(tester, 'Far').right, 400);
      // The marker stays at the content's start edge.
      expect(_bullet(tester).right, 30.5);
      expect(_rect(tester, '1. ').right, 40);
    });

    testWidgets('justified text spreads over the item\'s width', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="text-align:justify">aaaa bbbb '
        'cccc dddd eeee ffff</li></ul>',
      );
      // Chrome: the first line (19 glyphs) is justified to the 360px
      // content box, so its last glyph ends at 400.
      expect(_glyphs(tester, 'dddd').right, 400);
    });

    testWidgets('a block background inside an item spans its width', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li><div style="background:#ff0000">x</div>'
        '</li></ul>',
      );
      final box = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).color ==
                    const Color(0xffff0000),
          )
          .single;
      // Chrome: the div is a block of the item's 360px content box.
      final rect = tester.getRect(find.byWidget(box));
      expect(rect.left, 40);
      expect(rect.width, 360);
    });
  });

  group('right-to-left items', () {
    testWidgets('mirror the indent and the marker', (tester) async {
      await _pump(
        tester,
        '<ul dir="rtl" style="margin:0"><li>Item</li></ul>'
        '<ol dir="rtl" style="margin:0"><li>Next</li></ol>',
      );
      // Chrome: padding-inline-start is on the right, so the content ends
      // at 360; the bullet starts 13.5px right of it and the number "1. "
      // starts at the content's edge.
      expect(_glyphs(tester, 'Item').right, 360);
      expect(_bullet(tester), const Rect.fromLTRB(369.5, 8, 373.5, 12));
      expect(_rect(tester, '1. ').left, 360);
      expect(_glyphs(tester, 'Next').right, 360);
    });

    testWidgets('an item inherits the direction of its container', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div dir="rtl"><ul style="margin:0"><li>Item</li></ul></div>',
      );
      expect(_glyphs(tester, 'Item').right, 360);
      expect(_bullet(tester).left, 369.5);
    });
  });

  group('only display:list-item makes a marker', () {
    testWidgets('inline items share a line, without markers', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0;padding:0"><li style="display:inline">One</li>'
        ' <li style="display:inline">Two</li></ul>',
      );
      // Chrome: "One Two" on one line, a space apart.
      final one = _glyphs(tester, 'One');
      final two = _glyphs(tester, 'Two');
      expect(two.top, one.top);
      expect(two.left, one.right + 16);
      expect(_bullets(tester), isEmpty);
    });

    testWidgets('inline-block, block and flex items have no marker', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="display:inline-block">A</li>'
        '<li style="display:block">B</li>'
        '<li style="display:flex"><span>C</span><span>D</span></li></ul>',
      );
      expect(_bullets(tester), isEmpty);
      // The flex item's children sit in a row.
      expect(_glyphs(tester, 'D').left, _glyphs(tester, 'C').right);
    });

    testWidgets('any element of display:list-item gets a marker', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="display:list-item;margin-left:40px">Item</div>'
        '<p style="display:list-item;float:left;margin:0 0 0 140px">Float'
        '</p>',
      );
      // Chrome: a disc before the text, like an <li>, also on a float.
      expect(_bullets(tester), hasLength(2));
      expect(_bullet(tester).left, 26.5);
      expect(_bullet(tester, 1).left, 126.5);
    });

    testWidgets('a floated item is a float with its marker', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="float:left;width:100px">A</li>'
        '<li style="float:left">B</li></ul>'
        '<ol style="margin:0;clear:both"><li style="float:left;width:100px">'
        'C</li><li style="float:left">D</li></ol>',
      );
      // Chrome 156: the items sit side by side, each with its marker
      // hanging before it (over the float before it): B at 140 with its
      // disc 13.5px before it, D's "2. " ending at D.
      expect(_glyphs(tester, 'B').left, 140);
      expect(_glyphs(tester, 'B').top, _glyphs(tester, 'A').top);
      expect(_bullet(tester, 1).left, 126.5);
      expect(_rect(tester, '2. ').right, _glyphs(tester, 'D').left);
    });

    testWidgets('a hidden item takes no space', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li>Alpha</li><li style="display:none">x</li>'
        '<li>Bravo</li></ul>',
      );
      expect(_rect(tester, 'Bravo').top, 20);
      expect(_bullets(tester), hasLength(2));
    });
  });

  group('empty items', () {
    // Chrome 156: where "Bravo" starts after an empty item between it and
    // "Alpha" (20px lines).
    for (final (item, chrome) in [
      ('<li></li>', 40.0),
      ('<li><div></div></li>', 40.0),
      ('<li><p style="margin:0"></p></li>', 40.0),
      ('<li style="font-size:0"></li>', 40.0),
      ('<li><div style="height:5px"></div></li>', 40.0),
      // The margin of empty content is drawn above and below the line.
      ('<li><p></p></li>', 72.0),
      ('<li><div style="margin-top:16px"></div></li>', 72.0),
      ('<li style="margin:10px 0"></li>', 60.0),
      // Beside blocks, the marker's line extends the item's border box,
      // padding and borders included; the margin of an empty block still
      // leaves through an edge without padding.
      ('<li style="padding-top:4px"><p></p></li>', 56.0),
      ('<li style="padding-bottom:4px"><p></p></li>', 56.0),
      ('<li style="border-top:4px solid"><p></p></li>', 56.0),
      ('<li style="padding:4px 0"><p></p></li>', 44.0),
      ('<li style="padding-top:24px"><p></p></li>', 60.0),
      ('<li style="padding-top:4px"><p style="margin:0"></p></li>', 40.0),
      ('<li style="padding:4px 0 6px"><div></div></li>', 40.0),
      (
        '<li style="padding-top:4px"><div style="height:10px"></div></li>',
        40.0,
      ),
      (
        '<li style="padding-top:4px"><div style="height:30px"></div></li>',
        54.0,
      ),
      // Without blocks, the line is the content's.
      ('<li style="padding-top:4px"></li>', 44.0),
      ('<li style="padding-top:4px"><span></span></li>', 44.0),
      // Not a list item, or no marker: nothing to keep a line for.
      ('<li style="display:block"></li>', 20.0),
      ('<li style="display:inline"></li>', 20.0),
      ('<li style="float:left"></li>', 20.0),
      ('<li style="list-style:none"></li>', 20.0),
      // The marker's line is as tall as the item's line-height, however
      // tall the marker is drawn.
      ('<li style="line-height:0"></li>', 20.0),
      ('<li style="line-height:4px"></li>', 24.0),
      ('<li style="line-height:0.25"></li>', 24.0),
      ('<li style="line-height:8px"></li>', 28.0),
      ('<li style="line-height:0"><span></span></li>', 20.0),
    ]) {
      testWidgets(item, (tester) async {
        await _pump(
          tester,
          '<ul style="margin:0"><li>Alpha</li>$item<li>Bravo</li></ul>',
        );
        expect(_rect(tester, 'Bravo').top, chrome);
      });
    }

    testWidgets('an empty list-item div keeps its marker line', (tester) async {
      await _pump(
        tester,
        '<div>Alpha</div><div style="display:list-item;margin-left:40px">'
        '</div><div>Bravo</div>',
      );
      // Chrome: Bravo at 40, and the disc on the empty line (baseline 34).
      expect(_rect(tester, 'Bravo').top, 40);
      expect(_bulletBaseline(tester), 34);
    });

    testWidgets('an empty block item collapses through between margins', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="margin-bottom:10px">Alpha</li>'
        '<li style="margin:15px 0;display:block"></li>'
        '<li style="margin-top:5px">Bravo</li></ul>',
      );
      // Chrome: 10, 15, 15 and 5 collapse into one 15px gap.
      expect(_rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom, 15);
    });
  });

  test('the bullet symbols match their Chrome characters', () {
    expect(const CssSymbolMarker(CssMarkerSymbol.disc).character, '•');
    expect(const CssSymbolMarker(CssMarkerSymbol.circle).character, '◦');
    expect(const CssSymbolMarker(CssMarkerSymbol.square).character, '▪');
  });

  group('the marker outside the border box', () {
    testWidgets('padding and a start border do not move the marker', (
      tester,
    ) async {
      // Chrome: the bullets and the "1." of padded or bordered items sit
      // left of the padding or border, where an unpadded item's are; in
      // right-to-left text right of it.
      await _pump(
        tester,
        '<ul style="margin:0"><li style="padding-left:50px">Alpha</li>'
        '<li style="border-left:30px solid red">Bravo</li></ul>'
        '<ol style="margin:0"><li style="padding-left:50px">Delta</li></ol>'
        '<ul dir="rtl" style="margin:0"><li style="padding-right:50px">Echo'
        '</li></ul>',
      );
      expect(_bullet(tester, 0), const Rect.fromLTRB(26.5, 8, 30.5, 12));
      expect(_bullet(tester, 1), const Rect.fromLTRB(26.5, 28, 30.5, 32));
      // "1. " ends at 40, where the content of an unpadded item starts.
      expect(_glyphs(tester, '1.').right, closeTo(40 - 16, 0.01));
      expect(_bullet(tester, 2).left, closeTo(369.5, 0.01));
      expect(_glyphs(tester, 'Alpha').left, 90);
    });
  });

  group('items beside floats', () {
    testWidgets('the text starts at the float and the marker before it', (
      tester,
    ) async {
      // Chrome: Text and Two at x=100, the bullet and "1." right before it.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:100px"></div>'
        '<ul style="margin:0"><li>Text</li></ul>'
        '<ol style="margin:0"><li>Two</li></ol>',
      );
      expect(_glyphs(tester, 'Text').topLeft, const Offset(100, 2));
      expect(_glyphs(tester, 'Two').topLeft, const Offset(100, 22));
      expect(_bullet(tester).right, closeTo(100 - 9.5, 0.01));
      expect(_glyphs(tester, '1.').left, closeTo(100 - 48, 0.01));
    });

    testWidgets('the lines below the float take the full width', (
      tester,
    ) async {
      // Chrome: Alpha@100,0, Echo@324,20, Foxtrot@100,40, height 60.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:60px"></div>'
        '<ul style="margin:0"><li>Alpha Bravo Charlie Delta Echo Foxtrot '
        'Golf Hotel</li></ul><p style="margin:0">India</p>',
      );
      expect(_glyphs(tester, 'Alpha').topLeft, const Offset(100, 2));
      expect(_glyphs(tester, 'Echo').topLeft, const Offset(324, 22));
      expect(_glyphs(tester, 'Foxtrot').topLeft, const Offset(100, 42));
      expect(_glyphs(tester, 'India').top, 62);
    });

    testWidgets('a narrow float leaves the item at its own inset', (
      tester,
    ) async {
      // Chrome: Alpha@40,0 beside a 20px float.
      await _pump(
        tester,
        '<div style="float:left;width:20px;height:60px"></div>'
        '<ul style="margin:0"><li>Alpha</li></ul>',
      );
      expect(_glyphs(tester, 'Alpha').left, 40);
      expect(_bullet(tester), const Rect.fromLTRB(26.5, 8, 30.5, 12));
    });

    testWidgets('a float inside an item overhangs it', (tester) async {
      // Chrome: the next item wraps beside the float, Next at (70,20); an
      // item holding only a float keeps its marker's line.
      await _pump(
        tester,
        '<ul style="margin:0"><li><div style="float:left;width:30px;'
        'height:60px"></div>Short</li><li>Next</li></ul>',
      );
      expect(_glyphs(tester, 'Next').topLeft, const Offset(70, 22));
      await _pump(
        tester,
        '<ul style="margin:0"><li>Alpha</li><li><div style="float:left;'
        'height:30px;width:10px"></div></li><li>Bravo</li></ul>',
      );
      expect(_glyphs(tester, 'Bravo').top, 42);
    });

    testWidgets('a floated item draws its inside marker', (tester) async {
      // Chrome: "• C" and "• D".
      await _pump(
        tester,
        '<ul style="margin:0;list-style-position:inside">'
        '<li style="float:left;width:100px">C</li>'
        '<li style="float:left">D</li></ul>',
      );
      expect(_bullets(tester), hasLength(2));
      expect(_bullet(tester, 0).right, lessThan(_glyphs(tester, 'C').left));
      expect(_bullet(tester, 1).right, lessThan(_glyphs(tester, 'D').left));
    });
  });
}

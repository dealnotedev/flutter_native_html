// `display` values beyond block and inline: inline-flex, contents, the
// legacy -webkit-box and -webkit-inline-box, flow-root, the table-caption
// and table-column values outside a table, and grid without tracks.
//
// The expected values in the comments were measured in Chrome, in a
// 400px-wide `display: flow-root` box with `font: 16px/20px Ahem` (every
// glyph 1em wide, like Flutter's test font). A rect is
// [left, top, width, height] relative to that box. Chrome reports the rect
// of an inline element's text as its 16px content area, 2px below the top
// of its 20px line; the paragraphs found here are the whole line.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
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
                config: HtmlRenderConfig(
                  enableTextSelection: false,
                  links: HtmlLinkCallbacks(onTap: (_) {}),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  expect(tester.takeException(), isNull);
}

Finder _text(String text) => find.text(text, findRichText: true);

/// Where an inline box whose baseline is its text's sits in a 20px line,
/// and the line's height: Chrome's values. (The line used to spread its
/// leading in proportion to the font's ascent and descent, which put such
/// a box 1px lower with the test font and made the line 1px taller; it
/// keeps the CSS half-leading now.)
const _lineTop = 0.0;
const _lineHeight = 20.0;

/// The rect of the paragraph showing exactly [text], relative to the view.
Rect _rect(WidgetTester tester, String text) {
  final origin = tester.getTopLeft(find.byType(HtmlEmailView));
  return tester.getRect(_text(text).first).shift(-origin);
}

Offset _at(WidgetTester tester, String text) => _rect(tester, text).topLeft;

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

/// The rect of the inline placeholder holding the paragraph with [text]
/// (an inline-flex box), relative to the view.
Rect _inlineBoxOf(WidgetTester tester, String text) {
  final origin = tester.getTopLeft(find.byType(HtmlEmailView));
  final flex = find.ancestor(
    of: _text(text),
    matching: find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == 'CssFlexBox',
    ),
  );
  return tester.getRect(flex.first).shift(-origin);
}

void main() {
  group('inline-flex', () {
    testWidgets('is an inline box sized to its items', (tester) async {
      // gap:4px, padding:0 6px, a 10px square centred beside "Next".
      // Chrome: the box [48,0,90,20], the square [54,5,10,10], Next
      // [68,0,64,20]; one 20px line.
      await _pump(
        tester,
        '<p style="margin:0">Go <span style="display:inline-flex;'
        'align-items:center;gap:4px;padding:0 6px"><span style="width:10px;'
        'height:10px;background:red"></span><span>Next</span></span> now</p>',
      );
      // The box's baseline is its first item's, the square's bottom edge
      // (it has no text), so the box is not affected by the font.
      final box = _inlineBoxOf(tester, 'Next');
      expect((box.left, box.width, box.height), (54, 78, 20));
      expect(box.top, 0);
      expect(_at(tester, 'Next').dx, 68);
      // The box's baseline is 15px below its top, below the strut's ascent
      // (Ahem: 13 + 2; the test font: 12 + 2), and the strut's descent is
      // below it (Ahem: 3 + 2; the test font: 4 + 2): 20px with Ahem as
      // in Chrome, 21px with the test font.
      expect(_height(tester), 21);
    });

    testWidgets('a column inline-flex box sits on the line by its first '
        'item', (tester) async {
      // Chrome: the box [48,0,48,40], One at 0, Two at 20; the line is 40px
      // tall and "Go" is on its first line (the box's baseline is One's),
      // the next paragraph at 40. An inline-block of two blocks sits on its
      // last line instead: "Go" 20px lower.
      await _pump(
        tester,
        '<p style="margin:0">Go <span style="display:inline-flex;'
        'flex-direction:column"><span>One</span><span>Two</span></span> now'
        '</p><p style="margin:0">Delta</p>'
        '<p style="margin:0">Go <span style="display:inline-block">'
        '<span style="display:block">Three</span>'
        '<span style="display:block">Four</span></span> now</p>',
      );
      expect(_at(tester, 'One'), const Offset(48, _lineTop));
      expect(_at(tester, 'Two'), const Offset(48, 20 + _lineTop));
      expect(_at(tester, 'Delta'), const Offset(0, 20 + _lineHeight));
      double goTop(int index) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.textContaining('Go ', findRichText: true).at(index),
        );
        return paragraph
            .getOffsetForCaret(const TextPosition(offset: 0), Rect.zero)
            .dy;
      }

      expect(goTop(0), closeTo(0, 2));
      expect(goTop(1), closeTo(20, 2));
    });

    testWidgets('with a width it aligns its items inside it', (tester) async {
      // width:200px; justify-content:flex-end. Chrome: Ab [168,0,32,20], the
      // next paragraph at 20.
      await _pump(
        tester,
        '<div style="display:inline-flex;width:200px;'
        'justify-content:flex-end"><span>Ab</span></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_rect(tester, 'Ab'), const Rect.fromLTWH(168, _lineTop, 32, 20));
      expect(_at(tester, 'Delta'), const Offset(0, _lineHeight));
    });

    testWidgets('a link with inline-flex lays out its items and stays a '
        'link', (tester) async {
      // gap:8px. Chrome: the link [48,0,82,20], Next [66,0,64,20].
      await _pump(
        tester,
        '<p style="margin:0">Go <a href="https://example.com/next" '
        'style="display:inline-flex;align-items:center;gap:8px">'
        '<span style="width:10px;height:10px;background:red"></span>'
        '<span>Next</span></a> now</p>',
      );
      // The link sits on the line by its baseline, like a span with
      // inline-flex; with centred items that is exactly Chrome's geometry
      // (it was middle-aligned, 1px lower).
      expect(_at(tester, 'Next'), const Offset(66, 0));
      // 20px in Chrome with Ahem, 21px with the test font (see 'is an
      // inline box sized to its items').
      expect(_height(tester), 21);
      final semantics = tester.getSemantics(_text('Next').first);
      expect(
        semantics.getSemanticsData().flagsCollection.isLink ||
            _isInLink(tester, 'Next'),
        isTrue,
      );
    });
  });

  group('display: contents', () {
    testWidgets('its children become flex items of its parent', (tester) async {
      // Chrome: a [0,0,50,20], b [50,0,60,20], c [110,0,70,20]; the
      // children inherit color from the contents element.
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:50px">A</div>'
        '<div style="display:contents;color:#ff0000">'
        '<div style="width:60px">B</div><div style="width:70px">C</div>'
        '</div></div>',
      );
      expect(_rect(tester, 'B'), const Rect.fromLTWH(50, 0, 60, 20));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(110, 0, 70, 20));
      final text = tester.widget<RichText>(_text('B').first);
      expect(text.text.style?.color ?? _firstColor(text.text), isNotNull);
      expect(_firstColor(text.text), const Color(0xffff0000));
    });

    testWidgets('its own box, margins and background are gone', (tester) async {
      // margin:20px; padding:10px; background:red on the contents element.
      // Chrome: Alpha [0,0,400,20], Bravo at 20.
      await _pump(
        tester,
        '<div style="display:contents;margin:20px;padding:10px;'
        'background:red"><p style="margin:0">Alpha</p></div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(0, 0, 400, 20));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              (widget.decoration as BoxDecoration?)?.color ==
                  const Color(0xffff0000),
        ),
        findsNothing,
      );
    });

    testWidgets('inside a line its content stays in the line', (tester) async {
      // padding:0 20px on the contents span is ignored. Chrome: "bold"
      // starts at 48, one 20px line.
      await _pump(
        tester,
        '<p style="margin:0">Go <span style="display:contents;'
        'padding:0 20px"><b>bold</b></span> now</p>',
      );
      expect(find.text('Go bold now', findRichText: true), findsOneWidget);
      expect(_height(tester), 20);
    });

    testWidgets('a replaced element with display:contents is not rendered', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p style="margin:0">A<img alt="Logo" width="40" height="40" '
        'style="display:contents">B</p>',
      );
      expect(find.byType(Image), findsNothing);
      expect(_height(tester), 20);
    });

    testWidgets('a list with display:contents promotes its items', (
      tester,
    ) async {
      // The list's margins and 40px padding go with its box; the items
      // keep their outside markers: One at [0,0], Two at [0,20].
      await _pump(
        tester,
        '<ul style="display:contents"><li>One</li><li>Two</li></ul>',
      );
      expect(_at(tester, 'One'), Offset.zero);
      expect(_at(tester, 'Two'), const Offset(0, 20));
      expect(find.byType(CssListMarkerSymbol), findsNWidgets(2));
    });

    testWidgets('a list item with display:contents has no marker', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0"><li style="display:contents">One</li></ul>',
      );
      expect(_at(tester, 'One'), const Offset(40, 0));
      expect(find.byType(CssListMarkerSymbol), findsNothing);
    });

    testWidgets('a table row with display:contents promotes its cells', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table style="display:block"><tbody style="display:block">'
        '<tr style="display:contents"><td style="display:block;padding:0">'
        'Cell</td></tr></tbody></table>',
      );
      expect(_at(tester, 'Cell'), Offset.zero);
    });
  });

  group('lists as flex containers', () {
    testWidgets('a flex list lays its items out as flex items', (tester) async {
      // The items sit side by side: A [0,0,50,20], B [50,0,16,20].
      await _pump(
        tester,
        '<ul style="display:flex;margin:0;padding:0;list-style:none">'
        '<li style="width:50px">A</li><li>B</li></ul>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 50, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(50, 0, 16, 20));
    });

    testWidgets('the items of a flex list keep their markers', (tester) async {
      // A flex item of display:list-item stays a list item.
      await _pump(
        tester,
        '<ul style="display:flex;margin:0"><li style="width:80px">A</li>'
        '<li style="width:80px">B</li></ul>',
      );
      expect(find.byType(CssListMarkerSymbol), findsNWidgets(2));
      expect(_at(tester, 'B').dx, 120);
    });

    testWidgets('a flex list item lays its children out as flex items', (
      tester,
    ) async {
      // Only display:list-item has a marker. A [40,0,50,20],
      // B [90,0,16,20].
      await _pump(
        tester,
        '<ul style="margin:0"><li style="display:flex">'
        '<span style="width:50px">A</span><span>B</span></li></ul>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(40, 0, 50, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(90, 0, 16, 20));
      expect(find.byType(CssListMarkerSymbol), findsNothing);
    });
  });

  group('flex containers in other layouts', () {
    testWidgets('a floated flex container of auto width', (tester) async {
      // Shrink-to-fit: as wide as its items side by side (110px), with
      // the text beside it.
      await _pump(
        tester,
        '<div style="float:left;display:flex"><div style="width:50px">A'
        '</div><div style="width:60px">B</div></div>'
        '<p style="margin:0">Text</p>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 50, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(50, 0, 60, 20));
      expect(_at(tester, 'Text').dx, 110);
    });

    testWidgets('a floated flex container of a fixed width', (tester) async {
      // The 200px float on the right packs its items at its end:
      // A [368,0,16,20], B [384,0,16,20].
      await _pump(
        tester,
        '<div style="float:right;width:200px;display:flex;'
        'justify-content:flex-end"><span>A</span><span>B</span></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(368, 0, 16, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(384, 0, 16, 20));
    });

    testWidgets('a clearing flex container starts below the floats', (
      tester,
    ) async {
      // clear:both moves the flex box below the 40px float; without it the
      // box would sit beside the float at x 100.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:40px"></div>'
        '<div style="display:flex;clear:both"><span>A</span></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 40, 16, 20));
    });

    testWidgets('a flex link keeps its vertical margins', (tester) async {
      // A block-level flex container: its 10px margins apply. Link at
      // 20 + 10, Below at 30 + 20 + 10.
      await _pump(
        tester,
        '<p style="margin:0">Above</p><a href="https://example.com" '
        'style="display:flex;margin:10px 0"><span>Link</span></a>'
        '<p style="margin:0">Below</p>',
      );
      expect(_at(tester, 'Link').dy, 30);
      expect(_at(tester, 'Below'), const Offset(0, 60));
    });
  });

  group('-webkit-box', () {
    testWidgets('-webkit-box-flex grows an item', (tester) async {
      // Chrome: a [0,0,300,20], b [300,0,100,20].
      await _pump(
        tester,
        '<div style="display:-webkit-box"><div style="-webkit-box-flex:1">A'
        '</div><div style="width:100px">B</div></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 300, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(300, 0, 100, 20));
    });

    testWidgets('items without -webkit-box-flex do not shrink', (tester) async {
      // Chrome: a [0,0,300,20], b [300,0,300,20] (overflowing).
      await _pump(
        tester,
        '<div style="display:-webkit-box"><div style="width:300px">A</div>'
        '<div style="width:300px">B</div></div>',
      );
      expect(_rect(tester, 'B'), const Rect.fromLTWH(300, 0, 300, 20));
    });

    testWidgets('orient, pack and align map to the flex properties', (
      tester,
    ) async {
      // vertical + align:center: Alpha [160,0,80,20], B [192,20,16,20].
      // pack:center + align:end in 60px: [175,40,50,20].
      await _pump(
        tester,
        '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-box-align:center"><div>Alpha</div><div>B</div></div>'
        '<div style="display:-webkit-box;-webkit-box-pack:center;'
        '-webkit-box-align:end;height:60px"><div style="width:50px">C</div>'
        '</div>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(160, 0, 80, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(192, 20, 16, 20));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(175, 80, 50, 20));
    });

    testWidgets('-webkit-inline-box and -webkit-flex', (tester) async {
      // Chrome: the inline box's spans Ab at 48 and Cd at 80 on one line
      // (inline content of a legacy box stays in one run of text);
      // display:-webkit-flex with -webkit-justify-content:center puts a
      // 50px item at 175.
      await _pump(
        tester,
        '<p style="margin:0">Go <span style="display:-webkit-inline-box">'
        '<span>Ab</span><span>Cd</span></span> now</p>'
        '<div style="display:-webkit-flex;-webkit-justify-content:center">'
        '<div style="width:50px">E</div></div>',
      );
      expect(_rect(tester, 'AbCd'), const Rect.fromLTWH(48, _lineTop, 64, 20));
      expect(_at(tester, 'E'), const Offset(175, _lineHeight));
    });

    testWidgets('-webkit-line-clamp shows the first lines', (tester) async {
      // Four lines of two words in 100px, clamped to two. Chrome: the box
      // [0,0,100,40], the next paragraph at 40.
      await _pump(
        tester,
        '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-line-clamp:2;overflow:hidden;width:100px">'
        'Aa Bb Cc Dd Ee Ff Gg Hh</div><p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Delta'), const Offset(0, 40));
      // The second line ends in an ellipsis, as in Chrome.
      final text = tester.widget<RichText>(
        find.textContaining('Aa Bb', findRichText: true).first,
      );
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
    });

    testWidgets('-webkit-line-clamp counts the lines of several blocks', (
      tester,
    ) async {
      // Two one-line paragraphs, then a third: clamped to two lines the
      // box ends below the second. Chrome: the next paragraph at 40.
      await _pump(
        tester,
        '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-line-clamp:2;overflow:hidden"><p style="margin:0">Alpha</p>'
        '<p style="margin:0">Bravo</p><p style="margin:0">Charlie</p></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Delta'), const Offset(0, 40));
    });

    testWidgets('the text of a block child ends in the ellipsis', (
      tester,
    ) async {
      // Chrome draws "…" at the end of the second line whether the text is
      // directly in the box or in a <p>, a <div> or a block link.
      for (final child in [
        '<p style="margin:0">Aa Bb Cc Dd Ee Ff Gg Hh</p>',
        '<div>Aa Bb Cc Dd Ee Ff Gg Hh</div>',
        '<a href="https://example.com" style="display:block">Aa Bb Cc Dd '
            'Ee Ff Gg Hh</a>',
      ]) {
        await _pump(
          tester,
          '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
          '-webkit-line-clamp:2;overflow:hidden;width:100px">$child</div>'
          '<p style="margin:0">Delta</p>',
        );
        expect(_at(tester, 'Delta'), const Offset(0, 40), reason: child);
        final text = tester.widget<RichText>(
          find.textContaining('Aa Bb', findRichText: true).first,
        );
        expect(text.maxLines, 2, reason: child);
        expect(text.overflow, TextOverflow.ellipsis, reason: child);
      }
    });

    testWidgets('inline children stay in one run of lines', (tester) async {
      // Unlike a flex container, a legacy box keeps its text and inline
      // elements together. Chrome: clamped to two lines in 160px, "Bold
      // text" / "more words…": the box [0,0,160,40], the next paragraph at
      // 40; horizontally, "Bold text more words" on one 20px line, its
      // 320px item not grown (no -webkit-box-flex).
      await _pump(
        tester,
        '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-line-clamp:2;overflow:hidden;width:160px"><b>Bold</b> text '
        '<i>more</i> words here and on</div><p style="margin:0">Delta</p>'
        '<div style="display:-webkit-box"><b>Bold</b> text <i>more</i> words'
        '</div><p style="margin:0">Echo</p>',
      );
      expect(
        find.text('Bold text more words here and on', findRichText: true),
        findsOneWidget,
      );
      expect(_at(tester, 'Delta'), const Offset(0, 40));
      expect(
        _rect(tester, 'Bold text more words'),
        const Rect.fromLTWH(0, 60, 320, 20),
      );
      expect(_at(tester, 'Echo'), const Offset(0, 80));
    });

    testWidgets('one clamped line does not widen a table to its text', (
      tester,
    ) async {
      // Chrome: min-content of a line-clamp:1 box is its longest word, so
      // the inner width=100% table stays 300px in the padded cell, and a
      // shrink-to-fit cell stays within the view; the line is clamped.
      const clamped =
          '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
          '-webkit-line-clamp:1;overflow:hidden">Clamped words that go on '
          'and on far past the width of the view</div>';
      await _pump(
        tester,
        '<table width="100%" cellspacing="0" cellpadding="0"><tr>'
        '<td style="padding:0 50px"><table width="100%" cellspacing="0" '
        'cellpadding="0"><tr><td>$clamped</td></tr></table></td></tr></table>'
        '<table cellspacing="0" cellpadding="0"><tr><td>$clamped</td></tr>'
        '</table>',
      );
      final rects = tester
          .renderObjectList<RenderParagraph>(
            find.textContaining('Clamped', findRichText: true),
          )
          .map((paragraph) => paragraph.size.width)
          .toList();
      expect(rects, hasLength(2));
      expect(rects.first, lessThanOrEqualTo(300));
      expect(rects.last, lessThanOrEqualTo(400));
      expect(_height(tester), 40);
    });

    testWidgets('a clamped link', (tester) async {
      // Chrome: one 20px line, the next paragraph at 20.
      await _pump(
        tester,
        '<a href="https://example.com/" style="display:-webkit-box;'
        '-webkit-box-orient:vertical;-webkit-line-clamp:1;overflow:hidden;'
        'width:100px">Linked text that clamps</a>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Delta'), const Offset(0, 20));
      final text = tester.widget<RichText>(
        find.textContaining('Linked', findRichText: true).first,
      );
      expect(text.maxLines, 1);
    });
  });

  group('other display values', () {
    testWidgets('table-column hides its content; table-caption is a '
        'shrink-to-fit box', (tester) async {
      // Chrome: the table-column text is not rendered; the caption
      // [0,0,80,20]; Bravo at 20.
      await _pump(
        tester,
        '<div style="display:table-column">Hidden</div>'
        '<div style="display:table-caption;background:#eee">Alpha</div>'
        '<div>Bravo</div>',
      );
      expect(_text('Hidden'), findsNothing);
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(0, 0, 80, 20));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
    });

    testWidgets('flow-root keeps its children margins inside it', (
      tester,
    ) async {
      // Chrome: the box [0,0,400,40], Bravo at 40.
      await _pump(
        tester,
        '<div style="display:flow-root;background:#eee">'
        '<p style="margin:10px 0">Alpha</p></div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(0, 10));
      expect(_at(tester, 'Bravo'), const Offset(0, 40));
    });

    testWidgets('a grid without column tracks stacks its items', (
      tester,
    ) async {
      // Chrome: Alpha [0,0,400,20], Bravo [0,20,400,20].
      await _pump(
        tester,
        '<div style="display:grid"><div>Alpha</div><div>Bravo</div></div>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(0, 0, 400, 20));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
    });

    testWidgets('inline children of a flex container are blockified', (
      tester,
    ) async {
      // A span with padding:5px and margin-top:10px, then a link with
      // width:50px. Chrome: the span [0,10,26,30] (its text at 5,15), the
      // link [26,0,50,40] stretched, the next paragraph at 40.
      await _pump(
        tester,
        '<div style="display:flex"><span style="padding:5px;'
        'margin-top:10px">A</span><a href="https://example.com/" '
        'style="width:50px">B</a></div><p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'A'), const Offset(5, 15));
      expect(_rect(tester, 'B').left, 26);
      expect(_rect(tester, 'B').width, 50);
      expect(_at(tester, 'Delta'), const Offset(0, 40));
    });

    testWidgets('runs of text are anonymous items', (tester) async {
      // justify-content:space-between: Alpha, Bravo (a span), Charlie.
      // Chrome: Bravo [144,0,80,20].
      await _pump(
        tester,
        '<div style="display:flex;justify-content:space-between">Alpha'
        '<span>Bravo</span>Charlie</div>',
      );
      expect(_at(tester, 'Alpha'), Offset.zero);
      expect(_rect(tester, 'Bravo'), const Rect.fromLTWH(144, 0, 80, 20));
      expect(_at(tester, 'Charlie'), const Offset(288, 0));
    });

    testWidgets('a stretched column item makes its own items definite', (
      tester,
    ) async {
      // Chrome: the column [0,0,100,80] beside an 80px item; its flex:1
      // child fills it.
      await _pump(
        tester,
        '<div style="display:flex"><div style="display:flex;'
        'flex-direction:column;width:100px"><div style="flex:1;'
        'background:#eee">X</div></div><div style="height:80px">B</div>'
        '</div><p style="margin:0">Delta</p>',
      );
      final box = tester.getRect(
        find.ancestor(of: _text('X'), matching: find.byType(Container)).first,
      );
      expect(box.height, 80);
      expect(_at(tester, 'Delta'), const Offset(0, 80));
    });
  });
}

Color? _firstColor(InlineSpan span) {
  Color? color;
  span.visitChildren((child) {
    color ??= child.style?.color;
    return color == null;
  });
  return color ?? span.style?.color;
}

bool _isInLink(WidgetTester tester, String text) => find
    .ancestor(
      of: _text(text),
      matching: find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == 'HtmlLinkBox',
      ),
    )
    .evaluate()
    .isNotEmpty;

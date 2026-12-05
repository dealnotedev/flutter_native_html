// Block flow cases where the builder used to differ from Chrome: margin
// collapsing through lists, the body, new formatting contexts, floats and
// negative margins; preserved white space (tabs after inline elements,
// no-break spaces beside <br>, pre-line segment breaks); and right-to-left
// and nested lists. Every text line is 20px tall (`line-height:20px`), so
// the gaps are the collapsed margins alone; the test font draws every glyph
// one em wide.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/list_counter_styles.dart';
import 'package:flutter_native_html/src/rendering/layout/list_item.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
  bool wrap = true,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: HtmlEmailView(
                html: wrap
                    ? '<div style="font-size:16px;line-height:20px">$html</div>'
                    : html,
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Rect _rect(WidgetTester tester, String text) =>
    tester.getRect(find.textContaining(text, findRichText: true).first);

/// The space between the bottom of the line "Alpha" and the top of the line
/// "Bravo".
Future<double> _gap(WidgetTester tester, String html) async {
  await _pump(tester, html);
  return _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom;
}

void main() {
  group('margins of list items', () {
    for (final (html, chrome) in [
      (
        '<ul style="margin:0;padding-left:20px">'
            '<li style="margin-bottom:10px">Alpha</li>'
            '<li style="margin-top:20px">Bravo</li></ul>',
        20.0,
      ),
      (
        '<ul style="margin:0"><li><p>Alpha</p></li><li><p>Bravo</p></li>'
            '</ul>',
        16.0,
      ),
      ('<p style="margin:0">Alpha</p><ul><li><p>Bravo</p></li></ul>', 16.0),
      (
        '<ol style="margin:0"><li><p style="margin:12px 0">Alpha</p></li>'
            '<li><p style="margin:12px 0">Bravo</p></li></ol>',
        12.0,
      ),
      (
        '<p style="margin:0 0 8px">Alpha</p><ul style="margin:0">'
            '<li style="margin-top:4px"><p style="margin-top:30px">Bravo</p>'
            '</li></ul>',
        30.0,
      ),
      (
        '<ul style="margin:0"><li style="margin-bottom:10px">Alpha</li>'
            '<div style="margin-top:20px">Bravo</div></ul>',
        20.0,
      ),
      // An empty item has the 20px line of its marker: 15 + 20 + 15.
      (
        '<ul style="margin:0"><li style="margin-bottom:10px">Alpha</li>'
            '<li style="margin:15px 0"></li>'
            '<li style="margin-top:5px">Bravo</li></ul>',
        50.0,
      ),
    ]) {
      testWidgets('collapse as in Chrome: $html', (tester) async {
        expect(await _gap(tester, html), closeTo(chrome, 0.5));
      });
    }
  });

  group('the body', () {
    testWidgets('its margins collapse with its children\'s', (tester) async {
      await _pump(
        tester,
        '<html><body style="margin:30px;line-height:20px;font-size:16px">'
        '<p>Alpha</p><p style="margin-bottom:5px">Bravo</p></body></html>',
        wrap: false,
      );
      final view = tester.getRect(find.byType(HtmlEmailView));
      expect(_rect(tester, 'Alpha').top - view.top, closeTo(30, 0.5));
      expect(view.bottom - _rect(tester, 'Bravo').bottom, closeTo(30, 0.5));
    });

    testWidgets('its background still covers the collapsed margins', (
      tester,
    ) async {
      await _pump(
        tester,
        '<html><body style="margin:20px;background:#eeeeee;line-height:20px;'
        'font-size:16px"><p>Alpha</p><p>Bravo</p></body></html>',
        wrap: false,
      );
      final view = tester.getRect(find.byType(HtmlEmailView));
      expect(_rect(tester, 'Alpha').top - view.top, closeTo(20, 0.5));
      expect(view.bottom - _rect(tester, 'Bravo').bottom, closeTo(20, 0.5));
      final body = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).color ==
                    const Color(0xffeeeeee),
          )
          .single;
      final rect = tester.getRect(find.byWidget(body));
      expect(_rect(tester, 'Alpha').top - rect.top, closeTo(20, 0.5));
    });
  });

  group('formatting contexts', () {
    for (final property in [
      'display:flow-root',
      'display:grid',
      'column-count:1',
      'contain:layout',
      'overflow:auto',
    ]) {
      testWidgets('$property keeps its children\'s margins inside', (
        tester,
      ) async {
        expect(
          await _gap(
            tester,
            '<p style="margin:0 0 10px">Alpha</p><div style="$property">'
            '<p style="margin-top:25px">Bravo</p></div>',
          ),
          closeTo(35, 0.5),
        );
      });
    }

    // Two-value display keywords (CSS Display 3), as Chrome reads them.
    for (final display in [
      'block flow-root',
      'flow-root block',
      'flow-root list-item',
    ]) {
      testWidgets('display:$display keeps its children\'s margins inside', (
        tester,
      ) async {
        expect(
          await _gap(
            tester,
            '<p style="margin:0 0 10px">Alpha</p>'
            '<div style="display:$display;list-style:none">'
            '<p style="margin-top:25px">Bravo</p></div>',
          ),
          closeTo(35, 0.5),
        );
      });
    }

    for (final property in ['overflow:clip', 'display:block flow']) {
      testWidgets('$property lets its children\'s margins through', (
        tester,
      ) async {
        // Chrome: 25 (overflow:clip clips without a formatting context).
        expect(
          await _gap(
            tester,
            '<p style="margin:0 0 10px">Alpha</p><div style="$property">'
            '<p style="margin-top:25px">Bravo</p></div>',
          ),
          closeTo(25, 0.5),
        );
      });
    }
  });

  testWidgets('a float between blocks does not separate their margins', (
    tester,
  ) async {
    expect(
      await _gap(
        tester,
        '<p style="margin:0 0 20px">Alpha</p>'
        '<div style="float:right;width:50px;height:10px"></div>'
        '<p style="margin:10px 0 0">Bravo</p>',
      ),
      closeTo(20, 0.5),
    );
  });

  group('grid containers', () {
    testWidgets('the display:flex fallback before display:grid lays the items '
        'out side by side', (tester) async {
      // Chrome: two 200px columns.
      await _pump(
        tester,
        '<div style="display:flex;display:grid;'
        'grid-template-columns:1fr 1fr"><div>Alpha</div><div>Bravo</div>'
        '</div>',
      );
      expect(_rect(tester, 'Alpha').topLeft, Offset.zero);
      expect(_rect(tester, 'Bravo').topLeft, const Offset(200, 0));
    });

    testWidgets('items fill fixed, flexible and repeated tracks row by row, '
        'with gaps', (tester) async {
      await _pump(
        tester,
        '<div style="display:grid;grid-template-columns:100px 1fr;'
        'gap:10px 20px"><div>Alpha</div><div>Bravo</div><div>Charlie</div>'
        '<div>Delta</div></div>'
        '<div style="display:grid;grid-template-columns:repeat(4, 1fr)">'
        '<div>Echo</div><div>Foxtrot</div></div>',
      );
      expect(_rect(tester, 'Bravo').topLeft, const Offset(120, 0));
      expect(_rect(tester, 'Charlie').topLeft, const Offset(0, 30));
      expect(_rect(tester, 'Delta').topLeft, const Offset(120, 30));
      expect(_rect(tester, 'Foxtrot').left, 100);
      expect(_rect(tester, 'Foxtrot').top, _rect(tester, 'Echo').top);
    });

    testWidgets('a grid it cannot place stacks its items', (tester) async {
      for (final html in [
        '<div style="display:grid;grid-template-columns:1fr 1fr">'
            '<div style="grid-column:2">Alpha</div><div>Bravo</div></div>',
        '<div style="display:grid;'
            'grid-template-columns:repeat(auto-fill,minmax(100px,1fr))">'
            '<div>Alpha</div><div>Bravo</div></div>',
      ]) {
        await _pump(tester, html);
        expect(_rect(tester, 'Bravo').topLeft, const Offset(0, 20));
      }
    });
  });

  group('floats between blocks', () {
    const left = '<div style="float:left;width:50px;height:30px"></div>';
    const right = '<div style="float:right;width:50px;height:30px"></div>';
    // Chrome: the floats start after Alpha's margin; Bravo's collapses
    // with it (gap 20) and Bravo's line starts beside the floats.
    for (final (name, floats, x) in [
      ('a left and a right float', '$left$right', 50.0),
      ('two left floats', '$left$left', 100.0),
      ('a float and an empty inline element', '$left<span></span>', 50.0),
    ]) {
      testWidgets('$name keep the margins collapsing', (tester) async {
        await _pump(
          tester,
          '<p style="margin:0 0 20px">Alpha</p>$floats'
          '<p style="margin:10px 0 0">Bravo</p>',
        );
        expect(_rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom, 20);
        expect(_rect(tester, 'Bravo').left, x);
      });
    }

    testWidgets('a float starts after the margin before it only', (
      tester,
    ) async {
      // Chrome: the float at y 30 (Alpha + 10), Bravo at y 50 (Alpha + the
      // collapsed 30), below the 10px float, so at x 0.
      await _pump(
        tester,
        '<p style="margin:0 0 10px">Alpha</p>'
        '<div id="f" style="float:left;width:100px;height:10px;'
        'background:#ff0000"></div>'
        '<p style="margin:30px 0 0">Bravo</p>',
      );
      expect(_rect(tester, 'Bravo').top, 50);
      expect(_rect(tester, 'Bravo').left, 0);
      final float = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).color ==
                    const Color(0xffff0000),
          )
          .single;
      expect(tester.getRect(find.byWidget(float)).top, 30);
    });

    testWidgets('text flows beside each of two stacked floats', (tester) async {
      // Chrome: Alpha beside the 200px float, Bravo beside the 100px one
      // under it.
      await _pump(
        tester,
        '<div style="float:left;width:200px;height:20px"></div>'
        '<div style="float:left;clear:left;width:100px;height:40px"></div>'
        '<p style="margin:0">Alpha</p><p style="margin:0">Bravo</p>',
      );
      expect(_rect(tester, 'Alpha').topLeft, const Offset(200, 0));
      expect(_rect(tester, 'Bravo').topLeft, const Offset(100, 20));
    });

    testWidgets('a fixed float keeps its width in a narrow container', (
      tester,
    ) async {
      // Chrome: the 150px float in a 250px box; the text after it at 150.
      // (The box was 200px wide: the 80px test-font word does not fit in
      // the 50px beside the float, and a browser moves such a line below
      // the float, as the float flow now does too.)
      await _pump(
        tester,
        '<div style="width:250px"><div style="float:left;width:150px">'
        'Alpha</div>Bravo</div>',
      );
      expect(_rect(tester, 'Alpha').width, 150);
      expect(_rect(tester, 'Bravo').left, 150);
    });

    for (final (name, html) in [
      (
        'a 100% table',
        '<table width="100%" cellspacing="0"><tr><td style="padding:0">'
            'Bravo</td></tr></table>',
      ),
      (
        'a 350px table',
        '<table width="350" cellspacing="0"><tr><td style="padding:0">'
            'Bravo</td></tr></table>',
      ),
      (
        'a box with its own formatting context',
        '<div style="overflow:hidden;width:350px">Bravo</div>',
      ),
      (
        'a 100% table in a 100% div',
        '<div style="width:100%"><table width="100%" cellspacing="0"><tr>'
            '<td style="padding:0">Bravo</td></tr></table></div>',
      ),
      (
        'a wide block image',
        '<img style="display:block" width="380" height="20">'
            '<p style="margin:0">Bravo</p>',
      ),
    ]) {
      testWidgets('$name that does not fit beside a float goes below it', (
        tester,
      ) async {
        await _pump(
          tester,
          '<div style="float:left;width:100px;height:20px"></div>$html',
        );
        expect(_rect(tester, 'Bravo').left, 0);
        expect(_rect(tester, 'Bravo').top, html.contains('img') ? 40 : 20);
      });
    }

    testWidgets('a box with its own formatting context that fits sits beside '
        'a float', (tester) async {
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:20px"></div>'
        '<div style="overflow:hidden">Bravo</div>'
        '<table width="200" cellspacing="0"><tr><td style="padding:0">'
        'Charlie</td></tr></table>',
      );
      expect(_rect(tester, 'Bravo').topLeft, const Offset(100, 0));
      expect(_rect(tester, 'Charlie').topLeft, const Offset(0, 20));
    });

    for (final (align, clear, x) in [
      ('left', 'right', 100.0),
      ('right', 'left', 0.0),
      ('left', 'all', 0.0),
    ]) {
      testWidgets('br clear=$clear after an align=$align table', (
        tester,
      ) async {
        // Chrome: clearing the other side keeps Bravo beside the float.
        await _pump(
          tester,
          '<table align="$align" width="100" style="height:100px"><tr><td>'
          '</td></tr></table><p style="margin:0">Alpha</p>'
          '<br clear="$clear"><p style="margin:0">Bravo</p>',
        );
        expect(_rect(tester, 'Bravo').left, x);
        expect(_rect(tester, 'Bravo').top, clear == 'all' ? 100 : 40);
      });
    }
  });

  testWidgets('a net negative margin overlaps the boxes', (tester) async {
    expect(
      await _gap(
        tester,
        '<p style="margin:0">Alpha</p><p style="margin:-10px 0 0">Bravo</p>',
      ),
      closeTo(-10, 0.5),
    );
    expect(
      await _gap(
        tester,
        '<p style="margin:0 0 5px">Alpha</p>'
        '<p style="margin:-15px 0 0">Bravo</p>',
      ),
      closeTo(-10, 0.5),
    );
  });

  testWidgets('the flow continues from the bottom of the box a net negative '
      'margin moved up', (tester) async {
    // Chrome: Charlie starts where Bravo ends, above Alpha's bottom.
    for (final (margin, charlie) in [(-40.0, 0.0), (-25.0, 15.0)]) {
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p>'
        '<p style="margin:${margin}px 0 0">Bravo</p>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_rect(tester, 'Bravo').top, 20 + margin);
      expect(_rect(tester, 'Charlie').top, charlie, reason: '$margin');
    }
    // The container ends at the bottom of its last box: 10 + (20 - 30 + 20)
    // + 10.
    await _pump(
      tester,
      '<div style="padding:10px"><p style="margin:0">Alpha</p>'
      '<p style="margin:-30px 0 0">Bravo</p></div>'
      '<p style="margin:0">Charlie</p>',
    );
    expect(_rect(tester, 'Bravo').top, 0);
    expect(_rect(tester, 'Charlie').top, 30);
  });

  group('percentage vertical margins', () {
    // A 400px wide flow: 10% is 40px, resolved against the width of the
    // containing block, as in Chrome.
    for (final (html, chrome) in [
      (
        '<p style="margin:0">Alpha</p><p style="margin:10% 0 0">Bravo</p>',
        40.0,
      ),
      (
        '<p style="margin:0">Alpha</p>'
            '<p style="margin:calc(10% + 20px) 0 0">Bravo</p>',
        60.0,
      ),
      (
        '<p style="margin:0">Alpha</p><div style="padding-top:1px">'
            '<p style="margin:10% 0 0">Bravo</p></div>',
        41.0,
      ),
      (
        '<p style="margin:0">Alpha</p>'
            '<p style="margin:5% 0 0;padding-top:1px">Bravo</p>',
        21.0,
      ),
      (
        '<p style="margin:0 0 10%">Alpha</p>'
            '<div style="border-top:1px solid"><p style="margin:0">Bravo</p>'
            '</div>',
        41.0,
      ),
      // Through a wrapper with side padding: 10% of its 300px content.
      (
        '<p style="margin:0">Alpha</p><div style="padding:0 50px">'
            '<p style="margin:10% 0 0">Bravo</p></div>',
        30.0,
      ),
      // Collapsing with a fixed margin: the larger one.
      (
        '<p style="margin:0 0 50px">Alpha</p>'
            '<p style="margin:10% 0 0">Bravo</p>',
        50.0,
      ),
    ]) {
      testWidgets('resolve against the containing block: $html', (
        tester,
      ) async {
        expect(await _gap(tester, html), closeTo(chrome, 0.5));
      });
    }
  });

  group('white space', () {
    Future<double> columnOfD(WidgetTester tester, String pre) async {
      await _pump(tester, '<pre style="font-size:10px">$pre</pre>');
      final d = find.textContaining('d', findRichText: true).first;
      final paragraph = tester.renderObject<RenderParagraph>(d);
      final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
      final offset = paragraph.getOffsetForCaret(
        TextPosition(offset: text.indexOf('d')),
        Rect.zero,
      );
      return offset.dx / 10;
    }

    testWidgets('a tab after an inline element reaches the next tab stop', (
      tester,
    ) async {
      expect(await columnOfD(tester, 'abc\td'), 8);
      expect(await columnOfD(tester, '<b>abc</b>\td'), 8);
      expect(
        await columnOfD(tester, '<span style="color:#c00">abc</span>\td'),
        8,
      );
      expect(await columnOfD(tester, '<font color="red">ab</font>c\td'), 8);
    });

    testWidgets('a tab after an inline box or image reaches the next tab '
        'stop', (tester) async {
      // Chrome: column 8 (80px) after 50, 32, 30 and 30px of content.
      for (final pre in [
        '<span style="padding-left:20px">abc</span>\td',
        '<span style="border:1px solid">abc</span>\td',
        '<span style="display:inline-block">abc</span>\td',
        '<img width="30" height="10">\td',
        'a\tb\td',
      ]) {
        expect(
          await columnOfD(tester, pre),
          pre.startsWith('a\t') ? 16 : 8,
          reason: pre,
        );
      }
    });

    testWidgets('tab-size sets the distance between tab stops', (tester) async {
      // Chrome: 4 spaces (40px), and 25px.
      for (final (tabSize, column) in [('4', 4.0), ('25px', 2.5)]) {
        await _pump(
          tester,
          '<pre style="font-size:10px;tab-size:$tabSize">ab\td</pre>',
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.textContaining('d', findRichText: true).first,
        );
        final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
        // The tab stays a tab in the paragraph's text.
        expect(text, 'ab\td');
        final offset = paragraph.getOffsetForCaret(
          TextPosition(offset: text.indexOf('d')),
          Rect.zero,
        );
        expect(offset.dx / 10, column, reason: tabSize);
      }
    });

    testWidgets('lines of no-break or ideographic spaces have height', (
      tester,
    ) async {
      for (final (html, height) in [
        ('&nbsp;<br>&nbsp;', 40.0),
        ('<br>&nbsp;', 40.0),
        ('&nbsp;<br>&nbsp;<br>&nbsp;', 60.0),
        ('　<br>　', 40.0),
        ('<br><br>', 40.0),
      ]) {
        await _pump(
          tester,
          '<div id="box" style="background:#ff0000">$html</div>',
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
        expect(tester.getSize(find.byWidget(box)).height, height, reason: html);
      }
    });

    testWidgets('pre-line keeps a segment break at the start', (tester) async {
      await _pump(
        tester,
        '<div style="white-space:pre-line">\n  Hello\n  World\n</div>',
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.textContaining('Hello', findRichText: true),
      );
      expect(
        paragraph.text.toPlainText(includeSemanticsLabels: false),
        '\nHello\nWorld',
      );
    });
  });

  group('lists', () {
    testWidgets('a right-to-left list indents and marks on the right', (
      tester,
    ) async {
      // Chrome: the item's text ends 40px from the right edge.
      await _pump(
        tester,
        '<ul dir="rtl" style="margin:0"><li>Item</li></ul>'
        '<div dir="rtl"><ol style="margin:0"><li>Inner</li></ol></div>'
        '<dl dir="rtl" style="margin:0"><dd>Desc</dd></dl>',
      );
      expect(_rect(tester, 'Item').right, closeTo(360, 0.5));
      expect(_rect(tester, 'Inner').right, closeTo(360, 0.5));
      expect(_rect(tester, 'Desc').right, closeTo(360, 0.5));
      // The marker reads "1. " (with Chrome's suffix) right of the text.
      final marker = tester.getRect(find.text('1. '));
      expect(marker.left, greaterThanOrEqualTo(360));
    });

    testWidgets('nested lists and type hints choose their markers', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul><li>a<ul><li>b<ul><li>c</li></ul></li></ul></li></ul>'
        '<ol><li>o<ul><li>u</li></ul></li></ol>'
        '<ul type="circle"><li>t1</li></ul><ul type="square"><li>t2</li></ul>'
        '<ul><li type="square">t3</li></ul>',
      );
      // Chrome draws the bullets as shapes (disc, circle, square), not as
      // a font's glyphs; so does the renderer.
      Finder symbols(CssMarkerSymbol symbol) => find.byWidgetPredicate(
        (w) => w is CssListMarkerSymbol && w.symbol == symbol,
      );
      expect(symbols(CssMarkerSymbol.disc), findsOneWidget);
      expect(symbols(CssMarkerSymbol.circle), findsNWidgets(3));
      expect(symbols(CssMarkerSymbol.square), findsNWidgets(3));
    });
  });
}

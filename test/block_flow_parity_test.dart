// Block flow cases where the builder used to differ from Chrome: margin
// collapsing through lists, the body, new formatting contexts, floats and
// negative margins; preserved white space (tabs after inline elements,
// no-break spaces beside <br>, pre-line segment breaks); and right-to-left
// and nested lists. Every text line is 20px tall (`line-height:20px`), so
// the gaps are the collapsed margins alone; the test font draws every glyph
// one em wide.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_native_html/flutter_native_html.dart';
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
      final marker = tester.getRect(find.text('1.'));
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
      expect(find.text('•'), findsOneWidget);
      expect(find.text('◦'), findsNWidgets(3));
      expect(find.text('▪'), findsNWidgets(3));
    });
  });
}

// CSS flexbox layout (CSS Flexible Box Layout 1): directions, wrapping,
// gaps, order, flexible lengths, alignment and auto margins.
//
// The expected values in the comments were measured in Chrome, in a
// 400px-wide `display: flow-root` box with `font: 16px/20px Ahem` (every
// glyph 1em wide, like Flutter's test font). A rect is
// [left, top, width, height] relative to that box.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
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
  expect(tester.takeException(), isNull);
}

/// The rect of the paragraph showing exactly [text], relative to the view.
Rect _rect(WidgetTester tester, String text) {
  final origin = tester.getTopLeft(find.byType(HtmlEmailView));
  return tester
      .getRect(find.text(text, findRichText: true).first)
      .shift(-origin);
}

Offset _at(WidgetTester tester, String text) => _rect(tester, text).topLeft;

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

void main() {
  testWidgets('a fixed-height flex item allows its blocks to overflow', (
    tester,
  ) async {
    await _pump(
      tester,
      '<div style="display:flex;align-items:flex-start">'
      '<div style="width:100px;height:20px">'
      '<div>First</div><div>Second</div><div>Third</div></div>'
      '<div style="height:60px">Neighbor</div></div>',
    );
    expect(_rect(tester, 'Third'), const Rect.fromLTWH(0, 40, 100, 20));
    expect(_height(tester), 60);
  });
  group('direction', () {
    testWidgets('a row places fixed-width items from the left', (tester) async {
      // Chrome: a [0,0,50,20], b [50,0,60,20], c [110,0,70,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:50px">A</div>'
        '<div style="width:60px">B</div><div style="width:70px">C</div></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 50, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(50, 0, 60, 20));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(110, 0, 70, 20));
    });

    testWidgets('row-reverse places them from the right', (tester) async {
      // Chrome: a [350,0,50,20], b [290,0,60,20], c [220,0,70,20].
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:row-reverse">'
        '<div style="width:50px">A</div><div style="width:60px">B</div>'
        '<div style="width:70px">C</div></div>',
      );
      expect(_at(tester, 'A'), const Offset(350, 0));
      expect(_at(tester, 'B'), const Offset(290, 0));
      expect(_at(tester, 'C'), const Offset(220, 0));
    });

    testWidgets('a right-to-left row starts at the right', (tester) async {
      // Chrome: a [350,0,50,20], b [290,0,60,20]; with row-reverse
      // a [0,0,50,20], b [50,0,60,20].
      await _pump(
        tester,
        '<div dir="rtl" style="display:flex"><div style="width:50px">A</div>'
        '<div style="width:60px">B</div></div>'
        '<div dir="rtl" style="display:flex;flex-direction:row-reverse">'
        '<div style="width:50px">C</div><div style="width:60px">D</div></div>',
      );
      expect(_at(tester, 'A'), const Offset(350, 0));
      expect(_at(tester, 'B'), const Offset(290, 0));
      expect(_at(tester, 'C'), const Offset(0, 20));
      expect(_at(tester, 'D'), const Offset(50, 20));
    });

    testWidgets('a column stacks its items', (tester) async {
      // Chrome: a [0,0,400,20], b [0,20,400,30], c [0,50,400,20],
      // the next paragraph [0,70,400,20].
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column"><div>Alpha</div>'
        '<div style="height:30px">Bravo</div><div>Charlie</div></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(0, 0, 400, 20));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(_at(tester, 'Charlie'), const Offset(0, 50));
      expect(_at(tester, 'Delta'), const Offset(0, 70));
      expect(_height(tester), 90);
    });

    testWidgets('column-reverse stacks them from the bottom', (tester) async {
      // Chrome: a [0,50,400,20], b [0,20,400,30], c [0,0,400,20], the next
      // paragraph at 70.
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column-reverse">'
        '<div>Alpha</div><div style="height:30px">Bravo</div>'
        '<div>Charlie</div></div><p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(0, 50));
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(_at(tester, 'Charlie'), const Offset(0, 0));
      expect(_at(tester, 'Delta'), const Offset(0, 70));
    });

    testWidgets('column items shrink to fit when not stretched', (
      tester,
    ) async {
      // Chrome: a [160,0,80,20], b [184,20,32,20].
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;align-items:center">'
        '<div>Alpha</div><div>Br</div></div>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(160, 0, 80, 20));
      expect(_rect(tester, 'Br'), const Rect.fromLTWH(184, 20, 32, 20));
    });

    testWidgets('a right-to-left column aligns flex-start to the right', (
      tester,
    ) async {
      // Chrome: a [320,0,80,20]; align-self:end b [0,20,32,20].
      await _pump(
        tester,
        '<div dir="rtl" style="display:flex;flex-direction:column;'
        'align-items:flex-start"><div>Alpha</div>'
        '<div style="align-self:end">Br</div></div>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(320, 0, 80, 20));
      expect(_rect(tester, 'Br'), const Rect.fromLTWH(0, 20, 32, 20));
    });
  });

  group('wrapping and gaps', () {
    testWidgets('items wrap onto lines as tall as their tallest item', (
      tester,
    ) async {
      // Chrome: a [0,0,150,40], b [150,0,150,40], c [0,40,150,20], the
      // next paragraph at 60.
      await _pump(
        tester,
        '<div style="display:flex;flex-wrap:wrap">'
        '<div style="width:150px">A</div>'
        '<div style="width:150px;height:40px">B</div>'
        '<div style="width:150px">C</div></div><p style="margin:0">Delta</p>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 150, 40));
      expect(_at(tester, 'B'), const Offset(150, 0));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(0, 40, 150, 20));
      expect(_at(tester, 'Delta'), const Offset(0, 60));
    });

    testWidgets('wrap-reverse stacks the lines from the bottom', (
      tester,
    ) async {
      // Chrome: a [0,20,150,40], b [150,20,150,40], c [0,0,150,20], the
      // next paragraph at 60.
      await _pump(
        tester,
        '<div style="display:flex;flex-wrap:wrap-reverse">'
        '<div style="width:150px">A</div>'
        '<div style="width:150px;height:40px">B</div>'
        '<div style="width:150px">C</div></div><p style="margin:0">Delta</p>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 20, 150, 40));
      expect(_at(tester, 'B'), const Offset(150, 20));
      expect(_at(tester, 'C'), Offset.zero);
      expect(_at(tester, 'Delta'), const Offset(0, 60));
    });

    testWidgets('gap separates the items and the lines', (tester) async {
      // gap:10px 20px. Chrome: a [0,0,150,20], b [170,0,150,20],
      // c [0,30,150,20], the next paragraph at 50.
      await _pump(
        tester,
        '<div style="display:flex;flex-wrap:wrap;gap:10px 20px">'
        '<div style="width:150px">A</div><div style="width:150px">B</div>'
        '<div style="width:150px">C</div></div><p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'A'), Offset.zero);
      expect(_at(tester, 'B'), const Offset(170, 0));
      expect(_at(tester, 'C'), const Offset(0, 30));
      expect(_at(tester, 'Delta'), const Offset(0, 50));
    });

    testWidgets('a percentage column-gap is of the container width', (
      tester,
    ) async {
      // column-gap:5%. Chrome: b [70,0,50,20].
      await _pump(
        tester,
        '<div style="display:flex;column-gap:5%">'
        '<div style="width:50px">A</div><div style="width:50px">B</div></div>',
      );
      expect(_at(tester, 'B'), const Offset(70, 0));
    });
  });

  group('order', () {
    testWidgets('items are placed by order, then document order', (
      tester,
    ) async {
      // Chrome: c (order -1) [0,0,70,20], b [70,0,60,20], a (order 2)
      // [130,0,50,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:50px;order:2">A</div>'
        '<div style="width:60px">B</div>'
        '<div style="width:70px;order:-1">C</div></div>',
      );
      expect(_at(tester, 'C'), Offset.zero);
      expect(_at(tester, 'B'), const Offset(70, 0));
      expect(_at(tester, 'A'), const Offset(130, 0));
    });
  });

  group('flexible lengths', () {
    testWidgets('flex:1 and flex:3 share the row 1:3', (tester) async {
      // Chrome: a [0,0,100,20], b [100,0,300,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="flex:1">A</div>'
        '<div style="flex:3">B</div></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 100, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(100, 0, 300, 20));
    });

    testWidgets('flex:auto grows from the content width', (tester) async {
      // Alpha is 80px, B 16px; the 304px left are shared equally.
      // Chrome: a [0,0,232,20], b [232,0,168,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="flex:auto">Alpha</div>'
        '<div style="flex:auto">B</div></div>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(0, 0, 232, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(232, 0, 168, 20));
    });

    testWidgets('flex:none items overflow instead of shrinking', (
      tester,
    ) async {
      // Chrome: a [0,0,300,20], b [300,0,300,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="flex:none;width:300px">A</div>'
        '<div style="flex:none;width:300px">B</div></div>',
      );
      expect(_rect(tester, 'B'), const Rect.fromLTWH(300, 0, 300, 20));
    });

    testWidgets('widths shrink in proportion to shrink factor and size', (
      tester,
    ) async {
      // Chrome: two 300px items shrink to 200px each; flex:0 1 300px and
      // flex:0 3 300px shrink to 250px and 150px.
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:300px">A</div>'
        '<div style="width:300px">B</div></div>'
        '<div style="display:flex"><div style="flex:0 1 300px">C</div>'
        '<div style="flex:0 3 300px">D</div></div>',
      );
      expect(_rect(tester, 'B'), const Rect.fromLTWH(200, 0, 200, 20));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(0, 20, 250, 20));
      expect(_rect(tester, 'D'), const Rect.fromLTWH(250, 20, 150, 20));
    });

    testWidgets('an item does not shrink below its min-content width', (
      tester,
    ) async {
      // A 15-letter word is 240px: min-width:auto stops the item there and
      // its neighbour shrinks further. With min-width:0 both shrink alike.
      // Chrome: a [0,0,240,20], b [240,0,160,20]; with min-width:0
      // c [0,20,200,20], d [200,20,200,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:300px">'
        'Supercalifragil</div><div style="width:300px">B</div></div>'
        '<div style="display:flex"><div style="width:300px;min-width:0">'
        'Expialidocious</div><div style="width:300px">D</div></div>',
      );
      expect(_rect(tester, 'Supercalifragil').width, 240);
      expect(_rect(tester, 'B'), const Rect.fromLTWH(240, 0, 160, 20));
      // (Flutter breaks the overflowing word, so the row is taller.)
      expect(_at(tester, 'D'), const Offset(200, 20));
      expect(_rect(tester, 'D').width, 200);
    });

    testWidgets('a percentage basis follows box-sizing', (tester) async {
      // flex:0 0 25% with padding 0 10px. Chrome: border-box a
      // [0,0,100,20]; content-box b [100,0,120,20].
      await _pump(
        tester,
        '<div style="display:flex">'
        '<div style="flex:0 0 25%;padding:0 10px;box-sizing:border-box;'
        'background:#eee">A</div>'
        '<div style="flex:0 0 25%;padding:0 10px">B</div></div>',
      );
      // The text sits inside the padding.
      expect(_rect(tester, 'A'), const Rect.fromLTWH(10, 0, 80, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(110, 0, 100, 20));
    });

    testWidgets('flex:initial, unitless and max-width clamped items', (
      tester,
    ) async {
      // Chrome: flex:initial;width:100px beside flex:2 -> [0,0,100,20] and
      // [100,0,300,20]; flex:1 0 beside flex:1 0 100px -> [0,20,150,20]
      // and [150,20,250,20]; flex:1;max-width:100px beside flex:1 ->
      // [0,40,100,20] and [100,40,300,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="flex:initial;width:100px">'
        'A</div><div style="flex:2">B</div></div>'
        '<div style="display:flex"><div style="flex:1 0">C</div>'
        '<div style="flex:1 0 100px">D</div></div>'
        '<div style="display:flex"><div style="flex:1;max-width:100px">E</div>'
        '<div style="flex:1">F</div></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(0, 0, 100, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(100, 0, 300, 20));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(0, 20, 150, 20));
      expect(_rect(tester, 'D'), const Rect.fromLTWH(150, 20, 250, 20));
      expect(_rect(tester, 'E'), const Rect.fromLTWH(0, 40, 100, 20));
      expect(_rect(tester, 'F'), const Rect.fromLTWH(100, 40, 300, 20));
    });
  });

  group('justify-content', () {
    Future<List<double>> lefts(
      WidgetTester tester,
      String container,
      List<String> items,
    ) async {
      final boxes = items.map((text) => '<div style="width:50px">$text</div>');
      await _pump(
        tester,
        '<div style="display:flex;$container">${boxes.join()}</div>',
      );
      return [for (final text in items) _at(tester, text).dx];
    }

    testWidgets('distributes the free space', (tester) async {
      // Chrome, two or three 50px items in 400px. flex-end: 300, 350;
      // center: 150, 200; space-between: 0, 175, 350; space-around: 75,
      // 275; space-evenly: 100, 250.
      expect(await lefts(tester, 'justify-content:flex-end', ['A', 'B']), [
        300,
        350,
      ]);
      expect(await lefts(tester, 'justify-content:center', ['A', 'B']), [
        150,
        200,
      ]);
      expect(
        await lefts(tester, 'justify-content:space-between', ['A', 'B', 'C']),
        [0, 175, 350],
      );
      expect(await lefts(tester, 'justify-content:space-around', ['A', 'B']), [
        75,
        275,
      ]);
      expect(await lefts(tester, 'justify-content:space-evenly', ['A', 'B']), [
        100,
        250,
      ]);
    });

    testWidgets('start and left are physical edges, flex-start follows the '
        'direction', (tester) async {
      // Chrome: row-reverse + start: a 50, b 0; row-reverse + flex-start:
      // a 350, b 300; right: 350; left in a right-to-left row: 0.
      expect(
        await lefts(
          tester,
          'flex-direction:row-reverse;justify-content:start',
          ['A', 'B'],
        ),
        [50, 0],
      );
      expect(
        await lefts(
          tester,
          'flex-direction:row-reverse;justify-content:flex-start',
          ['A', 'B'],
        ),
        [350, 300],
      );
      expect(await lefts(tester, 'justify-content:right', ['A']), [350]);
      await _pump(
        tester,
        '<div dir="rtl" style="display:flex;justify-content:left">'
        '<div style="width:50px">A</div></div>',
      );
      expect(_at(tester, 'A').dx, 0);
    });

    testWidgets('an overflowing item is centred unless the alignment is '
        'safe', (tester) async {
      // Chrome: a 500px item centred in 400px is at -50, with
      // `safe center` at 0.
      await _pump(
        tester,
        '<div style="display:flex;justify-content:center">'
        '<div style="flex:none;width:500px">A</div></div>'
        '<div style="display:flex;justify-content:safe center">'
        '<div style="flex:none;width:500px">B</div></div>',
      );
      expect(_at(tester, 'A'), const Offset(-50, 0));
      expect(_at(tester, 'B'), const Offset(0, 20));
    });

    testWidgets('in a column of fixed height', (tester) async {
      // height:100px; justify-content:center. Chrome: a [0,30,400,20],
      // b [0,50,400,20], the next paragraph at 100.
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;'
        'justify-content:center;height:100px"><div>A</div><div>B</div></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'A'), const Offset(0, 30));
      expect(_at(tester, 'B'), const Offset(0, 50));
      expect(_at(tester, 'Delta'), const Offset(0, 100));
    });
  });

  group('space-around and space-evenly with overflow', () {
    testWidgets('fall back to the start', (tester) async {
      // Chrome 159: an overflowing item stays at the start (safe center),
      // in rows, columns and wrapped lines alike.
      for (final keyword in const ['space-around', 'space-evenly']) {
        await _pump(
          tester,
          '<div style="display:flex;justify-content:$keyword">'
          '<div style="flex:none;width:500px">A</div></div>',
        );
        expect(_at(tester, 'A').dx, 0, reason: keyword);
        await _pump(
          tester,
          '<div style="display:flex;flex-wrap:wrap;height:30px;'
          'align-content:$keyword"><div style="width:250px">A</div>'
          '<div style="width:250px">B</div></div>',
        );
        expect(_at(tester, 'A').dy, 0, reason: keyword);
        expect(_at(tester, 'B').dy, 20, reason: keyword);
        await _pump(
          tester,
          '<div style="display:flex;flex-direction:column;height:30px;'
          'justify-content:$keyword"><div style="flex:none">A</div>'
          '<div style="flex:none">B</div></div>',
        );
        expect(_at(tester, 'A').dy, 0, reason: keyword);
        expect(_at(tester, 'B').dy, 20, reason: keyword);
      }
    });
  });

  group('flex-basis: content', () {
    testWidgets('sizes the item from its content, not its width', (
      tester,
    ) async {
      // Chrome: the 200px width is ignored; "Alpha" is 80px, so B at 80.
      await _pump(
        tester,
        '<div style="display:flex"><div style="flex-basis:content;'
        'width:200px;flex-shrink:0">Alpha</div><div>B</div></div>',
      );
      expect(_at(tester, 'B').dx, 80);
    });
  });

  group('cross-axis alignment', () {
    testWidgets('items stretch to the line by default', (tester) async {
      // Chrome: a [0,0,50,60] beside a 60px tall item.
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:50px;'
        'background:#eee">A</div><div style="width:50px;height:60px">B'
        '</div></div><p style="margin:0">Delta</p>',
      );
      final box = tester.getRect(
        find
            .ancestor(
              of: find.text('A', findRichText: true),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(box.height, 60);
      expect(_at(tester, 'Delta'), const Offset(0, 60));
    });

    testWidgets('flex-end, center and align-self', (tester) async {
      // Chrome: align-items:flex-end a [0,40,50,20]; center a [0,20,50,20];
      // align-items:flex-start with align-self:flex-end a [0,40] and
      // align-self:center b [50,20].
      await _pump(
        tester,
        '<div style="display:flex;align-items:flex-end">'
        '<div style="width:50px">A</div>'
        '<div style="width:50px;height:60px">X</div></div>'
        '<div style="display:flex;align-items:center">'
        '<div style="width:50px">B</div>'
        '<div style="width:50px;height:60px">Y</div></div>'
        '<div style="display:flex;align-items:flex-start">'
        '<div style="width:50px;align-self:flex-end">C</div>'
        '<div style="width:50px;align-self:center">D</div>'
        '<div style="width:50px;height:60px">Z</div></div>',
      );
      expect(_at(tester, 'A'), const Offset(0, 40));
      expect(_at(tester, 'B'), const Offset(0, 80));
      expect(_at(tester, 'C'), const Offset(0, 160));
      expect(_at(tester, 'D'), const Offset(50, 140));
    });

    testWidgets('baseline aligns the first lines of the items', (tester) async {
      // Chrome (Ahem, ascent 0.8em): a [0,0,64,40], b [64,15,32,20],
      // c (padding-top:10px) [96,5,32,30], the next paragraph at 40. The
      // test font's ascent is 0.75em: a's baseline is 28px below its top
      // and b's 14px, so b is at 14 and c's text at 14.
      await _pump(
        tester,
        '<div style="display:flex;align-items:baseline">'
        '<div style="font-size:32px;line-height:40px">Aa</div>'
        '<div>Bb</div><div style="padding-top:10px">Cc</div></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Aa'), Offset.zero);
      expect(_at(tester, 'Bb'), const Offset(64, 14));
      expect(_at(tester, 'Cc'), const Offset(96, 14));
      expect(_at(tester, 'Delta'), const Offset(0, 40));
    });

    testWidgets('wrap-reverse flips flex-start', (tester) async {
      // Chrome: a [0,20,150,20] (at the bottom of the line), b
      // [150,0,150,40].
      await _pump(
        tester,
        '<div style="display:flex;flex-wrap:wrap-reverse;'
        'align-items:flex-start"><div style="width:150px">A</div>'
        '<div style="width:150px;height:40px">B</div></div>',
      );
      expect(_at(tester, 'A'), const Offset(0, 20));
      expect(_at(tester, 'B'), const Offset(150, 0));
    });

    testWidgets('align-content shares a fixed height among the lines', (
      tester,
    ) async {
      // Two 250px items wrap onto two lines in a 100px tall container.
      // Chrome: center a 30, b 50; space-between a 0, b 80; flex-end a 60,
      // b 80; stretch (the default) a [0,0,250,50], b at 50.
      for (final (value, a, b) in const [
        ('center', 30.0, 50.0),
        ('space-between', 0.0, 80.0),
        ('flex-end', 60.0, 80.0),
        ('normal', 0.0, 50.0),
      ]) {
        await _pump(
          tester,
          '<div style="display:flex;flex-wrap:wrap;height:100px;'
          'align-content:$value"><div style="width:250px">A</div>'
          '<div style="width:250px">B</div></div>',
        );
        expect(_at(tester, 'A').dy, a, reason: value);
        expect(_at(tester, 'B').dy, b, reason: value);
      }
    });
  });

  group('auto margins', () {
    testWidgets('push items along the main axis', (tester) async {
      // Chrome: margin-left:auto b [350,0]; two margin:0 auto items at 75
      // and 275.
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:50px">A</div>'
        '<div style="width:50px;margin-left:auto">B</div></div>'
        '<div style="display:flex"><div style="width:50px;margin:0 auto">C'
        '</div><div style="width:50px;margin:0 auto">D</div></div>',
      );
      expect(_at(tester, 'B'), const Offset(350, 0));
      expect(_at(tester, 'C'), const Offset(75, 20));
      expect(_at(tester, 'D'), const Offset(275, 20));
    });

    testWidgets('margin:auto centres in both axes', (tester) async {
      // Chrome: [175,40,50,20] in a 100px tall row; in a 100px column,
      // margin-top:auto and margin-left:auto put b at [384,80,16,20].
      await _pump(
        tester,
        '<div style="display:flex;height:100px">'
        '<div style="width:50px;margin:auto">A</div></div>'
        '<div style="display:flex;flex-direction:column;height:100px">'
        '<div>X</div><div style="margin-top:auto;margin-left:auto">B</div>'
        '</div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(175, 40, 50, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(384, 180, 16, 20));
    });
  });

  group('margins', () {
    testWidgets('percentage margins of row items are of the container width', (
      tester,
    ) async {
      // margin-top:10% of 400px. Chrome: Alpha at 40, the next paragraph at
      // 60, with or without width:200px.
      await _pump(
        tester,
        '<div style="display:flex"><div style="margin-top:10%">Alpha</div>'
        '</div><p style="margin:0">Bravo</p>'
        '<div style="display:flex"><div style="margin-top:10%;width:200px">'
        'Charlie</div></div><p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(0, 40));
      expect(_at(tester, 'Bravo'), const Offset(0, 60));
      expect(_rect(tester, 'Charlie'), const Rect.fromLTWH(0, 120, 200, 20));
      expect(_at(tester, 'Delta'), const Offset(0, 140));
    });

    testWidgets('two items with margin:5%', (tester) async {
      // Chrome: a [20,20,80,20], b [140,20,80,20], the next paragraph at 60.
      await _pump(
        tester,
        '<div style="display:flex"><div style="margin:5%">Alpha</div>'
        '<div style="margin:5%">Bravo</div></div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_rect(tester, 'Alpha'), const Rect.fromLTWH(20, 20, 80, 20));
      expect(_rect(tester, 'Bravo'), const Rect.fromLTWH(140, 20, 80, 20));
      expect(_at(tester, 'Charlie'), const Offset(0, 60));
    });

    testWidgets('percentage padding of an item is of the container width', (
      tester,
    ) async {
      // padding-top:10% on a 100px item. Chrome: the item is 60px tall,
      // its text 40px down; the next paragraph at 60.
      await _pump(
        tester,
        '<div style="display:flex"><div style="padding-top:10%;width:100px">'
        'Alpha</div></div><p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(0, 40));
      expect(_at(tester, 'Bravo'), const Offset(0, 60));
    });

    testWidgets('a negative margin in a column moves the following items', (
      tester,
    ) async {
      // Chrome: Bravo at -10, Charlie at 10, Delta at 30.
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column"><div>Alpha</div>'
        '<div style="margin-top:-30px">Bravo</div><div>Charlie</div></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, -10));
      expect(_at(tester, 'Charlie'), const Offset(0, 10));
      expect(_at(tester, 'Delta'), const Offset(0, 30));
    });

    testWidgets('horizontal margins, negative ones included', (tester) async {
      // Chrome: a [10,0,16,20], b (margin-left:-5px) [31,0,16,20].
      await _pump(
        tester,
        '<div style="display:flex"><div style="margin:0 10px">A</div>'
        '<div style="margin-left:-5px">B</div></div>',
      );
      expect(_rect(tester, 'A'), const Rect.fromLTWH(10, 0, 16, 20));
      expect(_rect(tester, 'B'), const Rect.fromLTWH(31, 0, 16, 20));
    });
  });

  group('columns', () {
    testWidgets('items grow into the container min-height', (tester) async {
      // Chrome: b [0,20,400,80], the next paragraph at 100.
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;min-height:100px">'
        '<div>Alpha</div><div style="flex:1">Bravo</div></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, 20));
      expect(_at(tester, 'Delta'), const Offset(0, 100));
    });

    testWidgets('flex factors share a fixed height', (tester) async {
      // height:100px, flex:1 and flex:3. Chrome: a [0,0,400,25],
      // b [0,25,400,75].
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;height:100px">'
        '<div style="flex:1">Alpha</div><div style="flex:3">Bravo</div>'
        '</div>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, 25));
    });

    testWidgets('items shrink to a fixed height down to their content', (
      tester,
    ) async {
      // Two 40px items in 50px. Chrome: a [0,0,400,25], b [0,25,400,25].
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;height:50px">'
        '<div style="height:40px">A</div>'
        '<div style="height:40px;overflow:hidden">B</div></div>',
      );
      expect(_at(tester, 'B'), const Offset(0, 25));
    });

    testWidgets('a wrapping column fills its lines across the width', (
      tester,
    ) async {
      // height:60px. Chrome: a [0,0,200,40], b [200,0,200,40],
      // c [200,40,200,20].
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;flex-wrap:wrap;'
        'height:60px"><div style="height:40px">A</div>'
        '<div style="height:40px">B</div><div>C</div></div>',
      );
      expect(_at(tester, 'A'), Offset.zero);
      expect(_rect(tester, 'A').width, 200);
      expect(_at(tester, 'B'), const Offset(200, 0));
      expect(_rect(tester, 'C'), const Rect.fromLTWH(200, 40, 200, 20));
    });
  });

  group('email patterns', () {
    // A 1x1 GIF; its width and height attributes size it.
    const pixel =
        'src="data:image/gif;base64,R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAA'
        'AAABAAEAAAICRAEAOw=="';

    Rect imageRect(WidgetTester tester) {
      final origin = tester.getTopLeft(find.byType(HtmlEmailView));
      return tester.getRect(find.byType(RawImage).first).shift(-origin);
    }

    testWidgets('an icon centred beside its label', (tester) async {
      // gap:10px. Chrome: the image [0,0,40,30], the label [50,5,64,20]; the
      // row is 30px tall.
      await _pump(
        tester,
        '<div style="display:flex;align-items:center;gap:10px">'
        '<img $pixel width="40" height="30"><span>Text</span></div>',
      );
      await tester.pumpAndSettle();
      expect(
        imageRect(tester),
        rectMoreOrLessEquals(const Rect.fromLTWH(0, 0, 40, 30), epsilon: 1e-3),
      );
      expect(_at(tester, 'Text'), const Offset(50, 5));
      expect(_height(tester), 30);
    });

    testWidgets('a wide image with max-width:100% fits the row', (
      tester,
    ) async {
      // width=600 height=100. Chrome: [0,0,400,100], the next paragraph at
      // 100.
      await _pump(
        tester,
        '<div style="display:flex"><img $pixel width="600" height="100" '
        'style="max-width:100%"></div><p style="margin:0">Delta</p>',
      );
      await tester.pumpAndSettle();
      expect(
        imageRect(tester),
        rectMoreOrLessEquals(
          const Rect.fromLTWH(0, 0, 400, 100),
          epsilon: 1e-3,
        ),
      );
      expect(_at(tester, 'Delta'), const Offset(0, 100));
    });

    testWidgets('a sized image in a column keeps its width', (tester) async {
      // Chrome: centred [180,0,40,30] with the label [168,30,64,20]; not
      // centred, [0,0,40,30] (its width is definite, so it is not
      // stretched).
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;align-items:center">'
        '<img $pixel width="40" height="30"><span>Text</span></div>'
        '<div style="display:flex;flex-direction:column">'
        '<img $pixel width="40" height="30"></div>',
      );
      await tester.pumpAndSettle();
      expect(
        imageRect(tester),
        rectMoreOrLessEquals(
          const Rect.fromLTWH(180, 0, 40, 30),
          epsilon: 1e-3,
        ),
      );
      expect(_at(tester, 'Text'), const Offset(168, 30));
      final second = tester.getRect(find.byType(RawImage).at(1));
      expect(second.size.width, moreOrLessEquals(40, epsilon: 1e-3));
      expect(second.size.height, moreOrLessEquals(30, epsilon: 1e-3));
      expect(_height(tester), 80);
    });

    testWidgets('two columns that wrap on a narrow screen', (tester) async {
      // flex:1 1 250px; padding:10px. Chrome: each item takes its own line
      // and grows to 400px: [0,0,400,40] and [0,40,400,40], the next
      // paragraph at 80.
      await _pump(
        tester,
        '<div style="display:flex;flex-wrap:wrap">'
        '<div style="flex:1 1 250px;padding:10px">Left column text</div>'
        '<div style="flex:1 1 250px;padding:10px">Right</div></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(
        _rect(tester, 'Left column text'),
        const Rect.fromLTWH(10, 10, 380, 20),
      );
      expect(_at(tester, 'Right'), const Offset(10, 50));
      expect(_at(tester, 'Delta'), const Offset(0, 80));
    });

    testWidgets('a full-width table beside a fixed item shrinks', (
      tester,
    ) async {
      // A width:100% table and a 100px item share 400px, shrinking in
      // proportion to their sizes. Chrome: the table 320px, the item
      // [320,0,80,...].
      await _pump(
        tester,
        '<div style="display:flex"><table style="width:100%"><tr><td>Alpha'
        '</td></tr></table><div style="width:100px">B</div></div>',
      );
      expect(_rect(tester, 'B').left, 320);
      expect(_rect(tester, 'B').width, 80);
    });
  });

  group('last baseline', () {
    testWidgets('aligns the baselines of the last lines of the items', (
      tester,
    ) async {
      // Chrome: Cc's last line on the baseline of "Bb", above the 20px
      // padding: Cc top 20.
      await _pump(
        tester,
        '<div style="display:flex;align-items:last baseline"><div '
        'style="padding-bottom:20px">Aa<br>Bb</div><div>Cc</div></div>'
        '<p style="margin:0">Dd</p>',
      );
      expect(_at(tester, 'Cc'), const Offset(32, 20));
      expect(_at(tester, 'Dd'), const Offset(0, 60));
      // Chrome: align-self:last baseline on two items of a flex-start row:
      // Ee top 10, on the baseline of the padded Cc.
      await _pump(
        tester,
        '<div style="display:flex;align-items:flex-start"><div style="'
        'font-size:32px;line-height:40px">Aa</div><div style="align-self:'
        'last baseline;padding-bottom:10px">Cc</div><div style="align-self:'
        'last baseline">Ee</div></div>',
      );
      expect(_at(tester, 'Ee').dy, 10);
    });
  });

  group('percentages in an inline-flex box', () {
    testWidgets('resolve against the box, not the line', (tester) async {
      // Chrome: 10% of the 32px box (3.2px) above Aa; with padding-left:50%
      // of the 64px box, Aa at x=80 and Bb at 112 after "Hi ".
      await _pump(
        tester,
        '<p style="margin:0">Hi <span style="display:inline-flex"><span '
        'style="padding-top:10%">Aa</span></span></p>'
        '<p style="margin:0">Dd</p>',
      );
      expect(_at(tester, 'Dd').dy, closeTo(23.2, 0.5));
      await _pump(
        tester,
        '<p style="margin:0">Hi <span style="display:inline-flex"><span '
        'style="padding-left:50%">Aa</span><span>Bb</span></span></p>',
      );
      expect(_rect(tester, 'Bb').left, closeTo(112, 0.01));
      expect(_rect(tester, 'Aa').left, closeTo(80, 0.01));
    });
  });

  group('anonymous items and display:contents', () {
    // The top-left corner of the glyphs of [text] (any paragraph).
    Offset glyphs(WidgetTester tester, String text) {
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
        final index = plain.indexOf(text);
        if (index < 0) continue;
        final box = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: index, extentOffset: index + 1),
            )
            .first;
        // The 16px glyphs are 2px below their 20px line's top.
        return paragraph.localToGlobal(Offset(box.left, box.top - 2)) - view;
      }
      throw StateError('no $text');
    }

    testWidgets('a line break stays in its anonymous item', (tester) async {
      // Chrome: both lines at x=136 (one centred item), Dd at 40.
      await _pump(
        tester,
        '<div style="display:flex;justify-content:center">Line one<br>Line '
        'two</div><p style="margin:0">Dd</p>',
      );
      expect(glyphs(tester, 'Line one'), const Offset(136, 0));
      expect(glyphs(tester, 'Line two'), const Offset(136, 20));
      expect(glyphs(tester, 'Dd'), const Offset(0, 40));
      // Chrome: City two at (50,20) beside a 40px box and a 10px gap.
      await _pump(
        tester,
        '<div style="display:flex;align-items:center;gap:10px"><div style="'
        'width:40px;height:40px"></div>Street one<br>City two</div>',
      );
      expect(glyphs(tester, 'City'), const Offset(50, 20));
    });

    testWidgets('a display:contents link hands its blocks to the container', (
      tester,
    ) async {
      // Chrome: Cd at (32,0) in a 20px box; Cd x=50 and Ef x=82.
      await _pump(
        tester,
        '<div style="display:flex"><a href="https://example.com/x" '
        'style="display:contents"><div>Ab</div><div>Cd</div></a></div>'
        '<p style="margin:0">Zz</p>',
      );
      expect(glyphs(tester, 'Cd'), const Offset(32, 0));
      expect(glyphs(tester, 'Zz'), const Offset(0, 20));
      // The blocks stay tappable as the link.
      final taps = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<div style="display:flex"><a href="https://example.com/x"'
                    ' style="display:contents"><div>Ab</div><div>Cd</div></a>'
                    '</div>',
                config: HtmlRenderConfig(
                  enableTextSelection: false,
                  links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Cd', findRichText: true));
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps, ['https://example.com/x']);
      await _pump(
        tester,
        '<div style="display:flex"><a href="https://example.com/x" '
        'style="display:contents"><span style="width:50px;display:block">Ab'
        '</span><span>Cd</span></a><div>Ef</div></div>',
      );
      expect(glyphs(tester, 'Cd'), const Offset(50, 0));
      expect(glyphs(tester, 'Ef'), const Offset(82, 0));
    });

    testWidgets('a display:contents image is not drawn; a list item hands '
        'over its children; a span stays in the text', (tester) async {
      await _pump(
        tester,
        '<div style="display:flex"><img style="display:contents" width="40" '
        'height="40" src="data:image/gif;base64,R0lGODlhAQABAAAAACw="><div>'
        'Ab</div></div><p style="margin:0">Dd</p>',
      );
      expect(glyphs(tester, 'Ab'), Offset.zero);
      expect(glyphs(tester, 'Dd'), const Offset(0, 20));
      await _pump(
        tester,
        '<ul style="display:flex;margin:0;padding:0;list-style:none">'
        '<li style="display:contents"><div>Ab</div><div>Cd</div></li></ul>',
      );
      expect(glyphs(tester, 'Cd'), const Offset(32, 0));
      // Chrome: Bb x=48, in the same anonymous item as the text around it.
      await _pump(
        tester,
        '<div style="display:flex;width:100px;flex-wrap:wrap">Aa <span '
        'style="display:contents">Bb</span> Cc Dd Ee</div>',
      );
      expect(glyphs(tester, 'Bb'), const Offset(48, 0));
    });
  });
}

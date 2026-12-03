// CSS floats placed like Chrome places them (CSS 2.1 §9.5): sized floats
// side by side and wrapping to the next line, shrink-to-fit floats,
// `clear`, block formatting contexts that hold their floats and sit beside
// them, floats that overhang their block into the blocks after it, and
// negative margins on floats.
//
// Every line is 20px tall and the test font draws every glyph 16px wide.
// The Chrome values in the comments were measured with a 16px-wide
// monospace font and `line-height:20px` in a 400px-wide `display:flow-root`
// box, so the lines break at the same words as here.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/float_flow.dart';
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
}

/// The top-left corner of [word]'s line box, relative to the view.
Offset _word(WidgetTester tester, String word) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = text.indexOf(word);
    if (index < 0) continue;
    final box = paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + word.length),
        )
        .first;
    final leading = (20 - (box.bottom - box.top)) / 2;
    return paragraph.localToGlobal(Offset(box.left, box.top - leading)) - view;
  }
  throw StateError('no paragraph with "$word"');
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

void main() {
  group('sized floats side by side', () {
    testWidgets('two 50% floats share the line', (tester) async {
      // Chrome: Alpha@0,0 Bravo@200,0 Charlie@0,20.
      await _pump(
        tester,
        '<div style="float:left;width:50%">Alpha</div>'
        '<div style="float:left;width:50%">Bravo</div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_word(tester, 'Alpha'), Offset.zero);
      expect(_word(tester, 'Bravo'), const Offset(200, 0));
      expect(_word(tester, 'Charlie'), const Offset(0, 20));
      expect(_height(tester), 40);
    });

    testWidgets('a left and a right 50% float, padding inside the share', (
      tester,
    ) async {
      // Chrome: Alpha@10,0 Bravo@200,0 Charlie@0,20.
      await _pump(
        tester,
        '<div style="float:left;width:50%;padding:0 10px;'
        'box-sizing:border-box">Alpha</div>'
        '<div style="float:right;width:50%">Bravo</div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(10, 0));
      expect(_word(tester, 'Bravo'), const Offset(200, 0));
      expect(_word(tester, 'Charlie'), const Offset(0, 20));
    });

    testWidgets('a percentage float that does not fit wraps below; the text '
        'sits beside the first', (tester) async {
      // Chrome: two 60% floats stack; Charlie@240,0.
      await _pump(
        tester,
        '<div style="float:left;width:60%;height:20px"></div>'
        '<div style="float:left;width:60%;height:20px"></div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_word(tester, 'Charlie'), const Offset(240, 0));
      expect(_height(tester), 40);
    });

    testWidgets('percentage floats on both sides', (tester) async {
      // Chrome: Alpha@120,0 Bravo@120,20 Charlie@216,20 Delta@0,40.
      await _pump(
        tester,
        '<div style="float:left;width:30%;height:40px"></div>'
        '<div style="float:right;width:30%;height:20px"></div>'
        '<p style="margin:0">Alpha Bravo Charlie Delta</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(120, 0));
      expect(_word(tester, 'Bravo'), const Offset(120, 20));
      expect(_word(tester, 'Charlie'), const Offset(216, 20));
      expect(_word(tester, 'Delta'), const Offset(0, 40));
    });

    testWidgets('three fixed floats: the third wraps below the shortest '
        'place it fits', (tester) async {
      // Chrome: Alpha@300,0 Bravo@300,20 Charlie@150,40, height 60.
      await _pump(
        tester,
        '<div style="float:left;width:150px;height:20px"></div>'
        '<div style="float:left;width:150px;height:40px"></div>'
        '<div style="float:left;width:150px;height:20px"></div>'
        '<p style="margin:0">Alpha</p><p style="margin:0">Bravo</p>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(300, 0));
      expect(_word(tester, 'Bravo'), const Offset(300, 20));
      expect(_word(tester, 'Charlie'), const Offset(150, 40));
      expect(_height(tester), 60);
    });

    testWidgets('a block after floats filling the line starts below them', (
      tester,
    ) async {
      // Chrome: Delta@200,20 (beside the third float, below the first two).
      await _pump(
        tester,
        '<div style="float:left;width:200px;height:20px"></div>'
        '<div style="float:left;width:200px;height:20px"></div>'
        '<div style="float:left;width:200px;height:20px"></div>'
        '<p style="margin:0">Delta</p>',
      );
      expect(_word(tester, 'Delta'), const Offset(200, 20));
      expect(_height(tester), 40);
    });

    testWidgets('percentage legacy float tables', (tester) async {
      // Chrome: X@300,0 Y@0,0 Alpha@100,0.
      await _pump(
        tester,
        '<table align=right width=25% cellspacing=0 cellpadding=0><tr><td>X'
        '</td></tr></table><table align=left width=25% cellspacing=0 '
        'cellpadding=0><tr><td>Y</td></tr></table>Alpha',
      );
      expect(_word(tester, 'X').dx, 300);
      expect(_word(tester, 'Y').dx, 0);
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
    });

    testWidgets('a float without a width shrinks to its content', (
      tester,
    ) async {
      // Chrome: Alpha@0,0 Bravo@80,0; a right float holding "Alpha Bravo"
      // with 4px padding and a 1px border is 186px wide: Alpha@219.
      await _pump(
        tester,
        '<div style="float:left;background:#eeeeee">Alpha</div>Bravo',
      );
      expect(_word(tester, 'Bravo'), const Offset(80, 0));
      await _pump(
        tester,
        '<div style="float:right;padding:0 4px;border:1px solid">'
        'Alpha Bravo</div>Charlie',
      );
      expect(_word(tester, 'Alpha').dx, 219);
      expect(_word(tester, 'Charlie'), Offset.zero);
    });

    testWidgets('a float with more text than the line is as wide as the line', (
      tester,
    ) async {
      // Chrome: the float fills the 400px line; Echo@0,20 India@0,40,
      // Juliet@0,60 below it.
      await _pump(
        tester,
        '<div style="float:left">Alpa Bravo Charlie Delta Echo Foxtrot Golf '
        'Hotel India</div>Juliet',
      );
      expect(_word(tester, 'Echo'), const Offset(0, 20));
      expect(_word(tester, 'India'), const Offset(0, 40));
      expect(_word(tester, 'Juliet'), const Offset(0, 60));
    });
  });

  group('clear', () {
    testWidgets('clear:left starts below the left floats', (tester) async {
      // Chrome: the float at 16 (after the collapsed margin above the
      // wrapper), Alpha@100,16, Bravo@0,116, height 152.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:100px"></div>'
        '<p style="margin:16px 0">Alpha</p>'
        '<p style="margin:16px 0;clear:left">Bravo</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 16));
      expect(_word(tester, 'Bravo'), const Offset(0, 116));
      expect(_height(tester), 152);
    });

    testWidgets('clearance absorbs the top margin of the first block', (
      tester,
    ) async {
      // Chrome: the clearing paragraph would collapse its margin with its
      // parent's, which puts it above the float's bottom, so it gets
      // clearance: its border edge at the float's bottom whatever its top
      // margin, and the float stays at the top. Alpha@0,60, height 90;
      // with a 50px margin after a 30px float, Alpha@0,30, height 50.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:60px"></div>'
        '<p style="margin:10px 0;clear:left">Alpha</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(0, 60));
      expect(_height(tester), 90);
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:30px"></div>'
        '<p style="margin:50px 0 0;clear:left">Alpha</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(0, 30));
      expect(_height(tester), 50);
    });

    testWidgets('clear:right keeps a block beside the left floats', (
      tester,
    ) async {
      // Chrome: Alpha@100,16 Bravo@100,52.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:100px"></div>'
        '<p style="margin:16px 0">Alpha</p>'
        '<p style="margin:16px 0;clear:right">Bravo</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 16));
      expect(_word(tester, 'Bravo'), const Offset(100, 52));
    });

    testWidgets('clear on each side and both', (tester) async {
      // Chrome: Alpha@100,0 Bravo@100,60 Charlie@0,100, height 120.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:100px"></div>'
        '<div style="float:right;width:100px;height:60px"></div>'
        '<p style="margin:0">Alpha</p>'
        '<p style="margin:0;clear:right">Bravo</p>'
        '<p style="margin:0;clear:both">Charlie</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Bravo'), const Offset(100, 60));
      expect(_word(tester, 'Charlie'), const Offset(0, 100));
      expect(_height(tester), 120);
    });

    testWidgets('a float that clears starts below the floats before it', (
      tester,
    ) async {
      // Chrome: Alpha@0,20 (the clearing shrink-to-fit float under the
      // first one), Bravo@100,0 beside the first.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:20px"></div>'
        '<div style="float:left;clear:left">Alpha</div>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(0, 20));
      expect(_word(tester, 'Bravo'), const Offset(100, 0));
    });

    testWidgets('<br clear=right> below a right float', (tester) async {
      // Chrome: Alpha@0,0 Bravo@0,100, height 120.
      await _pump(
        tester,
        '<div style="float:right;width:100px;height:100px"></div>'
        '<p style="margin:0">Alpha</p><br clear=right>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(_word(tester, 'Alpha'), Offset.zero);
      expect(_word(tester, 'Bravo'), const Offset(0, 100));
      expect(_height(tester), 120);
    });
  });

  group('formatting contexts', () {
    for (final (name, open, close) in [
      ('overflow:hidden', '<div style="overflow:hidden">', '</div>'),
      ('display:flow-root', '<div style="display:flow-root">', '</div>'),
      (
        'a table cell',
        '<table cellspacing=0 cellpadding=0><tr><td>',
        '</td></tr></table>',
      ),
      (
        'an inline-block',
        '<div style="display:inline-block;width:300px">',
        '</div>',
      ),
    ]) {
      testWidgets('$name holds its floats', (tester) async {
        // Chrome: Alpha@100,0 Bravo@0,60, height 80.
        await _pump(
          tester,
          '$open<img align=left width=100 height=60>Alpha$close'
          '<p style="margin:0">Bravo</p>',
        );
        // A baseline-aligned inline-block sits 1px lower than in Chrome
        // with the test font: a line with an inline box takes proportional
        // leading (a 15px strut ascent above the box's 14px baseline).
        final shift = name == 'an inline-block' ? 1.0 : 0.0;
        expect(_word(tester, 'Alpha'), Offset(100, shift));
        expect(_word(tester, 'Bravo'), Offset(0, 60 + shift));
        expect(_height(tester), 80 + shift);
      });
    }

    testWidgets('a block without one lets its float overhang the blocks '
        'after it', (tester) async {
      // Chrome: Alpha@100,0 Bravo@100,20 Charlie@100,40, height 60, with
      // and without a background on the block.
      for (final open in ['<div>', '<div style="background:#eeeeee">']) {
        await _pump(
          tester,
          '$open<div style="float:left;width:100px;height:50px"></div>'
          '<p style="margin:0">Alpha</p></div>'
          '<p style="margin:0">Bravo</p><p style="margin:0">Charlie</p>',
        );
        expect(_word(tester, 'Alpha'), const Offset(100, 0));
        expect(_word(tester, 'Bravo'), const Offset(100, 20));
        expect(_word(tester, 'Charlie'), const Offset(100, 40));
        expect(_height(tester), 60);
      }
    });

    testWidgets('a floated image in a paragraph overhangs the paragraphs '
        'after it', (tester) async {
      // Chrome: Alpha@100,16 Charlie@100,52 Delta@0,88, height 124.
      await _pump(
        tester,
        '<p><img align=left width=100 height=40>Alpha Bravo</p>'
        '<p>Charlie</p><p>Delta</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 16));
      expect(_word(tester, 'Charlie'), const Offset(100, 52));
      expect(_word(tester, 'Delta'), const Offset(0, 88));
      expect(_height(tester), 124);
    });

    testWidgets('a box with its own formatting context sits beside a float '
        'when it fits, else below it', (tester) async {
      // Chrome: Alpha@100,0 Bravo@0,50, height 70.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:50px"></div>'
        '<div style="overflow:hidden">Alpha</div>'
        '<div style="overflow:hidden;width:350px">Bravo</div>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Bravo'), const Offset(0, 50));
      expect(_height(tester), 70);
    });

    testWidgets('the text of a block with a left inset starts at the float '
        'or at its inset, whichever is further', (tester) async {
      // Chrome: Alpha@100,0 (padding-left 40) Bravo@150,20 (padding-left
      // 150) Charlie@100,40 (blockquote, margin-left 40).
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:60px"></div>'
        '<div style="padding-left:40px">Alpha</div>'
        '<div style="padding-left:150px">Bravo</div>'
        '<blockquote style="margin:0 0 0 40px">Charlie</blockquote>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Bravo'), const Offset(150, 20));
      expect(_word(tester, 'Charlie'), const Offset(100, 40));
      expect(_height(tester), 60);
    });
  });

  group('margins of floats', () {
    testWidgets('a negative bottom margin shortens the float\'s area', (
      tester,
    ) async {
      // Chrome: Alpha@100,0 Bravo@0,20.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:50px;'
        'margin-bottom:-30px"></div>Alpha<br>Bravo',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Bravo'), const Offset(0, 20));
    });

    testWidgets('a top margin moves the float down, its area starts at the '
        'margin', (tester) async {
      // Chrome: Alpha@100,0 Charlie@100,40 Delta@0,60, height 80.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:30px;margin-top:20px;'
        'background:#ff0000"></div>Alpha<br>Bravo<br>Charlie<br>Delta',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Charlie'), const Offset(100, 40));
      expect(_word(tester, 'Delta'), const Offset(0, 60));
      final flow = tester.renderObject<RenderFloatFlow>(
        find.byType(FloatFlow).first,
      );
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      expect(
        flow.firstChild!.localToGlobal(Offset.zero) - view,
        const Offset(0, 20),
      );
      expect(_height(tester), 80);
    });

    testWidgets('a negative left margin moves the float out', (tester) async {
      // Chrome: Alpha@60,0.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:30px;'
        'margin-left:-40px"></div>Alpha',
      );
      expect(_word(tester, 'Alpha'), const Offset(60, 0));
    });
  });

  group('intrinsic heights', () {
    testWidgets('match the laid-out height of text beside floats', (
      tester,
    ) async {
      // An IntrinsicHeight host or a table row asks the flow's intrinsic
      // height: the lines beside the floats, as laid out (60px), not the
      // whole paragraph narrowed beside them.
      for (final html in [
        '<img align="left" width="100" height="40">Alpha Bravo Charlie Delta '
            'Echo Foxtrot Golf Hotel',
        '<p style="margin:0">Alpha Bravo Charlie Delta Echo<img align="left" '
            'width="100" height="40"> Foxtrot Golf Hotel India</p>',
      ]) {
        await _pump(tester, html);
        final view = tester.renderObject<RenderBox>(find.byType(HtmlEmailView));
        expect(view.getMaxIntrinsicHeight(400), view.size.height, reason: html);
        expect(view.size.height, 60, reason: html);
      }
    });
  });

  group('render boxes', () {
    testWidgets('a message with floats passes the intrinsic size checks', (
      tester,
    ) async {
      debugCheckIntrinsicSizes = true;
      try {
        for (final width in [400.0, 260.0]) {
          await _pump(
            tester,
            '<div style="float:left;width:50%">Alpha</div>'
            '<div style="float:right;width:30%;margin-bottom:-10px">Bravo'
            '</div><p style="margin:16px 0">Charlie Delta Echo</p>'
            '<div style="overflow:hidden">Foxtrot</div>'
            '<p style="clear:left">Golf</p>'
            '<div><div style="float:left;width:100px;height:50px;'
            'margin-top:5px"></div><p style="margin:0">Hotel</p></div>'
            '<blockquote>India Juliet Kilo</blockquote>'
            '<div style="display:inline-block;width:150px">'
            '<div style="float:right">Lima</div>Mike</div>',
            width: width,
          );
          expect(tester.takeException(), isNull);
        }
      } finally {
        debugCheckIntrinsicSizes = false;
      }
    });

    testWidgets('a float overhanging a block is hit and painted over the '
        'blocks after it', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: FloatFlow.column(
                children: [
                  FloatFlow.column(
                    children: [
                      FloatFlowItem(
                        float: 'left',
                        width: 100,
                        child: GestureDetector(
                          onTap: () => taps++,
                          child: const ColoredBox(
                            color: Color(0xff0000ff),
                            child: SizedBox(width: 100, height: 60),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                  ),
                  const ColoredBox(
                    color: Color(0xffff0000),
                    child: SizedBox(height: 20),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final outer = tester.renderObject<RenderFloatFlow>(
        find.byType(FloatFlow).first,
      );
      // The inner flow ends at its 20px block; its float reaches 60.
      expect(outer.size.height, 60);
      // The second block starts at 20, under the float's lower part.
      await tester.tapAt(const Offset(50, 30));
      expect(taps, 1);
    });
  });

  group('a float met inside a paragraph', () {
    testWidgets('after a line break starts on the next line', (tester) async {
      // Chrome: Charlie@192,0, Delta@320,0, Echo@0,20, Hotel@0,40,
      // Kilo@0,60, height 80.
      await _pump(
        tester,
        'Alpha Bravo Charlie Delta<br><img align="right" width="100" '
        'height="40">Echo Foxtrot Golf Hotel India Juliet Kilo Lima Mike '
        'November',
      );
      expect(_word(tester, 'Charlie'), const Offset(192, 0));
      expect(_word(tester, 'Delta'), const Offset(320, 0));
      expect(_word(tester, 'Echo'), const Offset(0, 20));
      expect(_word(tester, 'Hotel'), const Offset(0, 40));
      expect(_word(tester, 'Kilo'), const Offset(0, 60));
      expect(_height(tester), 80);
    });

    testWidgets('is placed on the line that holds it', (tester) async {
      // Chrome: the float met after 14 words is at y=60, the line where
      // it is met: Mike@0,60, Oscar@0,80, Romeo@0,100.
      await _pump(
        tester,
        '<p style="margin:0">Alpha Bravo Charlie Delta Echo Foxtrot Golf '
        'Hotel India Juliet Kilo Lima Mike November <img align="right" '
        'width="100" height="40">Oscar Papa Quebec Romeo Sierra Tango '
        'Uniform Victor</p>',
      );
      expect(_word(tester, 'Charlie'), const Offset(192, 0));
      expect(_word(tester, 'Mike'), const Offset(0, 60));
      expect(_word(tester, 'Oscar'), const Offset(0, 80));
      expect(_word(tester, 'Romeo'), const Offset(0, 100));
    });

    testWidgets('a left float in the first line moves the lines after it', (
      tester,
    ) async {
      // Chrome: Alpha@0,0, Echo@100,20.
      await _pump(
        tester,
        'Alpha Bravo Charlie Delta Echo Foxtrot <img align="left" '
        'width="100" height="40"> Golf Hotel India Juliet',
      );
      expect(_word(tester, 'Alpha'), const Offset(0, 0));
      expect(_word(tester, 'Echo'), const Offset(100, 20));
    });

    testWidgets('leaves nothing in the copied text', (tester) async {
      String? clipboard;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    'Alpha Bravo <img align="left" width="100" height="40">'
                    'Charlie',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      Actions.invoke(
        tester.element(find.byType(RichText).first),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
      expect(clipboard, 'Alpha Bravo Charlie');
    });
  });

  group('float tables without a width', () {
    testWidgets('take the width of their content', (tester) async {
      // Chrome: Bravo@80,0, Charlie@176,0, Echo@0,20, height 40 (also with
      // float:left).
      for (final table in [
        '<table align="left" cellpadding="0" cellspacing="0">',
        '<table style="float:left" cellpadding="0" cellspacing="0">',
      ]) {
        await _pump(
          tester,
          '$table<tr><td>Alpha</td></tr></table>Bravo Charlie Delta Echo '
          'Foxtrot Golf',
        );
        expect(_word(tester, 'Bravo'), const Offset(80, 0));
        expect(_word(tester, 'Charlie'), const Offset(176, 0));
        expect(_word(tester, 'Echo'), const Offset(0, 20));
        expect(_height(tester), 40);
      }
    });

    testWidgets('a header row of a logo and a navigation table', (
      tester,
    ) async {
      // Chrome: the 150px logo on the left, "Alpha | Bravo" on the right
      // of the same line (Bravo@320,0).
      await _pump(
        tester,
        '<table align="left" width="150" cellpadding="0" cellspacing="0">'
        '<tr><td>Logo</td></tr></table><table align="right" cellpadding="0" '
        'cellspacing="0"><tr><td>Alpha | Bravo</td></tr></table>',
      );
      expect(_word(tester, 'Bravo'), const Offset(320, 0));
      expect(_height(tester), 20);
    });

    testWidgets('two of them share the line with the text after them', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table align="left" cellpadding="0" cellspacing="0"><tr><td>Alpha '
        'Bravo</td></tr></table><table align="left" cellpadding="0" '
        'cellspacing="0"><tr><td>Charlie</td></tr></table>'
        '<p style="margin:0">Delta</p>',
      );
      // Chrome: Charlie@176,0, Delta@288,0, height 20.
      expect(_word(tester, 'Charlie'), const Offset(176, 0));
      expect(_word(tester, 'Delta'), const Offset(288, 0));
      expect(_height(tester), 20);
    });
  });

  group('justified text beside a float', () {
    testWidgets('justifies every line but the last of the paragraph', (
      tester,
    ) async {
      // Chrome: on the line at y=20, beside the float, Delta@234 and
      // Echo@336 (the line spread to the float's edge).
      await _pump(
        tester,
        '<img align="left" width="100" height="40"><p style="margin:0;'
        'text-align:justify">Alpha Bravo Charlie Delta Echo Foxtrot Golf '
        'Hotel India Juliet Kilo Lima</p>',
      );
      expect(_word(tester, 'Bravo').dx, closeTo(320, 0.6));
      expect(_word(tester, 'Delta').dx, closeTo(234, 0.6));
      expect(_word(tester, 'Echo').dx, closeTo(336, 0.6));
      // The paragraph's last line stays at the start.
      expect(_word(tester, 'Lima').dx, 192);
    });
  });

  group('floated images and links', () {
    testWidgets('a percentage width is of the line, and text wraps beside '
        'it', (tester) async {
      // Chrome: Alpha@200,0, Charlie@200,20, Delta@0,40, Hotel@0,60.
      await _pump(
        tester,
        '<img style="float:left;width:50%" height="40">Alpha Bravo Charlie '
        'Delta Echo Foxtrot Golf Hotel',
      );
      expect(_word(tester, 'Alpha'), const Offset(200, 0));
      expect(_word(tester, 'Charlie'), const Offset(200, 20));
      expect(_word(tester, 'Delta'), const Offset(0, 40));
      expect(_word(tester, 'Hotel'), const Offset(0, 60));
      expect(_height(tester), 80);
    });
  });
}

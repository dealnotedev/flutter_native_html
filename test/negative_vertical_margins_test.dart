// Negative vertical margins pull the content after them up (CSS 2.1
// §8.3.1: a collapsed margin is the largest positive plus the most
// negative margin), on blocks, block images, inside inline-blocks and
// bordered boxes and beside floats. Every line is 20px tall; the Chrome
// values in the comments were measured in a 400px-wide `display:flow-root`
// box, so the leading margin is inside it as here.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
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

Offset _at(WidgetTester tester, String text) =>
    tester.getTopLeft(find.textContaining(text, findRichText: true).first) -
    tester.getTopLeft(find.byType(HtmlEmailView));

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

void main() {
  group('block images', () {
    testWidgets('a percentage top margin resolves against the width', (
      tester,
    ) async {
      // Chrome: the image at 76 (Alpha 16..36, then max(16, 10% of 400)),
      // Bravo@0,112, height 148.
      await _pump(
        tester,
        '<p style="margin:16px 0">Alpha</p>'
        '<img style="display:block;margin-top:10%" width=50 height=20>'
        '<p style="margin:16px 0">Bravo</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, 112));
      expect(_height(tester), 148);
    });

    testWidgets('a negative top margin pulls the image up', (tester) async {
      // Chrome: the image at 22 (36 + 16 - 30), Bravo@0,58, height 94.
      await _pump(
        tester,
        '<p style="margin:16px 0">Alpha</p>'
        '<img style="display:block;margin-top:-30px" width=50 height=20>'
        '<p style="margin:16px 0">Bravo</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, 58));
      expect(_height(tester), 94);
    });
  });

  group('blocks', () {
    testWidgets('a negative bottom margin pulls the next block up', (
      tester,
    ) async {
      // Chrome: Bravo@0,10, height 30.
      await _pump(
        tester,
        '<p style="margin:0 0 -10px">Alpha</p><p style="margin:0">Bravo</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, 10));
      expect(_height(tester), 30);
    });

    testWidgets('negative margins collapse through a wrapper: the most '
        'negative wins', (tester) async {
      // Chrome: Bravo@0,-10 (20 - 30), Charlie@0,10.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p><div style="margin-top:-30px">'
        '<p style="margin:-5px 0 0">Bravo</p></div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(0, -10));
      expect(_at(tester, 'Charlie'), const Offset(0, 10));
    });

    testWidgets('a card pulled over a hero', (tester) async {
      // Chrome: the card's box at 20,50 (360x22), Card@21,51, After@0,72,
      // height 92.
      await _pump(
        tester,
        '<div style="height:100px;background:#cccccc"></div>'
        '<div style="margin:-50px 20px 0;background:#ffffff;'
        'border:1px solid">Card</div><p style="margin:0">After</p>',
      );
      expect(_at(tester, 'Card'), const Offset(21, 51));
      expect(_at(tester, 'After'), const Offset(0, 72));
      expect(_height(tester), 92);
    });

    testWidgets('a negative bottom margin of the last child shortens a '
        'bordered box', (tester) async {
      // Chrome: Bravo@1,21, the box ends at 27, Charlie@0,27, height 47.
      await _pump(
        tester,
        '<div style="border:1px solid"><p style="margin:0">Alpha</p>'
        '<p style="margin:0 0 -15px">Bravo</p></div>'
        '<p style="margin:0">Charlie</p>',
      );
      expect(_at(tester, 'Bravo'), const Offset(1, 21));
      expect(_at(tester, 'Charlie'), const Offset(0, 27));
      expect(_height(tester), 47);
    });

    testWidgets('inside an inline-block a net negative margin overlaps the '
        'blocks', (tester) async {
      // Chrome: Alpha@0,16 Bravo@0,12, height 32.
      await _pump(
        tester,
        '<div style="display:inline-block;width:200px">'
        '<p style="margin:16px 0">Alpha</p><p style="margin:-40px 0 0">Bravo'
        '</p></div>',
      );
      expect(_at(tester, 'Alpha'), const Offset(0, 16));
      expect(_at(tester, 'Bravo'), const Offset(0, 12));
      expect(_height(tester), 32);
    });

    testWidgets('beside a float', (tester) async {
      // Chrome: Alpha@100,0 Bravo@100,-10 Charlie@0,40, height 60.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:40px"></div>'
        '<p style="margin:0">Alpha</p><p style="margin:-30px 0 0">Bravo</p>'
        '<p style="margin:30px 0 0">Charlie</p>',
      );
      expect(_at(tester, 'Alpha'), const Offset(100, 0));
      expect(_at(tester, 'Bravo'), const Offset(100, -10));
      expect(_at(tester, 'Charlie'), const Offset(0, 40));
      expect(_height(tester), 60);
    });
  });
}

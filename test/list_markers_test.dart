// List markers against Chrome 156: the counter styles of list-style-type,
// the marker chosen by the computed type rather than the tag, the numbers
// of a list (start, reversed, value, items behind wrappers), the type
// attributes, list-style-position: inside, list-style-image and the
// list-style shorthand, and markers that follow the item's colour and
// size.
//
// Lines are 20px (`font: 16px/20px`) in a 400px view; the test font draws
// every glyph one em wide with a 12px ascent.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/list_counter_styles.dart';
import 'package:flutter_native_html/src/rendering/handlers/list_item_ordinals.dart';
import 'package:flutter_native_html/src/rendering/layout/list_item.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) async {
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
                config: config,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The texts of the outside text markers, top to bottom.
List<String> _markers(WidgetTester tester) {
  final finder = find.descendant(
    of: find.byType(CssListItemBox),
    matching: find.byType(Text),
  );
  final markers = [
    for (final element in finder.evaluate())
      if ((element.widget as Text).data != null)
        (
          text: (element.widget as Text).data ?? '',
          top: tester
              .getTopLeft(find.byElementPredicate((e) => e == element))
              .dy,
        ),
  ]..sort((a, b) => a.top.compareTo(b.top));
  return [for (final marker in markers) marker.text];
}

List<CssMarkerSymbol> _symbols(WidgetTester tester) => [
  for (final symbol in tester.widgetList<CssListMarkerSymbol>(
    find.byType(CssListMarkerSymbol),
  ))
    symbol.symbol,
];

RenderParagraph _paragraph(WidgetTester tester, String text) => tester
    .renderObjectList<RenderParagraph>(
      find.textContaining(text, findRichText: true),
    )
    .last;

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

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF33AA66),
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

String _text(String type, int value) =>
    switch (CssCounterStyles.markerFor(type, value)) {
      CssTextMarker(:final text) => text,
      final other => '$other',
    };

void main() {
  late String icon; // 10x10
  setUpAll(() async {
    icon = await _pngDataUri(10, 10);
  });

  group('counter styles', () {
    test('numeric and alphabetic styles', () {
      // Chrome 156 draws these markers for these values.
      expect(_text('decimal', 7), '7. ');
      expect(_text('decimal', -3), '-3. ');
      expect(_text('decimal-leading-zero', 7), '07. ');
      expect(_text('decimal-leading-zero', 12), '12. ');
      expect(_text('decimal-leading-zero', -5), '-5. ');
      expect(_text('lower-alpha', 1), 'a. ');
      expect(_text('lower-latin', 27), 'aa. ');
      expect(_text('upper-alpha', 28), 'AB. ');
      expect(_text('upper-latin', 3), 'C. ');
      expect(_text('lower-alpha', 0), '0. ');
      expect(_text('lower-greek', 1), 'α. ');
      expect(_text('lower-greek', 24), 'ω. ');
      expect(_text('lower-greek', 25), 'αα. ');
      expect(_text('arabic-indic', 42), '٤٢. ');
      expect(_text('persian', 42), '۴۲. ');
      expect(_text('devanagari', 42), '४२. ');
      expect(_text('thai', 42), '๔๒. ');
      expect(_text('cjk-decimal', 10), '一〇、');
      expect(_text('hiragana', 1), 'あ、');
      expect(_text('katakana', 2), 'イ、');
      expect(_text('hiragana-iroha', 1), 'い、');
      expect(_text('katakana-iroha', 3), 'ハ、');
    });

    test('additive styles and their ranges', () {
      expect(_text('lower-roman', 4), 'iv. ');
      expect(_text('upper-roman', 1994), 'MCMXCIV. ');
      expect(_text('upper-roman', 4000), '4000. ');
      expect(_text('lower-roman', 0), '0. ');
      expect(_text('armenian', 2024), 'ՍԻԴ. ');
      expect(_text('lower-armenian', 1), 'ա. ');
      expect(_text('georgian', 1), 'ა. ');
      expect(_text('georgian', 2024), 'ცკდ. ');
      expect(_text('hebrew', 15), 'טו. ');
      expect(_text('hebrew', 16), 'טז. ');
      expect(_text('hebrew', 21), 'כא. ');
    });

    test('CJK longhand styles', () {
      expect(_text('cjk-ideographic', 0), '零、');
      expect(_text('cjk-ideographic', 10), '十、');
      expect(_text('cjk-ideographic', 11), '十一、');
      expect(_text('cjk-ideographic', 101), '一百零一、');
      expect(_text('cjk-ideographic', 110), '一百一十、');
      expect(_text('cjk-ideographic', 1010), '一千零一十、');
      expect(_text('cjk-ideographic', -3), '負三、');
      expect(_text('cjk-ideographic', 10000), '一〇〇〇〇、');
      expect(_text('korean-hangul-formal', 11), '일십일, ');
      expect(_text('korean-hangul-formal', 110), '일백일십, ');
      expect(_text('japanese-informal', 11), '十一、');
      expect(_text('japanese-informal', 1100), '千百、');
      expect(_text('korean-hanja-informal', 11), '十一, ');
    });

    test('bullets, strings, none and unknown names', () {
      expect(
        CssCounterStyles.markerFor('disc', 1),
        const CssSymbolMarker(CssMarkerSymbol.disc),
      );
      expect(
        CssCounterStyles.markerFor('square', 1),
        const CssSymbolMarker(CssMarkerSymbol.square),
      );
      expect(_text('disclosure-closed', 1), '▸ ');
      expect(_text('disclosure-open', 1), '▾ ');
      expect(_text('"→ "', 1), '→ ');
      expect(_text('"disc"', 1), 'disc');
      expect(CssCounterStyles.markerFor('none', 1), isNull);
      // Chrome: an unknown counter style counts in decimal.
      expect(_text('no-such-style', 3), '3. ');
    });
  });

  group('the marker comes from the computed type', () {
    testWidgets('not from the tag', (tester) async {
      await _pump(
        tester,
        '<ol style="list-style-type:disc"><li>A</li></ol>'
        '<ul style="list-style-type:decimal"><li>B</li><li>C</li></ul>'
        '<ul style="list-style-type:upper-roman"><li>D</li></ul>',
      );
      expect(_symbols(tester), [CssMarkerSymbol.disc]);
      expect(_markers(tester), ['1. ', '2. ', 'I. ']);
    });

    testWidgets('an inherited none does not hide a nested list\'s markers', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="list-style:none"><li>A<ol><li>B</li></ol>'
        '<ul><li>C</li></ul></li></ul>'
        '<div style="list-style-type:none"><ul><li>D</li></ul></div>',
      );
      // Chrome: the lists carry their own UA types: "1." for B, a circle
      // for C (a list in a list) and a disc for D.
      expect(_markers(tester), ['1. ']);
      expect(_symbols(tester), [CssMarkerSymbol.circle, CssMarkerSymbol.disc]);
    });

    testWidgets('string markers and decimal-leading-zero', (tester) async {
      await _pump(
        tester,
        '<ul style="list-style-type:\'→ \'"><li>A</li></ul>'
        '<ol style="list-style-type:decimal-leading-zero"><li>B</li></ol>'
        '<ol style="list-style-type:lower-greek"><li>C</li><li>D</li></ol>',
      );
      expect(_markers(tester), ['→ ', '01. ', 'α. ', 'β. ']);
    });
  });

  group('numbering', () {
    testWidgets('start, value and reversed', (tester) async {
      await _pump(
        tester,
        '<ol start="5"><li>a</li><li>b</li></ol>'
        '<ol><li value="10">c</li><li>d</li></ol>'
        '<ol reversed><li>e</li><li>f</li><li>g</li></ol>'
        '<ol reversed start="10"><li>h</li><li>i</li></ol>'
        '<ol start="-2"><li>j</li></ol>',
      );
      // Chrome 156.
      expect(_markers(tester), [
        '5. ',
        '6. ',
        '10. ',
        '11. ',
        '3. ',
        '2. ',
        '1. ',
        '10. ',
        '9. ',
        '-2. ',
      ]);
    });

    testWidgets('items behind wrappers count with their list', (tester) async {
      await _pump(
        tester,
        '<ol><div><li>a</li><li>b</li></div><li>c</li></ol>'
        '<ol style="list-style:none"><div><li>d</li></div></ol>',
      );
      // Chrome numbers a, b, c 1 to 3, and the inherited none hides the
      // wrapped item's marker.
      expect(_markers(tester), ['1. ', '2. ', '3. ']);
      expect(_symbols(tester), isEmpty);
    });

    testWidgets('items of another display are not counted', (tester) async {
      await _pump(
        tester,
        '<ol><li>A</li><li style="display:block">B</li><li>C</li>'
        '<li style="display:none">D</li><li>E</li></ol>',
      );
      // Chrome 156: "1. A", B without a marker, "2. C", "3. E".
      expect(_markers(tester), ['1. ', '2. ', '3. ']);
    });

    testWidgets('a nested list numbers its own items', (tester) async {
      await _pump(
        tester,
        '<ol><li>a<ol><li>x</li><li>y</li></ol></li><li>b</li></ol>',
      );
      expect(_markers(tester), ['1. ', '1. ', '2. ', '2. ']);
    });

    testWidgets('list items outside a list count among their siblings', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div style="list-style-type:decimal;padding-left:40px">'
        '<div style="display:list-item">a</div>'
        '<div style="display:list-item">b</div></div>',
      );
      expect(_markers(tester), ['1. ', '2. ']);
    });

    testWidgets('a long list is numbered in one pass', (tester) async {
      final items = List.generate(400, (i) => '<li>item <b>$i</b></li>');
      final before = ListItemOrdinals.debugVisitedElements;
      await _pump(tester, '<ol>${items.join()}</ol>');
      final markers = _markers(tester);
      expect(markers.first, '1. ');
      expect(markers.last, '400. ');
      // Each of the 800 elements is visited once, not once per item that
      // asks for its number (320,000 visits).
      expect(ListItemOrdinals.debugVisitedElements - before, 800);
    });
  });

  group('type attributes', () {
    testWidgets('ol type 1 a A i I', (tester) async {
      await _pump(
        tester,
        '<ol type="1"><li>a</li></ol><ol type="a"><li>b</li></ol>'
        '<ol type="A"><li>c</li></ol><ol type="i" start="4"><li>d</li></ol>'
        '<ol type="I" start="9"><li>e</li></ol>',
      );
      expect(_markers(tester), ['1. ', 'a. ', 'A. ', 'iv. ', 'IX. ']);
    });

    testWidgets('ul and li type disc circle square', (tester) async {
      await _pump(
        tester,
        '<ul type="square"><li>a</li><li type="circle">b</li></ul>'
        '<ol><li type="disc">c</li><li>d</li></ol>',
      );
      expect(_symbols(tester), [
        CssMarkerSymbol.square,
        CssMarkerSymbol.circle,
        CssMarkerSymbol.disc,
      ]);
      // The disc item still counts: d is the second item.
      expect(_markers(tester), ['2. ']);
    });
  });

  group('list-style-position: inside', () {
    // Chrome 156 (Arial 16px): the text follows a disc at 21.33px, a "1. "
    // at 17.79px (the marker's own width) and, after a block child, on the
    // next line. With the test font: the disc and its 1em margin take
    // 4 + 16 = 20px, "1. " 48px.
    testWidgets('the marker is the first box of the first line', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0;padding:0;list-style-position:inside">'
        '<li>Alpha</li></ul>'
        '<ol style="margin:0;padding:0;list-style-position:inside">'
        '<li>Bravo</li>'
        '</ol>',
      );
      expect(_glyphs(tester, 'Alpha').left, 20);
      expect(_glyphs(tester, 'Bravo').left, 48);
      expect(find.byType(CssListItemBox), findsNothing);
    });

    testWidgets('white space after the marker collapses', (tester) async {
      await _pump(
        tester,
        '<ol style="margin:0;padding:0;list-style-position:inside">'
        '<li>   Alpha</li></ol>',
      );
      expect(_glyphs(tester, 'Alpha').left, 48);
    });

    testWidgets('a block child starts on the line after the marker', (
      tester,
    ) async {
      await _pump(
        tester,
        '<ul style="margin:0;padding:0;list-style-position:inside">'
        '<li><p style="margin:0">Alpha</p></li></ul>',
      );
      expect(_glyphs(tester, 'Alpha').left, 0);
      // The glyphs are 16px tall, centred in the second 20px line.
      expect(_glyphs(tester, 'Alpha').top, 22);
    });
  });

  group('list-style-image', () {
    testWidgets('an image marker ends 7px before the content', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0;list-style-image:url($icon)"><li>Alpha</li>'
        '</ul>',
      );
      await _settleImages(tester);
      final image = tester.getRect(find.byType(RawImage));
      // Chrome: the 10px image ends 7px before the text, its bottom on the
      // baseline (14px).
      expect(image, const Rect.fromLTRB(23, 4, 33, 14));
      expect(_symbols(tester), isEmpty);
    });

    testWidgets('a blocked image falls back to the type', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0;list-style:square url(https://example.com/b.png)">'
        '<li>Alpha</li></ul>',
      );
      // Remote images are blocked by default: the square shows instead.
      expect(_symbols(tester), [CssMarkerSymbol.square]);
    });

    testWidgets('the shorthand sets type, position and image', (tester) async {
      await _pump(
        tester,
        '<ul style="margin:0;padding:0;list-style:square inside">'
        '<li>Alpha</li></ul>'
        '<ul style="list-style:inside;list-style-type:circle"><li>B</li>'
        '</ul>',
      );
      expect(_symbols(tester), [
        CssMarkerSymbol.square,
        CssMarkerSymbol.circle,
      ]);
      expect(_glyphs(tester, 'Alpha').left, 20);
    });
  });

  group('the marker follows the item\'s style', () {
    testWidgets('colour and size', (tester) async {
      await _pump(
        tester,
        '<ol style="margin:0"><li style="color:#ff0000;font-size:24px;'
        'font-weight:bold;text-decoration:underline">Alpha</li></ol>'
        '<ul><li style="color:#0000ff;font-size:32px">Bravo</li></ul>',
      );
      final number = tester.widget<Text>(find.text('1. '));
      expect(number.style!.color, const Color(0xffff0000));
      expect(number.style!.fontSize, 24);
      expect(number.style!.fontWeight, FontWeight.bold);
      // A marker is not part of the line its item decorates.
      expect(number.style!.decoration, TextDecoration.none);
      final disc = tester.widget<CssListMarkerSymbol>(
        find.byType(CssListMarkerSymbol),
      );
      expect(disc.color, const Color(0xff0000ff));
      // Chrome: from the 24px ascent, a 8px bullet ((16 + 1) ~/ 2).
      expect(disc.size, 8);
    });
  });
}

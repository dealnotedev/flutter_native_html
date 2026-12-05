// Text wraps around floats line by line (CSS 2.1 §9.5): the line boxes
// next to a float are shortened, those below it take the full width again,
// in the block that holds the float and in the blocks after it, in table
// cells and nested blocks.
//
// Every line is 20px tall and the test font draws every glyph 16px wide.
// The Chrome values in the comments were measured with a 16px-wide
// monospace font (Courier New at 26.667px) and `line-height:20px`, so the
// lines break at the same words as here.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/float_flow.dart';
import 'package:flutter_native_html/src/rendering/layout/float_text_wrap.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';
import 'support/test_images.dart';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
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
                config: config,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The top-left corner of [word]'s glyphs, relative to the view.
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
    // The line box: the glyph box and the line's half-leading.
    final leading = (20 - (box.bottom - box.top)) / 2;
    return paragraph.localToGlobal(Offset(box.left, box.top - leading)) - view;
  }
  throw StateError('no paragraph with "$word"');
}

/// The first float of the document: its margin box, relative to the view.
/// The first float of the first flow (a float met in a line of text
/// follows the paragraph that holds it).
RenderBox _firstFloat(WidgetTester tester) {
  final flow = tester.renderObject<RenderFloatFlow>(
    find.byType(FloatFlow).first,
  );
  for (var box = flow.firstChild; box != null; box = flow.childAfter(box)) {
    if ((box.parentData! as FloatFlowParentData).float != null) return box;
  }
  return flow.firstChild!;
}

Rect _float(WidgetTester tester) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  final box = _firstFloat(tester);
  return (box.localToGlobal(Offset.zero) - view) & box.size;
}

/// The box inside the first float's margins, relative to the view.
Rect _floatContent(WidgetTester tester) {
  final view = tester.getTopLeft(find.byType(HtmlEmailView));
  final box = (_firstFloat(tester) as RenderPadding).child!;
  return (box.localToGlobal(Offset.zero) - view) & box.size;
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

void main() {
  testWidgets('a float anchored in RTL text uses its visual line start', (
    tester,
  ) async {
    await _pump(
      tester,
      '<p dir="rtl">שלום<span style="float:left;width:48px">עוגן</span> עולם</p>',
      width: 375,
      config: const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
    );
    expect(tester.takeException(), isNull);
    expect(_word(tester, 'עוגן').dx, lessThan(_word(tester, 'שלום').dx));
  });
  group('lines beside a float', () {
    testWidgets('an align=left image shortens the lines beside it only', (
      tester,
    ) async {
      // Chrome: Alpha@100,0 Charlie@100,20 Foxtrot@0,40, height 60.
      await _pump(
        tester,
        '<img align=left width=100 height=40>'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Bravo'), const Offset(196, 0));
      expect(_word(tester, 'Charlie'), const Offset(100, 20));
      expect(_word(tester, 'Echo'), const Offset(324, 20));
      expect(_word(tester, 'Foxtrot'), const Offset(0, 40));
      expect(_word(tester, 'Hotel'), const Offset(208, 40));
      expect(_height(tester), 60);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a float:left image wraps the text like align=left', (
      tester,
    ) async {
      // Chrome: Alpha@100,0 Foxtrot@0,40.
      await _pump(
        tester,
        '<img style="float:left" width=100 height=40>'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Foxtrot'), const Offset(0, 40));
    });

    testWidgets('the paragraphs after the float wrap around it too', (
      tester,
    ) async {
      // Chrome: Alpha@100,16 Charlie@100,52 Delta@0,88, height 124.
      await _pump(
        tester,
        '<p style="margin:16px 0"><img align=left width=100 height=40>'
        'Alpha Bravo</p><p style="margin:16px 0">Charlie</p>'
        '<p style="margin:16px 0">Delta</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 16));
      expect(_word(tester, 'Charlie'), const Offset(100, 52));
      expect(_word(tester, 'Delta'), const Offset(0, 88));
      expect(_height(tester), 124);
    });

    testWidgets('inside a table cell', (tester) async {
      // Chrome: Alpha@100,0 Charlie@100,20 Delta@0,40 Echo@0,60,
      // height 80: the cell holds the float.
      await _pump(
        tester,
        '<table cellspacing=0 cellpadding=0><tr><td width=300>'
        '<img align=left width=100 height=40>Alpha Bravo Charlie Delta'
        '</td></tr></table><p style="margin:0">Echo</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Charlie'), const Offset(100, 20));
      expect(_word(tester, 'Delta'), const Offset(0, 40));
      expect(_word(tester, 'Echo'), const Offset(0, 60));
      expect(_height(tester), 80);
    });

    testWidgets('in nested blocks, at the float edge or their own inset', (
      tester,
    ) async {
      // Chrome: Alpha@100,0 Bravo@100,20 Charlie@100,40 Delta@0,60.
      await _pump(
        tester,
        '<img align=left width=100 height=50>'
        '<div style="padding-left:20px"><p style="margin:0">Alpha</p>'
        '<div><p style="margin:0">Bravo</p></div></div>'
        '<p style="margin:0">Charlie</p><p style="margin:0">Delta</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Bravo'), const Offset(100, 20));
      expect(_word(tester, 'Charlie'), const Offset(100, 40));
      expect(_word(tester, 'Delta'), const Offset(0, 60));
      expect(_height(tester), 80);
    });

    testWidgets('a bordered, padded block beside a float', (tester) async {
      // Chrome: Alpha@100,2 Charlie@100,22 Echo@12,42, height 64: the
      // block's lines start at the float or at its own content edge, below
      // its 2px top border.
      await _pump(
        tester,
        '<div style="float:left;width:100px;height:40px"></div>'
        '<div style="border:2px solid;padding:0 20px 0 10px">'
        'Alpha Bravo Charlie Delta Echo Foxtrot</div>',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 2));
      expect(_word(tester, 'Charlie'), const Offset(100, 22));
      expect(_word(tester, 'Echo'), const Offset(12, 42));
      expect(_height(tester), 64);
    });

    testWidgets('hspace and vspace widen the float\'s margin box', (
      tester,
    ) async {
      // Chrome: the image at 10,5; Alpha@120,0 Echo@120,40 Hotel@0,60
      // Lima@0,80, height 100.
      await _pump(
        tester,
        '<img align=left width=100 height=40 hspace=10 vspace=5>'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel India Juliet '
        'Kilo Lima',
      );
      expect(_float(tester), const Rect.fromLTWH(0, 0, 120, 50));
      expect(_floatContent(tester), const Rect.fromLTWH(10, 5, 100, 40));
      expect(_word(tester, 'Alpha'), const Offset(120, 0));
      expect(_word(tester, 'Echo'), const Offset(120, 40));
      expect(_word(tester, 'Hotel'), const Offset(0, 60));
      expect(_word(tester, 'Lima'), const Offset(0, 80));
      expect(_height(tester), 100);
    });

    testWidgets(
      'a floated image resolves its spacing against its containing block',
      (tester) async {
        final links = <String>[];
        for (final (width, imageLeft, imageTop, wrapX, clearY) in [
          (400, 110.0, 40.0, 210.0, 120.0),
          (280, 78.8, 28.0, 175.8, 96.0),
        ]) {
          await _pump(
            tester,
            '<div style="width:${width}px">'
            '<a href="https://example.test/play">'
            '<img src="$kEncodedPixelPngbf780" width="90" height="40" '
            'style="float:left;padding-left:25%;padding-top:5%;'
            'margin:5% 2.5% 10% calc(1% + 6px)"></a>'
            '<p style="margin:0">Alpha</p>'
            '<p style="margin:0;clear:both">Below</p></div>',
            width: 420,
            config: HtmlRenderConfig(
              enableTextSelection: false,
              pauseOffscreenImageAnimations: false,
              onLinkTap: (url, _) => links.add(url),
            ),
          );
          await tester.pump();

          final view = tester.getTopLeft(find.byType(HtmlEmailView));
          final image = tester.getRect(find.byType(Image)).shift(-view);
          expect(image.left, closeTo(imageLeft, 0.02));
          expect(image.top, imageTop);
          expect(image.width, closeTo(90, 0.02));
          expect(image.height, 40);
          expect(_word(tester, 'Alpha').dx, closeTo(wrapX, 0.02));
          expect(_word(tester, 'Below'), Offset(0, clearY));

          // Both the bitmap and the padding belong to the link. The margins do
          // not, and the old unpadded position no longer catches taps.
          links.clear();
          await tester.tapAt(view + image.center);
          await tester.tapAt(view + Offset(image.left - 8, image.center.dy));
          await tester.pump(const Duration(seconds: 1));
          expect(links, List.filled(2, 'https://example.test/play'));

          links.clear();
          await tester.tapAt(view + Offset(2, image.center.dy));
          await tester.tapAt(view + Offset(image.center.dx, 2));
          await tester.tapAt(view + Offset(image.right + 2, image.center.dy));
          await tester.pump(const Duration(seconds: 1));
          expect(links, isEmpty);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('a right floated image caps its percent width after sizing', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$kEncodedPixelPngbf780" '
        'style="float:right;width:50%;max-width:120px;height:40px;'
        'padding-left:20%;border:2px solid black;'
        'margin:5% 2.5% 10% calc(1% + 6px)">'
        '<p style="margin:0">Alpha</p>'
        '<p style="margin:0;clear:both">Below</p>',
        config: const HtmlRenderConfig(
          enableTextSelection: false,
          pauseOffscreenImageAnimations: false,
        ),
      );
      await tester.pump();

      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      expect(
        tester.getRect(find.byType(Image)).shift(-view),
        const Rect.fromLTWH(268, 22, 120, 40),
      );
      expect(_word(tester, 'Alpha'), Offset.zero);
      expect(_word(tester, 'Below'), const Offset(0, 104));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a right float shortens the lines on the right', (
      tester,
    ) async {
      // Chrome: Alpha@220,0 (right-aligned in the 300px beside the float).
      await _pump(
        tester,
        '<img align=right width=100 height=40>'
        '<p style="margin:0;text-align:right">Alpha</p>',
      );
      expect(_word(tester, 'Alpha'), const Offset(220, 0));
    });

    testWidgets('a left and a right float of different heights', (
      tester,
    ) async {
      // Chrome: Alpha@100,0 Charlie@100,20 Delta@0,40 Foxtrot@176,40
      // Golf@0,60 Juliet@272,60, height 80.
      await _pump(
        tester,
        '<img align=left width=100 height=40>'
        '<img align=right width=100 height=60>'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel India Juliet',
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Charlie'), const Offset(100, 20));
      expect(_word(tester, 'Delta'), const Offset(0, 40));
      expect(_word(tester, 'Foxtrot'), const Offset(176, 40));
      expect(_word(tester, 'Golf'), const Offset(0, 60));
      expect(_word(tester, 'Juliet'), const Offset(272, 60));
      expect(_height(tester), 80);
    });

    testWidgets('a float met inside a line starts at that line\'s top', (
      tester,
    ) async {
      // Chrome: Alpha@0,0 Bravo@96,0, the image at 300,0, height 40.
      await _pump(tester, 'Alpha <img align=right width=100 height=40> Bravo');
      expect(_word(tester, 'Alpha'), Offset.zero);
      expect(_word(tester, 'Bravo'), const Offset(96, 0));
      expect(_float(tester), const Rect.fromLTWH(300, 0, 100, 40));
      expect(_height(tester), 40);
    });

    testWidgets('a line whose word does not fit beside the float moves below '
        'it', (tester) async {
      // Chrome: Alpha@0,40 Bravo@96,40: "Alpha" (80px) does not fit in the
      // 50px beside the 150px float.
      await _pump(
        tester,
        '<div style="width:200px"><img align=left width=150 height=40>'
        'Alpha Bravo</div>',
      );
      expect(_word(tester, 'Alpha'), const Offset(0, 40));
      expect(_word(tester, 'Bravo'), const Offset(96, 40));
      expect(_height(tester), 60);
    });
  });

  group('the lines split around a float', () {
    testWidgets('keep the link, the style and the text order', (tester) async {
      final taps = <String>[];
      await _pump(
        tester,
        '<img align=left width=100 height=40><a href="https://example.com/a">'
        '<b>Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel</b></a>',
        config: HtmlRenderConfig(
          enableTextSelection: false,
          onLinkTap: (url, attributes) => taps.add(url),
        ),
      );
      // The runs beside and below the float.
      final runs = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .map((p) => p.text.toPlainText(includeSemanticsLabels: false))
          .where((t) => t.trim().isNotEmpty)
          .toList();
      expect(runs.join(), contains('Alpha Bravo Charlie Delta Echo '));
      expect(runs.join(), endsWith('Foxtrot Golf Hotel'));
      expect(runs, hasLength(2));
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + _word(tester, 'Golf') + const Offset(8, 10));
      expect(taps, ['https://example.com/a']);
      // Bold carries over to the run below the float.
      final below = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .firstWhere(
            (p) => p.text
                .toPlainText(includeSemanticsLabels: false)
                .contains('Golf'),
          );
      FontWeight? weight;
      below.text.visitChildren((span) {
        if (span is TextSpan && (span.text ?? '').contains('Golf')) {
          weight = span.style?.fontWeight;
        }
        return true;
      });
      expect(weight, FontWeight.bold);
    });

    testWidgets('a linked float wraps the text and opens its link', (
      tester,
    ) async {
      // Chrome: Alpha@100,0 Foxtrot@0,40; a click on the lower part of the
      // float (beside the second line) opens the float's link.
      final taps = <String>[];
      await _pump(
        tester,
        '<a href="https://example.com/i"><div style="float:left;width:100px;'
        'height:40px;background:#cccccc"></div></a>'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel',
        config: HtmlRenderConfig(
          enableTextSelection: false,
          onLinkTap: (url, attributes) => taps.add(url),
        ),
      );
      expect(_word(tester, 'Alpha'), const Offset(100, 0));
      expect(_word(tester, 'Foxtrot'), const Offset(0, 40));
      final view = tester.getTopLeft(find.byType(HtmlEmailView));
      await tester.tapAt(view + const Offset(50, 30));
      await tester.pump(const Duration(seconds: 1));
      expect(taps, ['https://example.com/i']);
    });

    testWidgets('semantics read the text in order', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        '<img align=left width=100 height=40 alt="">'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel',
      );
      final labels = <String>[];
      void visit(SemanticsNode node) {
        if (node.label.isNotEmpty) labels.add(node.label);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.getSemantics(find.byType(HtmlEmailView)));
      final text = labels.join(' ');
      expect(
        text.indexOf('Alpha'),
        lessThan(text.indexOf('Foxtrot')),
        reason: text,
      );
      semantics.dispose();
    });

    testWidgets('lay out once: a relayout with the same floats builds no '
        'runs', (tester) async {
      await _pump(
        tester,
        '<img align=left width=100 height=40>'
        'Alpha Bravo Charlie Delta Echo Foxtrot Golf Hotel',
      );
      final wrap = tester.renderObject<RenderFloatWrapText>(
        find.byType(FloatWrapText),
      );
      final builds = wrap.debugPlanBuilds;
      expect(wrap.debugRuns, hasLength(2));
      // One run beside the float measured, then the final runs.
      expect(builds, lessThanOrEqualTo(3));
      wrap.markNeedsLayout();
      await tester.pump();
      expect(wrap.debugPlanBuilds - builds, lessThanOrEqualTo(2));
    });

    testWidgets('a paragraph below every float is not split', (tester) async {
      await _pump(
        tester,
        '<img align=left width=100 height=20>Alpha'
        '${'<p style="margin:0">Bravo Charlie</p>' * 30}',
      );
      final wraps = tester.renderObjectList<RenderFloatWrapText>(
        find.byType(FloatWrapText),
      );
      expect(wraps.where((w) => w.debugRuns != null), hasLength(1));
      // One build: the lines beside the float fit, so the measured run is
      // the final one.
      expect(wraps.fold<int>(0, (sum, w) => sum + w.debugPlanBuilds), 1);
    });
  });

  group('sliceInlineSpan', () {
    test('keeps the part of the tree between two offsets', () {
      const span = TextSpan(
        text: 'ab',
        children: [
          TextSpan(text: 'cd', style: TextStyle(fontSize: 3)),
          WidgetSpan(child: SizedBox()),
          TextSpan(text: 'ef'),
        ],
      );
      String plain(InlineSpan s) =>
          s.toPlainText(includeSemanticsLabels: false);
      expect(plain(sliceInlineSpan(span, 0, 7)), 'abcd￼ef');
      expect(plain(sliceInlineSpan(span, 1, 3)), 'bc');
      expect(plain(sliceInlineSpan(span, 3, 6)), 'd￼e');
      expect(plain(sliceInlineSpan(span, 5, 7)), 'ef');
      final styled = sliceInlineSpan(span, 3, 4) as TextSpan;
      expect(
        (styled.children!.single as TextSpan).style,
        const TextStyle(fontSize: 3),
      );
      expect(identical(sliceInlineSpan(span, 0, 7), span), isTrue);
    });
  });

  group('render boxes', () {
    Future<void> withIntrinsicChecks(Future<void> Function() body) async {
      debugCheckIntrinsicSizes = true;
      try {
        await body();
      } finally {
        debugCheckIntrinsicSizes = false;
      }
    }

    testWidgets('a message with floats passes the intrinsic size checks', (
      tester,
    ) async {
      await withIntrinsicChecks(() async {
        for (final width in [400.0, 220.0]) {
          await _pump(
            tester,
            '<table cellspacing=0><tr><td>'
            '<p><img align=left width=100 height=40>Alpha Bravo Charlie '
            'Delta Echo</p><div style="padding-left:20px">Foxtrot Golf</div>'
            '</td><td><div style="float:right;width:30%">India</div>Juliet '
            'Kilo Lima</td></tr></table>'
            '<div><img align=right width=80 height=60><p>Mike November '
            'Oscar Papa Quebec</p></div><p style="clear:both">Romeo</p>',
            width: width,
          );
          expect(tester.takeException(), isNull);
        }
      });
    });

    testWidgets('report intrinsic sizes and dry baselines consistent with '
        'their layout', (tester) async {
      await withIntrinsicChecks(() async {
        for (final width in [400.0, 250.0]) {
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: const FloatFlow.column(
                    children: [
                      FloatFlowItem(
                        float: 'left',
                        width: 100,
                        child: SizedBox(width: 100, height: 40),
                      ),
                      FloatWrapText(
                        paragraph: Text(
                          'Several short words that wrap around a float',
                        ),
                        text: Text(
                          'Several short words that wrap around a float',
                        ),
                      ),
                      FloatFlowItem(
                        float: 'right',
                        widthFactor: 0.25,
                        marginTop: 4,
                        marginBottom: -2,
                        child: SizedBox(height: 30),
                      ),
                      Text('After'),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          final flow = tester.renderObject<RenderFloatFlow>(
            find.byType(FloatFlow),
          );
          expect(
            flow.getMinIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(flow.getMaxIntrinsicWidth(double.infinity)),
          );
          expect(
            flow.getDryLayout(BoxConstraints.tightFor(width: width)),
            flow.size,
          );
          // The dry baselines are checked against the real ones by
          // Flutter itself while debugCheckIntrinsicSizes is on.
          final wrap = tester.renderObject<RenderFloatWrapText>(
            find.byType(FloatWrapText),
          );
          expect(wrap.debugRuns, isNotNull);
        }
      });
    });
  });

  group('performance', () {
    testWidgets('a long paragraph beside a narrow band lays out in linear '
        'time', (tester) async {
      // Past a 40px band beside a 340px image, the rest of the paragraph
      // has a line per word at the band's width; only the lines beside the
      // band are measured (5 s for 2000 words when every line was).
      Widget app(String html) => MaterialApp(
        home: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 390, child: HtmlEmailView(html: html)),
          ),
        ),
      );
      String text(int words) =>
          List.generate(words, (i) => 'abc'.substring(0, 1 + i % 2)).join(' ');
      await tester.pumpWidget(
        app('<p><img align="left" width="340" height="200" hspace="5">x</p>'),
      );
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        app(
          '<p><img align="left" width="340" height="200" hspace="5">'
          '${text(2000)}</p>'
          '<div>${List.generate(8, (i) => '<img align="${i.isEven ? 'left' : 'right'}" width="120" height="100">${text(150)}').join()}</div>',
        ),
      );
      // Debug build: about 0.1 s; 2 s and more when every line was measured.
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 800)).inMilliseconds),
        reason: 'took ${watch.elapsedMilliseconds} ms',
      );
    }, tags: [perfTag]);
  });
}

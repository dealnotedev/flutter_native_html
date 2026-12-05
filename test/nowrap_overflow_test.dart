import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// `white-space:nowrap` text longer than its line stays on one line and
// overflows it, as in Chrome, rather than being split by the text engine.
// The test font is Ahem-like: every glyph is 1em wide, so the 20 glyphs of
// [_run] at 15px are 300px wide.

const _run = 'abcd efgh ijkl mnopq';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: HtmlEmailView(html: html, config: config),
      ),
    ),
  ),
);

/// The global rectangle of the first [word] drawn, in whichever paragraph
/// holds it.
Rect _word(WidgetTester tester, String word) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = text.indexOf(word);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + word.length),
    );
    if (boxes.isEmpty) continue;
    return MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      boxes.first.toRect(),
    );
  }
  throw StateError('no $word');
}

void main() {
  testWidgets('a run glued to the word before it keeps it on its line', (
    tester,
  ) async {
    // Chrome (and b87e732): 'bbbb' moves to the second line with 'cc'.
    await _pump(
      tester,
      '<div>aaaaa bbbb<span style="white-space:nowrap">cc dd</span></div>',
      width: 200,
    );
    await tester.pump();
    expect(_word(tester, 'bbbb').topLeft, const Offset(0, 14));
    expect(_word(tester, 'cc').topLeft, const Offset(56, 14));
    await _pump(
      tester,
      '<div>aaaaaa (<span style="white-space:nowrap">ccc ddd</span>) bb</div>',
      width: 200,
    );
    await tester.pump();
    expect(_word(tester, '(').topLeft, const Offset(0, 14));
    expect(_word(tester, 'ccc').topLeft, const Offset(14, 14));
  });

  testWidgets('a run glued to the text after it keeps it on its line', (
    tester,
  ) async {
    // Chrome and b87e732: the run moves to the second line with the word,
    // comma or full stop glued after it.
    await _pump(
      tester,
      '<div>aaaaa <nobr>cc dd</nobr>bbbb xx</div>',
      width: 168,
    );
    await tester.pump();
    expect(_word(tester, 'cc').topLeft, const Offset(0, 14));
    expect(_word(tester, 'bbbb').topLeft, const Offset(70, 14));
    await _pump(
      tester,
      '<div>aaaaa <span style="white-space:nowrap">cc dd</span>bbbb xx</div>',
      width: 168,
    );
    await tester.pump();
    expect(_word(tester, 'cc').topLeft, const Offset(0, 14));
    expect(_word(tester, 'bbbb').topLeft, const Offset(70, 14));
    await _pump(
      tester,
      '<div>aaaaa <span style="white-space:nowrap">cc dd</span>, xx yy zz'
      '</div>',
      width: 154,
    );
    await tester.pump();
    expect(_word(tester, 'cc').topLeft, const Offset(0, 14));
    expect(_word(tester, ',').topLeft, const Offset(70, 14));
    await _pump(
      tester,
      '<div>Total <span style="white-space:nowrap">USD 12.99</span>. Thanks'
      '</div>',
      width: 210,
    );
    await tester.pump();
    expect(_word(tester, 'USD').topLeft, const Offset(0, 14));
    expect(_word(tester, '. Thanks').topLeft, const Offset(126, 14));
    // A space or the end of the block after the run leaves the break.
    await _pump(
      tester,
      '<div>aaaaa <span style="white-space:nowrap">$_run</span> xx</div>',
      width: 200,
    );
    await tester.pump();
    expect(_word(tester, 'abcd').topLeft, const Offset(0, 14));
    expect(_word(tester, 'xx').top, 28);
  });

  testWidgets('a run that does not fit beside a float moves below it', (
    tester,
  ) async {
    // Chrome (and b87e732): the run starts below the float, at its full
    // line, instead of overflowing the band beside it or the float.
    await _pump(
      tester,
      '<div style="float:left;width:100px;height:40px"></div>'
      '<p style="margin:0">Several short '
      '<span style="white-space:nowrap">words that wrap</span> the float '
      'beside them and then go on below it</p>',
      width: 300,
    );
    await tester.pump();
    expect(_word(tester, 'words').topLeft, const Offset(0, 40));
    expect(tester.getSize(find.byType(HtmlEmailView)).height, 82);
    await _pump(
      tester,
      '<div style="float:right;width:100px;height:40px"></div>'
      '<p style="margin:0">Several '
      '<span style="white-space:nowrap">words that wrap</span> more</p>',
      width: 300,
    );
    await tester.pump();
    expect(_word(tester, 'words').topLeft, const Offset(0, 40));
    expect(tester.getSize(find.byType(HtmlEmailView)).height, 54);
  });

  testWidgets('a cell measures a run below its float as laid out', (
    tester,
  ) async {
    // The table measures the cell before laying it out (dry layout).
    await _pump(
      tester,
      '<table cellspacing=0 cellpadding=0><tr><td>'
      '<div style="float:left;width:100px;height:40px"></div>'
      '<p style="margin:0">Several short '
      '<span style="white-space:nowrap">words that wrap around</span> the '
      'float beside them</p></td></tr></table><p style="margin:0">after</p>',
      width: 300,
    );
    await tester.pump();
    expect(_word(tester, 'words').topLeft, const Offset(0, 40));
    expect(_word(tester, 'the float').topLeft, const Offset(0, 54));
    expect(_word(tester, 'after').topLeft, const Offset(0, 68));
  });

  for (final (name, open, close) in [
    ('a nowrap span', '<span style="white-space:nowrap">', '</span>'),
    ('<nobr>', '<nobr>', '</nobr>'),
  ]) {
    testWidgets('$name longer than its line stays on one line', (tester) async {
      // Chrome: "x" on the first line, the 300px run on the second line
      // from x=0 to x=300 (overflowing the 200px div), "y" on the third.
      await _pump(
        tester,
        '<div style="width:200px;font-size:15px">x $open$_run$close y</div>',
      );
      final first = _word(tester, 'abcd');
      final last = _word(tester, 'mnopq');
      expect(first.left, closeTo(0, 0.5));
      expect(first.top, closeTo(15, 0.5));
      expect(last.top, closeTo(first.top, 0.5));
      expect(last.right, closeTo(300, 0.5));
      expect(_word(tester, 'y').top, closeTo(30, 0.5));
      expect(tester.getSize(find.byType(HtmlEmailView)).height, 45);
    });
  }

  testWidgets('the overflowing run is painted whole', (tester) async {
    // Chrome draws the overflow (overflow:visible); the paragraph does not
    // clip it at the div's edge.
    await _pump(
      tester,
      '<div style="width:200px;font-size:15px">'
      '<span style="white-space:nowrap">$_run</span></div>',
    );
    final paragraph = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere(
          (paragraph) => paragraph.text
              .toPlainText(includeSemanticsLabels: false)
              .contains('￼'),
        );
    expect(paragraph.overflow, TextOverflow.visible);
  });

  testWidgets('an auto table widens to the run', (tester) async {
    // Chrome: the run is the cell's min-content width (300px), so the auto
    // table in the 200px div is 306px wide (1px cell padding, 2px border
    // spacing): the cell's content box is 300px wide, "x" on the first
    // line and the run on the second. (The engine split the run at the
    // div's width.)
    await _pump(
      tester,
      '<div style="width:200px;font-size:15px"><table><tr><td>x '
      '<span style="white-space:nowrap">$_run</span></td></tr></table></div>',
    );
    final cell = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere(
          (paragraph) => paragraph.text
              .toPlainText(includeSemanticsLabels: false)
              .startsWith('x '),
        );
    expect(cell.size.width, closeTo(300, 0.5));
    final first = _word(tester, 'abcd');
    final last = _word(tester, 'mnopq');
    expect(last.top, closeTo(first.top, 0.5));
    expect(last.right - first.left, closeTo(300, 0.5));
    expect(first.top, greaterThan(_word(tester, 'x').top));
  });

  testWidgets('a shrink-to-fit float widens to the run', (tester) async {
    // Chrome: the float's min-content width is the 300px run, wider than
    // the 200px container.
    await _pump(
      tester,
      '<div style="width:200px;font-size:15px"><div style="float:left;'
      'background:#eeeeee">x <nobr>$_run</nobr></div></div>',
    );
    final last = _word(tester, 'mnopq');
    final first = _word(tester, 'abcd');
    expect(last.top, closeTo(first.top, 0.5));
    expect(last.right - first.left, closeTo(300, 0.5));
  });

  testWidgets('a line of only the run keeps the line height', (tester) async {
    // Chrome: 30px, the block's line height; the run is text of the line.
    await _pump(
      tester,
      '<div style="line-height:30px"><span style="white-space:nowrap">'
      'Accept the invitation</span></div>',
    );
    expect(tester.getSize(find.byType(HtmlEmailView)).height, 30);
  });

  testWidgets('a run that fits stays where its text was', (tester) async {
    // A short run (a phone number) is laid out as before: on the line after
    // the text before it, with the text after it on the same line.
    await _pump(
      tester,
      '<p style="margin:0">Call <span style="white-space:nowrap">'
      '555 0100</span> today</p>',
    );
    expect(_word(tester, '555').left, closeTo(70, 0.5));
    expect(_word(tester, 'today').left, closeTo(196, 0.5));
    expect(_word(tester, 'today').top, closeTo(0, 0.5));
  });

  testWidgets('a paragraph with a run is read as one line', (tester) async {
    // Screen readers read the run in place, as Chrome's text: not
    // 'Call \n555 0100 ext 7\n now'.
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      '<p style="margin:0">Call <span style="white-space:nowrap">555 0100 '
      'ext 7</span> now</p>',
      width: 300,
    );
    final labels = <String>[];
    void visit(SemanticsNode node) {
      final label = node.getSemanticsData().label;
      if (label.isNotEmpty) labels.add(label);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.getSemantics(find.byType(HtmlEmailView)));
    expect(labels, contains('Call 555 0100 ext 7 now'));
    expect(labels.join('|'), isNot(contains('\n')));
    handle.dispose();
  });

  testWidgets('a nowrap link is one link node', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      '<p style="margin:0">Then <a href="https://example.com/a" '
      'style="white-space:nowrap">open the page</a></p>',
      width: 200,
      config: HtmlRenderConfig(onLinkTap: (_, _) {}),
    );
    final links = <SemanticsData>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.isLink) links.add(data);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.getSemantics(find.byType(HtmlEmailView)));
    expect(links, hasLength(1));
    expect(links.single.label, contains('open the page'));
    handle.dispose();
  });

  testWidgets('a nowrap span in a nowrap cell stays text of its line', (
    tester,
  ) async {
    // The cell does not wrap anyway: the span is text of its paragraph.
    await _pump(
      tester,
      '<table><tr><td nowrap>x <span style="white-space:nowrap">$_run'
      '</span></td></tr></table>',
    );
    final paragraphs = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .map(
          (paragraph) =>
              paragraph.text.toPlainText(includeSemanticsLabels: false),
        )
        .toList();
    expect(paragraphs, hasLength(1));
    expect(paragraphs.single, contains('x '));
  });
}

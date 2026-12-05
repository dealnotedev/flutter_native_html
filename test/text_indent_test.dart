import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_text_indent.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html, {double width = 400}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html),
          ),
        ),
      ),
    );

/// The global left edge of [char] (its [nth] occurrence) in the paragraph
/// that contains it.
double _left(WidgetTester tester, String char, {int nth = 0}) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .firstWhere(
        (p) => p.text.toPlainText(includeSemanticsLabels: false).contains(char),
      );
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  var index = text.indexOf(char);
  for (var i = 0; i < nth; i++) {
    index = text.indexOf(char, index + 1);
  }
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .first;
  return paragraph.localToGlobal(Offset(box.left, box.top)).dx;
}

void main() {
  group('a positive text-indent', () {
    testWidgets('indents the first line by a length', (tester) async {
      // Chrome: "a" at 30px, and at 28px for 2em of a 14px font.
      await _pump(tester, '<p style="text-indent:30px">abc</p>');
      expect(_left(tester, 'a'), 30);
      await _pump(tester, '<p style="text-indent:2em">abc</p>');
      expect(_left(tester, 'a'), 28);
    });

    testWidgets('a percentage is of the block width', (tester) async {
      // Chrome: 10% of the 400px block.
      await _pump(tester, '<p style="text-indent:10%">abc</p>');
      expect(_left(tester, 'a'), 40);
    });

    testWidgets('indents only the first line', (tester) async {
      // 100px: "aaaa" after the 30px indent fills the first line (86px);
      // the wrapped "bbbb" starts at the edge.
      await _pump(
        tester,
        '<p style="text-indent:30px">aaaa bbbb</p>',
        width: 100,
      );
      expect(_left(tester, 'a'), 30);
      expect(_left(tester, 'b'), 0);
    });

    testWidgets('not after a line break, unless each-line', (tester) async {
      await _pump(tester, '<p style="text-indent:30px">one<br>two</p>');
      expect(_left(tester, 'o'), 30);
      expect(_left(tester, 't'), 0);
      await _pump(
        tester,
        '<p style="text-indent:30px each-line">one<br>two</p>',
      );
      expect(_left(tester, 'o'), 30);
      expect(_left(tester, 't'), 30);
    });

    testWidgets('is inherited by child blocks, and text after a child block '
        'is not a first line', (tester) async {
      // Chrome: the inner div's first line is indented (text-indent is
      // inherited); the outer div's anonymous line after it is not.
      await _pump(
        tester,
        '<div style="text-indent:30px"><div>x</div>after</div>',
      );
      expect(_left(tester, 'x'), 30);
      expect(_left(tester, 'f'), 14);
    });
  });

  group('a negative text-indent', () {
    testWidgets('hangs the bullet of an Outlook list paragraph', (
      tester,
    ) async {
      // Word's list paragraph: margin-left 36pt (48px), text-indent -18pt
      // (-24px). Chrome draws the bullet at 24px and the wrapped lines at
      // 48px, under the item text rather than under the bullet.
      await _pump(
        tester,
        '<p class="MsoListParagraph" style="margin:0 0 0 36pt;'
        'text-indent:-18pt">*&nbsp;Item text that wraps onto a second '
        'line</p>',
        width: 300,
      );
      final indent = tester.renderObject<RenderTextIndent>(
        find.byType(TextIndent),
      );
      expect(indent.debugFirstLineShift, -24);
      expect(indent.debugOtherLinesInset, 0);
      // The paragraph lays out at the margin; its first line starts 24px
      // further left.
      expect(_left(tester, '*'), closeTo(24, 0.01));
      expect(_left(tester, 'w', nth: 0), greaterThanOrEqualTo(48));
    });

    testWidgets('a hanging indent indents the lines after the first', (
      tester,
    ) async {
      // Chrome: `2em hanging` leaves the first line at the edge and indents
      // the others by 28px.
      await _pump(
        tester,
        '<p style="text-indent:2em hanging">aaaa bbbb cccc dddd</p>',
        width: 120,
      );
      final indent = tester.renderObject<RenderTextIndent>(
        find.byType(TextIndent),
      );
      expect(indent.debugOtherLinesInset, 28);
      expect(indent.debugFirstLineShift, -28);
      expect(_left(tester, 'c'), 28);
    });

    testWidgets('hit testing follows the moved first line', (tester) async {
      String? tapped;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<p style="margin:0 0 0 100px;text-indent:-100px">'
                    '<a href="https://example.com/a">link</a> text</p>',
                config: HtmlRenderConfig(
                  links: HtmlLinkCallbacks(onTap: (link) => tapped = link.url),
                ),
              ),
            ),
          ),
        ),
      );
      // The link is drawn at the left edge, 100px before its layout box.
      await tester.tapAt(const Offset(20, 7));
      expect(tapped, 'https://example.com/a');
    });
  });

  group('text-indent applies to block containers only', () {
    testWidgets('a superscript or shifted span does not indent again', (
      tester,
    ) async {
      // Chrome: the sup and the shifted span follow "x" directly; only the
      // paragraph's first line is indented.
      for (final inline in const [
        '<sup>2</sup>',
        '<span style="vertical-align:4px">2</span>',
        '<span style="overflow:hidden;display:inline">2</span>',
      ]) {
        await _pump(
          tester,
          '<p style="text-indent:30px;margin:0">x${inline}y</p>',
        );
        expect(_left(tester, 'x'), 30, reason: inline);
        expect(_left(tester, '2'), closeTo(44, 0.5), reason: inline);
      }
    });

    testWidgets('table cells do not inherit it', (tester) async {
      // Chrome's `table { text-indent: initial }`.
      await _pump(
        tester,
        '<div style="text-indent:30px"><table cellspacing="0" '
        'cellpadding="0"><tr><td>cell</td></tr></table></div>',
      );
      expect(_left(tester, 'c'), 0);
    });
  });

  group('a negative text-indent with inline boxes', () {
    testWidgets('hangs the bullet of an item with a footnote or a padded '
        'span', (tester) async {
      // Chrome: the bullet at 24px, the superscript right after "text",
      // and the wrapped line at 48px.
      for (final inline in const [
        '<sup>1</sup>',
        '<span style="background:#eee;padding:0 2px">1</span>',
      ]) {
        await _pump(
          tester,
          '<p style="margin:0 0 0 48px;text-indent:-24px">*&nbsp;'
          'text$inline and more words that wrap here</p>',
          width: 300,
        );
        expect(_left(tester, '*'), closeTo(24, 0.01), reason: inline);
        expect(_left(tester, '1'), greaterThan(_left(tester, 't')));
        expect(_left(tester, '1'), lessThan(_left(tester, 'a')));
        expect(_left(tester, 'w'), greaterThanOrEqualTo(48));
      }
    });

    testWidgets('gives the first line the extra width', (tester) async {
      // Chrome: the first line starts 24px before the others and is 24px
      // wider, so "bb" (which needs 238..266 of 290) stays on it.
      await _pump(
        tester,
        '<p style="margin:0;padding-left:24px;text-indent:-24px">'
        'aaaaaaaaaaaaaaaa bb cc</p>',
        width: 290,
      );
      expect(_left(tester, 'a'), 0);
      expect(_left(tester, 'b'), closeTo(238, 0.01));
    });

    testWidgets('select-all paints the selection once', (tester) async {
      await _pump(
        tester,
        '<p style="margin-left:48px;text-indent:-24px">Item one two</p>',
      );
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}

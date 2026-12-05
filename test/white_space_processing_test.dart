import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
        ),
      ),
    ),
  ),
);

/// The plain text of every paragraph, in paint order.
List<String> _paragraphs(WidgetTester tester) => [
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    paragraph.text.toPlainText(includeSemanticsLabels: false),
];

String _codes(String text) =>
    text.runes.map((rune) => rune.toRadixString(16).padLeft(4, '0')).join(' ');

void main() {
  group('collapsible white space (CSS Text 3)', () {
    testWidgets('an ideographic space indent survives at the line start', (
      tester,
    ) async {
      // Chrome renders the U+3000 indent: it is not collapsible white space.
      await _pump(tester, '<p>\n\u3000\u3000Indented text</p>');
      expect(_paragraphs(tester), ['\u3000\u3000Indented text']);
    });

    testWidgets('non-ASCII spaces are neither collapsed nor trimmed', (
      tester,
    ) async {
      const spaces = [
        '\u2000',
        '\u2003',
        '\u2009',
        '\u200a',
        '\u202f',
        '\u205f',
        '\u3000',
      ];
      for (final space in spaces) {
        await _pump(tester, '<p>${space}a$space${space}b$space</p>');
        expect(
          _codes(_paragraphs(tester).single),
          _codes('${space}a$space${space}b$space'),
          reason: 'U+${space.codeUnitAt(0).toRadixString(16)}',
        );
      }
    });

    testWidgets('ASCII white space still collapses around them', (
      tester,
    ) async {
      await _pump(tester, '<p>  a \t\n b\u2003 \u2003c  </p>');
      expect(_codes(_paragraphs(tester).single), _codes('a b\u2003 \u2003c'));
    });

    testWidgets('a non-breaking space at the edges is kept', (tester) async {
      await _pump(tester, '<p> \u00a0x\u00a0 </p>');
      expect(_codes(_paragraphs(tester).single), _codes('\u00a0x\u00a0'));
    });
  });

  group('white-space:pre-line', () {
    testWidgets('a newline-only text node between inline elements breaks '
        'the line', (tester) async {
      // Chrome: "a" and "b" on two lines; the segment break is preserved.
      await _pump(
        tester,
        '<div style="white-space:pre-line;font-size:16px;line-height:20px">'
        '<span>a</span>\n<span>b</span></div>',
      );
      expect(_paragraphs(tester), ['a\nb']);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      // Two 20px lines (Chrome: the div is 40px tall).
      expect(paragraph.size.height, 40);
    });

    testWidgets('a source newline before a block is an empty line', (
      tester,
    ) async {
      // Chrome keeps white-space-only text under pre-line: the segment break
      // forms a line of its own above the paragraph (20px + 20px).
      await _pump(
        tester,
        '<div style="white-space:pre-line;font-size:16px;line-height:20px">'
        '\n<p style="margin:0">x</p></div>',
      );
      expect(tester.getSize(find.byType(HtmlEmailView)).height, 40);
    });

    testWidgets('spaces around the newline still collapse', (tester) async {
      await _pump(
        tester,
        '<div style="white-space:pre-line"><b>a</b>  \n  <b>b</b></div>',
      );
      expect(_paragraphs(tester), ['a\nb']);
    });
  });

  group('edge trimming', () {
    testWidgets('leading space after an empty first child is trimmed', (
      tester,
    ) async {
      // Chrome: "Hello" starts at the left edge of the line.
      await _pump(tester, '<p><span><b></b> Hello</span></p>');
      expect(_paragraphs(tester), ['Hello']);
    });

    testWidgets('trailing space before an empty last child is trimmed', (
      tester,
    ) async {
      await _pump(tester, '<p><span>Hello <i></i></span></p>');
      expect(_paragraphs(tester), ['Hello']);
    });

    testWidgets('an inline image stops trimming at the edge', (tester) async {
      await _pump(
        tester,
        '<p><span><img src="https://example.com/a.png" width="10" '
        'height="10"> after</span></p>',
      );
      expect(_paragraphs(tester).single, endsWith(' after'));
    });
  });

  group('tabs in preserved white space', () {
    // The text keeps its tabs; each tab is as wide as the space to the next
    // stop, 8 columns of the 14px test font apart (112px).
    double columnOf(WidgetTester tester, String char, {int nth = 0}) {
      final paragraph = tester
          .renderObjectList<RenderParagraph>(find.byType(RichText))
          .firstWhere(
            (p) => p.text
                .toPlainText(includeSemanticsLabels: false)
                .contains(char),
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
          .single;
      // Rounded to 1e-4 column: the engine positions glyphs in 32-bit
      // floats, and a tab at the start of a line reaches its stop through
      // a fractional letter spacing.
      return (box.left / 14 * 1e4).round() / 1e4;
    }

    testWidgets('advance to the next 8-column tab stop', (tester) async {
      // Chrome (tab-size:8): "a" then 7 columns of tab, "abcdefgh" then a
      // full 8, and a tab at the line start takes 8.
      await _pump(tester, '<pre>a\tb\n\tc\nabcdefgh\tz\nab\tc\td</pre>');
      expect(_paragraphs(tester).first, 'a\tb\n\tc\nabcdefgh\tz\nab\tc\td');
      expect(columnOf(tester, 'b'), 8);
      expect(columnOf(tester, 'c'), 8);
      expect(columnOf(tester, 'z'), 16);
      expect(columnOf(tester, 'c', nth: 2), 8);
      expect(columnOf(tester, 'd', nth: 1), 16);
    });

    testWidgets('columns count across the runs of one line', (tester) async {
      // A link's text is a run of the same paragraph: "abc" takes three
      // columns, so the tab advances five (Chrome: "x" at column 8).
      await _pump(
        tester,
        '<pre><a href="https://example.com/">abc</a>\tx\n12\t<a '
        'href="https://example.com/">y</a></pre>',
      );
      expect(columnOf(tester, 'x'), 8);
      expect(columnOf(tester, 'y'), 8);
    });

    testWidgets('pre-wrap text expands tabs too', (tester) async {
      await _pump(tester, '<div style="white-space:pre-wrap">1\t2</div>');
      expect(columnOf(tester, '2'), 8);
    });

    testWidgets('copied text keeps the tabs', (tester) async {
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
      await _pump(tester, '<pre>Item\t5\nTotal\t9</pre>');
      await tester.pumpAndSettle();
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .selectAll(SelectionChangedCause.keyboard);
      Actions.invoke(
        tester.element(find.byType(RichText).first),
        CopySelectionTextIntent.copy,
      );
      await tester.pump();
      expect(clipboard?.codeUnits, 'Item\t5\nTotal\t9'.codeUnits);
    });
  });

  group('pre-wrap runs inside links', () {
    testWidgets('keep their spaces', (tester) async {
      // Chrome keeps every space of the pre-wrap span, link or not.
      await _pump(
        tester,
        '<p>x <a href="https://example.com/"><span '
        'style="white-space:pre-wrap">  two  spaces</span></a></p>',
      );
      expect(_paragraphs(tester).single, 'x   two  spaces');
    });

    testWidgets('match the same span outside a link', (tester) async {
      await _pump(
        tester,
        '<p>x <span style="white-space:pre-wrap">  two  spaces</span></p>',
      );
      expect(_paragraphs(tester).single, 'x   two  spaces');
    });
  });
}

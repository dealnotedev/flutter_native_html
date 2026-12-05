import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/paragraph_min_width.dart';
import 'package:flutter_native_html/src/rendering/text_wrapping.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

Widget _app(String html, {double width = 400, bool fit = false}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: HtmlEmailView(
        html: html,
        config: fit
            ? const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth)
            : const HtmlRenderConfig(),
      ),
    ),
  ),
);

/// The min-content width of the first paragraph's [ParagraphMinWidth].
double _minContent(WidgetTester tester) => tester
    .renderObject<RenderBox>(find.byType(ParagraphMinWidth).first)
    .getMinIntrinsicWidth(double.infinity);

void main() {
  group('min-content of opted-in breaks', () {
    testWidgets('break-all text is as wide as its widest letter', (
      tester,
    ) async {
      // Chrome: a break-all word's min-content is one letter (14px in the
      // 14px test font).
      await tester.pumpWidget(
        _app('<p style="word-break:break-all">abcdefghij klmnop</p>'),
      );
      expect(_minContent(tester), 14);
    });

    testWidgets('words outside the break-all run keep their width', (
      tester,
    ) async {
      // Chrome: "keepwhole" (9 letters, 126px) is the widest unbreakable
      // segment.
      await tester.pumpWidget(
        _app(
          '<p><span style="word-break:break-all">abcdefghijklmnopqrstu'
          '</span> keepwhole x</p>',
        ),
      );
      expect(_minContent(tester), 126);
    });

    testWidgets('overflow-wrap:anywhere text measures one cluster', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          '<p style="overflow-wrap:anywhere">'
          'https://example.com/a/very/long/path</p>',
        ),
      );
      expect(_minContent(tester), 14);
    });

    testWidgets('a long break-all paragraph is measured with one short '
        'text layout', (tester) async {
      // Every letter used to become a line of the measuring layout (about
      // 220000 lines here). The isolated letters are now summed from
      // cluster advances and left out of the one layout.
      final word = List.filled(400, 'abcdefghij').join();
      final html =
          '<div style="word-break:break-all">'
          '${List.filled(50, '$word ').join()}</div>';
      await tester.pumpWidget(_app(html));
      final layouts = ParagraphMinWidth.debugLayoutCount;
      final stopwatch = Stopwatch()..start();
      expect(_minContent(tester), 14);
      stopwatch.stop();
      expect(ParagraphMinWidth.debugLayoutCount - layouts, 1);
      expect(ParagraphMinWidth.debugLastMeasuredLength, lessThan(200));
      // About 470 ms before; about 50 ms now in debug.
      expect(
        stopwatch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 250)).inMilliseconds),
      );
    }, tags: [perfTag]);
  });

  group('break opportunities of a paragraph', () {
    test('are found in one pass over 200 000 characters', () {
      final text = List.filled(20000, 'abcdefghij ').join();
      final stopwatch = Stopwatch()..start();
      final wrap = ParagraphWrap(
        WrappingTextSpan(wrapping: TextWrapping.breakAll, text: text),
      );
      stopwatch.stop();
      // Nine opportunities inside each ten-letter word.
      expect(wrap.minContentBreaks, hasLength(180000));
      // About 90 ms with a regular expression per cluster; about 25 ms now.
      expect(
        stopwatch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 80)).inMilliseconds),
      );
    }, tags: [perfTag]);

    test('classify non-ASCII clusters like the regular expressions', () {
      // Cyrillic letters do not join: break-all may break between them.
      final cyrillic = ParagraphWrap(
        const WrappingTextSpan(wrapping: TextWrapping.breakAll, text: 'абв'),
      );
      // Offsets in the text with the inserted soft breaks: a|б|в.
      expect(cyrillic.minContentBreaks, [2, 4]);
      expect(cyrillic.hasVisualBreaks, isTrue);
      // A no-break space and a combining mark stay unbroken.
      final marks = ParagraphWrap(
        const WrappingTextSpan(wrapping: TextWrapping.anywhere, text: 'é x'),
      );
      expect(marks.minContentBreaks, isEmpty);
    });
  });

  testWidgets('fit-to-width measures long links as breakable', (tester) async {
    // A 40-character link breaks anywhere for the fit decision: the
    // message is not scaled down for it.
    await tester.pumpWidget(
      _app(
        '<p>See https://example.com/some/very/long/link/path/x for more</p>',
        width: 200,
        fit: true,
      ),
    );
    expect(_minContent(tester), lessThan(100));
  });
}

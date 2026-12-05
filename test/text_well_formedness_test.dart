import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/analysis/html_plain_text.dart'
    show plainTextOfHtmlSource;
import 'package:flutter_native_html/src/parsing/utf16.dart';
import 'package:flutter_native_html/src/preparation/plain_text_fallback.dart';
import 'package:flutter_native_html/src/widget/plain_text_fallback.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

void main() {
  test('cuts a UTF-16 prefix without leaving an unpaired surrogate', () {
    const text = 'a😀b';
    expect(
      [
        for (final size in [-1, 0, 1, 2, 3, 6]) htmlSafePrefix(text, size),
      ],
      ['', '', 'a', 'a', 'a😀', text],
    );
    expect(identical(htmlWellFormed(text), text), isTrue);
    expect(htmlWellFormed('a\ud800😀\udc00b'), 'a�😀�b');
    expect(plainTextOfHtmlSource('<p>a😀b</p>', maxCharacters: 5), 'a');
    expect(
      plainTextOfHtmlSource('<P>İ😀<BR>OK</p>', maxCharacters: 50),
      'İ😀\nOK',
    );
  });

  test('prep, analysis and titles preserve well-formed UTF-16', () async {
    const sample = '<p>a\ud800b</p>';
    final prepared = await prepareHtmlEmail(sample);
    expect(prepared.email.root.text, contains('a�b'));
    expect(analyzeHtmlEmail(sample).plainText, 'a�b');
    final source = '<title>${'😀' * 300}</title><p>body</p>';
    final title = HtmlEmailParser().parse(source).facts.title!;
    expect(title, isNotEmpty);
    expect(htmlWellFormed(title), title);
  });

  test('long mixed-script pieces round-trip without splitting a cluster', () {
    final random = Random(2026);
    const syllables = ['a', ' ', '\n', '&', '餐', 'กิ', '한', '😀', 'a\u0301'];
    for (var sample = 0; sample < 200; sample++) {
      final text = List.generate(
        random.nextInt(42000),
        (_) => syllables[random.nextInt(syllables.length)],
      ).join();
      final copy = StringBuffer();
      for (final piece in plainTextPieces(text)) {
        final run = text.substring(piece.start, piece.end);
        expect(identical(htmlWellFormed(run), run), isTrue);
        expect(
          run,
          isNot(matches(r'^[\u0300-\u036f\u0e31\u0e34-\u0e3a\u0e47-\u0e4e]')),
        );
        if (!run.endsWith('\n')) expect(run.length, lessThanOrEqualTo(16384));
        if (piece.breakBefore) copy.write('\n');
        copy.write(run);
      }
      expect(copy.toString(), text);
    }
  });

  test('unclosed styles use the bounded linear error fallback', () {
    final text = '<style>' * 20000;
    final watch = Stopwatch()..start();
    expect(plainTextOfFailedSource('${text}x', maxCharacters: 200000), isEmpty);
    expect(
      watch.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 200))),
    );
  }, tags: perfTag);

  testWidgets('view and sliver keep valid fallback text at a split emoji', (
    tester,
  ) async {
    const config = HtmlRenderConfig(maxHtmlCharacters: 5);
    const html = '<p>a😀tail</p>';
    for (final widget in [
      const HtmlEmailView(html: html, config: config),
      const CustomScrollView(
        slivers: [SliverHtmlEmail(html: html, config: config)],
      ),
      const HtmlEmailView.plainText('a\udc00b'),
      const HtmlEmailView(html: '<p>a\ud800b</p>'),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.text(
          widget is HtmlEmailView && widget.config != config ? 'a�b' : 'a',
        ),
        findsOneWidget,
      );
    }
  });
}

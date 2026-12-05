@Tags(['perf'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

// Performance budgets for the controller: finds are indexed once per
// built message, stepping never rebuilds the message, and block scrollers
// cost little when nothing overflows. Times are debug-mode times.

String _paragraphs(int count) => [
  for (var i = 0; i < count; i++)
    '<p>Paragraph $i of the long message: lorem ipsum dolor sit amet, '
        'needle $i.</p>',
].join();

void main() {
  testWidgets('finds in 2,000 paragraphs stay fast', (tester) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final html = _paragraphs(2000);
    expect(html.length, greaterThan(150000));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [HtmlEmailView(html: html, controller: controller)],
          ),
        ),
      ),
    );
    await tester.pump();
    final builds = HtmlEmailView.debugDocumentBuildCount;

    final first = Stopwatch()..start();
    final result = await controller.find('needle');
    first.stop();
    expect(result.matchCount, 2000);
    // The first find indexes the text: well under 100 ms.
    expect(
      first.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 100))),
    );

    for (final query in ['needle 1', 'needle 19', 'lorem', 'zzz']) {
      final later = Stopwatch()..start();
      await controller.find(query);
      later.stop();
      // Later finds reuse the index.
      expect(
        later.elapsed,
        lessThan(perfBudget(const Duration(milliseconds: 30))),
        reason: query,
      );
    }
    expect(controller.findResult.matchCount, 0);

    await controller.find('needle');
    await tester.pump();
    await controller.findNext();
    await tester.pump();
    await controller.findPrevious();
    await tester.pump();
    controller.highlightStyle = const HtmlFindHighlightStyle(
      matchColor: Color(0xFF00FF00),
    );
    await tester.pump();
    controller.clearFind();
    await tester.pump();
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
  });

  testWidgets('block scrollers add little to a message of tables', (
    tester,
  ) async {
    final html = [
      for (var i = 0; i < 200; i++)
        '<table width="100%"><tr><td>Row $i</td><td>value $i</td></tr>'
            '</table>',
    ].join();
    Future<Duration> time(HtmlOverflowStrategy overflow, int run) async {
      await tester.pumpWidget(const SizedBox());
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: HtmlEmailView(
              // A new message every run: nothing is cached.
              html: '$html<p>run $run</p>',
              config: HtmlRenderConfig(overflow: overflow),
            ),
          ),
        ),
      );
      watch.stop();
      return watch.elapsed;
    }

    // Warm up, then keep the fastest of a few runs of each.
    await time(HtmlOverflowStrategy.clip, 0);
    await time(HtmlOverflowStrategy.scrollableBlocks, 0);
    var clip = const Duration(days: 1);
    var blocks = const Duration(days: 1);
    for (var run = 1; run <= 3; run++) {
      final a = await time(HtmlOverflowStrategy.clip, run);
      final b = await time(HtmlOverflowStrategy.scrollableBlocks, run);
      if (a < clip) clip = a;
      if (b < blocks) blocks = b;
    }
    expect(
      blocks,
      lessThanOrEqualTo(perfBudget(clip * 1.3)),
      reason: 'clip $clip, scrollableBlocks $blocks',
    );
  });

  testWidgets('block scrollers that overflow settle in one frame', (
    tester,
  ) async {
    // 200 tables wider than the 375px view: each block scrolls. A
    // scroller used to get its Scrollable in a second frame, which cost
    // as much as the first (2x clip in all).
    final html = [
      for (var i = 0; i < 200; i++)
        '<table width="800"><tr><td>Row $i</td><td>value $i</td></tr>'
            '</table>',
    ].join();
    Future<Duration> time(HtmlOverflowStrategy overflow, int run) async {
      await tester.pumpWidget(const SizedBox());
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 375,
                child: HtmlEmailView(
                  html: '$html<p>run $run</p>',
                  config: HtmlRenderConfig(overflow: overflow),
                ),
              ),
            ),
          ),
        ),
      );
      // The frame after: nothing more to do.
      await tester.pump();
      watch.stop();
      return watch.elapsed;
    }

    await time(HtmlOverflowStrategy.clip, 0);
    await time(HtmlOverflowStrategy.scrollableBlocks, 0);
    var clip = const Duration(days: 1);
    var blocks = const Duration(days: 1);
    for (var run = 1; run <= 3; run++) {
      final a = await time(HtmlOverflowStrategy.clip, run);
      final b = await time(HtmlOverflowStrategy.scrollableBlocks, run);
      if (a < clip) clip = a;
      if (b < blocks) blocks = b;
    }
    expect(
      blocks,
      lessThanOrEqualTo(perfBudget(clip * 1.4)),
      reason: 'clip $clip, scrollableBlocks $blocks',
    );
  });
}

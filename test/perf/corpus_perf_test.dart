@Tags(['perf'])
library;

// Debug JIT measurements catch shape regressions and gross slowdowns.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/preparation/preparation_worker.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hosts.dart';
import '../support/perf.dart';
import '../support/synthetic_emails.dart';
import 'perf_budgets.dart';

void _budget(HtmlPerfSample sample) =>
    expectWithinBudget(sample, htmlPerfBudgets[sample.key]!);

void main() {
  final fixtures = {
    'newsletter': (60, syntheticNewsletter(60)),
    'thread': (2000, syntheticThread(2000)),
    'table': (300, syntheticDataTable(300, 6)),
    'nested': (24, syntheticNestedTables(24)),
    'lines': (16000, syntheticBrLines(16000)),
  };
  for (final entry in fixtures.entries) {
    final (size, html) = entry.value;
    for (final width in [375, 680]) {
      testWidgets('${entry.key} first build at $width px', (tester) async {
        _budget(
          await measure(
            entry.key,
            'build',
            size,
            () async {
              HtmlRenderReport? report;
              await tester.pumpWidget(const SizedBox());
              await pumpHtmlEmail(
                tester,
                html,
                width: width.toDouble(),
                config: HtmlRenderConfig(
                  onRenderReport: (value) => report = value,
                ),
              );
              expect(tester.takeException(), isNull);
              expect(report?.outcome, HtmlRenderOutcome.rendered);
              return report!.timings.build + report!.timings.layout;
            },
            width: width,
            runs: 3,
          ),
        );
      });
    }
  }

  testWidgets('stylesheet cascade preparation budget', (tester) async {
    final scheduler = PreparationScheduler.instance;
    final previous = scheduler.debugForceCallingIsolate;
    scheduler.debugForceCallingIsolate = true;
    try {
      final html = syntheticStylesheetHeavy(3000, 2000);
      _budget(
        await measure('styles', 'prepare', 3000, () async {
          final prepared = (await tester.runAsync(
            () => prepareHtmlEmail(html),
          ))!;
          return prepared.stats.parse + prepared.stats.cascade;
        }, runs: 3),
      );
    } finally {
      scheduler.debugForceCallingIsolate = previous;
    }
  });

  test('plain-text parse and message analysis budgets', () async {
    final text = syntheticPlainText(1024);
    _budget(
      await measure('plaintext', 'parse', 1024, () async {
        final watch = Stopwatch()..start();
        parsePlainTextEmail(text);
        return watch.elapsed;
      }, runs: 3),
    );
    final html = syntheticThread(4000);
    _budget(
      await measure('thread', 'analysis', 4000, () async {
        final watch = Stopwatch()..start();
        analyzeHtmlEmail(html);
        return watch.elapsed;
      }, runs: 3),
    );
  });

  testWidgets('find across a long message', (tester) async {
    final controller = HtmlEmailController();
    try {
      await pumpHtmlEmail(
        tester,
        syntheticThread(4000),
        width: 375,
        controller: controller,
      );
      _budget(
        await measure('thread', 'find', 4000, () async {
          controller.clearFind();
          final watch = Stopwatch()..start();
          controller.find('paragraph 3999');
          return watch.elapsed;
        }, width: 375),
      );
    } finally {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

  testWidgets('sliver frame budget while flinging a large message', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 375,
            child: HtmlEmailScrollView(html: syntheticThread(5000)),
          ),
        ),
      ),
    );
    await tester.fling(
      find.byType(HtmlEmailScrollView),
      const Offset(0, -600),
      3500,
    );
    final times = <Duration>[];
    for (var frame = 0; frame < 60; frame++) {
      final watch = Stopwatch()..start();
      await tester.pump(const Duration(milliseconds: 16));
      times.add(watch.elapsed);
    }
    _budget(HtmlPerfSample('thread', 'scroll', 5000, times, width: 375));
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, html) in <(String, int, String Function(int))>[
    ('newsletter', 30, syntheticNewsletter),
    ('thread', 200, syntheticThread),
    ('table', 75, (rows) => syntheticDataTable(rows, 6)),
    ('lines', 1000, syntheticBrLines),
    ('stylesheet', 150, (n) => syntheticStylesheetHeavy(n, n)),
  ]) {
    test('$name parse work scales across four times the input', () async {
      Future<HtmlPerfSample> sample(int count) async {
        final input = html(count);
        return measure(name, 'parse', count, () async {
          final watch = Stopwatch()..start();
          HtmlEmailParser().parse(input);
          return watch.elapsed;
        }, runs: 3);
      }

      expectScalesLinearly(
        await sample(size),
        await sample(size * 4),
        sizeRatio: 4,
      );
    });
  }
}

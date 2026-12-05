@Tags(['fuzz', 'perf'])
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/hosts.dart';
import '../support/html_fuzz.dart';
import '../support/perf_budget.dart';
import '../support/test_environment.dart';

void main() {
  final selected = HtmlTestEnvironment.fuzzSeed;
  final seeds = selected == null
      ? Iterable<int>.generate(HtmlTestEnvironment.fuzzSeeds)
      : [selected];
  for (final profile in HtmlFuzzProfile.values) {
    testWidgets('$profile generated documents have bounded, usable layouts', (
      tester,
    ) async {
      stubHostTextActions(tester);
      var baselineRss = ProcessInfo.currentRss;
      var renderedCases = 0;
      final semantics = tester.ensureSemantics();
      try {
        for (final seed in seeds) {
          final sample = HtmlFuzzGenerator(
            seed,
            profile: profile,
            maxBytes: HtmlTestEnvironment.fuzzMaxBytes,
          ).next();
          for (final overflow in [
            HtmlOverflowStrategy.clip,
            HtmlOverflowStrategy.fitToWidth,
          ]) {
            final failureContext =
                'Seed $seed, case ${sample.index}, profile $profile, $overflow.\n'
                'flutter test --dart-define=FNH_FUZZ_SEED=$seed test/fuzz/html_fuzz_test.dart\n'
                '${sample.html}';
            HtmlRenderReport? report;
            final errors = <Object?>[];
            final controller = HtmlEmailController();
            final watch = Stopwatch()..start();
            final root = await pumpHtmlEmail(
              tester,
              sample.html,
              width: 375,
              controller: controller,
              brightness: seed % 8 == 0 ? Brightness.dark : Brightness.light,
              textScale: seed % 8 == 0 ? 2 : 1,
              config: HtmlRenderConfig(
                overflow: overflow,
                colorMode: seed % 8 == 0
                    ? HtmlEmailColorMode.auto
                    : HtmlEmailColorMode.original,
                onError: (error, stackTrace) => errors.add(error),
                onRenderReport: (value) => report = value,
              ),
            );
            watch.stop();
            await tester.pump();
            expect(tester.takeException(), isNull, reason: failureContext);
            expect(errors, isEmpty, reason: failureContext);
            expect(report, isNotNull, reason: failureContext);
            expect(
              report!.outcome.name,
              isNot('failed'),
              reason: failureContext,
            );
            expect(
              watch.elapsed,
              lessThanOrEqualTo(perfBudget(const Duration(seconds: 3))),
              reason: failureContext,
            );
            final timing = report!.timings;
            expect(
              timing.parse + timing.build + timing.layout,
              lessThanOrEqualTo(perfBudget(const Duration(seconds: 2))),
              reason: failureContext,
            );
            var objects = 0;
            void visit(RenderObject node) {
              objects++;
              if (node is RenderBox && node.hasSize) {
                expect(
                  node.size.isFinite &&
                      node.size.width >= 0 &&
                      node.size.height >= 0,
                  isTrue,
                  reason: failureContext,
                );
                expect(
                  node.localToGlobal(Offset.zero).isFinite,
                  isTrue,
                  reason: failureContext,
                );
              }
              node.visitChildren(visit);
            }

            visit(root);
            expect(
              objects,
              lessThanOrEqualTo(64 * (report!.nodeCount + 4)),
              reason: failureContext,
            );
            if (sample.preservesText) {
              final text = renderedText(tester).toLowerCase();
              for (final marker in sample.markers) {
                expect(text, contains(marker), reason: failureContext);
                expect(
                  controller.plainText.toLowerCase(),
                  contains(marker),
                  reason: failureContext,
                );
              }
            }
            await tester.pumpWidget(const SizedBox());
            controller.dispose();
            // Let the engine initialize its font and rendering caches before
            // measuring retained memory. Layout checks still cover these cases.
            if (++renderedCases == 8) baselineRss = ProcessInfo.currentRss;
          }
        }
        expect(
          ProcessInfo.currentRss - baselineRss,
          lessThanOrEqualTo(256 * 1024 * 1024),
        );
      } finally {
        semantics.dispose();
      }
    });
  }
}

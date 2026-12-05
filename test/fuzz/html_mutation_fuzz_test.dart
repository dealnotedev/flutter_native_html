@Tags(['fuzz'])
library;

import 'dart:math';

import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/html_fuzz.dart';
import '../support/test_environment.dart';

void main() {
  final count = HtmlTestEnvironment.fuzzSeeds;
  final seed = HtmlTestEnvironment.fuzzSeed ?? 2026;
  final fixtures = syntheticFixtures();
  testWidgets('synthetic fixture mutations reach the renderer safely', (
    tester,
  ) async {
    stubHostTextActions(tester);
    final random = Random(seed);
    for (var index = 0; index < count; index++) {
      final source = fixtures[random.nextInt(fixtures.length)];
      final html = mutateHtml(readSyntheticFixture(source), random);
      final errors = <Object?>[];
      await pumpHtmlEmail(
        tester,
        html,
        width: 375,
        config: HtmlRenderConfig(
          onError: (error, stackTrace) => errors.add(error),
          overflow: HtmlOverflowStrategy.fitToWidth,
        ),
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'seed $seed, mutation $index, $source\n$html',
      );
      expect(
        errors,
        isEmpty,
        reason: 'seed $seed, mutation $index, $source\n$html',
      );
    }
  });
}

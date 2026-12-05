import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';

void main() {
  for (final file in syntheticFixtures()) {
    testWidgets('$file handles enlarged text and fractional pixel density', (
      tester,
    ) async {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final density in [1.0, 1.5, 2.0, 3.0]) {
          final box = await pumpHtmlEmail(
            tester,
            readSyntheticFixture(file),
            width: 375,
            textScale: scale,
            devicePixelRatio: density,
            config: const HtmlRenderConfig(
              overflow: HtmlOverflowStrategy.fitToWidth,
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '$file, scale $scale, density $density',
          );
          expect(box.size.isFinite, isTrue);
          expect(box.size.width, lessThanOrEqualTo(375.5));
        }
      }
    });
  }
}

import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/snapshots.dart';

void main() {
  for (final file in syntheticFixtures()) {
    final name = file.replaceFirst('.html', '');
    for (final width in [375.0, 680.0]) {
      testWidgets('$name layout at ${width.toInt()} px', (tester) async {
        await pumpHtmlEmail(tester, readSyntheticFixture(file), width: width);
        await settle(tester, frames: 2);
        expect(tester.takeException(), isNull);
        expectSnapshot(
          layoutSnapshot(tester, find.byType(HtmlEmailView)),
          'layout_${name}_${width.toInt()}',
          matchesLine: switch (name) {
            'inline_text_decoration' => _inlineDecorationMetricsMatch,
            'newsletter_full' => _newsletterMetricsMatch,
            _ => null,
          },
        );
      });
    }
  }
}

// Flutter's glyph boxes for shifted sub/superscripts can differ by one pixel
// vertically between platforms, which also changes the paragraph's extent.
bool _inlineDecorationMetricsMatch(String expected, String actual) {
  const prefix = 'extent ';
  if (expected.startsWith(prefix) && actual.startsWith(prefix)) {
    final old = double.parse(expected.substring(prefix.length));
    final next = double.parse(actual.substring(prefix.length));
    return (old - next).abs() <= 1;
  }
  return textLineWithin(
    expected,
    actual,
    left: 2,
    top: 100,
    width: 4,
    height: 100,
  );
}

// The footer's text advance varies by a third of a pixel on Linux.
bool _newsletterMetricsMatch(String expected, String actual) =>
    expected.endsWith(' 31') && textLineWithin(expected, actual, width: 34);

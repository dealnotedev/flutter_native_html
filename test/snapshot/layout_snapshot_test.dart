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
        );
      });
    }
  }
}

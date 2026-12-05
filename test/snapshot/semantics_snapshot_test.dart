import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/snapshots.dart';

void main() {
  for (final file in syntheticFixtures()) {
    final name = file.replaceFirst('.html', '');
    testWidgets('$name accessibility snapshot', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pumpHtmlEmail(tester, readSyntheticFixture(file), width: 375);
        await settle(tester, frames: 2);
        expect(tester.takeException(), isNull);
        expectSnapshot(
          semanticsSnapshot(tester, find.byType(HtmlEmailView)),
          'semantics_$name',
        );
      } finally {
        semantics.dispose();
      }
    });
  }
}

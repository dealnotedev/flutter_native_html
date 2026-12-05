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
          matchesLine: name == 'inline_text_decoration'
              ? _inlineDecorationHeightMatches
              : null,
        );
      } finally {
        semantics.dispose();
      }
    });
  }
}

final _semanticsHeight = RegExp(r'^(.* rect=-?\d+,-?\d+,\d+,)(\d+)$');

// Match the one-pixel platform variation in the paragraph's line metrics.
bool _inlineDecorationHeightMatches(String expected, String actual) {
  final old = _semanticsHeight.firstMatch(expected);
  final next = _semanticsHeight.firstMatch(actual);
  return old != null &&
      next != null &&
      old[1] == next[1] &&
      (int.parse(old[2]!) - int.parse(next[2]!)).abs() <= 1;
}

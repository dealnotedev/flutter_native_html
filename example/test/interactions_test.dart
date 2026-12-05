import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show RichText;
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_harness.dart';

void main() {
  demoWidgetTest('email links show parsed recipients and copy action locally', (
    tester,
  ) async {
    await pumpMailbox(tester);
    await openMessage(tester, 'Welcome aboard');
    final paragraph = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere(
          (paragraph) => paragraph.text.toPlainText().contains('email support'),
        );
    final text = paragraph.text.toPlainText();
    final offset = text.indexOf('email support');
    final link = paragraph
        .getBoxesForSelection(
          TextSelection(
            baseOffset: offset,
            extentOffset: offset + 'email support'.length,
          ),
        )
        .first;
    await tester.tapAt(paragraph.localToGlobal(link.toRect().center));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.text('Link details'), findsOneWidget);
    expect(find.textContaining('support@example.com'), findsWidgets);
    expect(find.text('Copy link'), findsOneWidget);
  });
}

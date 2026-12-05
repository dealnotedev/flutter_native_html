// User-agent and presentational cases where the renderer used to differ
// from Chrome: `<br clear>`, the colour and side borders of `<hr>`, lines
// propagated onto auto-detected links, and atomic inline flex and grid
// boxes.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<div style="font-size:16px;line-height:20px">$html</div>',
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Rect _rect(WidgetTester tester, String text) =>
    tester.getRect(find.textContaining(text, findRichText: true).first);

TextStyle _style(WidgetTester tester, String text) {
  TextSpan? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) found = span;
      return true;
    });
  }
  return found!.style!;
}

/// The decorated box of the rule between "Above" and "Below".
({Rect rect, BoxDecoration decoration}) _rule(WidgetTester tester) {
  final above = _rect(tester, 'Above').bottom;
  final below = _rect(tester, 'Below').top;
  for (final element in find.byType(DecoratedBox).evaluate()) {
    final box = element.widget as DecoratedBox;
    final decoration = box.decoration;
    if (decoration is! BoxDecoration || decoration.border == null) continue;
    final rect = tester.getRect(find.byWidget(box));
    if (rect.top >= above - 0.01 && rect.bottom <= below + 0.01) {
      return (rect: rect, decoration: decoration);
    }
  }
  throw StateError('no rule found');
}

void main() {
  testWidgets('<br clear="all"> moves what follows below the floats', (
    tester,
  ) async {
    // Chrome: "Below" at (0, 100), under the 100px float.
    await _pump(
      tester,
      '<div><table align="left" width="100" style="height:100px" '
      'cellpadding="0" cellspacing="0"><tr><td>F</td></tr></table>'
      '<p style="margin:0">Beside</p><br clear="all">'
      '<p style="margin:0">Below</p></div>',
    );
    final host = tester.getRect(find.byType(HtmlEmailView));
    final below = _rect(tester, 'Below');
    expect(below.left - host.left, 0);
    expect(below.top - host.top, closeTo(100, 0.5));
  });

  group('<hr>', () {
    testWidgets('an author colour recolours the user-agent borders', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p style="margin:0">Above</p><hr style="color:#ff0000">'
        '<p style="margin:0">Below</p>',
      );
      final border = _rule(tester).decoration.border! as Border;
      expect(border.top.color, const Color(0xffff0000));
      expect(border.bottom.color, const Color(0xffff0000));
    });

    testWidgets('a sized solid rule keeps 1px side borders', (tester) async {
      // Chrome: the box is 102px wide (100 + two 1px borders), 4px high.
      await _pump(
        tester,
        '<p style="margin:0">Above</p><hr size="4" noshade width="100">'
        '<p style="margin:0">Below</p>',
      );
      final rule = _rule(tester);
      expect(rule.rect.width, 102);
      expect(rule.rect.height, 4);
      final border = rule.decoration.border! as Border;
      expect(border.left.width, 1);
      expect(border.top.width, 1);
    });
  });

  group('auto-detected links', () {
    testWidgets('keep the lines their ancestors propagate', (tester) async {
      await _pump(tester, '<s>Visit https://example.com/page today</s>');
      final url = _style(tester, 'https://example.com/page').decoration!;
      expect(url.contains(TextDecoration.lineThrough), isTrue);
      expect(url.contains(TextDecoration.underline), isTrue);
    });

    testWidgets('a link reset does not remove an ancestor underline', (
      tester,
    ) async {
      await _pump(
        tester,
        '<style>a{text-decoration:none}</style>'
        '<u>Mail me@example.com now</u>',
      );
      final address = _style(tester, 'me@example.com').decoration!;
      expect(address.contains(TextDecoration.underline), isTrue);
    });
  });

  testWidgets('inline-flex and inline-grid boxes stop propagation', (
    tester,
  ) async {
    await _pump(
      tester,
      '<u>a<span style="display:inline-flex">InFlex</span>'
      '<span style="display:inline-grid">InGrid</span></u>',
    );
    for (final text in ['InFlex', 'InGrid']) {
      final decoration = _style(tester, text).decoration;
      expect(
        decoration?.contains(TextDecoration.underline) ?? false,
        isFalse,
        reason: text,
      );
    }
  });
}

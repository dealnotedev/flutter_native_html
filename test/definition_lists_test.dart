// Definition lists and the other list variants against Chrome 156's
// user-agent style sheet: `dl` has 1em vertical margins, `dd` a 40px
// inline-start margin, a list or `dl` inside a list or `dl` loses its
// vertical margins, and `menu` and `dir` are unordered lists. Lines are
// 20px (`font: 16px/20px`) in a 400px view.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/list_counter_styles.dart';
import 'package:flutter_native_html/src/rendering/layout/list_item.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 1600);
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

/// The top-left corner of the line holding [text].
Offset _at(WidgetTester tester, String text) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(
        find.textContaining(text, findRichText: true),
      )
      .last;
  return paragraph.localToGlobal(Offset.zero);
}

void main() {
  testWidgets('dl has 1em margins and dd a 40px indent', (tester) async {
    await _pump(
      tester,
      '<p style="margin:0">Before</p><dl><dt>Term</dt><dd>Desc</dd></dl>'
      '<p style="margin:0">After</p>',
    );
    // Chrome: Term (0, 36), Desc (40, 56), After (0, 92).
    expect(_at(tester, 'Term'), const Offset(0, 36));
    expect(_at(tester, 'Desc'), const Offset(40, 56));
    expect(_at(tester, 'After'), const Offset(0, 92));
  });

  testWidgets('dd before dt keeps the source order', (tester) async {
    await _pump(
      tester,
      '<p style="margin:0">Before</p><dl><dd>Desc</dd><dt>Term</dt></dl>'
      '<p style="margin:0">After</p>',
    );
    // Chrome: Desc (40, 36), Term (0, 56).
    expect(_at(tester, 'Desc'), const Offset(40, 36));
    expect(_at(tester, 'Term'), const Offset(0, 56));
  });

  testWidgets('a dl in a list loses its vertical margins', (tester) async {
    await _pump(
      tester,
      '<p style="margin:0">Before</p><ul><li><dl><dt>Term</dt><dd>Desc</dd>'
      '</dl></li></ul><p style="margin:0">After</p>',
    );
    // Chrome: Term (40, 36), Desc (80, 56), After (0, 92): only the
    // list's own 16px margins.
    expect(_at(tester, 'Term'), const Offset(40, 36));
    expect(_at(tester, 'Desc'), const Offset(80, 56));
    expect(_at(tester, 'After'), const Offset(0, 92));
  });

  testWidgets('nested definition lists indent again', (tester) async {
    await _pump(
      tester,
      '<dl style="margin:0"><dt>Term</dt><dd><dl><dt>Inner</dt>'
      '<dd>Desc</dd></dl></dd></dl><p style="margin:0">After</p>',
    );
    // Chrome: Inner (40, 20), Desc (80, 40), After (0, 60).
    expect(_at(tester, 'Inner'), const Offset(40, 20));
    expect(_at(tester, 'Desc'), const Offset(80, 40));
    expect(_at(tester, 'After'), const Offset(0, 60));
  });

  testWidgets('a list nested in a list item has no margins', (tester) async {
    await _pump(
      tester,
      '<p style="margin:0">Before</p><ol><li>Item<ul><li>Desc</li></ul>'
      '</li></ol><p style="margin:0">After</p>',
    );
    // Chrome: Item (40, 36), Desc (80, 56), After (0, 92).
    expect(_at(tester, 'Item'), const Offset(40, 36));
    expect(_at(tester, 'Desc'), const Offset(80, 56));
    expect(_at(tester, 'After'), const Offset(0, 92));
    // An unordered list in a list is drawn with circles.
    expect(
      tester
          .widget<CssListMarkerSymbol>(find.byType(CssListMarkerSymbol))
          .symbol,
      CssMarkerSymbol.circle,
    );
  });

  testWidgets('menu and dir number and nest like ul', (tester) async {
    await _pump(
      tester,
      '<menu style="list-style-type:decimal"><li>a</li><li>b</li></menu>'
      '<dir><li>c<dir><li>d</li></dir></li></dir>',
    );
    expect(find.text('1. '), findsOneWidget);
    expect(find.text('2. '), findsOneWidget);
    expect([
      for (final symbol in tester.widgetList<CssListMarkerSymbol>(
        find.byType(CssListMarkerSymbol),
      ))
        symbol.symbol,
    ], unorderedEquals([CssMarkerSymbol.disc, CssMarkerSymbol.circle]));
    expect(_at(tester, 'd').dx, 80);
  });
}

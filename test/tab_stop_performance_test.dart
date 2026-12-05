import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_advances.dart';
import 'package:flutter_native_html/src/rendering/layout/tab_stops.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

Widget _app(String html, double width) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: SingleChildScrollView(child: HtmlEmailView(html: html)),
    ),
  ),
);

/// [rows] lines of five tab-separated columns.
String _table(int rows) {
  final buffer = StringBuffer('<pre>');
  for (var row = 0; row < rows; row++) {
    buffer
      ..write('r$row\tcol b\t${row * 7}\tsome text\tend')
      ..write('\n');
  }
  buffer.write('</pre>');
  return buffer.toString();
}

double _columnOf(WidgetTester tester, String needle) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .firstWhere(
        (p) =>
            p.text.toPlainText(includeSemanticsLabels: false).contains(needle),
      );
  final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final index = text.indexOf(needle);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: index, extentOffset: index + 1),
      )
      .first;
  return box.left / 14;
}

void main() {
  testWidgets('2000 tab-separated rows lay out in linear time', (tester) async {
    // Each tab used to be an inline box located with one text query, and
    // the paragraph was laid out twice: about 9.6 s here. Expanding the
    // tabs to spaces took about 20 ms; the tab stops now cost about that.
    final html = _table(2000);
    // Warm up the fonts and the parser.
    await tester.pumpWidget(_app(_table(20), 600));
    await tester.pumpWidget(const SizedBox());

    final layout = Stopwatch()..start();
    await tester.pumpWidget(_app(html, 600));
    layout.stop();
    expect(
      layout.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 300))),
      reason: 'first layout took ${layout.elapsedMilliseconds} ms',
    );

    final relayout = Stopwatch()..start();
    await tester.pumpWidget(_app(html, 500));
    relayout.stop();
    expect(
      relayout.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 100))),
      reason: 'relayout took ${relayout.elapsedMilliseconds} ms',
    );

    // The tabs still reach their stops: "r1999" is five columns, so its tab
    // advances to column 8, "col b" to 16 (Chrome, tab-size 8).
    expect(_columnOf(tester, 'col b'), 8);
    expect(_columnOf(tester, '13993'), 16);
  }, tags: [perfTag]);

  testWidgets('cluster advances are measured once per style', (tester) async {
    // A text scale no other test uses: nothing is cached for it yet.
    final before = ClusterAdvances.debugMeasureCount;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.37)),
        child: _app(_table(500), 600),
      ),
    );
    expect(find.byType(TabStops), findsOneWidget);
    // One measurement per distinct character (and the space and the tab),
    // not one per character or per tab: 2000 tabs, about 30 characters.
    expect(ClusterAdvances.debugMeasureCount - before, lessThan(60));
  });

  testWidgets('a tab-heavy table copies with its tabs', (tester) async {
    // Past RenderTabStops.maxExactTabs the tabs are drawn as spaces; the
    // copied text still has the tabs (Chrome copies them).
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(_app(_table(40), 600));
    await tester.pumpAndSettle();
    expect(_columnOf(tester, 'col b'), 8);
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    Actions.invoke(
      tester.element(find.byType(RichText).first),
      CopySelectionTextIntent.copy,
    );
    await tester.pump();
    final expected = _table(
      40,
    ).replaceAll('<pre>', '').replaceAll('</pre>', '').trimRight();
    expect(clipboard?.trimRight(), expected);
  });

  testWidgets('a tab after an inline image counts the image width', (
    tester,
  ) async {
    // Chrome: the 30px image and "a" (14px) end at 44px; the tab advances
    // to the first stop at 112px.
    await tester.pumpWidget(
      _app('<pre><img width="30" height="10" alt="">a\tb</pre>', 600),
    );
    expect(_columnOf(tester, 'b'), 8);
  });

  testWidgets('a tab after a soft wrap measures from the wrapped line', (
    tester,
  ) async {
    // Chrome: "bb" wraps to the second line of the 200px pre-wrap block,
    // and the tab after it advances to the first stop, 112px (8 spaces).
    await tester.pumpWidget(
      _app(
        '<div style="white-space:pre-wrap;width:200px">aaaaaaaaaaaa bb'
        '\tc</div>',
        600,
      ),
    );
    expect(_columnOf(tester, 'c'), 8);
  });
}

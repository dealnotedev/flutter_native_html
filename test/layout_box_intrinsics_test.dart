// The custom table and row render boxes report intrinsic sizes, dry layouts
// and dry baselines consistent with their real layout (Flutter verifies this
// while debugCheckIntrinsicSizes is on), avoid needless relayout on rebuild,
// and describe themselves in diagnostics.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/block_column.dart';
import 'package:flutter_native_html/src/rendering/layout/css_flex_box.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/collapsed_borders.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/column_widths.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/row_heights.dart';
import 'package:flutter_native_html/src/rendering/layout/float_flow.dart';
import 'package:flutter_native_html/src/rendering/layout/negative_margin.dart';
import 'package:flutter_native_html/src/rendering/layout/percent_boxes.dart';
import 'package:flutter_native_html/src/rendering/layout/tab_stops.dart';
import 'package:flutter_native_html/src/rendering/layout/vertical_align_box.dart';
import 'package:flutter_native_html/src/widget/fit_to_width.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [body] with Flutter's intrinsic/dry-layout consistency checks on.
/// The flag must be reset before the test ends (not in a tear-down).
Future<void> _withIntrinsicChecks(Future<void> Function() body) async {
  debugCheckIntrinsicSizes = true;
  try {
    await body();
  } finally {
    debugCheckIntrinsicSizes = false;
  }
}

const _words = 'Several short words that wrap';

Widget _text(String text) => Text(text, textDirection: TextDirection.ltr);

const _side = CssCollapsedBorder(width: 3, color: Color(0xff000000));
const _sides = CssCollapsedSides(
  top: _side,
  right: _side,
  bottom: _side,
  left: _side,
);

Widget _cell(
  int row,
  int column,
  String text, {
  int rowSpan = 1,
  int columnSpan = 1,
  double? fixedWidth,
  double? percentWidth,
  CssTableVerticalAlign verticalAlign = CssTableVerticalAlign.middle,
}) => CssTableCell(
  row: row,
  column: column,
  rowSpan: rowSpan,
  columnSpan: columnSpan,
  fixedWidth: fixedWidth,
  percentWidth: percentWidth,
  verticalAlign: verticalAlign,
  child: Padding(
    padding: const EdgeInsets.all(2),
    child: CssTableCellContent(
      verticalAlign: verticalAlign,
      child: _text(text),
    ),
  ),
);

final _boxes = <String, Widget Function()>{
  'CssTableCellContent': () => CssTableCellContent(
    verticalAlign: CssTableVerticalAlign.bottom,
    child: _text(_words),
  ),
  'FillWidth': () => FillWidth(child: _text(_words)),
  'CssTable': () => CssTable(
    rowCount: 2,
    columnCount: 2,
    columnHints: const [CssTableColumnHint(percent: 40)],
    horizontalSpacing: 2,
    verticalSpacing: 2,
    children: [
      _cell(0, 0, _words, rowSpan: 2),
      _cell(0, 1, 'B'),
      _cell(1, 1, 'C', verticalAlign: CssTableVerticalAlign.bottom),
    ],
  ),
  'CssTable (baseline, rtl, height)': () => CssTable(
    rowCount: 1,
    columnCount: 3,
    textDirection: TextDirection.rtl,
    rowHeights: const [CssTableRowHeight(fixed: 30)],
    height: 60,
    children: [
      _cell(0, 0, _words, verticalAlign: CssTableVerticalAlign.baseline),
      _cell(0, 1, 'Big', verticalAlign: CssTableVerticalAlign.baseline),
      _cell(0, 2, 'Fixed', fixedWidth: 50),
    ],
  ),
  'CssTable (fixed layout, collapsed borders)': () => CssTable(
    rowCount: 1,
    columnCount: 2,
    width: const CssTableWidth.fixed(200),
    fixedLayout: true,
    collapsedBorders: resolveCssCollapsedBorders(
      rows: 1,
      columns: 2,
      cells: const [
        (row: 0, column: 0, rows: 1, columns: 1, sides: _sides),
        (row: 0, column: 1, rows: 1, columns: 1, sides: _sides),
      ],
    ),
    children: [_cell(0, 0, _words, fixedWidth: 80), _cell(0, 1, 'Auto')],
  ),
  'CssTable (percent width and height)': () => CssTable(
    rowCount: 2,
    columnCount: 2,
    width: const CssTableWidth.percent(80),
    heightPercent: 100,
    rowHeights: const [CssTableRowHeight.auto, CssTableRowHeight(percent: 100)],
    children: [
      _cell(0, 0, _words, columnSpan: 2),
      _cell(1, 0, 'A', percentWidth: 30),
      _cell(1, 1, 'B'),
    ],
  ),
  'CssFlexBox': () => CssFlexBox(
    spec: const CssFlexSpec(rootFontSize: 14),
    items: const [
      CssFlexItemSpec(grow: 1),
      CssFlexItemSpec(style: HtmlStyle(width: CssLength(90, CssLengthUnit.px))),
    ],
    children: [_text(_words), _text('Fixed')],
  ),
  'CssFlexBox (baseline, wrapping)': () => CssFlexBox(
    spec: const CssFlexSpec(
      wrap: CssFlexWrap.wrap,
      justifyContent: CssBoxAlign(CssBoxAlignKeyword.center),
      alignItems: CssBoxAlign(CssBoxAlignKeyword.baseline),
      rootFontSize: 14,
    ),
    items: const [
      CssFlexItemSpec(
        style: HtmlStyle(width: CssLength(60, CssLengthUnit.percent)),
      ),
      CssFlexItemSpec(
        style: HtmlStyle(width: CssLength(60, CssLengthUnit.percent)),
      ),
    ],
    children: [_text(_words), _text('Second')],
  ),
  'CssFlexBox (column, gaps, margins)': () => CssFlexBox(
    spec: const CssFlexSpec(
      direction: CssFlexDirection.column,
      rowGap: CssLength(6, CssLengthUnit.px),
      alignItems: CssBoxAlign(CssBoxAlignKeyword.center),
    ),
    items: const [
      CssFlexItemSpec(
        style: HtmlStyle(
          margin: CssEdges(top: CssLength(5, CssLengthUnit.percent)),
        ),
      ),
      CssFlexItemSpec(grow: 1, shrink: 0),
    ],
    children: [_text(_words), _text('Second')],
  ),
  'CssFlexBox (column, wrap-reverse, rtl)': () => CssFlexBox(
    spec: const CssFlexSpec(
      direction: CssFlexDirection.columnReverse,
      wrap: CssFlexWrap.wrapReverse,
      textDirection: TextDirection.rtl,
      alignContent: CssBoxAlign(CssBoxAlignKeyword.spaceBetween),
    ),
    items: const [CssFlexItemSpec(), CssFlexItemSpec()],
    children: [_text(_words), _text('Second')],
  ),
  'CssFlexBox (row-reverse, auto margins, shrink-wrap)': () => CssFlexBox(
    spec: const CssFlexSpec(
      direction: CssFlexDirection.rowReverse,
      shrinkWrap: true,
      columnGap: CssLength(4, CssLengthUnit.px),
    ),
    items: const [
      CssFlexItemSpec(
        style: HtmlStyle(
          margin: CssEdges(left: CssLength.auto, top: CssLength.auto),
        ),
      ),
      CssFlexItemSpec(basis: CssLength(30, CssLengthUnit.px)),
    ],
    children: [_text(_words), _text('Second')],
  ),
  'PercentMaxWidthBox': () =>
      PercentMaxWidthBox(widthFactor: 0.5, maxWidth: 120, child: _text(_words)),
  'PercentMaxWidthBox (uncapped)': () =>
      PercentMaxWidthBox(widthFactor: 0.7, child: _text(_words)),
  'ShrinkableMaxWidthBox': () =>
      ShrinkableMaxWidthBox(maxWidth: 100, child: _text(_words)),
  'PercentPadding': () => PercentPadding(
    fractions: const EdgeInsets.fromLTRB(0.1, 0.05, 0.05, 0.1),
    child: _text(_words),
  ),
  'FractionalWidthBox': () => FractionalWidthBox(
    widthFactor: 0.6,
    alignment: Alignment.topRight,
    child: _text(_words),
  ),
  'FloatFlow': () => FloatFlow(
    right: true,
    children: [_text('Float'), _text(_words), _text('After')],
  ),
  'FloatFlow (fixed float)': () => FloatFlow(
    floatWidth: 60,
    right: false,
    children: [const SizedBox(width: 60, height: 30), _text(_words)],
  ),
  'FloatFlow (several floats)': () => FloatFlow(
    floatWidth: 60,
    right: false,
    exactWidth: true,
    children: [
      const SizedBox(width: 60, height: 30),
      const FloatFlowItem(
        float: 'right',
        width: 40,
        child: SizedBox(width: 40, height: 50),
      ),
      _text(_words),
      const FloatFlowItem(
        float: 'left',
        width: 30,
        clear: FloatClear.left,
        child: SizedBox(width: 30, height: 20),
      ),
      FloatAvoider(width: 200, child: _text('Avoider')),
      CssMarginGap(HtmlCollapsedMargin(-6)),
      _text('After'),
    ],
  ),
  'CssBlockColumn': () => CssBlockColumn(
    children: [
      _text(_words),
      CssMarginGap(
        HtmlCollapsedMargin.relative(
          const CssLength(10, CssLengthUnit.percent),
          fontSize: 16,
          rootFontSize: 16,
        ),
      ),
      _text('Second'),
      const CssMarginGap(HtmlCollapsedMargin(-30)),
      _text('Third'),
      const CssMarginGap(HtmlCollapsedMargin(8), allowNegative: false),
    ],
  ),
  'CssContainingBlock': () => CssContainingBlock(
    child: Row(
      children: [
        Flexible(
          child: PercentPadding(
            fractions: const EdgeInsets.fromLTRB(0.2, 0.05, 0, 0),
            negativeSides: true,
            fromContainingBlock: true,
            child: _text(_words),
          ),
        ),
      ],
    ),
  ),
  'TabStops': () => const TabStops(
    tabSize: null,
    style: TextStyle(fontSize: 14),
    child: Text.rich(
      TextSpan(
        text: 'ab',
        children: [
          TabStopSpan(),
          TextSpan(text: 'cd'),
          TabStopSpan(),
          TextSpan(text: 'Several short words that wrap'),
        ],
      ),
      textDirection: TextDirection.ltr,
    ),
  ),
  'NegativeHorizontalMargin': () =>
      NegativeHorizontalMargin(left: 8, right: 4, child: _text(_words)),
  'FitToWidth': () => FitToWidth(
    declaredWidthHint: 300,
    minScale: 0.25,
    child: SizedBox(width: 300, child: _text(_words)),
  ),
};

/// Places [box] where its parents ask for intrinsics, dry layouts and
/// baselines as well as for a real layout.
List<Widget> _hosts(Widget Function() box) => [
  // A plain bounded layout.
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 240, child: box()),
  ),
  // Bounded height (percentage heights resolve against it).
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 240, height: 200, child: box()),
  ),
  // Intrinsic height and width.
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 240, child: IntrinsicHeight(child: box())),
  ),
  Align(
    alignment: Alignment.topLeft,
    child: IntrinsicWidth(child: box()),
  ),
  // Inline in a paragraph, aligned by its baseline: the paragraph's
  // intrinsics ask for the box's dry layout and dry baseline.
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 240,
      child: Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'Before '),
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: SizedBox(width: 160, child: box()),
            ),
          ],
        ),
        textDirection: TextDirection.ltr,
      ),
    ),
  ),
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 240,
      child: IntrinsicHeight(
        child: Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Before '),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: SizedBox(width: 160, child: box()),
              ),
            ],
          ),
          textDirection: TextDirection.ltr,
        ),
      ),
    ),
  ),
];

Widget _app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(data: const MediaQueryData(), child: child),
);

void main() {
  for (final MapEntry(key: name, value: box) in _boxes.entries) {
    testWidgets('$name intrinsics, dry layout and baselines are consistent', (
      tester,
    ) async {
      for (final host in _hosts(box)) {
        await _withIntrinsicChecks(() => tester.pumpWidget(_app(host)));
        expect(tester.takeException(), isNull, reason: '$name in $host');
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('email tables pass the intrinsic consistency checks', (
    tester,
  ) async {
    const html =
        '<table width="100%" cellpadding="4" style="width:100%;min-width:50%">'
        '<tr><td width="30%" valign="bottom">One two three</td>'
        '<td style="height:40px">Two</td></tr></table>'
        '<table cellspacing="2"><tr><td width="80">Fixed</td>'
        '<td width="300">Wider fixed cell text</td></tr></table>'
        '<table width="60%" align="center"><tr><td rowspan="2">Span</td>'
        '<td>A</td></tr><tr><td>B</td></tr></table>'
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:40%">Cell one</div>'
        '<div style="display:table-cell;width:120px">Cell two</div>'
        '<div style="display:table-cell">Cell three</div></div>'
        '<div style="display:flex"><div style="flex:1">Flex one</div>'
        '<div style="width:100px">Flex two</div></div>'
        '<p style="padding:5%">Padded <span style="display:inline-block;'
        'width:50%;max-width:200px">inline box</span></p>';
    await _withIntrinsicChecks(
      () => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HtmlEmailView(
                html: html,
                config: const HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Cell three', findRichText: true), findsOne);
  });

  testWidgets('every box of the message answers dry baselines', (tester) async {
    // Floats in a cell and in an inline-block, negative margins, and
    // blocked, unsized and failed images, under every overflow strategy.
    // A box without computeDryBaseline fails a debug-only check when a
    // parent asks (a baseline-aligned row, an inline view), while release
    // builds get null: debug and release then lay the message out
    // differently. With debugCheckIntrinsicSizes on, Flutter also verifies
    // at paint time that each box's dry baseline matches its real one.
    const html =
        '<table><tr><td><div style="float:right">R</div>cell text</td>'
        '<td>x</td></tr></table>'
        '<div style="float:left;width:80px">Float</div><p>Beside</p>'
        '<p>Inline <span style="display:inline-block">'
        '<span style="float:left">F</span>box</span></p>'
        '<div style="margin:0 -8px">Negative margin</div>'
        '<img src="https://example.com/a.png" width="40" height="20" alt="A">'
        '<img src="https://example.com/b.png" alt="Unsized">'
        '<img src="data:image/png;base64,AAAA" width="40" alt="Broken">';
    // Flutter's own boxes: a proxy whose child has no baseline (Semantics
    // over a placeholder or image) reports dry baselines as unsupported,
    // as do RenderImage and the horizontal scroll viewport.
    const framework = {
      'RenderSemanticsAnnotations',
      'RenderImage',
      '_RenderSingleChildViewport',
    };
    for (final overflow in HtmlOverflowStrategy.values) {
      // fitToWidth scales once more for content painted past its measured
      // width (the negative margin here), which only a real layout reveals,
      // so its dry layout is an estimate and is not checked.
      final check = overflow == HtmlOverflowStrategy.fitToWidth
          ? (Future<void> Function() body) => body()
          : _withIntrinsicChecks;
      await check(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: HtmlEmailView(
                    html: html,
                    config: HtmlRenderConfig(
                      overflow: overflow,
                      fitToWidthMinScale: 0.25,
                      zoom: const HtmlZoomConfig(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      });
      expect(tester.takeException(), isNull, reason: '$overflow');

      final unsupported = <String>{};
      // Children first: a failed query leaves Flutter's in-progress flag set
      // on every box it passed through.
      void visit(RenderObject node) {
        node.visitChildren(visit);
        if (node is! RenderBox || !node.hasSize) return;
        try {
          node.getDryBaseline(node.constraints, TextBaseline.alphabetic);
        } on FlutterError catch (error) {
          final match = RegExp(
            r'The (\S+) class does not implement "computeDryBaseline"',
          ).firstMatch('$error');
          if (match != null) unsupported.add(match.group(1)!);
        } on AssertionError {
          // A descendant already failed (see above).
        }
      }

      final view = tester.renderObject(find.byType(HtmlEmailView));
      visit(view);
      expect(unsupported.difference(framework), isEmpty, reason: '$overflow');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('fixed cells narrow using real min-content intrinsics', (
    tester,
  ) async {
    // Cells hold a baseline-aligned inline table. Its min-content width
    // must come from a real measurement (not a debug-only error caught and
    // replaced with the cell's full width), so debug and release builds
    // narrow the two 300px cells alike to fit 260px.
    Widget cell(int column, String text) => CssTableCell(
      row: 0,
      column: column,
      fixedWidth: 300,
      child: CssTableCellContent(
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$text '),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: CssTable(
                  rowCount: 1,
                  columnCount: 1,
                  children: [_cell(0, 0, 'inline')],
                ),
              ),
            ],
          ),
          textDirection: TextDirection.ltr,
        ),
      ),
    );
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 260,
            child: CssTable(
              rowCount: 1,
              columnCount: 2,
              children: [cell(0, 'First'), cell(1, 'Second')],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final table = tester.renderObject<RenderCssTable>(
      find.byType(CssTable).first,
    );
    expect(table.size.width, lessThanOrEqualTo(260));
    expect(table.debugColumnWidths[0], closeTo(130, 0.5));
  });

  testWidgets('rebuilding with equal lists does not lay rows out again', (
    tester,
  ) async {
    Widget build() => _app(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: Column(
            children: [
              CssTable(
                rowCount: 1,
                columnCount: 2,
                columnHints: [CssTableColumnHint(fixed: 50)],
                rowHeights: [CssTableRowHeight(fixed: 20)],
                children: [_cell(0, 0, 'A'), _cell(0, 1, 'B')],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(build());
    debugProfileLayoutsEnabled = true;
    FlutterTimeline.debugCollectionEnabled = true;
    FlutterTimeline.debugReset();
    try {
      // New, equal list instances.
      await tester.pumpWidget(build());
      final timings = FlutterTimeline.debugCollect();
      for (final type in const ['RenderCssTable']) {
        expect(timings.getAggregated(type).count, 0, reason: type);
      }
    } finally {
      debugProfileLayoutsEnabled = false;
      FlutterTimeline.debugCollectionEnabled = false;
      FlutterTimeline.debugReset();
    }
  });

  testWidgets('custom boxes describe their layout in diagnostics', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: OverflowBox(
              maxHeight: double.infinity,
              alignment: Alignment.topLeft,
              child: Column(children: [for (final box in _boxes.values) box()]),
            ),
          ),
        ),
      ),
    );
    final description = tester.renderObject(find.byType(Column)).toStringDeep();
    for (final property in const [
      'verticalAlign',
      'columnWidths',
      'rowHeights',
      'rowCount: 2',
      'textDirection: rtl',
      'rootFontSize',
      'widthFactor',
      'maxWidth',
      'fractions',
    ]) {
      expect(description, contains(property));
    }
  });
}

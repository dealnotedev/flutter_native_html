// The custom table and row render boxes report intrinsic sizes, dry layouts
// and dry baselines consistent with their real layout (Flutter verifies this
// while debugCheckIntrinsicSizes is on), avoid needless relayout on rebuild,
// and describe themselves in diagnostics.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/css_flex_row.dart';
import 'package:flutter_native_html/src/rendering/layout/equal_height_row.dart';
import 'package:flutter_native_html/src/rendering/layout/float_flow.dart';
import 'package:flutter_native_html/src/rendering/layout/negative_margin.dart';
import 'package:flutter_native_html/src/rendering/layout/percent_boxes.dart';
import 'package:flutter_native_html/src/rendering/layout/percent_height.dart';
import 'package:flutter_native_html/src/rendering/layout/proportional_row.dart';
import 'package:flutter_native_html/src/rendering/layout/spanning_table.dart';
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

final _boxes = <String, Widget Function()>{
  'VerticalAlignBox': () =>
      VerticalAlignBox(alignment: Alignment.bottomRight, child: _text(_words)),
  'VerticalAlignBox (fill width)': () => VerticalAlignBox(
    alignment: Alignment.center,
    fillWidth: true,
    child: _text(_words),
  ),
  'StretchedCellBox': () => StretchedCellBox(child: _text(_words)),
  'FillWidth': () => FillWidth(child: _text(_words)),
  'BoundedWidth': () => BoundedWidth(child: _text(_words)),
  'EqualHeightRow': () => EqualHeightRow(
    mainAxisAlignment: MainAxisAlignment.start,
    textDirection: TextDirection.ltr,
    widthPercents: const [30, null, null],
    fixedWidths: const [null, 80, null],
    children: [_text('Percent'), _text(_words), _text('Auto')],
  ),
  'EqualHeightRow (centered)': () => EqualHeightRow(
    mainAxisAlignment: MainAxisAlignment.center,
    textDirection: TextDirection.rtl,
    widthPercents: const [null, null],
    fixedWidths: const [60, null],
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [_text(_words), _text('Auto')],
  ),
  'ProportionalRow': () => ProportionalRow(
    widths: const [120, 10, 200],
    shrinkable: const [true, false, true],
    children: [_text(_words), const SizedBox(), _text(_words)],
  ),
  'SpanningTable': () => SpanningTable(
    textDirection: TextDirection.ltr,
    rows: 2,
    columns: 2,
    columnWidths: const [(px: 0, percent: 40), (px: 0, percent: 0)],
    horizontalSpacing: 2,
    verticalSpacing: 2,
    children: [
      SpanningTableCell(
        row: 0,
        column: 0,
        rowSpan: 2,
        columnSpan: 1,
        child: _text(_words),
      ),
      SpanningTableCell(
        row: 0,
        column: 1,
        rowSpan: 1,
        columnSpan: 1,
        child: _text('B'),
      ),
      SpanningTableCell(
        row: 1,
        column: 1,
        rowSpan: 1,
        columnSpan: 1,
        child: _text('C'),
      ),
    ],
  ),
  'CssFlexRow': () => CssFlexRow(
    itemStyles: const [
      HtmlStyle(flexGrow: 1),
      HtmlStyle(width: CssLength(90, CssLengthUnit.px)),
    ],
    rootFontSize: 14,
    wraps: false,
    mainAxisAlignment: MainAxisAlignment.start,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    textDirection: TextDirection.ltr,
    children: [_text(_words), _text('Fixed')],
  ),
  'CssFlexRow (baseline, wrapping)': () => CssFlexRow(
    itemStyles: const [
      HtmlStyle(width: CssLength(60, CssLengthUnit.percent)),
      HtmlStyle(width: CssLength(60, CssLengthUnit.percent)),
    ],
    rootFontSize: 14,
    wraps: true,
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textDirection: TextDirection.ltr,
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
  'PercentHeightBox': () => PercentHeightBox(percent: 0.5, child: _text('Hi')),
  'PercentSpacerColumn': () => PercentSpacerColumn(
    spacers: const [false, true, false],
    children: [_text(_words), const SizedBox(), _text('End')],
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

  testWidgets('shrinkable cells use real min-content intrinsics', (
    tester,
  ) async {
    // Cells hold a baseline-aligned inline row. Its min-content width used to
    // throw a debug-only FlutterError (no dry baseline), which ProportionalRow
    // caught and replaced with the cell's full width: debug builds then kept
    // the 300px cells while release builds shrank them.
    Widget cell(String text) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$text '),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: EqualHeightRow(
              mainAxisAlignment: MainAxisAlignment.start,
              textDirection: TextDirection.ltr,
              widthPercents: const [null],
              children: [_text('inline')],
            ),
          ),
        ],
      ),
      textDirection: TextDirection.ltr,
    );
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 260,
            child: ProportionalRow(
              widths: const [300, 300],
              shrinkable: const [true, true],
              children: [cell('First'), cell('Second')],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final row = tester.renderObject<RenderBox>(find.byType(ProportionalRow));
    expect(row.size.width, lessThanOrEqualTo(260));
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
              ProportionalRow(
                widths: [100, 150],
                shrinkable: [true, true],
                children: [_text('A'), _text('B')],
              ),
              EqualHeightRow(
                mainAxisAlignment: MainAxisAlignment.start,
                textDirection: TextDirection.ltr,
                widthPercents: [50, null],
                fixedWidths: [null, 40],
                children: [_text('C'), _text('D')],
              ),
              SpanningTable(
                textDirection: TextDirection.ltr,
                rows: 1,
                columns: 1,
                columnWidths: [(px: 0, percent: 0)],
                horizontalSpacing: 0,
                verticalSpacing: 0,
                children: [
                  SpanningTableCell(
                    row: 0,
                    column: 0,
                    rowSpan: 1,
                    columnSpan: 1,
                    child: _text('E'),
                  ),
                ],
              ),
              PercentSpacerColumn(spacers: [false], children: [_text('F')]),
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
      for (final type in const [
        'RenderProportionalRow',
        '_RenderEqualHeightRow',
        '_RenderSpanningTable',
        '_RenderPercentSpacerColumn',
      ]) {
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
      'alignment',
      'widthPercents',
      'fixedWidths',
      'widths: 120.0, 10.0, 200.0',
      'shrinkable',
      'columnWidths',
      'rootFontSize',
      'widthFactor',
      'maxWidth',
      'fractions',
      'percent: 0.5',
      'spacers',
    ]) {
      expect(description, contains(property));
    }
  });
}

// Layout cost and consistency of flex containers.
//
// A flex container measures each item and then lays it out again at its
// final size (stretched, flexed). If the second layout reached the nested
// content again, nested containers would cost 2^depth layouts. These tests
// count real layouts (debugProfileLayoutsEnabled) and flex layout passes
// (RenderCssFlexBox.debugLayoutCount, dry ones included) and require them
// to grow linearly with depth. They also check that intrinsic sizes, dry
// layouts and dry baselines agree with real layout
// (debugCheckIntrinsicSizes) and that HtmlRenderConfig.maxLayoutNesting
// bounds flex nesting.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/css_flex_box.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

typedef _Shape = String Function(int depth);

String _nested(int depth, String Function(int level, String inner) wrap) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html = wrap(i, html);
  }
  return html;
}

final _shapes = <String, _Shape>{
  'stretched rows': (depth) => _nested(
    depth,
    (i, inner) =>
        '<div style="display:flex"><div style="flex:1">A$i<br>more</div>'
        '<div style="flex:1;display:flex;background:#eee">$inner</div></div>',
  ),
  'columns': (depth) => _nested(
    depth,
    (i, inner) =>
        '<div style="display:flex;flex-direction:column;padding:1px">'
        '<div>A$i</div><div style="flex:1;display:flex;'
        'flex-direction:column">$inner</div></div>',
  ),
  'columns in stretched rows': (depth) => _nested(
    depth,
    (i, inner) =>
        '<div style="display:flex"><div style="width:30px">A$i<br>b<br>c'
        '</div><div style="flex:1;display:flex;flex-direction:column">'
        '<div style="flex:1">$inner</div><div>Z$i</div></div></div>',
  ),
  'wrapping rows': (depth) => _nested(
    depth,
    (i, inner) =>
        '<div style="display:flex;flex-wrap:wrap;gap:2px">'
        '<div style="width:40%">A$i</div>'
        '<div style="flex:1 1 200px;display:flex;flex-wrap:wrap">$inner'
        '</div></div>',
  ),
  'baseline rows': (depth) => _nested(
    depth,
    (i, inner) =>
        '<div style="display:flex;align-items:baseline">'
        '<div style="font-size:20px">A$i</div>'
        '<div style="display:flex;align-items:baseline">$inner</div></div>',
  ),
  'inline-flex boxes': (depth) => _nested(
    depth,
    (i, inner) =>
        'A$i <span style="display:inline-flex;align-items:center;'
        'padding:1px">$inner</span>',
  ),
  'legacy boxes': (depth) => _nested(
    depth,
    (i, inner) =>
        '<div style="display:-webkit-box"><div style="-webkit-box-flex:1">'
        'A$i</div><div style="display:-webkit-box;-webkit-box-flex:1">'
        '$inner</div></div>',
  ),
};

Widget _host(String html, {HtmlRenderConfig? config}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: SizedBox(
        width: 600,
        child: HtmlEmailView(
          html: html,
          config:
              config ??
              const HtmlRenderConfig(
                enableTextSelection: false,
                maxLayoutNesting: 64,
              ),
        ),
      ),
    ),
  ),
);

/// Pumps [html] and returns how many times flex containers and paragraphs
/// were laid out during that frame, and how many flex layout passes ran.
Future<Map<String, int>> _countLayouts(WidgetTester tester, String html) async {
  await tester.pumpWidget(const SizedBox());
  debugProfileLayoutsEnabled = true;
  FlutterTimeline.debugCollectionEnabled = true;
  FlutterTimeline.debugReset();
  RenderCssFlexBox.debugLayoutCount = 0;
  try {
    await tester.pumpWidget(_host(html));
    final timings = FlutterTimeline.debugCollect();
    return {
      for (final name in ['RenderCssFlexBox', 'RenderParagraph'])
        name: timings.getAggregated(name).count,
      'passes': RenderCssFlexBox.debugLayoutCount,
    };
  } finally {
    debugProfileLayoutsEnabled = false;
    FlutterTimeline.debugCollectionEnabled = false;
    FlutterTimeline.debugReset();
  }
}

void main() {
  for (final MapEntry(key: name, value: shape) in _shapes.entries) {
    testWidgets('nested $name lay out in linear time', (tester) async {
      final counts = <int, Map<String, int>>{};
      for (final depth in const [4, 8, 12, 16]) {
        counts[depth] = await _countLayouts(tester, shape(depth));
        expect(tester.takeException(), isNull);
      }
      for (final type in const [
        'RenderCssFlexBox',
        'RenderParagraph',
        'passes',
      ]) {
        final c4 = counts[4]![type]!;
        final c8 = counts[8]![type]!;
        final c12 = counts[12]![type]!;
        final c16 = counts[16]![type]!;
        final reason = '$type at depth 4/8/12/16: $c4/$c8/$c12/$c16';
        // Twice the depth costs about twice the layouts (linear growth,
        // plus a constant for the frame). Doubling per level would make
        // depth 16 cost 256 times depth 8.
        expect(c16, lessThanOrEqualTo(2.5 * c8 + 8), reason: reason);
        expect(c12, lessThanOrEqualTo(c16), reason: reason);
        expect(c16, lessThanOrEqualTo(16 * 12), reason: reason);
      }
    });
  }

  testWidgets('forty nested flex containers of each kind render quickly', (
    tester,
  ) async {
    for (final MapEntry(key: name, value: shape) in _shapes.entries) {
      await tester.pumpWidget(const SizedBox());
      final stopwatch = Stopwatch()..start();
      await tester.pumpWidget(_host(shape(40)));
      stopwatch.stop();
      expect(tester.takeException(), isNull, reason: name);
      // Linear layout takes well under a second; doubling per level would
      // need about 2^40 item layouts.
      expect(
        stopwatch.elapsed,
        lessThan(perfBudget(const Duration(seconds: 5))),
        reason: '$name took ${stopwatch.elapsed}',
      );
      expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
    }
  }, tags: [perfTag]);

  testWidgets('nested flex containers past maxLayoutNesting become block '
      'flow', (tester) async {
    // Twelve nested columns with a budget of four: the inner eight are
    // blocks, all text still renders.
    await tester.pumpWidget(
      _host(
        _shapes['columns']!(12),
        config: const HtmlRenderConfig(
          enableTextSelection: false,
          maxLayoutNesting: 4,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CssFlexBox), findsNWidgets(4));
    expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
    expect(find.textContaining('A11', findRichText: true), findsOneWidget);
  });

  testWidgets('flex layouts pass the intrinsic consistency checks', (
    tester,
  ) async {
    const html =
        '<div style="display:flex;flex-wrap:wrap;gap:4px 2%;'
        'align-items:baseline;justify-content:space-between">'
        '<div style="flex:1 1 120px;margin:2%">Wrapping item text</div>'
        '<div style="font-size:20px;order:-1">Big</div>'
        '<div style="width:30%;margin-left:auto">Pushed</div></div>'
        '<div style="display:flex;flex-direction:column;align-items:center;'
        'min-height:80px"><div style="margin-top:auto">Bottom</div>'
        '<div style="flex:1;align-self:stretch">Grows</div></div>'
        '<div style="display:flex;flex-direction:row-reverse;'
        'flex-wrap:wrap-reverse;align-content:center;height:90px" dir="rtl">'
        '<div style="width:60%">One</div><div style="width:60%">Two</div>'
        '</div>'
        '<p>Text <span style="display:inline-flex;align-items:center;'
        'gap:3px"><b>inline</b><i>flex</i></span> after</p>'
        '<table><tr><td><div style="display:flex"><div style="flex:1">Cell'
        '</div><div style="width:40px">box</div></div></td>'
        '<td style="vertical-align:baseline"><div style="display:flex;'
        'flex-direction:column"><span>First</span><span>Second</span></div>'
        '</td></tr></table>'
        '<div style="display:flex"><div style="display:contents">'
        '<div style="flex:1">Contents A</div><div>Contents B</div></div></div>'
        '<div style="display:-webkit-box;-webkit-box-orient:vertical;'
        '-webkit-line-clamp:1;overflow:hidden">Clamped text that runs on '
        'and on for a few lines in a narrow box</div>';
    debugCheckIntrinsicSizes = true;
    try {
      for (final width in const [320.0, 600.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: width,
                  child: HtmlEmailView(
                    html: html,
                    config: const HtmlRenderConfig(enableTextSelection: false),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'at $width');
      }
    } finally {
      debugCheckIntrinsicSizes = false;
    }
  });
}

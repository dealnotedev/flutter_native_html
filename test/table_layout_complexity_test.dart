// Layout cost of nested tables and table-like rows.
//
// Every table level used to lay its cells out twice with different
// constraints (measure, then stretch to the row height), and the second
// layout reached the nested content again. Nested tables therefore cost
// 2^depth layouts: 16 nested tables took about 65,000 table layouts
// and 40 never finished. These tests count real layouts (via
// debugProfileLayoutsEnabled) and require them to grow linearly with depth.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

typedef _Shape = String Function(int depth);

String _nestedTables(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html = '<table><tr><td>A$i</td><td>$html</td></tr></table>';
  }
  return html;
}

String _nestedPercentTables(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html =
        '<table width="100%" height="100%" style="height:100%"><tr>'
        '<td width="30%" style="background:#eee">A$i<br>more</td>'
        '<td style="height:100%">$html</td></tr></table>';
  }
  return html;
}

String _nestedCssTables(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html =
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:50%">A$i<br>more</div>'
        '<div style="display:table-cell;width:50%">$html</div></div>';
  }
  return html;
}

String _nestedRowspanTables(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html =
        '<table><tr><td rowspan="2">A$i</td><td>B$i</td></tr>'
        '<tr><td>$html</td></tr></table>';
  }
  return html;
}

String _nestedShrinkTables(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html = '<table align="center"><tr><td>$html</td></tr></table>';
  }
  return html;
}

String _nestedSpacedTables(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html =
        '<table cellspacing="2"><tr><td>A$i<br>more</td>'
        '<td>$html</td></tr></table>';
  }
  return html;
}

String _nestedPxRows(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html =
        '<table cellspacing="1"><tr><td width="60">A$i<br>more</td>'
        '<td width="400">$html</td></tr></table>';
  }
  return html;
}

String _nestedFlexRows(int depth) {
  var html = 'Leaf';
  for (var i = 0; i < depth; i++) {
    html =
        '<div style="display:flex"><div style="flex:1">A$i<br>more</div>'
        '<div style="flex:1;display:flex;background:#eee">$html</div></div>';
  }
  return html;
}

const _shapes = <String, _Shape>{
  'nested tables': _nestedTables,
  'nested 100% tables with percentage heights': _nestedPercentTables,
  'nested display:table rows': _nestedCssTables,
  'nested rowspan tables': _nestedRowspanTables,
  'nested shrink-to-fit tables': _nestedShrinkTables,
  'nested cellspacing tables': _nestedSpacedTables,
  'nested fixed-width cell rows': _nestedPxRows,
  'nested flex rows': _nestedFlexRows,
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

/// Pumps [html] and returns how many times each render object type was laid
/// out during that frame.
Future<Map<String, int>> _countLayouts(WidgetTester tester, String html) async {
  await tester.pumpWidget(const SizedBox());
  debugProfileLayoutsEnabled = true;
  FlutterTimeline.debugCollectionEnabled = true;
  FlutterTimeline.debugReset();
  try {
    await tester.pumpWidget(_host(html));
    final timings = FlutterTimeline.debugCollect();
    return {
      for (final name in ['RenderCssTable', 'RenderParagraph'])
        name: timings.getAggregated(name).count,
    };
  } finally {
    debugProfileLayoutsEnabled = false;
    FlutterTimeline.debugCollectionEnabled = false;
    FlutterTimeline.debugReset();
  }
}

void main() {
  for (final MapEntry(key: name, value: shape) in _shapes.entries) {
    testWidgets('$name lay out in linear time', (tester) async {
      final counts = <int, Map<String, int>>{};
      for (final depth in const [4, 8, 12, 16]) {
        counts[depth] = await _countLayouts(tester, shape(depth));
        expect(tester.takeException(), isNull);
      }
      for (final type in const ['RenderCssTable', 'RenderParagraph']) {
        final c4 = counts[4]![type]!;
        final c8 = counts[8]![type]!;
        final c12 = counts[12]![type]!;
        final c16 = counts[16]![type]!;
        final reason = '$type layouts at depth 4/8/12/16: $c4/$c8/$c12/$c16';
        // Twice the depth costs about twice the layouts (linear growth, plus
        // a constant for the frame). With the old doubling per level, depth
        // 16 took 256 times as many layouts as depth 8: tens of thousands.
        expect(c16, lessThanOrEqualTo(2.5 * c8 + 8), reason: reason);
        expect(c12, lessThanOrEqualTo(c16), reason: reason);
        expect(c16, lessThanOrEqualTo(16 * 8), reason: reason);
      }
    });
  }

  testWidgets('forty nested layouts of each kind render within a time budget', (
    tester,
  ) async {
    for (final MapEntry(key: name, value: shape) in _shapes.entries) {
      await tester.pumpWidget(const SizedBox());
      final stopwatch = Stopwatch()..start();
      await tester.pumpWidget(_host(shape(40)));
      stopwatch.stop();
      expect(tester.takeException(), isNull, reason: name);
      // Linear layout takes well under a second here; the old exponential
      // layout would need about 2^40 cell layouts.
      expect(
        stopwatch.elapsed,
        lessThan(perfBudget(const Duration(seconds: 5))),
        reason: '$name took ${stopwatch.elapsed}',
      );
      expect(find.textContaining('Leaf', findRichText: true), findsOneWidget);
    }
  }, tags: [perfTag]);
}

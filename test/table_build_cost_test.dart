// Building nested tables is linear: each element's style is resolved a
// bounded number of times, and no table walks the subtrees of the tables
// nested in it. The table handler used to inspect every cell's whole
// subtree (nested tables included) with a style context per (node, cell)
// pair, so N nested tables resolved about N/2 styles per element.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

class _CountingResolver extends StyleResolver {
  _CountingResolver({
    required super.stylesheet,
    required super.rootStyle,
    required super.availableWidth,
  });

  int resolutions = 0;

  @override
  HtmlStyle resolve(dom.Element element, HtmlStyle inherited) {
    resolutions++;
    return super.resolve(element, inherited);
  }
}

String _nested(int depth) {
  var html = '<p>Leaf <a href="https://example.com/leaf">link</a></p>';
  for (var i = 0; i < depth; i++) {
    html =
        '<table width="100%" cellpadding="4"><tr>'
        '<td width="40"><img src="https://example.com/$i.png" width="24" '
        'height="24"></td>'
        '<td valign="top"><a href="https://example.com/$i">Item $i</a> text'
        '<div>$html</div></td></tr></table>';
  }
  return html;
}

Future<({int resolutions, int elements})> _build(
  WidgetTester tester,
  int depth,
) async {
  late _CountingResolver resolver;
  late int elements;
  final html = _nested(depth);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          final parsed = HtmlEmailParser().parse(html);
          final config = HtmlRenderConfig(
            enableTextSelection: false,
            maxLayoutNesting: depth + 4,
            maxBoxNesting: 4 * depth + 16,
            links: HtmlLinkCallbacks(onTap: (_) {}),
          );
          final rootStyle = HtmlStyle(fontSize: config.baseFontSize);
          resolver = _CountingResolver(
            stylesheet: parsed.stylesheet,
            rootStyle: rootStyle,
            availableWidth: 600,
          );
          final builder = HtmlTreeBuilder(
            config: config,
            buildContext: context,
            rootStyle: rootStyle,
            resolver: resolver,
          );
          final widget = builder.buildRoot(parsed.root);
          elements = parsed.root.querySelectorAll('*').length + 1;
          return SingleChildScrollView(
            child: SizedBox(width: 600, child: widget),
          );
        },
      ),
    ),
  );
  expect(tester.takeException(), isNull);
  return (resolutions: resolver.resolutions, elements: elements);
}

void main() {
  testWidgets('nested tables resolve each element a bounded number of times', (
    tester,
  ) async {
    for (final depth in const [10, 80]) {
      final cost = await _build(tester, depth);
      // A small constant per element (the cell walk, the table model and
      // the build each resolve it once at most), not one per enclosing
      // table: the old walks needed about depth / 2 per element (40 at
      // depth 80, against fewer than 3 now).
      expect(
        cost.resolutions,
        lessThanOrEqualTo(3.5 * cost.elements),
        reason: 'depth $depth: ${cost.resolutions} for ${cost.elements}',
      );
    }
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

Future<void> _pump(
  WidgetTester tester,
  String html,
  HtmlRenderConfig config, {
  double width = 300,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 50),
            child: SizedBox(
              width: width,
              child: SingleChildScrollView(
                child: HtmlEmailView(html: html, config: config),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The union of the clips between [text]'s render object and the view, in
/// global coordinates (null when nothing clips it).
Rect? _clipAround(WidgetTester tester, Finder text) {
  final view = tester.renderObject(find.byType(HtmlEmailView));
  RenderObject node = tester.renderObject(text);
  Rect? clip;
  while (node != view) {
    final parent = node.parent!;
    final local = parent.describeApproximatePaintClip(node);
    if (local != null) {
      final global = MatrixUtils.transformRect(
        parent.getTransformTo(null),
        local,
      );
      clip = clip == null ? global : clip.intersect(global);
    }
    node = parent;
  }
  return clip;
}

Finder _rich(String text) => find.byWidgetPredicate(
  (w) => w is RichText && w.text.toPlainText().contains(text),
);

void main() {
  testWidgets('by default content cannot paint outside the view', (
    tester,
  ) async {
    await _pump(
      tester,
      '<div style="margin-left:-300px">Escaping text</div>'
      '<table width="600"><tr><td>Wide table cell</td></tr></table>',
      const HtmlRenderConfig(enableTextSelection: false),
    );
    expect(tester.takeException(), isNull);
    final view = tester.getRect(find.byType(HtmlEmailView));
    // Laid out outside the view, as the author asked...
    expect(tester.getRect(_rich('Escaping text')).left, lessThan(view.left));
    // ...but clipped to the view, like a WebView frame.
    final clip = _clipAround(tester, _rich('Escaping text'));
    expect(clip, isNotNull);
    expect(clip!.left, greaterThanOrEqualTo(view.left - 0.5));
    expect(clip.right, lessThanOrEqualTo(view.right + 0.5));
  });

  testWidgets('fitToWidth scales oversized content into the view', (
    tester,
  ) async {
    await _pump(
      tester,
      '<table width="600"><tr><td>Wide table cell</td></tr></table>',
      const HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        enableTextSelection: false,
      ),
    );
    final view = tester.getRect(find.byType(HtmlEmailView));
    final table = tester.getRect(find.byType(CssTable).first);
    expect(table.width, lessThanOrEqualTo(view.width + 0.5));
  });

  testWidgets('horizontalScroll pans across wide content', (tester) async {
    await _pump(
      tester,
      '<table width="600" cellpadding="0" cellspacing="0"><tr>'
      '<td width="300">Left cell</td><td width="300">Right cell</td>'
      '</tr></table><p>Short paragraph.</p>',
      const HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.horizontalScroll,
        enableTextSelection: false,
      ),
    );
    expect(tester.takeException(), isNull);
    final view = tester.getRect(find.byType(HtmlEmailView));
    expect(view.width, 300);
    final scrollable = find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, closeTo(300, 1));

    final before = tester.getRect(_rich('Right cell')).left;
    await tester.drag(_rich('Left cell'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(100));
    expect(
      tester.getRect(_rich('Right cell')).left,
      closeTo(before - position.pixels, 1),
    );
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('display:table div stacks block icon children like a browser', (
    tester,
  ) async {
    // Block children of a table box share one anonymous cell (CSS 2.1
    // §17.2.1), so Chrome, Gmail and Apple Mail stack these icons vertically.
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="display:table;width:100%">'
        '<div style="text-align:center"><img width="44" src="$png"></div>'
        '<div style="width:15px"></div>'
        '<div style="text-align:left"><img width="44" src="$png"></div>'
        '<div style="width:15px"></div>'
        '<div style="text-align:left"><img width="44" src="$png"></div>'
        '</div>',
        width: 400,
      ),
    );
    final images = find.byType(Image);
    expect(images, findsNWidgets(3));
    final imageWidgets = images.evaluate().map((e) => find.byWidget(e.widget));
    final rects = imageWidgets.map(tester.getRect).toList();
    expect(rects[1].top, greaterThanOrEqualTo(rects[0].bottom));
    expect(rects[2].top, greaterThanOrEqualTo(rects[1].bottom));
    // The first icon is centred in its full-width block; the others start left.
    final box = tester.getRect(find.byType(HtmlEmailView));
    expect(rects[0].center.dx, closeTo(box.center.dx, 1));
    expect(rects[1].left, closeTo(box.left, 1));
  });

  testWidgets('display:table row follows the box alignment, not always center', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    String html(String style) =>
        '<div style="display:table;width:100%;$style">'
        '<div style="width:40px"><img width="40" src="$png"></div>'
        '<div style="width:40px"><img width="40" src="$png"></div>'
        '</div>';

    // Default: cells left-pack (CSS behaviour), so the first icon sits at the
    // box's left edge.
    await tester.pumpWidget(renderFixHost(html(''), width: 400));
    final defaultLeft = tester.getRect(find.byType(Image).first).left;

    // text-align:center clusters them in the middle, pushing the first icon in.
    await tester.pumpWidget(
      renderFixHost(html('text-align:center'), width: 400),
    );
    final centeredLeft = tester.getRect(find.byType(Image).first).left;

    expect(centeredLeft, greaterThan(defaultLeft + 50));
  });

  testWidgets('display:table distributes percent-width cells across the width', (
    tester,
  ) async {
    // The Lovable social-icon footer: a `display:table;width:100%` box whose
    // `display:table-cell;width:20%` cells must spread evenly across the full
    // width (each cell flexes to its percentage) rather than packing to content
    // at the left. Here two 50% cells, each holding a left-aligned icon, put the
    // second icon at the box's midpoint — not snug against the first.
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:50%;text-align:left">'
        '<img width="40" src="$png"></div>'
        '<div style="display:table-cell;width:50%;text-align:left">'
        '<img width="40" src="$png"></div>'
        '</div>',
        width: 400,
      ),
    );
    final rects = find
        .byType(Image)
        .evaluate()
        .map((e) => tester.getRect(find.byWidget(e.widget)))
        .toList();
    expect(rects, hasLength(2));
    // Cell 0 expanded to ~50% (≈200px), so the second icon starts near the
    // midpoint — far past where content-packing (~40px) would leave it.
    expect(rects[1].left - rects[0].left, greaterThan(150));
  });

  testWidgets('display:table over-specified columns scale to fit', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:20%;height:12px;background:#111111">&nbsp;</div>'
        '<div style="display:table-cell;width:15px;height:12px;background:#222222">&nbsp;</div>'
        '<div style="display:table-cell;width:20%;height:12px;background:#333333">&nbsp;</div>'
        '<div style="display:table-cell;width:15px;height:12px;background:#444444">&nbsp;</div>'
        '<div style="display:table-cell;width:20%;height:12px;background:#555555">&nbsp;</div>'
        '<div style="display:table-cell;width:15px;height:12px;background:#666666">&nbsp;</div>'
        '<div style="display:table-cell;width:20%;height:12px;background:#777777">&nbsp;</div>'
        '<div style="display:table-cell;width:15px;height:12px;background:#888888">&nbsp;</div>'
        '<div style="display:table-cell;width:20%;height:12px;background:#999999">&nbsp;</div>'
        '</div>',
        width: 300,
      ),
    );

    Finder box(Color color) => find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == color,
    );

    final colors = [
      const Color(0xFF111111),
      const Color(0xFF222222),
      const Color(0xFF333333),
      const Color(0xFF444444),
      const Color(0xFF555555),
      const Color(0xFF666666),
      const Color(0xFF777777),
      const Color(0xFF888888),
      const Color(0xFF999999),
    ];
    final rects = [for (final color in colors) tester.getRect(box(color))];
    final view = tester.getRect(find.byType(HtmlEmailView));
    final totalWidth = rects.fold<double>(0, (sum, rect) => sum + rect.width);

    expect(rects.last.right, lessThanOrEqualTo(view.right + 0.01));
    expect(totalWidth, lessThanOrEqualTo(view.width + 0.01));
  });

  testWidgets('display:table exact-fit percent cells keep their widths', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:50%;height:12px;background:#123456">&nbsp;</div>'
        '<div style="display:table-cell;width:50%;height:12px;background:#abcdef">&nbsp;</div>'
        '</div>',
        width: 400,
      ),
    );

    Finder box(Color color) => find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == color,
    );

    expect(tester.getSize(box(const Color(0xFF123456))).width, closeTo(200, 1));
    expect(tester.getSize(box(const Color(0xFFABCDEF))).width, closeTo(200, 1));
  });

  testWidgets('display:table scaled columns still share equal height', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="display:table;width:100%">'
        '<div style="display:table-cell;width:80%;height:48px;background:#334455">&nbsp;</div>'
        '<div style="display:table-cell;width:80%;height:12px;background:#556677">&nbsp;</div>'
        '</div>',
        width: 240,
      ),
    );

    Finder box(Color color) => find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == color,
    );

    final tall = tester.getRect(box(const Color(0xFF334455)));
    final short = tester.getRect(box(const Color(0xFF556677)));
    expect(tall.height, closeTo(short.height, 0.01));
    expect(tall.height, greaterThan(40));
  });

  testWidgets('CSS table border has no internal cell divider', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="border:1px;border-style:solid;border-color:#b1d3ff">'
        '<tr><td>Copy</td><td>Button</td></tr></table>',
      ),
    );
    // Only the table's own box is outlined; the cells draw no dividers.
    final outerBorders = tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.byType(CssTable),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.border)
        .whereType<Border>()
        .where((border) => border.top.color == const Color(0xFFB1D3FF))
        .toList();
    expect(outerBorders, hasLength(1));
    expect(outerBorders.single.top.width, 0);
    expect(outerBorders.single.top, isNot(BorderSide.none));
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';

void main() {
  testWidgets('float:left pins a max-width box to the left, not centered', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="text-align:center">'
        '<div style="float:left;max-width:200px;width:100%;background:#eeeeee">x</div>'
        '</div>',
        width: 600,
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFEEEEEE),
        );
    // The 600px host is centered in the 800px test view (left edge x=100), so
    // a left-aligned box sits at ~100; a centered one would be far to the right.
    expect(tester.getTopLeft(find.byWidget(box)).dx, lessThan(150));
  });

  testWidgets('unused width separates left and right floated badge groups', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:540px">'
        '<table style="float:left"><tr><td style="width:120px">One</td>'
        '<td style="width:20px"></td></tr></table>'
        '<table style="float:left"><tr><td style="width:120px">Two</td>'
        '<td style="width:20px"></td></tr></table>'
        '<table style="float:left"><tr><td style="width:120px">Three</td></tr></table>'
        '<table style="float:right"><tr><td style="width:120px">Four</td></tr></table>'
        '</div>',
        width: 600,
      ),
    );
    final three = find.byWidget(renderFixRichContaining(tester, 'Three')!);
    final four = find.byWidget(renderFixRichContaining(tester, 'Four')!);
    final tables = find.byType(CssTable);
    expect(tables, findsNWidgets(4));
    final thirdTable = tables.at(2);
    final fourthTable = tables.at(3);

    expect(tester.getTopLeft(four).dy, closeTo(tester.getTopLeft(three).dy, 2));
    // The right float sits at the box's right edge: the width the four
    // tables leave is between the groups. (Floats take their tables' own
    // widths, cell padding and spacing included, not the declared cell
    // widths: 540px less the four tables. Chrome's tables, with its 2px
    // default border spacing, are wider and the fourth wraps below.)
    final box = tester.getRect(find.byType(HtmlEmailView));
    final widths = [
      for (var i = 0; i < 4; i++) tester.getRect(tables.at(i)).width,
    ].fold<double>(0, (sum, width) => sum + width);
    expect(
      tester.getRect(fourthTable).left - tester.getRect(thirdTable).right,
      closeTo(540 - widths, 1),
    );
    expect(tester.getRect(fourthTable).right, closeTo(box.left + 540, 1));
  });
}

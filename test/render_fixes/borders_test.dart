import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/paint/css_box_decoration.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('dashed cell border uses patterned border decoration', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="0" cellpadding="0"><tbody><tr>'
        '<td style="width:118px;height:118px;border-radius:16px;'
        'border:1px dashed #facdcd">x</td>'
        '</tr></tbody></table>',
      ),
    );

    // The CSS box decoration paints the dashed sides with the background.
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere((c) => c.decoration is CssBoxDecoration);
    final decoration = box.decoration! as CssBoxDecoration;
    expect(decoration.cssBorders!.top!.style, CssBorderStyle.dashed);
  });

  testWidgets('border shorthand without a style does not draw a border', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="border:medium;color:#000;table-layout:fixed;width:100%">'
        '<tr><td><a style="color:#fff;text-decoration:underline">COLORS</a></td>'
        '<td><a style="color:#fff;text-decoration:underline">PRODUCTS</a></td>'
        '<td><a style="color:#fff;text-decoration:underline">REVIEWS</a></td>'
        '</tr></table>',
        width: 600,
      ),
    );

    final visibleBorders = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.border)
        .whereType<Border>()
        .where(
          (border) =>
              border.top != BorderSide.none ||
              border.right != BorderSide.none ||
              border.bottom != BorderSide.none ||
              border.left != BorderSide.none,
        )
        .toList();
    expect(visibleBorders, isEmpty);

    final linkSpan = renderFixSpanWithText(tester, 'COLORS')!;
    expect(linkSpan.style?.color, const Color(0xffffffff));
    expect(linkSpan.style?.decoration, TextDecoration.underline);
    expect(linkSpan.style?.decorationColor, const Color(0xffffffff));
  });

  testWidgets('border longhands (style/width/color) draw a border', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="border-style:solid;border-width:thin;border-color:#dadce0;'
        'border-radius:8px;padding:10px">boxed</div>',
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).border != null,
        );
    final deco = box.decoration as BoxDecoration;
    expect(deco.border!.top.color, const Color(0xFFDADCE0));
    expect(deco.borderRadius, BorderRadius.circular(8));
  });

  testWidgets('img border-radius:50% clips to an oval', (tester) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<img src="$png" width="20" height="20" style="border-radius:50%" alt="a">',
      ),
    );
    expect(find.byType(ClipOval), findsOneWidget);
  });

  testWidgets('border:0 draws no border (not a 1px hairline)', (tester) async {
    // `border: 0` parses to a zero-width side; Flutter renders BorderSide(width:0)
    // as a 1px hairline, so it must map to BorderSide.none instead of a black line.
    await tester.pumpWidget(
      renderFixHost(
        '<table style="border:0"><tbody><tr>'
        '<td style="border:0">a</td><td style="border:0">b</td>'
        '</tr></tbody></table>',
      ),
    );
    expect(tester.takeException(), isNull);
    for (final d in tester.widgetList<DecoratedBox>(
      find.byType(DecoratedBox),
    )) {
      final dec = d.decoration;
      if (dec is BoxDecoration && dec.border != null) {
        expect(
          dec.border!.top,
          BorderSide.none,
          reason: 'border:0 must not draw a hairline',
        );
      }
    }
    // A non-table box with border:0 likewise draws nothing.
    await tester.pumpWidget(renderFixHost('<div style="border:0">x</div>'));
    for (final d in tester.widgetList<DecoratedBox>(
      find.byType(DecoratedBox),
    )) {
      final dec = d.decoration;
      if (dec is BoxDecoration && dec.border != null) {
        expect(dec.border!.top, BorderSide.none);
      }
    }
  });

  testWidgets('per-corner border-radius rounds only the named corners', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="200" bgcolor="#ffffff" '
        'style="border-top-left-radius:16px;border-top-right-radius:16px">'
        '<tbody><tr><td>card</td></tr></tbody></table>',
        width: 300,
      ),
    );
    expect(tester.takeException(), isNull);
    BorderRadius? found;
    for (final c in tester.widgetList<Container>(find.byType(Container))) {
      final d = c.decoration;
      if (d is BoxDecoration && d.borderRadius is BorderRadius) {
        found = d.borderRadius as BorderRadius;
      }
    }
    expect(found, isNotNull);
    expect(found!.topLeft, const Radius.circular(16));
    expect(found.topRight, const Radius.circular(16));
    expect(found.bottomLeft, Radius.zero);
    expect(found.bottomRight, Radius.zero);
  });

  testWidgets('border-spacing pads a single-cell box (no cell padding)', (
    tester,
  ) async {
    // A metric tile whose only inset comes from `border-spacing` on the table.
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-color:#18181B">'
        '<table style="border-spacing:30px 10px"><tbody><tr>'
        '<td style="padding:0">Subs</td>'
        '</tr></tbody></table></div>',
        width: 400,
      ),
    );
    expect(tester.takeException(), isNull);
    final text = renderFixRichContaining(tester, 'Subs')!;
    final t = tester.getRect(find.byWidget(text));
    // Find the dark box and confirm the text is inset by border-spacing.
    for (final c in tester.widgetList<Container>(find.byType(Container))) {
      final d = c.decoration;
      final col = d is BoxDecoration ? d.color : c.color;
      if (col == const Color(0xFF18181B)) {
        final box = tester.getRect(find.byWidget(c));
        expect(t.left - box.left, greaterThan(20)); // ~30px horizontal
        expect(t.top - box.top, greaterThan(6)); // ~10px vertical
        return;
      }
    }
    fail('dark box not found');
  });

  testWidgets('boxed links keep their border and shrink to content', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:600px">'
        '<a style="display:flex;float:right;border:1px solid #c1b8ca;'
        'border-radius:4px;padding:8px 15px">Set up in Slack</a>'
        '</div>',
        width: 600,
      ),
    );

    final border = renderFixDecoratedBorder(tester);
    expect(border.top.color, const Color(0xFFC1B8CA));
    expect(border.top.width, 1);

    final button = tester.getRect(find.text('Set up in Slack'));
    expect(button.width, lessThan(300));
  });
}

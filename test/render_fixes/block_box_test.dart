import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('empty block honors CSS height (logo divider)', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<span style="display:block;height:40px;background:#cccccc"></span>',
      ),
    );
    final size = tester.getSize(find.byType(HtmlEmailView));
    expect(size.height, 40);
  });

  testWidgets('a cell with its own align=center still centers', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr><td align="center">mid</td></tr></tbody></table>',
      ),
    );
    final rich = renderFixRichContaining(tester, 'mid');
    expect(rich!.textAlign, TextAlign.center);
  });

  testWidgets('receipt cell keeps padding and nested labels left aligned', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="400"><tr><td align="center" style="padding:25px 15%">'
        '<table width="100%" style="text-align:left"><tr>'
        '<td>Merchant</td><td style="text-align:right">Xsolla</td>'
        '</tr></table></td></tr></table>',
        width: 800,
      ),
    );
    expect(
      renderFixRichContaining(tester, 'Merchant')!.textAlign,
      TextAlign.left,
    );
    expect(
      renderFixRichContaining(tester, 'Xsolla')!.textAlign,
      TextAlign.right,
    );
    final table = tester.widget<CssTable>(find.byType(CssTable).first);
    final text = renderFixRichContaining(tester, 'Merchant')!;
    expect(
      tester.getTopLeft(find.byWidget(text)).dx -
          tester.getTopLeft(find.byWidget(table)).dx,
      closeTo(60, 3),
    );
  });

  testWidgets('a non-breaking-space block keeps its line-box height', (
    tester,
  ) async {
    // `<div>&nbsp;</div>` is a visible spacer bar (the nbsp is significant, not
    // collapsible whitespace) — it must not collapse to zero height. (Binance
    // footer gray divider.)
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-color:#efefef">&nbsp;</div>',
        width: 400,
      ),
    );
    final box = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          ((w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).color ==
                      const Color(0xFFEFEFEF)) ||
              w.color == const Color(0xFFEFEFEF)),
    );
    expect(box, findsWidgets);
    expect(tester.getSize(box.first).height, greaterThan(8));
  });

  testWidgets('max-width block fills its container, not shrinks to content', (
    tester,
  ) async {
    // A `max-width` block (no explicit width) fills up to that width like any
    // block, rather than collapsing to its content — Binance's white spacer
    // bar (`<div style="max-width:600px">&nbsp;</div>`).
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-color:#abcdef;max-width:600px;margin:0 auto">'
        '&nbsp;</div>',
        width: 1000,
      ),
    );
    final box = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFFABCDEF),
    );
    expect(box, findsWidgets);
    expect(tester.getSize(box.first).width, closeTo(600, 1));
  });

  testWidgets('inline small line-height does not collapse the block line box', (
    tester,
  ) async {
    // A link with `line-height:12px` inside a `line-height:1.6em` paragraph
    // must keep the block's line-height as the floor (CSS strut), so the
    // spacing above/below stays — Apple's "View ..." link rows.
    await tester.pumpWidget(
      renderFixHost(
        '<p style="font-size:17px;line-height:1.6em;margin:0">'
        '<a href="https://x.test" style="line-height:12px">View App Store Connect</a>'
        '</p>',
        width: 400,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) {},
        ),
      ),
    );
    final rt = renderFixRichContaining(tester, 'View App Store Connect')!;
    // ~1.6 * 17 = 27px, not the link's 12px.
    expect(tester.getSize(find.byWidget(rt)).height, greaterThan(24));
  });

  testWidgets('a button cell is tappable across its padding, not just the icon', (
    tester,
  ) async {
    // A social-icon/button cell: the link only wraps a small icon, but the user
    // aims at the whole padded box (the gray circle). Tapping the padding ring —
    // outside the icon — must still navigate.
    const png = kBlack12By12Png;
    String? tapped;
    await tester.pumpWidget(
      renderFixHost(
        '<table style="background:#bdc1c6;border-radius:50px;width:12px"><tbody>'
        '<tr><td style="padding:8px;font-size:0;width:12px">'
        '<a href="https://x.test/social"><img src="$png" width="12" height="12" '
        'alt=""></a></td></tr></tbody></table>',
        width: 400,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          // Opt-in: Chrome hits the cell, not the link, in its padding.
          linkHitArea: HtmlLinkHitArea.buttonCells,
          onLinkTap: (url, _) => tapped = url,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final box = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFFBDC1C6),
    );
    final rect = tester.getRect(box.first);
    // 3px in from the top edge — inside the gray ring, outside the centred icon.
    await tester.tapAt(Offset(rect.center.dx, rect.top + 3));
    await tester.pump();
    expect(tapped, 'https://x.test/social');
  });

  testWidgets('negative margin is clamped instead of crashing', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="margin-left:-20px;padding:-5px">offset list</div>',
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('offset list'), findsOneWidget);
  });

  testWidgets('empty cell honors a row height="24px" spacer', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table cellpadding="0"><tbody>'
        '<tr height="24px"><td style="background:#f8f9fa"></td></tr>'
        '</tbody></table>',
        width: 600,
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFF8F9FA),
        );
    expect(tester.getSize(find.byWidget(box)).height, greaterThanOrEqualTo(24));
  });

  testWidgets('px line-height is fixed, not scaled by a larger child font', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="line-height:32px"><div style="font-size:24px">Big</div></div>',
      ),
    );
    final span = renderFixSpanWithText(tester, 'Big')!;
    // height multiplier resolves against the child's own 24px font: 32/24.
    expect(span.style!.height, closeTo(32 / 24, 0.01));
  });

  testWidgets('em line-height resolves against the element own font-size', (
    tester,
  ) async {
    // An `<h1 style="font-size:40px;line-height:1.1em">` is 44px tall, not
    // 1.1×parent — otherwise wrapped lines overlap (Apple "Welcome" header).
    await tester.pumpWidget(
      renderFixHost(
        '<h1 style="font-size:40px;line-height:1.1em">Welcome to the Apple '
        'Developer Program</h1>',
        width: 260,
      ),
    );
    final span = renderFixSpanWithText(tester, 'Welcome')!;
    expect(span.style!.fontSize, 40);
    expect(span.style!.height, closeTo(1.1, 0.01)); // 44px / 40px
  });

  testWidgets(
    'percent-height product wrapper is safe during intrinsic sizing',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table style="width:100%"><tr>'
          '<td style="width:100%;padding:0">'
          '<table style="width:100%;height:100%"><tr><td style="padding:0">'
          '<table style="width:100%;height:100%"><tbody>'
          '<tr><td>Title</td></tr>'
          '<tr><td style="height:100%"></td></tr>'
          '<tr><td><a>SHOP NOW</a></td></tr>'
          '</tbody></table>'
          '</td></tr></table>'
          '</td></tr></table>',
          width: 600,
        ),
      );

      expect(renderFixRichContaining(tester, 'SHOP NOW'), isNotNull);
    },
  );

  testWidgets('max-width limits a block width', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="max-width:300px">A fairly long line of text that would '
        'otherwise stretch far wider than three hundred logical pixels</div>',
        width: 1000,
      ),
    );
    final rich = renderFixRichContaining(tester, 'fairly long')!;
    expect(tester.getSize(find.byWidget(rich)).width, lessThanOrEqualTo(301));
  });

  testWidgets('margin:0 auto 0 0 left-aligns a max-width block', (
    tester,
  ) async {
    // `margin-right:auto` (with margin-left:0) pushes the box left, not centre
    // — a left-aligned icon (`max-width:25px;margin:0 auto 0 0`).
    await tester.pumpWidget(
      renderFixHost(
        '<div style="text-align:center">'
        '<div style="max-width:50px;margin:0 auto 0 0;background-color:#abcdef">x</div>'
        '</div>',
        width: 600,
      ),
    );
    final box = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFFABCDEF),
    );
    final hostLeft = tester.getTopLeft(find.byType(HtmlEmailView)).dx;
    // The box hugs the left edge, not centred.
    expect(tester.getTopLeft(box).dx, closeTo(hostLeft, 2));
  });

  testWidgets('em letter-spacing resolves against the element font-size', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<p style="font-size:40px;letter-spacing:0.1em">AB</p>',
        width: 400,
      ),
    );
    final span = renderFixSpanWithText(tester, 'AB');
    // 0.1em of 40px = 4px, not 0.1 x a smaller inherited size.
    expect(span?.style?.letterSpacing, closeTo(4.0, 0.2));
  });

  testWidgets('min-height reserves space including content-box padding', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="min-height:40px;padding:12px 0;background:#abcdef">x</div>',
        width: 300,
      ),
    );
    // content-box: 40 + 12 + 12 = 64.
    final box = tester.widgetList<Container>(find.byType(Container)).where((c) {
      final d = c.decoration;
      return d is BoxDecoration && d.color == const Color(0xFFABCDEF);
    }).toList();
    expect(box, isNotEmpty);
    expect(
      tester.getSize(find.byWidget(box.first)).height,
      greaterThanOrEqualTo(63.5),
    );
  });
}

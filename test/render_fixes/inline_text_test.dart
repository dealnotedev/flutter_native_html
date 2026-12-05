import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('empty inline elements do not add a line before a block CTA', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="400" cellspacing="0" cellpadding="0" '
        'style="border-collapse:collapse"><tbody><tr>'
        '<td style="padding:0;background:#fa1ed2">'
        '<em></em><span></span>'
        '<a style="display:block;font-size:18px;line-height:28px;'
        'padding:8px 16px;border:1px solid #fa1ed2;'
        'background:#fa1ed2">Watch now</a>'
        '</td></tr></tbody></table>',
        width: 400,
      ),
    );

    // The CTA is exactly its 28px line box + 16px vertical padding + 2px
    // border. Empty formatting nodes before it must not create another line.
    expect(
      tester.getSize(find.byType(HtmlEmailView)).height,
      closeTo(46, 0.01),
    );
    expect(renderFixRichContaining(tester, 'Watch now'), isNotNull);
  });

  testWidgets('meaningful empty-looking inline content is preserved', (
    tester,
  ) async {
    const png = kGreenPixelPng;
    await tester.pumpWidget(
      renderFixHost(
        '<div><span></span>&nbsp;<br><img src="$png" width="1" height="1"></div>',
      ),
    );

    final rich = tester.widgetList<RichText>(find.byType(RichText)).toList();
    expect(rich.any((r) => r.text.toPlainText().contains('\u00a0\n')), isTrue);
    expect(
      rich.any((r) {
        var hasWidget = false;
        r.text.visitChildren((span) {
          if (span is WidgetSpan) hasWidget = true;
          return true;
        });
        return hasWidget;
      }),
      isTrue,
    );
  });

  testWidgets('cell inherits text-align:center from an ancestor (CSS)', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="text-align:center">'
        '<table><tbody><tr><td>cell text</td></tr></tbody></table>'
        '</div>',
      ),
    );
    final rich = renderFixRichContaining(tester, 'cell text');
    expect(rich, isNotNull);
    expect(rich!.textAlign, TextAlign.center);
  });

  testWidgets('th remains centered by default', (tester) async {
    await tester.pumpWidget(
      renderFixHost('<table><thead><tr><th>Header</th></tr></thead></table>'),
    );

    expect(
      renderFixRichContaining(tester, 'Header')!.textAlign,
      TextAlign.center,
    );
  });

  testWidgets('leading whitespace at a block edge is trimmed', (tester) async {
    // Source indentation before a marker (`<td>\n    •</td>`) collapses to a
    // leading space; CSS strips whitespace at a block's edge. Without trimming,
    // that space + the bullet wrap onto a second line in a narrow cell, dropping
    // the dot a line below its text. The cell's text must start at the bullet.
    await tester.pumpWidget(
      renderFixHost(
        '<table cellpadding="0"><tbody>'
        '<tr><td style="width:10px;padding-left:24px;font-size:18px">\n'
        '          &#8226;</td><td>item</td></tr>'
        '<tr><td colspan="2"></td></tr>'
        '</tbody></table>',
        width: 400,
      ),
    );
    expect(renderFixRichContaining(tester, '•')!.text.toPlainText(), '•');
  });

  testWidgets('a non-breaking space at a block edge is preserved', (
    tester,
  ) async {
    // Only collapsible whitespace is stripped at the edge — `&nbsp;` stays.
    await tester.pumpWidget(renderFixHost('<p>&nbsp;keep</p>'));
    expect(
      renderFixRichContaining(tester, 'keep')!.text.toPlainText(),
      ' keep',
    );
  });

  testWidgets('narrow width= cell is not clamped (no char-wrap squish)', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr>'
        '<td>Date</td><td>Description</td>'
        '<td width="20" align="right">Amount Paid</td>'
        '</tr></tbody></table>',
      ),
    );
    // The amount column should grow to fit "Amount Paid" on one line, so its
    // rendered RichText is far wider than the 20px hint.
    final rich = renderFixRichContaining(tester, 'Amount Paid');
    expect(rich, isNotNull);
    expect(tester.getSize(find.byWidget(rich!)).width, greaterThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('font-size:0 collapses line metrics so an icon button is round', (
    tester,
  ) async {
    // A round icon button (social-icon footer): the cell sets `font-size:0` so
    // the line box hugs the icon instead of sitting in a ~20px default-font
    // line, which would make the padded box a tall pill. We render the rich text
    // with a 0 base font so the empty-line metrics collapse; the icon (a
    // WidgetSpan) still defines the line's height. Assert that mechanism — the
    // icon-bearing rich text uses a 0 base font.
    const png = kBlack12By12Png;
    final html =
        '<table style="background:#bdc1c6;border-radius:50px;width:12px"><tbody>'
        '<tr><td style="padding:8px;font-size:0;width:12px">'
        '<img src="$png" width="12" height="12" alt=""></td></tr></tbody></table>';
    await tester.runAsync(() async {
      await tester.pumpWidget(renderFixHost(html, width: 400));
      // Let the MemoryImage decode so the icon's WidgetSpan gets its 12px size.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    });
    await tester.pump();

    // Mechanism: the icon-bearing rich text (a WidgetSpan, no text runs) carries
    // a ~1px base font, collapsing the empty-line metrics.
    final iconRich = tester.widgetList<RichText>(find.byType(RichText)).where((
      rt,
    ) {
      var hasWidget = false;
      rt.text.visitChildren((s) {
        if (s is WidgetSpan) hasWidget = true;
        return true;
      });
      return hasWidget;
    });
    expect(iconRich, isNotEmpty);
    expect(iconRich.first.text.style?.fontSize, 1);

    // Result: the padded box hugs the 12px icon (~12 + 8*2 = 28 square — a
    // circle), instead of a taller pill from a default ~20px line.
    final box = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFFBDC1C6),
    );
    final s = tester.getSize(box.first);
    expect(s.height, closeTo(28, 2));
    expect(s.height, closeTo(s.width, 1));
  });

  testWidgets('by default a button cell is tappable on its icon only', (
    tester,
  ) async {
    // Chrome: a click on the cell's padding ring hits the TD; a click on
    // the linked icon follows the link.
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
    await tester.tapAt(Offset(rect.center.dx, rect.top + 3));
    await tester.pump();
    expect(tapped, isNull);
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(tapped, 'https://x.test/social');
  });

  testWidgets('text-transform:uppercase uppercases inherited text', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="text-transform:uppercase"><a href="x">Contacts</a></div>',
      ),
    );
    final rich = renderFixRichContaining(tester, 'CONTACTS');
    expect(rich, isNotNull);
    expect(renderFixRichContaining(tester, 'Contacts'), isNull);
  });

  testWidgets('email inside an <a> is not double-linkified', (tester) async {
    String? tapped;
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://x.test">write to a@example.com now</a>',
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) => tapped = url,
        ),
      ),
    );
    // The email stays part of the anchor's single run and taps go to the
    // anchor href — not a separate mailto: auto-link.
    final span = renderFixSpanWithText(tester, 'a@example.com');
    expect(span!.recognizer, isNotNull);
    (span.recognizer as dynamic).onTap();
    expect(tapped, 'https://x.test');
  });

  testWidgets('cells without valign default to vertical middle', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr>'
        '<td style="padding:20px 0">CONTACTS</td>'
        '<td><div style="width:1px;height:16px;background:#000;display:block"></div></td>'
        '<td style="padding:20px 0">SUPPORT</td>'
        '</tr></tbody></table>',
      ),
    );
    final divider = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (w) =>
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == const Color(0xff000000),
        );
    final dividerRect = tester.getRect(find.byWidget(divider));
    final contacts = tester.getRect(find.text('CONTACTS'));
    final support = tester.getRect(find.text('SUPPORT'));
    expect(dividerRect.center.dy, closeTo(contacts.center.dy, 0.01));
    expect(dividerRect.center.dy, closeTo(support.center.dy, 0.01));
    expect(dividerRect.height, 16);
  });

  testWidgets('img width="N" is used when CSS width is percent', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="max-width:75px"><img style="width:100%" width="75" src="$png" alt="logo"></div>',
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.width, 75);
  });

  testWidgets('all-fixed-width fallback row scales to fit, no overflow', (
    tester,
  ) async {
    // cellspacing forces the Row fallback; fixed cells summing over the
    // (border-shrunk) container must scale down instead of overflowing.
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="2" style="border:1px solid #cccccc"><tbody><tr>'
        '<td width="300">a</td><td width="300">b</td>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('heading UA font-size is relative to the parent font-size', (
    tester,
  ) async {
    // An `<h6>` inside a `font-size:24px` block is 0.67x24 = 16.08px (Chrome's
    // `h6 { font-size: 0.67em }`), not 0.67x root — UA heading `em` sizes
    // follow the parent (Binance subject heading wrapped in a 24px div).
    await tester.pumpWidget(
      renderFixHost('<div style="font-size:24px"><h6>Margin Call</h6></div>'),
    );
    final span = renderFixSpanWithText(tester, 'Margin Call')!;
    expect(span.style!.fontSize, closeTo(16.08, 0.1));
  });

  testWidgets('fixed-width block is centered inside align="center"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%"><tbody><tr><td align="center">'
        '<table width="200"><tbody><tr><td>x</td></tr></tbody></table>'
        '</td></tr></tbody></table>',
        width: 1000,
      ),
    );
    final inner = tester
        .widgetList<CssTable>(find.byType(CssTable))
        .firstWhere((t) => tester.getSize(find.byWidget(t)).width == 200);
    expect(tester.getCenter(find.byWidget(inner)).dx, closeTo(500, 1));
  });

  testWidgets('a <center> keeps centering inside an aligned cell', (
    tester,
  ) async {
    // A parent cell's `align` is inherited-like: an element with its own
    // alignment (here `<center>`, UA text-align:center) must keep it rather
    // than being overridden by the enclosing `<td align="left">`.
    await tester.pumpWidget(
      renderFixHost(
        '<table><tr><td align="left">'
        '<center><a href="https://x.test">hi</a></center>'
        '</td></tr></table>',
      ),
    );
    expect(renderFixRichContaining(tester, 'hi')!.textAlign, TextAlign.center);
  });

  testWidgets('bold font-family names preserve explicit CSS text weight', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<span style="font-family:&quot;Arial Black&quot;,&quot;Arial Bold&quot;,'
        'Gadget,sans-serif;font-size:16px;font-weight:400">\$350.00</span>',
      ),
    );

    final price = renderFixSpanWithText(tester, r'$350.00')!;
    expect(price.style?.fontWeight, FontWeight.normal);
  });

  testWidgets('product card spacer rows align CTA buttons at the bottom', (
    tester,
  ) async {
    String card(String title, String price) =>
        '<div style="display:table-cell;vertical-align:top;width:33.333333%">'
        '<table height="100%" width="100%" style="height:100%;table-layout:fixed">'
        '<tbody><tr><td style="padding:10px;vertical-align:top">'
        '<table width="100%" style="height:100%;table-layout:fixed"><tbody>'
        '<tr><td style="height:120px;background:#eee">image</td></tr>'
        '<tr><td align="center"><table align="center"><tr>'
        '<td style="font-size:16px;line-height:1.3;text-align:center">$title</td>'
        '</tr></table></td></tr>'
        '<tr><td align="center"><table align="center"><tr>'
        '<td style="font-family:&quot;Arial Black&quot;,&quot;Arial Bold&quot;,'
        'Gadget,sans-serif;font-size:16px;font-weight:400">$price</td>'
        '</tr></table></td></tr>'
        '<tr><td style="height:100%"></td></tr>'
        '<tr><td align="center" style="padding-top:9px">'
        '<table style="border-collapse:separate;line-height:100%"><tr>'
        '<td bgcolor="#6490F4" style="background:#6490F4">'
        '<a style="display:inline-block;background:#6490F4;'
        'padding:15px 20px;color:#fff;text-decoration:none">SHOP NOW</a>'
        '</td></tr></table>'
        '</td></tr></tbody></table>'
        '</td></tr></tbody></table>'
        '</div>';

    await tester.pumpWidget(
      renderFixHost(
        '<div style="display:table;width:100%;height:100%">'
        '${card('Burgundy with butterflies 16 quinceanera champagne glasses', r'$350.00')}'
        '${card('Green quinceanera brindis package', r'$140.00')}'
        '${card('Gold quinceanera cake knife and server', r'$39.00')}'
        '</div>',
        width: 600,
      ),
    );

    final buttons = tester
        .widgetList<RichText>(find.byType(RichText))
        .where((rt) => rt.text.toPlainText().contains('SHOP NOW'))
        .map((rt) => find.byWidget(rt))
        .toList();

    expect(buttons, hasLength(3));
    final tops = buttons.map((button) => tester.getTopLeft(button).dy).toList();
    expect(tops[1], closeTo(tops[0], 2));
    expect(tops[2], closeTo(tops[0], 2));
  });

  testWidgets('percentage-width block paints only its declared fraction', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:200px;background:#fadecd">'
        '<div style="width:59%;height:6px;background:#e77427"></div></div>',
        width: 400,
      ),
    );
    final fill = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFFE77427),
    );
    expect(tester.getSize(fill).width, closeTo(118, 1));
  });

  testWidgets('percentage-width progress fill ignores inherited text-align', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%" style="text-align:center"><tr><td>'
        '<table width="100%" style="background:#e3e3e3;height:8px">'
        '<tr><td style="padding:0">'
        '<table width="92.639%" style="height:8px"><tr>'
        '<td style="background:#b3261e;height:8px;font-size:1px">&nbsp;</td>'
        '</tr></table>'
        '</td></tr></table>'
        '</td></tr></table>',
        width: 464,
      ),
    );

    final grey = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == const Color(0xFFE3E3E3),
    );
    final red = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == const Color(0xFFB3261E),
    );
    final greyRect = tester.getRect(grey.first);
    final redRect = tester.getRect(red.first);
    expect(redRect.left, closeTo(greyRect.left, 0.01));
    expect(redRect.width, closeTo(greyRect.width * 0.92639, 1));
  });

  testWidgets('icon+label pill button stays on one line (no icon-over-text)', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%"><tbody><tr>'
        '<td><a style="display:inline-block;padding:9px 14px;border-radius:9999px">'
        '<img width="18" height="18" style="margin-right:8px" src="$png"><span>Comment</span></a></td>'
        '<td width="8"></td>'
        '<td><a style="display:inline-block;padding:9px 14px;border-radius:9999px">'
        '<img width="18" height="18" style="margin-right:8px" src="$png"><span>Restack</span></a></td>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    final rich = renderFixRichContaining(tester, 'Comment')!;
    // One line: icon (18) + label fit on a single ~18px-tall run, not stacked.
    expect(tester.getSize(find.byWidget(rich)).height, lessThan(28));
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets(
    'a table button centers a plain inline link despite CSS dimensions',
    (tester) async {
      const label = 'Accept invitation';
      const href = 'https://example.test/invite';
      final taps = <String>[];
      for (final (width, height) in [(390.0, 44.0), (700.0, 36.0)]) {
        await tester.pumpWidget(
          renderFixHost(
            '''
          <style>
            a, span { border:0 !important; padding:0 !important; }
            @media (max-width:600px) {
              td, a, span { height:44px !important; line-height:24px !important; }
            }
          </style>
          <table cellpadding="0" cellspacing="0" style="font-size:16px;line-height:30px">
            <tr><td align="center" height="36" style="background:#625afa;border-radius:4px">
              <a href="$href" style="height:28px;width:100%;color:white">
                <span style="white-space:nowrap;height:36px;font-weight:bold">&nbsp;&nbsp;$label&nbsp;&nbsp;</span>
              </a>
            </td></tr>
          </table>
          ''',
            width: width,
            config: HtmlRenderConfig(
              pauseOffscreenImageAnimations: false,
              onLinkTap: (url, _) => taps.add(url),
            ),
          ),
        );

        final button = tester.getRect(
          find.byWidgetPredicate((widget) {
            final decoration = widget is DecoratedBox
                ? widget.decoration
                : null;
            return decoration is BoxDecoration &&
                decoration.color == const Color(0xff625afa);
          }),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.byWidget(renderFixRichContaining(tester, label)!),
        );
        final start = paragraph.text.toPlainText().indexOf(label);
        final textBox = paragraph
            .getBoxesForSelection(
              TextSelection(
                baseOffset: start,
                extentOffset: start + label.length,
              ),
            )
            .single
            .toRect();
        final labelCenter = paragraph.localToGlobal(textBox.center);
        expect(button.height, closeTo(height, 0.1));
        expect(labelCenter.dy, closeTo(button.center.dy, 2));
        expect(labelCenter.dx, closeTo(button.center.dx, 1));
        await tester.tapAt(Offset(button.left + 2, button.center.dy));
        expect(tester.takeException(), isNull);
      }
      expect(taps, [href, href]);
    },
  );

  testWidgets('fixed-height table cell centers its content vertically', (
    tester,
  ) async {
    const png = kGreenPixelPng;
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="0" cellpadding="0"><tbody><tr>'
        '<td style="padding:0;width:118px;height:118px;background:#16161d;'
        'border-radius:16px;border:1px dashed #facdcd">'
        '<div style="max-width:56px;margin:0 auto">'
        '<img src="$png" width="56" height="56" '
        'style="display:block;margin:0 auto"></div>'
        '</td></tr></tbody></table>',
        width: 200,
      ),
    );

    final cellBox = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFF16161D),
        );
    final cellRect = tester.getRect(find.byWidget(cellBox));
    final imageRect = tester.getRect(find.byType(Image));
    expect(imageRect.center.dy, closeTo(cellRect.center.dy, 0.01));
  });

  testWidgets('fixed-height table cell still honors valign top', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="0" cellpadding="0"><tbody><tr>'
        '<td valign="top" style="padding:0;width:118px;height:118px">'
        '<div style="display:block;width:20px;height:20px;background:#f00"></div>'
        '</td></tr></tbody></table>',
      ),
    );

    final cellRect = tester.getRect(find.byType(CssTableCell));
    final marker = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFFF0000),
        );
    expect(
      tester.getRect(find.byWidget(marker)).top,
      closeTo(cellRect.top, 0.01),
    );
  });

  testWidgets('table text-align overrides the default th centering', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="text-align:left;width:300px"><thead><tr>'
        '<th style="width:24px;padding:16px 0 16px 16px">Status</th>'
        '<th style="width:100%;padding:16px">Job</th>'
        '<th style="white-space:nowrap;padding:16px 16px 16px 0">Annotations</th>'
        '</tr></thead><tbody><tr>'
        '<td style="padding:16px 0 16px 16px">x</td>'
        '<td style="width:100%;padding:16px">CI / verify</td>'
        '<td style="white-space:nowrap;padding:16px 16px 16px 0">2</td>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );

    expect(
      renderFixRichContaining(tester, 'Status')!.textAlign,
      TextAlign.left,
    );
    expect(renderFixRichContaining(tester, 'Job')!.textAlign, TextAlign.left);
    expect(
      renderFixRichContaining(tester, 'Annotations')!.textAlign,
      TextAlign.left,
    );
    expect(
      tester.getTopLeft(find.textContaining('Job')).dx,
      closeTo(tester.getTopLeft(find.textContaining('CI / verify')).dx, 1),
    );
  });

  testWidgets('full-width block text does not widen fixed email tables', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:650px;border-collapse:collapse"><tr>'
        '<td style="padding:0 16px">'
        '<span style="display:block;width:100%;font-size:24px;line-height:28px">'
        'Dear customer, thank you for placing your order!'
        '</span>'
        '</td></tr></table>',
        width: 700,
      ),
    );

    final view = tester.getRect(find.byType(HtmlEmailView));
    final headline = tester.getRect(find.textContaining('thank you'));
    expect(headline.left, greaterThanOrEqualTo(view.left));
    expect(headline.right, lessThanOrEqualTo(view.right));
  });

  testWidgets('flex table columns use remaining width beside fixed siblings', (
    tester,
  ) async {
    const png = kGreenPixelPng;

    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:650px;border-collapse:collapse"><tr>'
        '<td style="padding:0 16px">'
        '<table style="width:100%;border-collapse:collapse"><tr>'
        '<th style="width:160px;padding:0;vertical-align:top">'
        '<img src="$png" width="160" height="190" style="display:block;width:auto;max-width:160px">'
        '</th>'
        '<th style="padding:0 0 0 16px;vertical-align:top">'
        '<table style="width:100%;border-collapse:collapse"><tr><td>'
        '<span style="display:block;width:100%">'
        'Automatic coffee machine with a milk frother and slim housing'
        '</span>'
        '</td></tr><tr><td>'
        '<span style="display:block;width:100%">Price: UAH 15,999</span>'
        '</td></tr></table>'
        '</th>'
        '<th style="width:130px;padding:0 0 0 16px;vertical-align:top">'
        '<span style="display:inline-block;font-size:24px">15 999 ₴</span>'
        '</th>'
        '</tr></table>'
        '</td></tr></table>',
        width: 700,
      ),
    );

    final view = tester.getRect(find.byType(HtmlEmailView));
    final title = tester.getRect(
      find.textContaining('Automatic coffee machine'),
    );
    final total = tester.getRect(find.textContaining('15 999 ₴'));
    expect(title.right, lessThanOrEqualTo(total.left));
    expect(total.right, lessThanOrEqualTo(view.right));
  });

  testWidgets('CSS text-align overrides a cell align attribute', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tr><td align="center" style="text-align:left">left</td></tr></table>',
      ),
    );
    expect(renderFixRichContaining(tester, 'left')!.textAlign, TextAlign.left);
  });

  testWidgets('table align="center" positions the table, not the cell text', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table align="center"><tbody><tr><td>x</td></tr></tbody></table>',
      ),
    );
    final rich = renderFixRichContaining(tester, 'x');
    // The table is centered as a box, but the cell text is not forced center.
    expect(rich!.textAlign, isNot(TextAlign.center));
  });

  testWidgets('fixed-width padded bullet cell does not overlap text (colspan '
      'fallback)', (tester) async {
    // A `width:10px` bullet cell with `padding-left:24px`, in a table made
    // irregular by a trailing `colspan` row (so it takes the Row fallback). The
    // bullet's border box must include its padding, or the dot overflows onto
    // the text. Assert the bullet ends before the text begins.
    await tester.pumpWidget(
      renderFixHost(
        '<table cellpadding="0"><tbody>'
        '<tr><td style="width:10px;padding:0 10px 0 24px;font-size:18px">&#8226;</td>'
        '<td style="padding:0 24px 0 0">Lorem ipsum dolor sit amet here</td></tr>'
        '<tr><td style="padding:0 10px 0 24px;font-size:18px">&#8226;</td>'
        '<td style="padding:0 24px 0 0">Second item without repeated width</td></tr>'
        '<tr><td colspan="2" style="height:20px"></td></tr>'
        '</tbody></table>',
        width: 600,
      ),
    );
    final bullet = renderFixRichContaining(tester, '•')!;
    final text = renderFixRichContaining(tester, 'Lorem')!;
    final bulletRight = tester.getBottomRight(find.byWidget(bullet)).dx;
    final textLeft = tester.getTopLeft(find.byWidget(text)).dx;
    expect(textLeft, greaterThanOrEqualTo(bulletRight));
    final secondBullet = renderFixRichContaining(tester, '•')!;
    final secondText = renderFixRichContaining(tester, 'Second item')!;
    expect(
      tester.getTopLeft(find.byWidget(secondText)).dx -
          tester.getBottomRight(find.byWidget(secondBullet)).dx,
      lessThan(40),
    );
  });

  testWidgets(
    'auto table distributes extra width by the authored cell widths',
    (tester) async {
      for (final (cssWidth, expectedWidth) in [
        ('100%', 330.0),
        ('172px', 172.0),
      ]) {
        await tester.pumpWidget(
          renderFixHost(
            '<table cellpadding="0" cellspacing="0" style="width:$cssWidth">'
            '<tr><td width="22">·</td><td width="128">Docs</td></tr>'
            '</table>',
            width: 330,
          ),
        );
        final table = tester.getRect(find.byType(CssTable));
        final label = tester.getTopLeft(
          find.byWidget(renderFixRichContaining(tester, 'Docs')!),
        );
        expect(table.width, closeTo(expectedWidth, 0.1));
        expect(label.dx - table.left, closeTo(expectedWidth * 22 / 150, 0.1));
      }
    },
  );

  testWidgets('inline-table elements flow horizontally, not stacked', (
    tester,
  ) async {
    // `display:inline-table` (e.g. a row of social-icon tables) must lay out
    // side by side, not as block tables stacked vertically.
    await tester.pumpWidget(
      renderFixHost(
        '<div>'
        '<table style="display:inline-table"><tbody><tr><td>A</td></tr></tbody></table>'
        '<table style="display:inline-table"><tbody><tr><td>B</td></tr></tbody></table>'
        '</div>',
        width: 400,
      ),
    );
    final a = find.byWidget(renderFixRichContaining(tester, 'A')!);
    final b = find.byWidget(renderFixRichContaining(tester, 'B')!);
    expect(tester.getTopLeft(a).dy, closeTo(tester.getTopLeft(b).dy, 2));
    expect(tester.getTopLeft(b).dx, greaterThan(tester.getTopLeft(a).dx));
  });

  testWidgets('stylesheet table width bounds inline-block percent tables', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<style>'
        '.email-body_inner{width:570px;margin:0 auto}'
        '.card{padding:6px 8px;text-align:center;border:1px solid #dedfe2}'
        '</style>'
        '<table width="100%" cellpadding="0" cellspacing="0"><tr>'
        '<td align="center">'
        '<table class="email-body_inner" width="1000" cellpadding="0" cellspacing="0">'
        '<tr><td>'
        '<main style="display:inline-block;max-width:800px;background:#eeeeee">'
        '<div style="display:inline-block;width:100%;max-width:100%">'
        '<table align="left" width="33.3%" cellpadding="10" cellspacing="5" '
        'style="height:120px"><tr><td class="card" style="background:#111111">'
        '<a>0</a><p style="margin:0">New Events</p>'
        '</td></tr></table>'
        '<table align="left" width="33.3%" cellpadding="10" cellspacing="5" '
        'style="height:120px"><tr><td class="card" style="background:#222222">'
        '<a>0</a><p style="margin:0">Volume Anomalies</p>'
        '</td></tr></table>'
        '<table align="right" width="33.3%" cellpadding="10" cellspacing="5" '
        'style="height:120px"><tr><td class="card" style="background:#333333">'
        '<a>19</a><p style="margin:0">Events with Property Issues</p>'
        '</td></tr></table>'
        '</div>'
        '</main>'
        '</td></tr></table>'
        '</td></tr></table>',
        width: 1000,
      ),
    );

    Finder box(Color color) => find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == color,
    );

    final mainRect = tester.getRect(box(const Color(0xFFEEEEEE)));
    final cardRects = [
      tester.getRect(box(const Color(0xFF111111))),
      tester.getRect(box(const Color(0xFF222222))),
      tester.getRect(box(const Color(0xFF333333))),
    ];

    expect(mainRect.width, lessThanOrEqualTo(570.01));
    expect(cardRects[0].top, closeTo(cardRects[1].top, 0.01));
    expect(cardRects[1].top, closeTo(cardRects[2].top, 0.01));
    expect(cardRects.last.right, lessThanOrEqualTo(mainRect.right + 0.01));
  });

  testWidgets('fixed-width table grows to fit content (not clamped)', (
    tester,
  ) async {
    // A table/cell `width` is a minimum: content (here wide text in a 20px
    // cell) grows the table instead of being squeezed — Binance social icons.
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:20px"><tbody><tr>'
        '<td style="width:20px">WIDETEXT</td></tr></tbody></table>',
        width: 400,
      ),
    );
    expect(tester.getSize(find.byType(CssTable)).width, greaterThan(40));
  });

  testWidgets('fixed-width table keeps its width and is not stretched', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:600px;margin:0 auto;background:#cccccc">'
        '<tbody><tr><td>x</td></tr></tbody></table>',
        width: 1000,
      ),
    );
    // The table must stay 600px wide instead of filling the 1000px host.
    expect(tester.getSize(find.byType(CssTable)).width, 600);
  });

  testWidgets('a fixed-width content table keeps its width on a wide screen', (
    tester,
  ) async {
    // A classic 775px email panel full of text must stay 775 (centered) on a
    // wide window — not balloon to the unwrapped text width / fill the viewport.
    // (The fixed-width column grows only to min-content, not max-content.)
    await tester.pumpWidget(
      renderFixHost(
        '<table width="775"><tbody><tr>'
        '<td style="width:775px;background:#212429">'
        '<p style="color:#fff">Mini Motorways is a strategy simulation game '
        'about designing the road map for a growing city. Build a traffic '
        'network, one road at a time, to create a bustling metropolis.</p>'
        '</td></tr></tbody></table>',
        width: 1200,
      ),
    );
    await tester.pump();
    final panel = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == const Color(0xFF212429),
    );
    expect(tester.getSize(panel.first).width, closeTo(775, 1));
  });

  testWidgets(
    'full-width profile table gives its image column the capped width',
    (tester) async {
      const png = kEncodedPixelPngbf780;
      await tester.pumpWidget(
        renderFixHost(
          '<table width="100%" style="max-width:200px;margin:0 auto;'
          'background-color:#FA1ED2;border-radius:200px"><tbody><tr>'
          '<td style="padding:4px"><div style="max-width:200px;margin:0 auto">'
          '<img src="$png" alt="profile" width="112" height="112" '
          'style="display:block;width:100%;height:auto;margin:0 auto;'
          'border-radius:200px">'
          '</div></td></tr></tbody></table>',
          width: 450,
        ),
      );
      await tester.pump();

      final image = tester
          .widgetList<Image>(find.byType(Image))
          .singleWhere((widget) => widget.semanticLabel == 'profile');
      expect(tester.getSize(find.byWidget(image)), const Size(192, 192));
      final background = tester
          .widgetList<Container>(find.byType(Container))
          .singleWhere(
            (container) =>
                container.decoration is BoxDecoration &&
                (container.decoration as BoxDecoration).color ==
                    const Color(0xFFFA1ED2),
          );
      expect(tester.getSize(find.byWidget(background)), const Size(200, 200));
    },
  );

  testWidgets('table cell preserves background border-radius', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr>'
        '<td style="background-color:#a0d4b4;border-radius:8px;padding:10px">go</td>'
        '</tr></tbody></table>',
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFA0D4B4),
        );
    expect(
      (box.decoration as BoxDecoration).borderRadius,
      BorderRadius.circular(8),
    );
  });

  testWidgets('fixed inline-block table cells wrap instead of being squeezed', (
    tester,
  ) async {
    String cell(String label) =>
        '<td width="118" style="display:inline-block;width:118px;'
        'padding:0 8px 16px"><div>$label</div></td>';
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%" style="max-width:536px;margin:0 auto;'
        'text-align:center">'
        '<tbody><tr>${cell('One')}${cell('Two')}${cell('Three')}'
        '${cell('Four')}</tr></tbody></table>',
        width: 450,
      ),
    );

    final one = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'One')!),
    );
    final two = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Two')!),
    );
    final three = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Three')!),
    );
    final four = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Four')!),
    );
    expect(two.top, closeTo(one.top, 0.01));
    expect(three.top, closeTo(one.top, 0.01));
    expect(four.top, greaterThan(one.bottom));
    final view = tester.getRect(find.byType(HtmlEmailView));
    expect(four.center.dx, closeTo(view.center.dx, 0.01));
  });

  testWidgets('responsive half-width table cells wrap into a 2x2 grid', (
    tester,
  ) async {
    String cell(String label) =>
        '<td class="half" width="118" style="display:inline-block;'
        'max-width:118px;padding:0 8px 16px"><div>$label</div></td>';
    await tester.pumpWidget(
      renderFixHost(
        '<style>@media only screen and (max-width:599px){'
        '.icons{max-width:268px!important}'
        '.half{width:50%!important;max-width:50%!important;'
        'padding-left:0!important;padding-right:0!important;'
        'display:inline-block!important}}</style>'
        '<table class="icons" width="100%" style="max-width:536px;'
        'margin:0 auto"><tbody><tr>${cell('One')}${cell('Two')}'
        '${cell('Three')}${cell('Four')}</tr></tbody></table>',
        width: 500,
      ),
    );

    final one = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'One')!),
    );
    final two = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Two')!),
    );
    final three = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Three')!),
    );
    final four = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Four')!),
    );
    expect(two.top, closeTo(one.top, 0.01));
    expect(three.top, greaterThan(one.bottom));
    expect(four.top, closeTo(three.top, 0.01));
    expect(three.left, closeTo(one.left, 0.01));
    expect(four.left, closeTo(two.left, 0.01));
  });

  testWidgets('table cell with display:none is dropped', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr>'
        '<th style="display:none">HIDDEN</th>'
        '<th>SHOWN</th>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    expect(renderFixRichContaining(tester, 'SHOWN'), isNotNull);
    expect(renderFixRichContaining(tester, 'HIDDEN'), isNull);
  });

  testWidgets('responsive table renders only the visible desktop/mobile row', (
    tester,
  ) async {
    const html =
        '<style>'
        '@media only screen and (max-width:600px){'
        '.desktop{display:none!important}'
        '.mobile{display:table-row!important}'
        '}'
        '</style>'
        '<table><tbody>'
        '<tr class="desktop"><td>DESKTOP BADGES</td></tr>'
        '<tr class="mobile" style="display:none"><td>MOBILE BADGES</td></tr>'
        '</tbody></table>';

    await tester.pumpWidget(renderFixHost(html, width: 800));
    expect(renderFixRichContaining(tester, 'DESKTOP BADGES'), isNotNull);
    expect(renderFixRichContaining(tester, 'MOBILE BADGES'), isNull);

    await tester.pumpWidget(renderFixHost(html, width: 400));
    expect(renderFixRichContaining(tester, 'DESKTOP BADGES'), isNull);
    expect(renderFixRichContaining(tester, 'MOBILE BADGES'), isNotNull);
  });

  testWidgets('fallback table: fixed-width cell of wrapping text does not crash', (
    tester,
  ) async {
    // A px-width cell in the Row-based fallback must be bounded; otherwise the
    // wrapping text inside it gets infinite width and the layout asserts.
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="2"><tbody><tr>'
        '<td width="400">This is a long sentence that must wrap inside a fixed '
        'width cell without crashing the layout engine</td>'
        '<td>x</td>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline-block table shrinks to content (icons do not spread)', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="text-align:center">'
        '<table style="display:inline-block"><tbody><tr>'
        '<td width="48">A</td><td width="48">B</td><td width="48">C</td>'
        '</tr></tbody></table></div>',
        width: 600,
      ),
    );
    // Sized to its ~144px content, not stretched across the 600px line.
    expect(tester.getSize(find.byType(CssTable)).width, lessThan(200));
  });

  testWidgets('table-layout:fixed fits its container (no content overflow)', (
    tester,
  ) async {
    // Long unbreakable IDs must not push a fixed-layout table past its width:
    // columns split equally and the content wraps inside.
    await tester.pumpWidget(
      renderFixHost(
        '<table style="table-layout:fixed;width:100%"><tbody><tr>'
        '<td>imagen-4.0-ultra-generate-001</td>'
        '<td>gemini-3.1-flash-image</td>'
        '</tr></tbody></table>',
        width: 300,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CssTable)).width, lessThanOrEqualTo(300));
  });

  testWidgets(
    'a cell wider than its table fills the row instead of overflowing',
    (tester) async {
      // A `full-width` fill idiom expressed in px (a cell asking for the whole
      // body width inside a narrower table) must yield to its fixed gutters and
      // fill the remainder, not force the column to its literal width.
      await tester.pumpWidget(
        renderFixHost(
          '<table style="width:520px"><tbody><tr>'
          '<td style="width:60px">&nbsp;</td>'
          '<td style="width:600px;text-align:center">Disclaimer</td>'
          '<td style="width:60px">&nbsp;</td>'
          '</tr></tbody></table>',
          width: 700,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(CssTable)).width,
        lessThanOrEqualTo(520.5),
      );
      // The three fixed columns ask for 62 + 602 + 62 = 726px (cell padding
      // included) of a 520px table, so each narrows from its specified
      // width toward its min-content width in proportion to how far apart
      // the two are (CSS Tables, as in Chrome): the &nbsp; gutters (16px
      // min-content) keep 44.8px and the copy column (142px min-content)
      // gets 430.3px, i.e. 428.3px of text width inside its padding.
      final rt = renderFixRichContaining(tester, 'Disclaimer')!;
      expect(tester.getSize(find.byWidget(rt)).width, closeTo(428.3, 1));
    },
  );

  testWidgets('fallback (ragged) table centres a centred text cell', (
    tester,
  ) async {
    // A colspan makes the table ragged → fallback path. A `text-align:center`
    // cell must still centre its content (the cell box must not shrink it to the
    // left), matching the native path. Mirrors Google One's footer address.
    await tester.pumpWidget(
      renderFixHost(
        '<table align=center style="width:400px;text-align:center;margin:0 auto">'
        '<tbody>'
        '<tr><td align=center>Centred line</td></tr>'
        '<tr><td colspan=3 style="font-size:0;line-height:0">&nbsp;</td></tr>'
        '<tr><td align=center>Another centred line</td></tr>'
        '</tbody></table>',
        width: 600,
      ),
    );
    expect(tester.takeException(), isNull);
    final a = renderFixRichContaining(tester, 'Centred line')!;
    final b = renderFixRichContaining(tester, 'Another centred line')!;
    double cx(RichText rt) =>
        tester.getTopLeft(find.byWidget(rt)).dx +
        tester.getSize(find.byWidget(rt)).width / 2;
    // Both rows share the same 400px table, so they centre on the same axis.
    expect(cx(a), closeTo(cx(b), 1));
  });

  testWidgets('per-side table border draws only the given edges', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%;border-top:2px solid #00a046;'
        'border-bottom:1px solid #eaeaea"><tbody><tr><td>x</td></tr></tbody></table>',
        width: 600,
      ),
    );
    final border = renderFixDecoratedBorder(tester);
    expect(border.top.color, const Color(0xFF00A046));
    expect(border.top.width, 2);
    expect(border.bottom.color, const Color(0xFFEAEAEA));
    expect(border.left, BorderSide.none);
    expect(border.right, BorderSide.none);
  });

  testWidgets('widthless align="center" table shrinks and centers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      renderFixHost(
        '<table align="center"><tbody><tr>'
        '<td>A</td><td>email@example.com</td>'
        '</tr></tbody></table>',
        width: 1000,
      ),
    );
    final size = tester.getSize(find.byType(CssTable));
    expect(size.width, lessThan(900)); // shrunk to content, not full width
    expect(tester.getCenter(find.byType(CssTable)).dx, closeTo(500, 1));
  });

  testWidgets(
    'cell align centers a block heading without leaking into tables',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table width="100%"><tr><td align="center">'
          '<h3>Convenient with us</h3></td></tr></table>',
          width: 600,
        ),
      );
      expect(
        renderFixRichContaining(tester, 'Convenient with us')!.textAlign,
        TextAlign.center,
      );
    },
  );

  testWidgets('two floated menu tables form one four-item row', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div><table style="float:left;width:275px"><tr>'
        '<td width="50%">One</td><td width="50%">Two</td></tr></table>'
        '<table style="float:right;width:275px"><tr>'
        '<td width="50%">Three</td><td width="50%">Four</td></tr></table></div>',
        width: 600,
      ),
    );
    final widgets = ['One', 'Two', 'Three', 'Four']
        .map((text) => find.byWidget(renderFixRichContaining(tester, text)!))
        .toList();
    final top = tester.getTopLeft(widgets.first).dy;
    for (final widget in widgets.skip(1)) {
      expect(tester.getTopLeft(widget).dy, closeTo(top, 2));
    }
  });

  testWidgets('legacy align left/right auto tables share one header row', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="600" cellspacing="0" cellpadding="0"><tr><td>'
        '<table align="left" width="auto" cellspacing="0" cellpadding="0">'
        '<tr><td>Google Cloud</td></tr></table>'
        '<table align="right" width="auto" cellspacing="0" cellpadding="0">'
        '<tr><td><a>MY CONSOLE</a></td></tr></table>'
        '</td></tr></table>',
        width: 600,
      ),
    );

    final logo = find.byWidget(
      renderFixRichContaining(tester, 'Google Cloud')!,
    );
    final console = find.byWidget(
      renderFixRichContaining(tester, 'MY CONSOLE')!,
    );
    final hostRect = tester.getRect(find.byType(HtmlEmailView));

    expect(
      tester.getTopLeft(console).dy,
      closeTo(tester.getTopLeft(logo).dy, 2),
    );
    expect(tester.getRect(logo).left, closeTo(hostRect.left, 2));
    expect(tester.getRect(console).right, closeTo(hostRect.right, 2));
  });

  testWidgets('responsive inline-block social table stays centered', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<style>@media only screen and (max-width:600px){'
        '.social,.social td{display:inline-block!important}'
        'table.social{width:auto!important}'
        '}</style>'
        '<table style="width:600px"><tr><td style="padding:0 30px">'
        '<table style="width:100%"><tr><td align="left" style="width:540px">'
        '<table style="width:100%"><tr><td align="center">'
        '<table class="social"><tr>'
        '<td style="padding-right:10px"><img width="48" src="$png"></td>'
        '<td style="padding-right:10px"><img width="48" src="$png"></td>'
        '<td style="padding-right:10px"><img width="48" src="$png"></td>'
        '<td><img width="48" src="$png"></td>'
        '</tr></table>'
        '</td></tr></table>'
        '</td></tr></table>'
        '</td></tr></table>',
        width: 400,
      ),
    );
    final images = find.byType(Image);
    expect(images, findsNWidgets(4));
    final first = tester.getRect(images.first);
    final last = tester.getRect(images.last);
    final groupCenter = (first.left + last.right) / 2;
    final viewCenter = tester.getRect(find.byType(HtmlEmailView)).center.dx;

    for (var i = 1; i < 4; i++) {
      expect(tester.getRect(images.at(i)).top, closeTo(first.top, 2.1));
    }
    expect(groupCenter, closeTo(viewCenter, 2));
  });

  testWidgets('auto-width floated image tables fit and wrap inside a cell', (
    tester,
  ) async {
    const pixel = kEncodedPixelPngbf780;
    String icon(int index) =>
        '''
      <table align="left" cellspacing="0" cellpadding="0" style="display:inline;float:left">
        <tr><td style="padding:0 ${index == 3 ? 0 : 10}px 9px 0">
          <a href="https://example.test/$index"><img src="$pixel" width="48" height="48" style="display:block"></a>
        </td></tr>
      </table>
    ''';

    for (final width in [390.0, 156.0, 390.0]) {
      await tester.pumpWidget(
        renderFixHost('''
          <table width="100%" cellspacing="0" cellpadding="0">
            <tr><td align="center" style="padding:0 18px">
              <table align="center" cellspacing="0" cellpadding="0">
                <tr><td align="center">
                  ${List.generate(4, icon).join('\n')}
                </td></tr>
              </table>
            </td></tr>
          </table>
          ''', width: width),
      );
      final email = tester.getRect(find.byType(HtmlEmailView));
      final imageWidgets = find.byType(Image);
      expect(imageWidgets, findsNWidgets(4));
      final images = [
        for (var i = 0; i < 4; i++) tester.getRect(imageWidgets.at(i)),
      ];
      for (final image in images) {
        expect(image.width, closeTo(48, 0.1));
        expect(image.left, greaterThanOrEqualTo(email.left + 18 - 0.1));
        expect(image.right, lessThanOrEqualTo(email.right - 18 + 0.1));
      }
      if (width == 390) {
        for (var i = 1; i < images.length; i++) {
          expect(images[i].top, closeTo(images.first.top, 0.1));
          expect(images[i].left - images[i - 1].right, closeTo(10, 0.1));
        }
        expect(
          (images.first.left + images.last.right) / 2,
          closeTo(email.center.dx, 0.1),
        );
      } else {
        expect(images[1].top, closeTo(images[0].top, 0.1));
        expect(images[2].top, greaterThan(images[1].bottom));
        expect(images[3].top, closeTo(images[2].top, 0.1));
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('percent table inside auto inline-block cell shrinks to content', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tr>'
        '<td style="display:inline-block;width:32px;height:32px;background:#999">A</td>'
        '<td style="display:inline-block;width:32px;height:32px;background:#999">B</td>'
        '<td style="display:inline-block;padding-left:8px">'
        '<table width="100%"><tr>'
        '<td style="width:32px;height:32px;border:1px solid #424242;text-align:center">+1</td>'
        '</tr></table>'
        '</td>'
        '</tr></table>',
        width: 400,
      ),
    );

    final plus = find.byWidget(renderFixRichContaining(tester, '+1')!);
    final plusRect = tester.getRect(plus);
    // The table around "+1" (the outer table is a row of inline-blocks).
    final innerTables = [
      find.ancestor(of: plus, matching: find.byType(CssTable)).first,
    ];

    expect(plusRect.width, lessThan(80));
    expect(
      innerTables.map(tester.getSize).any((size) => size.width > 100),
      isFalse,
      reason: 'the +1 inner table must not stretch across the whole row',
    );
  });

  testWidgets('inline-block link with full-width table keeps the table width', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a style="display:inline-block;text-decoration:none">'
        '<table width="100%" style="background:#fff"><tr>'
        '<td style="width:50%;padding:24px"><h2>Widget copy</h2></td>'
        '<td style="width:50%;text-align:right"><div style="width:260px;height:160px;background:#ddd"></div></td>'
        '</tr></table>'
        '</a>',
        width: 512,
      ),
    );

    final widestTable = tester
        .widgetList<CssTable>(find.byType(CssTable))
        .map((table) => tester.getSize(find.byWidget(table)).width)
        .fold<double>(0, (max, width) => width > max ? width : max);
    expect(widestTable, greaterThan(450));
  });

  testWidgets('fixed-width linked table button stays visible on narrow screens', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%"><tr><td style="text-align:center">'
        '<table width="100%"><tr><td align="middle">'
        '<a style="display:inline-block;vertical-align:top;text-decoration:none">'
        '<table width="auto" style="border-collapse:separate"><tr>'
        '<td width="390" style="width:390px;border-radius:24px;'
        'padding:12px 24px;text-align:center;font-size:16px;font-weight:600;'
        'background-color:#0a66c2;color:#ffffff;border:1px solid #0a66c2;'
        'line-height:1.25">'
        '<a style="display:inline-block;text-decoration:none">'
        '<span style="color:#ffffff">View this post</span>'
        '</a>'
        '</td></tr></table>'
        '</a>'
        '</td></tr></table>'
        '</td></tr></table>',
        width: 320,
      ),
    );

    final label = renderFixRichContaining(tester, 'View this post');
    expect(label, isNotNull);
    expect(tester.getSize(find.byWidget(label!)).height, lessThan(80));

    final buttonBox = find
        .byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              ((widget.decoration as BoxDecoration).color ==
                  const Color(0xff0a66c2)),
        )
        .first;
    final rect = tester.getRect(buttonBox);
    expect(rect.width, greaterThan(250));
    expect(rect.height, lessThan(80));
  });

  testWidgets(
    'widthless table button inside centered cell shrinks to content',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table width="100%"><tr><td align="center">'
          '<table style="border-collapse:separate;line-height:100%">'
          '<tr><td bgcolor="#EA71DF" style="background:#EA71DF">'
          '<a style="display:inline-block;background:#EA71DF;'
          'font-size:14px;font-weight:700;padding:18px 30px;'
          'color:#fff;text-decoration:none">ORDER WITH DISCOUNT</a>'
          '</td></tr></table>'
          '</td></tr></table>',
          width: 600,
        ),
      );

      final pinkBoxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where(
            (box) =>
                box.decoration is BoxDecoration &&
                ((box.decoration as BoxDecoration).color ==
                    const Color(0xffea71df)),
          )
          .map((box) => find.byWidget(box))
          .toList();
      final widestPink = pinkBoxes
          .map((box) => tester.getSize(box).width)
          .fold<double>(0, (max, width) => width > max ? width : max);

      expect(widestPink, lessThan(340));
      expect(widestPink, greaterThan(180));
    },
  );

  testWidgets('widthless cell-styled link button table shrinks to content', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="600" cellspacing="0" cellpadding="0"><tr><td>'
        '<table width="100%" cellspacing="0" cellpadding="0"><tr><td>'
        '<table cellspacing="0" cellpadding="0" role="presentation">'
        '<tr><th bgcolor="#0078D4" style="background:#0078D4;'
        'border:1px solid #0078D4;border-radius:2px;'
        'padding:8px 20px;min-width:100px;font-size:18px;'
        'line-height:24px;font-weight:600">'
        '<a href="https://x.test" style="text-decoration:none;color:#fff">'
        '<strong style="color:#fff">Submit your interest</strong>'
        '</a></th></tr></table>'
        '</td></tr></table>'
        '</td></tr></table>',
        width: 600,
      ),
    );

    final blueBoxes = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where(
          (box) =>
              box.decoration is BoxDecoration &&
              ((box.decoration as BoxDecoration).color ==
                  const Color(0xff0078d4)),
        )
        .map((box) => find.byWidget(box))
        .toList();
    final widestBlue = blueBoxes
        .map((box) => tester.getSize(box).width)
        .fold<double>(0, (max, width) => width > max ? width : max);

    // Flutter widget tests use the Ahem font, so this is wider than the real
    // Segoe UI button. The regression is the 600px full-width stretch.
    expect(widestBlue, lessThan(500));
    expect(widestBlue, greaterThan(180));
  });

  testWidgets('responsive full-width float tables stack into a 2x2 grid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      renderFixHost(
        '<style>@media only screen and (max-width:600px){'
        '.es-left,.es-right{width:100% !important}}</style>'
        '<div><table class="es-left" style="float:left;width:275px"><tr>'
        '<td width="50%">One</td><td width="50%">Two</td></tr></table>'
        '<table class="es-right" style="float:right;width:275px"><tr>'
        '<td width="50%">Three</td><td width="50%">Four</td></tr></table></div>',
        width: 400,
      ),
    );
    final one = find.byWidget(renderFixRichContaining(tester, 'One')!);
    final two = find.byWidget(renderFixRichContaining(tester, 'Two')!);
    final three = find.byWidget(renderFixRichContaining(tester, 'Three')!);
    final four = find.byWidget(renderFixRichContaining(tester, 'Four')!);
    expect(tester.getTopLeft(two).dy, closeTo(tester.getTopLeft(one).dy, 2));
    expect(tester.getTopLeft(four).dy, closeTo(tester.getTopLeft(three).dy, 2));
    expect(
      tester.getTopLeft(three).dy,
      greaterThan(tester.getBottomLeft(one).dy),
    );
  });

  testWidgets('unequal floated tables preserve their ratio without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="600"><tr><td><div>'
        '<table style="float:left"><tr><td width="390">Wide</td></tr></table>'
        '<table style="float:right"><tr><td width="190">Narrow</td></tr></table>'
        '</div></td></tr></table>',
        width: 600,
      ),
    );
    final wide = find.byWidget(renderFixRichContaining(tester, 'Wide')!);
    final narrow = find.byWidget(renderFixRichContaining(tester, 'Narrow')!);
    expect(
      tester.getTopLeft(narrow).dy,
      closeTo(tester.getTopLeft(wide).dy, 2),
    );
    final host = find.byType(HtmlEmailView);
    expect(
      tester.getRect(narrow).right,
      lessThanOrEqualTo(tester.getRect(host).right + 1),
    );
  });

  testWidgets('percentage-width table paints only its declared fraction', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="50%" align="center" style="background:#9146ff;'
        'border-radius:50px"><tbody><tr><td style="padding:14px">CTA</td>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );
    final button = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == const Color(0xFF9146FF),
    );
    final rect = tester.getRect(button.first);
    final view = tester.getRect(find.byType(HtmlEmailView));
    expect(rect.width, closeTo(200, 0.01));
    expect(rect.center.dx, closeTo(view.center.dx, 0.01));
  });

  testWidgets('image-only table column stays intrinsic beside text', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%"><tr><td><img width="20" src="$png"></td>'
        '<td>Suggestion text</td></tr></table>',
        width: 500,
      ),
    );
    final image = find.byType(Image).first;
    final text = find.byWidget(
      renderFixRichContaining(tester, 'Suggestion text')!,
    );
    // Chrome gives auto columns the table's spare width in proportion to
    // their max-content widths, the image column too (a 22px image cell
    // and a 212px text cell share 500px as 47 | 453), which is why email
    // templates put width="1" on such cells. The image keeps its 20px.
    expect(tester.getRect(image).width, 20);
    expect(
      tester.getTopLeft(text).dx - tester.getRect(image).right,
      closeTo(27, 1),
    );
  });

  testWidgets('three legacy aligned percent tables share one row', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div><table width="33.3%" align="left"><tr><td>Card A</td></tr></table>'
        '<table width="33.3%" align="left"><tr><td>Card B</td></tr></table>'
        '<table width="33.3%" align="right"><tr><td>Card C</td></tr></table></div>',
        width: 600,
      ),
    );
    final cards = [
      'Card A',
      'Card B',
      'Card C',
    ].map((s) => find.byWidget(renderFixRichContaining(tester, s)!)).toList();
    final y = tester.getTopLeft(cards.first).dy;
    for (final card in cards.skip(1)) {
      expect(tester.getTopLeft(card).dy, closeTo(y, 2));
    }
  });

  testWidgets('transparent table border reserves layout spacing', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:200px;height:40px;background:#cccccc"></div>'
        '<table style="width:200px;border:20px solid transparent">'
        '<tr><td><div style="width:40px;height:10px;background:#ff0000"></div></td></tr></table>',
        width: 300,
      ),
    );

    final hero = find
        .byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  const Color(0xffcccccc),
        )
        .first;
    final content = find
        .byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  const Color(0xffff0000),
        )
        .first;

    expect(
      tester.getRect(content).top - tester.getRect(hero).bottom,
      allOf(greaterThanOrEqualTo(20), lessThan(25)),
    );
  });

  testWidgets('dir="rtl" reverses table column order', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table dir="rtl" style="direction:rtl" width="400"><tbody><tr>'
        '<td style="direction:ltr">FIRST</td>'
        '<td style="direction:ltr">SECOND</td>'
        '</tr></tbody></table>',
        width: 1000,
      ),
    );
    final first = renderFixRichContaining(tester, 'FIRST')!;
    final second = renderFixRichContaining(tester, 'SECOND')!;
    // In RTL the first DOM cell renders on the right.
    expect(
      tester.getCenter(find.byWidget(first)).dx,
      greaterThan(tester.getCenter(find.byWidget(second)).dx),
    );
  });

  testWidgets('cellspacing table fills cell backgrounds to full row height', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="3"><tbody><tr>'
        '<td bgcolor="#ff0000" valign="top">A</td>'
        '<td bgcolor="#00ff00" valign="top">B<br>C<br>D</td>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    Container boxOf(Color c) => tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (w) =>
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == c,
        );
    final short = tester.getSize(find.byWidget(boxOf(const Color(0xFFFF0000))));
    final tall = tester.getSize(find.byWidget(boxOf(const Color(0xFF00FF00))));
    // The single-line red cell's background fills the same height as the
    // 3-line green cell (the row height), not just its own text height.
    expect(short.height, tall.height);
    expect(short.height, greaterThan(40));
  });

  testWidgets('table background-image with background-size:100% scales to fit', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table style="background-image:url($png);background-size:100%;width:200px">'
        '<tbody><tr><td>hi</td></tr></tbody></table>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    // A full-width background image scales to the box width, its height
    // following the image's ratio (Chrome: 100% auto).
    final found = renderFixBackgroundLayers(tester).single;
    expect(
      found.layer.layer.size,
      const CssBackgroundSize(width: CssLength(100, CssLengthUnit.percent)),
    );
    final tile = renderFixTiling(found, const Size(10, 5)).tile;
    expect(tile.width, closeTo(found.box.width, 0.01));
    expect(tile.height, closeTo(found.box.width / 2, 0.01));
  });

  testWidgets('table cell renders its CSS background-image', (tester) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr><td style="background-image:url($png);'
        'background-size:cover;width:200px;height:100px">cell</td>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final background = renderFixBackgroundLayers(
      tester,
    ).where((found) => found.layer.layer.size == CssBackgroundSize.cover);
    expect(background, isNotEmpty);
    expect(background.first.layer.image, isNotNull);
  });

  testWidgets('spanning table cell keeps its CSS background-image', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody><tr><td>a</td><td>b</td></tr><tr>'
        '<td colspan="2" style="background-image:url($png);'
        'background-size:cover;height:100px">wide</td>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    final background = renderFixBackgroundLayers(
      tester,
    ).where((found) => found.layer.layer.size == CssBackgroundSize.cover);
    expect(background, isNotEmpty);
    expect(background.first.layer.image, isNotNull);
  });

  testWidgets('width:100% inline-block table is full-width (divider rule)', (
    tester,
  ) async {
    // A `display:inline-block; width:100%` table is a full-width divider, not a
    // content-sized inline element — its border-top must span the width.
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%" style="border-top:solid 2px #202124;'
        'display:inline-block"><tbody><tr><td></td></tr></tbody></table>',
        width: 500,
      ),
    );
    expect(renderFixDecoratedBorder(tester).top.width, 2);
    expect(tester.getSize(find.byType(CssTable)).width, greaterThan(400));
  });

  testWidgets('empty nested table does not steal width from centered buttons', (
    tester,
  ) async {
    // Substack footer shape: [ <table margin:0 auto> group ] [ empty table ].
    // The structural empty table must collapse so the first cell receives the
    // full row width and can centre its group against the whole email.
    await tester.pumpWidget(
      renderFixHost(
        '<table width="100%"><tbody><tr>'
        '<td><table width="auto" style="margin:0 auto"><tbody><tr>'
        '<td><a style="display:inline-block;padding:9px 14px">Like</a></td>'
        '</tr></tbody></table></td>'
        '<td align="right"><table width="auto"><tbody><tr></tr></tbody></table></td>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    expect(tester.takeException(), isNull);
    final like = renderFixRichContaining(tester, 'Like')!;
    final r = tester.getRect(find.byWidget(like));
    final view = tester.getRect(find.byType(HtmlEmailView));
    final center = (r.left + r.right) / 2;
    final viewCenter = (view.left + view.right) / 2;
    // Centre of the "Like" group sits near the email's midpoint, not pinned to
    // the left edge.
    expect(
      (center - viewCenter).abs(),
      lessThan(40),
      reason: 'group center=$center should be ~$viewCenter',
    );
    expect(
      r.left,
      greaterThan(view.left + 60),
      reason: 'group should not hug the left edge',
    );
  });

  testWidgets(
    'real sibling beside centered sub-table remains in the same row',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table width="100%"><tbody><tr>'
          '<td><table width="auto" style="margin:0 auto"><tbody><tr>'
          '<td>Like</td></tr></tbody></table></td>'
          '<td align="right">Read</td>'
          '</tr></tbody></table>',
          width: 600,
        ),
      );
      expect(tester.takeException(), isNull);
      final like = tester.getRect(
        find.byWidget(renderFixRichContaining(tester, 'Like')!),
      );
      final read = tester.getRect(
        find.byWidget(renderFixRichContaining(tester, 'Read')!),
      );
      expect(
        (like.center.dy - read.center.dy).abs(),
        lessThan(3),
        reason: 'a non-empty sibling must not be moved to a stacked row',
      );
    },
  );

  testWidgets('a colspan header spans the columns of the rows below', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody>'
        '<tr><td colspan="2">wide header</td></tr>'
        '<tr><td>a</td><td>b</td></tr>'
        '</tbody></table>',
      ),
    );
    // One grid for every row: the header covers both columns.
    expect(find.byType(CssTable), findsOneWidget);
    final header = tester.getRect(find.textContaining('wide header'));
    expect(header.left, closeTo(tester.getRect(find.text('a')).left, 0.5));
    expect(
      header.right,
      greaterThanOrEqualTo(tester.getRect(find.text('b')).right),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('spacer cell height is honored in a colspan/fallback table', (
    tester,
  ) async {
    // Email vertical rhythm uses 1px-line spacer cells sized only by height=N.
    // A colspan row forces the fallback path, which must still apply the height.
    await tester.pumpWidget(
      renderFixHost(
        '<table width="600"><tbody>'
        '<tr><td colspan="2" height="48" style="font-size:1px;line-height:1px">'
        '<div>&nbsp;</div></td></tr>'
        '<tr><td>left</td><td>right</td></tr>'
        '</tbody></table>',
        width: 600,
      ),
    );
    expect(tester.takeException(), isNull);
    final left = renderFixRichContaining(tester, 'left')!;
    // The 48px spacer pushes the content row down by ~48px.
    expect(tester.getRect(find.byWidget(left)).top, greaterThan(40));
  });

  testWidgets('colgroup widths apply in border-spacing fallback tables', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:600px;border-collapse:separate;border-spacing:5px">'
        '<colgroup><col style="width:130px"></colgroup><tbody>'
        '<tr><th style="padding:2px 0;text-align:left">Project</th>'
        '<td style="padding:5px 10px;background:#f4f5f6">friday</td></tr>'
        '<tr><th style="padding:2px 0;text-align:left">Level</th>'
        '<td style="padding:5px 10px;background:#f4f5f6">error</td></tr>'
        '</tbody></table>',
        width: 700,
      ),
    );

    final labelLeft = tester.getTopLeft(find.text('Project')).dx;
    final valueLeft = tester.getTopLeft(find.text('friday')).dx;

    expect(valueLeft - labelLeft, closeTo(145, 10));
  });

  testWidgets('inline-block linked auto button table stays inside card column', (
    tester,
  ) async {
    String card(String name) =>
        '<table width="100%" style="border:1px solid #e6e6e6;'
        'border-radius:8px"><tbody><tr><td style="padding:8px">'
        '<table width="100%"><tbody>'
        '<tr><td align="center" style="height:120px">$name</td></tr>'
        '<tr><td style="height:70px">'
        '<table width="100%"><tbody><tr><td align="middle">'
        '<a style="display:inline-block;text-decoration:none">'
        '<table width="auto" style="border-collapse:separate"><tbody><tr>'
        '<td style="border:1px solid #0a66c2;border-radius:24px;'
        'padding:12px 24px;font-size:16px;font-weight:600;line-height:1.25;'
        'color:#0a66c2;text-align:center">'
        '<a href="https://example.test" '
        'style="display:inline-block;text-decoration:none;color:#0a66c2">'
        '<span>Establish contact</span></a>'
        '</td></tr></tbody></table>'
        '</a>'
        '</td></tr></tbody></table>'
        '</td></tr></tbody></table>'
        '</td></tr></tbody></table>';

    await tester.pumpWidget(
      renderFixHost(
        '<table width="512" style="border-collapse:collapse"><tbody><tr>'
        '<td width="50%" style="width:50%;padding-right:8px">${card('A')}</td>'
        '<td width="50%" style="width:50%;padding-left:8px">${card('B')}</td>'
        '</tr></tbody></table>',
        width: 512,
      ),
    );

    Rect renderRect(Element element) {
      final box = element.renderObject! as RenderBox;
      return box.localToGlobal(Offset.zero) & box.size;
    }

    final blueButtons = find
        .byWidgetPredicate((widget) {
          if (widget is! DecoratedBox) return false;
          final decoration = widget.decoration;
          if (decoration is! BoxDecoration) return false;
          final border = decoration.border;
          return border is Border &&
              border.top.color == const Color(0xFF0A66C2) &&
              border.top.width == 1;
        })
        .evaluate()
        .map(renderRect)
        .toList();
    expect(blueButtons, hasLength(2));

    final leftButton = blueButtons.reduce((a, b) => a.left < b.left ? a : b);
    final rightButton = blueButtons.reduce((a, b) => a.left > b.left ? a : b);

    expect(leftButton.width, greaterThan(200));
    expect(rightButton.width, greaterThan(200));
    expect(leftButton.right, lessThan(rightButton.left));
  });

  testWidgets(
    'inline-block linked auto button table keeps content width when it fits',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table width="512"><tbody><tr><td align="center">'
          '<a style="display:inline-block;text-decoration:none">'
          '<table width="auto" style="border-collapse:separate"><tbody><tr>'
          '<td bgcolor="#0a66c2" style="background:#0a66c2;'
          'border-radius:24px;padding:12px 24px;font-size:16px;'
          'font-weight:600;line-height:1.25;color:#ffffff;text-align:center">'
          '<a href="https://example.test" '
          'style="display:inline-block;text-decoration:none;color:#ffffff">'
          '<span>Establish contact</span></a>'
          '</td></tr></tbody></table>'
          '</a>'
          '</td></tr></tbody></table>',
          width: 512,
        ),
      );

      final blueButton = find.byWidgetPredicate((widget) {
        if (widget is! DecoratedBox) return false;
        final decoration = widget.decoration;
        return decoration is BoxDecoration &&
            decoration.color == const Color(0xFF0A66C2);
      }).first;
      final rect = tester.getRect(blueButton);

      expect(rect.width, greaterThan(300));
      expect(rect.height, lessThan(60));
    },
  );

  testWidgets('td align=middle centers linked auto button tables', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table width="512"><tbody><tr><td align="middle">'
        '<a style="display:inline-block;text-decoration:none">'
        '<table width="auto" style="border-collapse:separate"><tbody><tr>'
        '<td bgcolor="#0a66c2" style="background:#0a66c2;'
        'border-radius:24px;padding:12px 24px;font-size:16px;'
        'font-weight:600;line-height:1.25;color:#ffffff;text-align:center">'
        '<a href="https://example.test" '
        'style="display:inline-block;text-decoration:none;color:#ffffff">'
        '<span>See more</span></a>'
        '</td></tr></tbody></table>'
        '</a>'
        '</td></tr></tbody></table>',
        width: 512,
      ),
    );

    final blueButton = find.byWidgetPredicate((widget) {
      if (widget is! DecoratedBox) return false;
      final decoration = widget.decoration;
      return decoration is BoxDecoration &&
          decoration.color == const Color(0xFF0A66C2);
    }).first;
    final rect = tester.getRect(blueButton);
    final host = tester.getRect(find.byType(HtmlEmailView));

    expect(rect.center.dx, closeTo(host.center.dx, 2));
  });

  testWidgets('a colspan cell overlapping a rowspan cell overlays it', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    // Twitch "Top Clip" shape: thumbnail spans both rows; the play icon row
    // (colspan) starts in the first column and spans into the thumbnail's
    // slot. Like Chrome (an HTML table model error), both cells are drawn:
    // the icon over the thumbnail, not dropped below it.
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody>'
        '<tr><td></td>'
        '<td rowspan="2"><img src="$png" width="200" height="120"></td></tr>'
        '<tr><td colspan="2"><img src="$png" width="40" height="40"></td></tr>'
        '</tbody></table>',
        width: 400,
      ),
    );
    expect(tester.takeException(), isNull);
    final imgs = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(imgs.length, 2);
    final a = tester.getRect(find.byWidget(imgs[0]));
    final b = tester.getRect(find.byWidget(imgs[1]));
    expect(a.overlaps(b), isTrue);
    expect(b.bottom, lessThanOrEqualTo(a.bottom + 2));
  });

  testWidgets('empty decorated table resolves percent height from ancestor', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="height:200px">'
        '<table style="height:25%;width:100%"><tbody><tr>'
        '<td style="padding:0;background:#bf94ff"></td>'
        '</tr></tbody></table></div>',
        width: 300,
      ),
    );
    expect(tester.takeException(), isNull);
    Rect? decorated;
    for (final c in tester.widgetList<Container>(find.byType(Container))) {
      final d = c.decoration;
      if (d is BoxDecoration && d.color == const Color(0xFFBF94FF)) {
        decorated = tester.getRect(find.byWidget(c));
      }
    }
    expect(decorated, isNotNull);
    expect(decorated!.height, closeTo(50, 1));
  });

  testWidgets('bottom-aligned percentage chart bars meet the x-axis', (
    tester,
  ) async {
    const purple = Color(0xFFBF94FF);
    const axisColor = Color(0xFFADADB8);
    await tester.pumpWidget(
      renderFixHost(
        '<div style="height:322px;padding:20px 30px">'
        '<table style="width:100%;height:100%"><tbody>'
        '<tr style="height:0%"><td><table style="width:100%;margin-bottom:30px">'
        '<tr><td>Average Viewers</td></tr></table></td></tr>'
        '<tr><td><table style="width:100%;height:100%"><tbody><tr>'
        '<td style="width:6%"><table style="height:100%"><tr><td>11</td></tr>'
        '<tr><td>6</td></tr><tr><td>0</td></tr></table></td>'
        '<td><table style="width:100%;height:90%"><tbody><tr><td style="padding:0;height:100%;'
        'border-left:2px solid #ADADB8;border-bottom:2px solid #ADADB8">'
        '<table style="width:100%;height:235px;border-spacing:1px 0"><tr>'
        '<td style="vertical-align:bottom;padding:0"><table style="width:100%;'
        'height:100%"><tr><td style="vertical-align:bottom;padding:0">'
        '<table style="width:100%;height:50%"><tr><td style="background-color:'
        '#BF94FF;padding:0"></td></tr></table></td></tr></table></td>'
        '<td style="vertical-align:bottom;padding:0"><table style="width:100%;'
        'height:100%"><tr><td style="vertical-align:bottom;padding:0">'
        '<table style="width:100%;height:90%"><tr><td style="background-color:'
        '#BF94FF;padding:0"></td></tr></table></td></tr></table></td>'
        '</tr></table></td></tr><tr></tr></tbody></table>'
        '<table style="width:100%"><tr><td>00:00:00</td><td>04:23:00</td>'
        '</tr></table></td></tr></tbody></table></td></tr></tbody></table></div>',
        width: 600,
      ),
    );

    Rect? axis;
    final bars = <Rect>[];
    for (final container in tester.widgetList<Container>(
      find.byType(Container),
    )) {
      final decoration = container.decoration;
      if (decoration is! BoxDecoration) continue;
      if (decoration.color == purple) {
        bars.add(tester.getRect(find.byWidget(container)));
      }
      final border = decoration.border;
      if (border is Border && border.bottom.color == axisColor) {
        axis = tester.getRect(find.byWidget(container));
      }
    }
    expect(axis, isNotNull);
    expect(bars, isNotEmpty);
    for (final bar in bars) {
      expect(bar.width, greaterThan(0));
      expect(bar.height, greaterThan(0));
      expect(bar.bottom, closeTo(axis!.bottom - 2, 0.01));
    }
  });

  testWidgets(
    'single-column percent table distributes definite sibling height',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table style="width:100%"><tbody><tr>'
          '<td style="width:6%;padding:0">'
          '<table style="height:100%"><tbody>'
          '<tr><td>A</td></tr><tr><td>B</td></tr><tr><td>C</td></tr>'
          '</tbody></table></td>'
          '<td style="padding:0"><table style="height:240px;width:100%">'
          '<tbody><tr><td></td></tr></tbody></table></td>'
          '</tr></tbody></table>',
          width: 500,
        ),
      );
      expect(tester.takeException(), isNull);
      final a = tester.getRect(
        find.byWidget(renderFixRichContaining(tester, 'A')!),
      );
      final b = tester.getRect(
        find.byWidget(renderFixRichContaining(tester, 'B')!),
      );
      final c = tester.getRect(
        find.byWidget(renderFixRichContaining(tester, 'C')!),
      );
      expect(b.top - a.top, greaterThan(60));
      expect(c.top - b.top, greaterThan(60));
    },
  );

  testWidgets('negative cellpadding/cellspacing do not crash', (tester) async {
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<table cellpadding="-5" cellspacing="-3"><tbody>'
        '<tr><td><img src="$png" width="10" height="10"></td></tr></tbody></table>',
        width: 300,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Image)).height, closeTo(10, 0.5));
  });

  testWidgets('image-only table keeps a percent-width email hero visible', (
    tester,
  ) async {
    const png = kEncoded2By1Png;
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:650px"><tbody><tr><td>'
        '<table style="width:100%"><tbody><tr><td>'
        '<div style="max-width:606px"><a href="https://example.test">'
        '<img src="$png" width="606" '
        'style="display:block;height:auto;width:100%">'
        '</a></div></td></tr></tbody></table>'
        '</td></tr></tbody></table>',
        width: 700,
      ),
    );
    await tester.pumpAndSettle();

    final size = tester.getSize(find.byType(Image));
    expect(size.width, greaterThan(500));
    // The wrapper reserves the percent-width image's layout height even before
    // the provider reports a decoded aspect ratio. Once the header is read
    // the box takes the bitmap's own 2:1 ratio before decoding, as Chrome
    // lays the decoded image out (606x303).
    expect(tester.getSize(find.byType(HtmlEmailView)).height, greaterThan(300));
  });

  testWidgets('single-cell wrapper grows to its nested email table footer', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1607, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final rows = List.generate(
      30,
      (index) =>
          '<tr><td style="padding:12px;width:580px">Row $index: '
          'long wrapping text long wrapping text long wrapping text</td></tr>',
    ).join();
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: SizedBox(
            width: 1607,
            child: HtmlEmailView(
              html:
                  '<table width="100%">'
                  '<tr><td style="display:none">preview</td></tr>'
                  '<tr><td><table width="640" align="center">$rows'
                  '<tr><td>FOOTER-MARKER</td></tr>'
                  '</table></td></tr></table>',
              config: const HtmlRenderConfig(
                pauseOffscreenImageAnimations: false,
                fitToWidth: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final view = tester.getRect(find.byType(HtmlEmailView));
    final footer = tester.getRect(find.text('FOOTER-MARKER'));
    expect(view.bottom, greaterThanOrEqualTo(footer.bottom));
    expect(tester.takeException(), isNull);
  });
}

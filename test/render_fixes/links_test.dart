import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';

void main() {
  testWidgets('vertical padding on a plain inline link leaves line height', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="font-size:14px;line-height:21px">'
        '<div><a href="#plain">Plain link</a></div>'
        '<div><a href="#padded" style="padding:10px 0">Padded link</a></div>'
        '<div>Following line</div></div>',
        width: 330,
      ),
    );
    double heightAt(String text) => tester
        .getTopLeft(find.byWidget(renderFixRichContaining(tester, text)!))
        .dy;
    final plain = heightAt('Plain link');
    final padded = heightAt('Padded link');
    final following = heightAt('Following line');
    expect(padded - plain, closeTo(21, 0.1));
    expect(following - padded, closeTo(21, 0.1));
  });

  testWidgets('text-decoration:none removes the link underline', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://x.test" style="text-decoration:none">Contacts</a>',
      ),
    );
    TextSpan? found;
    for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
      rt.text.visitChildren((span) {
        if (span is TextSpan && (span.text ?? '').contains('Contacts')) {
          found = span;
        }
        return true;
      });
    }
    expect(found, isNotNull);
    expect(found!.style?.decoration, TextDecoration.none);
  });

  testWidgets('block link inside <a> shows a click cursor on hover', (
    tester,
  ) async {
    final config = HtmlRenderConfig(
      pauseOffscreenImageAnimations: false,
      onLinkTap: (url, _) {},
    );
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://x.test"><p>News and Updates</p></a>',
        config: config,
      ),
    );
    final region = tester
        .widgetList<MouseRegion>(find.byType(MouseRegion))
        .where((m) => m.cursor == SystemMouseCursors.click);
    expect(
      region,
      isNotEmpty,
      reason: 'a block link needs a hand cursor like inline links',
    );
  });

  testWidgets('inline text link carries a click cursor', (tester) async {
    final config = HtmlRenderConfig(
      pauseOffscreenImageAnimations: false,
      onLinkTap: (url, _) {},
    );
    await tester.pumpWidget(
      renderFixHost(
        '<p><a href="https://x.test">View your account</a></p>',
        config: config,
      ),
    );
    final span = renderFixSpanWithText(tester, 'View your account')!;
    expect(span.mouseCursor, SystemMouseCursors.click);
  });

  testWidgets('p{color} applies to a block inside a link, as in Chrome', (
    tester,
  ) async {
    // The link's colour is inherited like any colour, so the generic
    // `p{color:#666}` rule matching the `<p>` inside the `<a>` wins
    // (Chrome: rgb(102, 102, 102)). The renderer used to force the link
    // colour onto it.
    await tester.pumpWidget(
      renderFixHost(
        '<html><head><style>p{color:#666666}</style></head><body>'
        '<a href="https://x.test" style="color:#0088cc">'
        '<p>News and Updates</p></a></body></html>',
      ),
    );
    final span = renderFixSpanWithText(tester, 'News and Updates')!;
    expect(span.style?.color, const Color(0xFF666666));
    // The link's underline still runs under it, in the link's colour.
    expect(span.style?.decoration, TextDecoration.underline);
    expect(span.style?.decorationColor, const Color(0xFF0088CC));
  });

  testWidgets('a descendant inline colour still beats the link colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://x.test" style="color:#0088cc">'
        '<span style="color:#ff0000">Red</span></a>',
      ),
    );
    final span = renderFixSpanWithText(tester, 'Red')!;
    expect(span.style?.color, const Color(0xFFFF0000));
  });

  testWidgets('bare email with no link CSS is a blue underlined link', (
    tester,
  ) async {
    String? tapped;
    await tester.pumpWidget(
      renderFixHost(
        '<span style="color:#888888">DEMO.READER@EXAMPLE.COM</span>',
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) => tapped = url,
        ),
      ),
    );
    final span = renderFixSpanWithText(tester, 'DEMO.READER@EXAMPLE.COM');
    expect(span, isNotNull);
    // No author <a> CSS -> Gmail default: blue + underlined, tappable.
    expect(span!.style?.color, const Color(0xFF1155CC));
    expect(span.style?.decoration, TextDecoration.underline);
    expect(span.recognizer, isNotNull);
    (span.recognizer as dynamic).onTap();
    expect(tapped, 'mailto:DEMO.READER@EXAMPLE.COM');
  });

  testWidgets('pointer-events:none exposes a suppressed email as a real link', (
    tester,
  ) async {
    String? tapped;
    await tester.pumpWidget(
      renderFixHost(
        '<span style="pointer-events:none;text-decoration:none;color:#888888">'
        'DEMO.READER@EXAMPLE.COM</span>',
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) => tapped = url,
        ),
      ),
    );
    final span = renderFixSpanWithText(tester, 'DEMO.READER@EXAMPLE.COM');
    expect(span, isNotNull);
    // The sender tried to hide the link; we override to the Gmail link look.
    expect(span!.style?.color, const Color(0xFF1155CC));
    expect(span.style?.decoration, TextDecoration.underline);
    expect(span.recognizer, isNotNull);
    (span.recognizer as dynamic).onTap();
    expect(tapped, 'mailto:DEMO.READER@EXAMPLE.COM');
  });

  testWidgets('inline icon inside a normal link does not create a CTA column', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%"><tr><td>Top Suggestions</td>'
        '<td style="text-align:right"><a><span>View All Suggestions</span>'
        '<img width="20"></a></td></tr></table>',
        width: 600,
      ),
    );
    // Chrome: both auto columns share the 600px table in proportion to
    // their max-content widths (Ahem-like 14px test glyphs):
    // "Top Suggestions" 210 + 2 and "View All Suggestions" 280 + 20px
    // image + 2, i.e. 212:302 of 600 = 247.5 | 352.5.
    final widths = tester
        .renderObject<RenderCssTable>(find.byType(CssTable))
        .debugColumnWidths;
    expect(widths[0], closeTo(247.5, 1));
    expect(widths[1], closeTo(352.5, 1));
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('@media (max-width) is ignored above the breakpoint', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<html><head><style>'
        '@media (max-width:480px){ .shell { width:100% !important; } }'
        '</style></head><body>'
        '<table class="shell" width="600"><tbody><tr><td>x</td></tr></tbody></table>'
        '</body></html>',
        width: 800,
      ),
    );
    // Rendered wide (>480px): the mobile rule does not apply; table stays 600.
    expect(tester.getSize(find.byType(CssTable)).width, 600);
  });

  testWidgets('@media (max-width) !important applies below the breakpoint', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<html><head><style>'
        '@media (max-width:480px){ .shell { width:100% !important; } }'
        '</style></head><body>'
        '<table class="shell" width="600"><tbody><tr><td>x</td></tr></tbody></table>'
        '</body></html>',
        width: 400,
      ),
    );
    // Rendered narrow (<=480px): width:100%!important beats the width="600"
    // attribute, so the table fills the available 400px instead of overflowing.
    expect(tester.getSize(find.byType(CssTable)).width, 400);
  });

  testWidgets('@media border-style:none overrides an inline border', (
    tester,
  ) async {
    // A responsive rule that hides a decorative frame must actually remove the
    // inline `border:` shorthand, not be ignored (Twitch hero avatar frame).
    await tester.pumpWidget(
      renderFixHost(
        '<html><head><style>'
        '@media screen and (min-width:50px){'
        '.frame{border-style:none !important;border-width:0 !important;'
        'border-color:transparent !important}}'
        '</style></head><body>'
        '<div class="frame" style="border:6px solid #FF73E5;padding:4px">x</div>'
        '</body></html>',
        width: 400,
      ),
    );
    const pink = Color(0xFFFF73E5);
    for (final c in tester.widgetList<Container>(find.byType(Container))) {
      final deco = c.decoration;
      if (deco is BoxDecoration && deco.border is Border) {
        final b = deco.border as Border;
        for (final s in [b.top, b.right, b.bottom, b.left]) {
          expect(
            s.color == pink && s.width > 0,
            isFalse,
            reason: 'pink frame border should be removed by @media',
          );
        }
      }
    }
  });

  testWidgets('media overlay fallback preserves tables with other content', (
    tester,
  ) async {
    const png = kEncodedPixelPng623be;
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody>'
        '<tr><td>caption</td><td rowspan="2"><img src="$png"></td></tr>'
        '<tr><td colspan="2"><img src="$png"></td></tr>'
        '</tbody></table>',
      ),
    );
    expect(tester.takeException(), isNull);
    expect(renderFixRichContaining(tester, 'caption'), isNotNull);
  });
}

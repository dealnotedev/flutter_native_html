@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';
import '../support/golden.dart';
import '../support/test_fonts.dart';

void main() {
  for (final file in syntheticFixtures()) {
    final name = file.replaceFirst('.html', '');
    for (final width in [375.0, 680.0]) {
      testWidgets('$name at ${width.toInt()} px', (tester) async {
        await expectHtmlGolden(
          tester,
          readSyntheticFixture(file),
          '${name}_${width.toInt()}',
          width: width,
          config: file == 'quotes_and_replies.html'
              ? const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig())
              : const HtmlRenderConfig(),
        );
      });
    }
  }

  for (final name in [
    'dark_author_theme',
    'dark_light_newsletter',
    'newsletter_full',
  ]) {
    testWidgets('$name in a dark host', (tester) async {
      await expectHtmlGolden(
        tester,
        readSyntheticFixture('$name.html'),
        '${name}_dark',
        brightness: Brightness.dark,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.auto),
      );
    });
  }

  testWidgets('forced dark rendering', (tester) async {
    await expectHtmlGolden(
      tester,
      readSyntheticFixture('dark_light_newsletter.html'),
      'forced_dark',
      brightness: Brightness.dark,
      config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
    );
  });

  testWidgets('fit a wide table inside the viewport', (tester) async {
    await expectHtmlGolden(
      tester,
      '<table width="800" bgcolor="#e3e8fa"><tr><td>Wide table</td><td>Fit this</td></tr></table>',
      'fit_to_width',
      config: const HtmlRenderConfig(fitToWidth: true),
    );
  });

  testWidgets('RTL paragraph within a left-to-right document', (tester) async {
    await expectHtmlGolden(
      tester,
      '<p>First paragraph.</p><p dir="rtl">فقرة عربية رقم 42</p>',
      'mixed_direction',
    );
  });

  for (final scale in [1.3, 2.0]) {
    for (final name in ['inline_text_decoration', 'tables_layout']) {
      testWidgets('$name at text scale $scale', (tester) async {
        await expectHtmlGolden(
          tester,
          readSyntheticFixture('$name.html'),
          '${name}_scale_${(scale * 10).round()}',
          textScale: scale,
        );
      });
    }
  }

  for (final dpr in [2.0, 3.0]) {
    testWidgets('hairline borders at DPR $dpr', (tester) async {
      await expectHtmlGolden(
        tester,
        readSyntheticFixture('borders_all_styles.html'),
        'borders_dpr_${dpr.toInt()}',
        devicePixelRatio: dpr,
      );
    });
  }

  testWidgets('real glyph text decoration', (tester) async {
    await expectHtmlGolden(
      tester,
      readSyntheticFixture('inline_text_decoration.html'),
      'inline_text_real_glyphs',
      config: const HtmlRenderConfig(defaultFontFamily: htmlTestSans),
    );
  });
}

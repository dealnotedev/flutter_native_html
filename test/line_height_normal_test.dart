import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// The initial `line-height` is `normal` (CSS 2.1 §10.8.1): the font's own
// metrics, a null TextStyle.height, as in a browser. In Chrome a 16px Arial
// line is 18.4px tall; the test font's metrics make it 16px here.

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) async {
  tester.view.physicalSize = const Size(400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    ),
  );
}

TextStyle _style(WidgetTester tester, String text) {
  TextSpan? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) found = span;
      return true;
    });
  }
  return found!.style!;
}

/// The natural height of one line of [style] text (font metrics only).
double _metricsHeight(TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: 'x', style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

void main() {
  testWidgets('unstyled text uses the font metrics', (tester) async {
    await _pump(tester, '<p style="font-size:16px">Plain message text</p>');
    final style = _style(tester, 'Plain message text');
    expect(style.height, isNull);
    // One line, as tall as the font's metrics make it (no 1.35 factor).
    expect(
      tester.getSize(find.text('Plain message text')).height,
      closeTo(_metricsHeight(style), 0.01),
    );
  });

  testWidgets('line-height:normal equals unset', (tester) async {
    await _pump(
      tester,
      '<div style="line-height:2"><p style="line-height:normal">Reset</p>'
      '<p>Doubled</p></div>',
    );
    expect(_style(tester, 'Reset').height, isNull);
    expect(_style(tester, 'Doubled').height, 2);
  });

  testWidgets('numbers, lengths and percentages keep working', (tester) async {
    await _pump(
      tester,
      '<div style="font-size:16px">'
      '<p style="line-height:1.5">Number</p>'
      '<p style="line-height:24px">Length</p>'
      '<p style="line-height:150%">Percent</p></div>',
    );
    for (final text in ['Number', 'Length', 'Percent']) {
      expect(_style(tester, text).height, closeTo(1.5, 1e-9), reason: text);
      // Chrome: 24px line boxes.
      expect(tester.getSize(find.text(text)).height, 24, reason: text);
    }
  });

  testWidgets('a smaller inline font keeps the block line height', (
    tester,
  ) async {
    await _pump(
      tester,
      '<div style="font-size:20px"><span style="font-size:10px">small</span>'
      '<b style="font-size:10px">print</b></div>',
    );
    // CSS: the line box is at least the block's strut, a 20px line of the
    // block's font with normal line height.
    final block = _metricsHeight(const TextStyle(fontSize: 20));
    final paragraph = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((rich) => rich.text.toPlainText().contains('small'));
    expect(
      tester.getSize(find.byWidget(paragraph)).height,
      closeTo(block, 0.01),
    );
  });

  group('HtmlRenderConfig.defaultLineHeight', () {
    testWidgets('sets the root line height', (tester) async {
      await _pump(
        tester,
        '<p style="font-size:20px">Loose</p>',
        config: const HtmlRenderConfig(
          enableTextSelection: false,
          defaultLineHeight: 1.35,
        ),
      );
      expect(_style(tester, 'Loose').height, 1.35);
      expect(tester.getSize(find.text('Loose')).height, closeTo(27, 0.01));
    });

    testWidgets('author line heights win', (tester) async {
      await _pump(
        tester,
        '<p style="line-height:1.1">Tight</p>'
        '<p style="line-height:normal">Normal</p>',
        config: const HtmlRenderConfig(
          enableTextSelection: false,
          defaultLineHeight: 1.35,
        ),
      );
      expect(_style(tester, 'Tight').height, closeTo(1.1, 1e-9));
      expect(_style(tester, 'Normal').height, isNull);
    });

    test('takes part in equality and copyWith', () {
      const loose = HtmlRenderConfig(defaultLineHeight: 1.4);
      expect(loose, const HtmlRenderConfig(defaultLineHeight: 1.4));
      expect(
        loose.hashCode,
        const HtmlRenderConfig(defaultLineHeight: 1.4).hashCode,
      );
      expect(loose, isNot(const HtmlRenderConfig()));
      expect(loose.copyWith(defaultLineHeight: 1.6).defaultLineHeight, 1.6);
      expect(loose.copyWith(baseFontSize: 15).defaultLineHeight, 1.4);
      expect(
        loose.copyWith(clearDefaultLineHeight: true).defaultLineHeight,
        isNull,
      );
    });
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/layout/inline_vertical_align.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, {HtmlRenderConfig? config}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 320,
      child: SingleChildScrollView(
        child: HtmlEmailView(
          html: html,
          config: config ?? const HtmlRenderConfig(),
        ),
      ),
    ),
  ),
);

/// Every font size used by the rendered paragraphs.
List<double> _fontSizes(WidgetTester tester) {
  final sizes = <double>[];
  for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
    text.text.visitChildren((span) {
      final size = span.style?.fontSize;
      if (size != null) sizes.add(size);
      return true;
    });
  }
  return sizes;
}

void main() {
  group('nested sub/sup', () {
    for (final levels in [13, 30, 300]) {
      for (final fit in [false, true]) {
        testWidgets('$levels empty levels lay out (fitToWidth: $fit)', (
          tester,
        ) async {
          await tester.pumpWidget(
            _host(
              'x${'<sup>' * levels}${'</sup>' * levels}y',
              config: HtmlRenderConfig(fitToWidth: fit),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.textContaining('x'), findsOneWidget);
        });

        testWidgets('$levels levels with text lay out (fitToWidth: $fit)', (
          tester,
        ) async {
          await tester.pumpWidget(
            _host(
              'x${'<sub>a' * levels}${'</sub>' * levels}',
              config: HtmlRenderConfig(fitToWidth: fit),
            ),
          );
          expect(tester.takeException(), isNull);
          // Compounding 0.75x per level stops at 1 logical px.
          final sizes = _fontSizes(tester);
          expect(sizes, isNotEmpty);
          expect(sizes.every((size) => size >= 1), isTrue);
        });
      }
    }

    testWidgets('a single empty sup under fitToWidth adds nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          '<p>H<sub>2</sub>O and E=mc<sup>2</sup><sup></sup></p>',
          config: const HtmlRenderConfig(fitToWidth: true),
        ),
      );
      expect(tester.takeException(), isNull);
      // The two non-empty ones still shift in their own placeholders. The
      // shift is a baseline shift now (it raises the line like Chrome's),
      // not a paint-only Transform.
      expect(
        find.descendant(
          of: find.byType(HtmlEmailView),
          matching: find.byType(CssInlineBlockBaseline),
        ),
        findsNWidgets(2),
      );
    });
  });

  group('font-size range', () {
    testWidgets('tiny sizes stay at 1px so placeholders lay out', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          '<p style="font-size:0.3px"><span style="display:inline-block">'
          '</span>tiny</p>'
          '${'<span style="display:inline-block;font-size:50%">' * 20}'
          '${'</span>' * 20}x',
        ),
      );
      expect(tester.takeException(), isNull);
      final sizes = _fontSizes(tester);
      expect(sizes.every((size) => size == 0 || size >= 1), isTrue);
      expect(sizes, contains(1.0));
    });

    testWidgets('huge sizes stop at 2000px', (tester) async {
      await tester.pumpWidget(
        _host(
          '<p style="font-size:100000px">big</p>'
          '${'<span style="font-size:300%">' * 40}x${'</span>' * 40}',
        ),
      );
      expect(tester.takeException(), isNull);
      final sizes = _fontSizes(tester);
      expect(sizes, contains(2000.0));
      expect(sizes.every((size) => size <= 2000), isTrue);
    });

    testWidgets('font-size:0 still collapses', (tester) async {
      await tester.pumpWidget(
        _host('<div style="font-size:0">hidden</div><p>shown</p>'),
      );
      expect(_fontSizes(tester), contains(0.0));
    });
  });
}

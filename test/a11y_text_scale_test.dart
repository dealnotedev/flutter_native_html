import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/fit_to_width.dart';
import 'package:flutter_test/flutter_test.dart';

class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize <= 14 ? fontSize * 2 : fontSize + 14;

  @override
  double get textScaleFactor => 2;
}

void main() {
  testWidgets('fitting respects the text-scaling floor of a responsive message', (
    tester,
  ) async {
    Widget host({required bool preserveScale}) => MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(textScaler: _NonlinearScaler()),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: HtmlEmailView(
                html:
                    '<p style="white-space:nowrap">Long customer account information received</p>',
                config: HtmlRenderConfig(
                  overflow: HtmlOverflowStrategy.fitToWidth,
                  accessibility: HtmlAccessibilityConfig(
                    textScaleLimitsFitToWidth: preserveScale,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host(preserveScale: true));
    double scale() =>
        tester.renderObject<RenderFitToWidth>(find.byType(FitToWidth)).scale;
    expect(scale(), 1);
    await tester.pumpWidget(host(preserveScale: false));
    expect(scale(), lessThan(1));
  });
}

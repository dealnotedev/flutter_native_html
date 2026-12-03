import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/html_image.dart';

const _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
void main() {
  testWidgets('plate', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<p>Hello</p><img src="$_png" width="120" height="40" alt="Logo">',
                config: const HtmlRenderConfig(
                  colorMode: HtmlEmailColorMode.dark,
                  enableTextSelection: false,
                  darkImageTreatment: HtmlDarkImageTreatment.recommended,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    print(
      'plates=${find.byType(HtmlImageBackplate, skipOffstage: false).evaluate().length} images=${find.byType(Image, skipOffstage: false).evaluate().length} raw=${find.byType(RawImage, skipOffstage: false).evaluate().length}',
    );
    final img = t.widget<Image>(find.byType(Image, skipOffstage: false).first);
    print('frameBuilder=${img.frameBuilder}');
  });
}

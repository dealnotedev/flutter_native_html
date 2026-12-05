// Background images in forced dark mode: a blocked image leaves no light
// island behind (its colours adapt like any background), a painted bitmap
// still keeps the colours around it, and gradients are adapted stop by stop
// with the text over them readable against every stop.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/email_color_transform.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

const _canvas = Color(0xff181818);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

Map<String, HtmlStyle> _forcedDark(String html, {bool imagesPaint = true}) {
  final document = HtmlEmailParser().parse(html);
  final resolver = StyleResolver(
    stylesheet: document.stylesheet,
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)),
    availableWidth: 600,
    brightness: Brightness.dark,
    canvasColor: _canvas,
    colorTransform: EmailColorTransform(),
    paintsBackgroundImage: (_) => imagesPaint,
  );
  final found = <String, HtmlStyle>{};
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    if (element.id.isNotEmpty) found[element.id] = style;
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(document.root, const HtmlStyle(fontSize: 16));
  return found;
}

List<Color> _stops(HtmlStyle style) => [
  for (final image in style.backgroundLayers!.images!)
    if (image is CssGradient) ...image.colors,
];

Color _textColor(WidgetTester tester, String text) {
  Color? found;
  void visit(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (span is TextSpan) {
      if (span.text?.contains(text) ?? false) found = style.color;
      for (final child in span.children ?? <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final rich in tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(HtmlEmailView),
      matching: find.byType(RichText),
    ),
  )) {
    visit(rich.text, const TextStyle());
  }
  expect(found, isNotNull, reason: text);
  return found!;
}

const _patterned =
    '<body style="background:#fff">'
    '<table id="frame" background="https://example.com/pattern.png" '
    'bgcolor="#ffffff" width="100%"><tr><td id="cell">'
    '<div id="card" style="background:#f4f4f4"><p id="text" '
    'style="color:#333333">Card text</p></div>'
    '<p id="loose" style="color:#333333">Frame text</p>'
    '</td></tr></table></body>';

void main() {
  group('blocked background images', () {
    test('a blocked pattern frame adapts like a plain background', () {
      final styles = _forcedDark(_patterned, imagesPaint: false);
      // Chrome with the image blocked: a white frame. Adapted: the canvas.
      expect(styles['frame']!.backgroundColor, _canvas);
      // Its text is light text, readable on the frame.
      final loose = styles['loose']!.color!;
      expect(_contrast(loose, _canvas), greaterThanOrEqualTo(4.5));
      expect(loose.computeLuminance(), greaterThan(0.3));
      // The card inside keeps its step above the frame.
      final card = styles['card']!.backgroundColor!;
      expect(card.computeLuminance(), greaterThan(_canvas.computeLuminance()));
      expect(card.computeLuminance(), lessThan(0.05));
    });

    test('a painted pattern keeps the colours around it', () {
      final styles = _forcedDark(_patterned);
      // Bitmap contrast is unknown: the source colours stay.
      expect(styles['frame']!.backgroundColor, const Color(0xffffffff));
      expect(styles['loose']!.color, const Color(0xff333333));
    });

    testWidgets('the view treats the default blocked remote image as absent', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html: _patterned,
                config: const HtmlRenderConfig(
                  colorMode: HtmlEmailColorMode.dark,
                  enableTextSelection: false,
                ),
              ),
            ),
          ),
        ),
      );
      // Remote images are blocked by default: the frame text is adapted.
      final color = _textColor(tester, 'Frame text');
      expect(_contrast(color, _canvas), greaterThanOrEqualTo(4.5));
      expect(color.computeLuminance(), greaterThan(0.3));
    });

    testWidgets('an allowed remote pattern keeps its source colours', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html: _patterned,
                config: const HtmlRenderConfig(
                  colorMode: HtmlEmailColorMode.dark,
                  enableTextSelection: false,
                  imageResolver: DefaultHtmlImageResolver(
                    allowRemoteImages: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(_textColor(tester, 'Frame text'), const Color(0xff333333));
    });
  });

  group('gradients', () {
    test('a light gradient is adapted stop by stop', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(#ffffff, #eeeeee)"><p id="t" style="color:#222222">'
        'On the gradient</p></div></body>',
      );
      final stops = _stops(styles['g']!);
      expect(stops, hasLength(2));
      // White becomes the canvas; #eeeeee a step above it.
      expect(stops.first, _canvas);
      expect(
        stops.last.computeLuminance(),
        greaterThan(stops.first.computeLuminance()),
      );
      expect(stops.last.computeLuminance(), lessThan(0.05));
      final text = styles['t']!.color!;
      for (final stop in stops) {
        expect(_contrast(text, stop), greaterThanOrEqualTo(4.5));
      }
    });

    test('text is readable against the lightest adapted stop', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(90deg, #ffffff, #999999)"><p id="t" '
        'style="color:#000000">On the gradient</p></div></body>',
      );
      final stops = _stops(styles['g']!);
      final text = styles['t']!.color!;
      for (final stop in stops) {
        expect(_contrast(text, stop), greaterThanOrEqualTo(4.5));
      }
    });

    test('a dark brand gradient with white text is kept', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(#0b3d91, #0b5394);color:#ffffff">'
        '<p id="t">Header</p></div></body>',
      );
      expect(_stops(styles['g']!), const [
        Color(0xff0b3d91),
        Color(0xff0b5394),
      ]);
      expect(styles['t']!.color, const Color(0xffffffff));
    });

    test('a gradient over a blocked image is still adapted', () {
      final styles = _forcedDark(
        '<body style="background:#fff"><div id="g" style="background:'
        'linear-gradient(#ffffff, #f4f4f4), url(https://example.com/a.png)">'
        '<p id="t" style="color:#333">Text</p></div></body>',
        imagesPaint: false,
      );
      final stops = _stops(styles['g']!);
      expect(stops.every((stop) => stop.computeLuminance() < 0.05), isTrue);
      expect(
        _contrast(styles['t']!.color!, stops.last),
        greaterThanOrEqualTo(4.5),
      );
    });
  });
}

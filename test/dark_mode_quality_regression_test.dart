// Dark-mode quality regression suite: synthetic messages with the parts real
// mail is made of (cards, buttons, dividers, grey text scales, tinted
// panels, highlights, links, logos, author dark themes), adapted to the dark
// canvas. Every assertion is numeric: WCAG contrast ratios against the
// adapted backdrop, and lightness ordering. The light (Chrome) values are in
// the comments.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/email_color_transform.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_native_html/src/widget/html_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

const _canvas = Color(0xff181818);

double _contrast(Color foreground, Color background) =>
    HtmlOklabColorTransform.contrast(foreground, background);

/// One element of an adapted message: its style and the opaque colour its
/// content is painted on.
typedef _Painted = ({
  dom.Element element,
  HtmlStyle style,
  Color backdrop,
  bool hasText,
});

/// Resolves every element of [html] as a forced dark build does.
Map<String, _Painted> _adapt(String html, {List<_Painted>? all}) {
  final document = HtmlEmailParser().parse(html);
  final resolver = StyleResolver(
    stylesheet: document.stylesheet,
    rootStyle: const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)),
    availableWidth: 600,
    brightness: Brightness.dark,
    canvasColor: _canvas,
    colorTransform: EmailColorTransform(),
    paintsBackgroundImage: (_) => false,
  );
  final byId = <String, _Painted>{};
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    if (style.display == CssDisplay.none) return;
    final painted = (
      element: element,
      style: style,
      backdrop: resolver.backdropOf(element),
      hasText: element.nodes.any(
        (node) => node is dom.Text && node.data.trim().isNotEmpty,
      ),
    );
    all?.add(painted);
    if (element.id.isNotEmpty) byId[element.id] = painted;
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(document.root, const HtmlStyle(fontSize: 16, color: Color(0xffeeeeee)));
  return byId;
}

const _newsletter = '''
<body style="margin:0;background:#f2f2f2;color:#222222;font-family:Arial">
<span id="hidden" style="color:#f2f2f2">hidden keywords</span>
<table width="100%" bgcolor="#f2f2f2"><tr><td id="page">
<div id="card" style="background:#ffffff;border:1px solid #e0e0e0;padding:16px">
  <h1 id="title" style="color:#111111;font-size:28px">Monthly update</h1>
  <p id="body" style="color:#333333">Body copy.</p>
  <p id="secondary" style="color:#666666">Secondary copy.</p>
  <p id="muted" style="color:#999999">Muted copy.</p>
  <p id="fine" style="color:#b3b3b3;font-size:11px">Fine print.</p>
  <div id="divider" style="height:1px;background:#e6e6e6"></div>
  <hr id="rule" style="border:0;border-top:1px solid #dddddd">
  <div id="chip" style="display:inline-block;background:#eeeeee;color:#555555;padding:2px 8px">Chip</div>
  <a id="ghost" href="https://example.com" style="display:inline-block;border:1px solid #cccccc;color:#333333;padding:8px">Ghost button</a>
  <a id="grey-button" href="https://example.com" style="display:inline-block;background:#9e9e9e;color:#ffffff;padding:8px">Grey button</a>
  <a id="brand-button" href="https://example.com" style="display:inline-block;background:#1a73e8;color:#ffffff;padding:8px">Brand button</a>
  <a id="orange-button" href="https://example.com" style="display:inline-block;background:#ff9900;color:#ffffff;padding:8px">Orange button</a>
  <div id="panel" style="background:#e8f0fe;color:#1a3d6b;padding:12px">
    Tinted panel
    <div id="inner-panel" style="background:#d2e3fc;padding:8px">Nested tint
      <a id="panel-button" href="https://example.com" style="display:inline-block;background:#4285f4;color:#ffffff;padding:4px">Go</a>
    </div>
  </div>
  <div id="frost" style="background:rgba(0,0,0,0.04);padding:8px">Translucent tint</div>
  <p id="highlighted">Note: <mark id="mark">read this</mark>.</p>
  <p id="links"><a id="link" href="https://example.com">A link</a></p>
</div>
<p id="footer" style="color:#8a8a8a;font-size:12px">Footer text</p>
</td></tr></table></body>
''';

void main() {
  group('a newsletter adapted to the dark canvas', () {
    final all = <_Painted>[];
    final styles = _adapt(_newsletter, all: all);
    _Painted at(String id) => styles[id]!;
    double lightness(Color c) => c.computeLuminance();

    test('every text reaches 4.5:1 (3:1 large) on its own backdrop', () {
      var checked = 0;
      for (final painted in all) {
        if (!painted.hasText || painted.element.id == 'hidden') continue;
        final style = painted.style;
        final size = style.fontSize ?? 16;
        final bold = (style.fontWeight?.value ?? 400) >= 700;
        final floor = size >= 24 || (bold && size >= 18.66) ? 3.0 : 4.5;
        expect(
          _contrast(style.color!, painted.backdrop),
          greaterThanOrEqualTo(floor),
          reason:
              '<${painted.element.localName} id="${painted.element.id}"> '
              '${style.color} on ${painted.backdrop}',
        );
        checked++;
      }
      expect(checked, greaterThan(15));
    });

    test('the grey text scale keeps its order', () {
      // Light: #111 > #333 > #666 > #999 > #b3b3b3 in contrast on white.
      final scale = ['title', 'body', 'secondary', 'muted', 'fine'];
      final contrasts = [
        for (final id in scale) _contrast(at(id).style.color!, at(id).backdrop),
      ];
      for (var k = 1; k < contrasts.length; k++) {
        expect(
          contrasts[k],
          lessThan(contrasts[k - 1]),
          reason: '${scale[k]} below ${scale[k - 1]}',
        );
      }
      // Body copy is comfortable, not at the floor.
      expect(contrasts[1], greaterThan(7));
    });

    test('the page, card and chip keep their lightness steps', () {
      // Light: page #f2f2f2, card #fff on it (1.12:1), chip #eee on the
      // card (1.16:1).
      final page = at('page').backdrop;
      final card = at('card').style.backgroundColor!;
      final chip = at('chip').style.backgroundColor!;
      for (final surface in [page, card, chip]) {
        expect(lightness(surface), lessThan(0.05));
      }
      // The white card was the lightest: it is the closest to the canvas,
      // a visible step from the page; the chip is a step above the card.
      expect(lightness(card), lessThan(lightness(page)));
      expect(_contrast(card, page), greaterThan(1.05));
      expect(lightness(chip), greaterThan(lightness(card)));
      expect(_contrast(chip, card), greaterThan(1.05));
    });

    test('dividers and borders stay subtle but visible', () {
      final card = at('card').style.backgroundColor!;
      final divider = at('divider').style.backgroundColor!;
      // Light: #e6e6e6 on white is 1.26:1.
      expect(_contrast(divider, card), inInclusiveRange(1.1, 1.6));
      final rule = at('rule').style.borders!.top!.color;
      expect(_contrast(rule, card), inInclusiveRange(1.1, 1.6));
      final cardBorder = at('card').style.borders!.top!.color;
      expect(_contrast(cardBorder, card), inInclusiveRange(1.05, 1.6));
      final ghost = at('ghost').style.borders!.top!.color;
      // Light: #ccc on white is 1.61:1.
      expect(_contrast(ghost, card), inInclusiveRange(1.2, 2.2));
    });

    test('buttons stay distinct from their card with readable labels', () {
      final card = at('card').style.backgroundColor!;
      for (final id in ['grey-button', 'brand-button', 'orange-button']) {
        final button = at(id).style.backgroundColor!;
        expect(_contrast(button, card), greaterThan(1.5), reason: id);
        expect(
          _contrast(at(id).style.color!, button),
          greaterThanOrEqualTo(4.5),
          reason: id,
        );
      }
      // The brand blue made for white text is kept as it is.
      expect(at('brand-button').style.backgroundColor, const Color(0xff1a73e8));
    });

    test('tinted panels keep their hue and nesting', () {
      final panel = at('panel').style.backgroundColor!;
      final inner = at('inner-panel').style.backgroundColor!;
      final button = at('panel-button').style.backgroundColor!;
      for (final color in [panel, inner]) {
        expect(lightness(color), lessThan(0.06));
        expect(color.b, greaterThan(color.r));
      }
      expect(_contrast(inner, panel), greaterThan(1.1));
      expect(_contrast(button, inner), greaterThan(1.8));
      expect(button.b, greaterThan(button.r + 0.1));
    });

    test('a translucent tint is judged by its composite', () {
      // Light: 4% black over white is #f5f5f5, a card-like step.
      final frost = at('frost');
      final card = at('card').style.backgroundColor!;
      expect(frost.style.backgroundColor!.a, lessThan(1));
      expect(_contrast(frost.backdrop, card), inInclusiveRange(1.02, 1.3));
    });

    test('the highlight keeps dark text on a dimmed light yellow', () {
      final mark = at('mark');
      final highlight = mark.style.backgroundColor!;
      expect(lightness(highlight), inInclusiveRange(0.3, 0.8));
      expect(lightness(mark.style.color!), lessThan(0.05));
      expect(_contrast(mark.style.color!, highlight), greaterThan(7));
    });

    test('links keep their blue', () {
      final link = at('link').style.color!;
      expect(link.b, greaterThan(link.r + 0.15));
      expect(_contrast(link, at('link').backdrop), greaterThanOrEqualTo(4.5));
    });

    test('hidden same-colour text stays hidden', () {
      // Light: #f2f2f2 on #f2f2f2, 1:1.
      final hidden = at('hidden');
      expect(_contrast(hidden.style.color!, hidden.backdrop), lessThan(1.2));
    });
  });

  group('an author dark theme', () {
    const authored = '''
<meta name="color-scheme" content="light dark">
<style>
body { background: #ffffff; color: #222222; }
@media (prefers-color-scheme: dark) {
  body { background: #101418 !important; color: #dde3ea !important; }
  .cta { background: #8ab4f8 !important; color: #0b1a33 !important; }
}
</style>
<body><p>Body</p><a class="cta" href="https://example.com">Open</a></body>
''';

    testWidgets('is rendered as written, not transformed', (tester) async {
      HtmlEmailColorDecision? decision;
      await tester.pumpWidget(
        MaterialApp(
          home: HtmlEmailView(
            html: authored,
            config: HtmlRenderConfig(
              colorMode: HtmlEmailColorMode.dark,
              enableTextSelection: false,
              onColorDecision: (value) => decision = value,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(decision!.treatment, HtmlEmailColorTreatment.authorDark);
      // The view's canvas is the host's dark surface; the body paints the
      // author's own dark background on it, exactly as written.
      expect(decision!.canvasColor, _canvas);
      final backgrounds = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(HtmlEmailView),
              matching: find.byType(Container),
            ),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color);
      expect(backgrounds, contains(const Color(0xff101418)));
      // The link is an inline element: its background is its text's.
      final textBackgrounds = <Color?>[];
      void collect(InlineSpan span) {
        textBackgrounds.add(span.style?.backgroundColor);
        span.visitDirectChildren((child) {
          collect(child);
          return true;
        });
      }

      for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
        collect(text.text);
      }
      expect(textBackgrounds, contains(const Color(0xff8ab4f8)));
    });
  });

  group('a personal message with a transparent logo', () {
    testWidgets('gets a backplate when the host asks for one', (tester) async {
      const png =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1'
          'HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<p>Thanks!</p><img src="$png" width="96" height="32" '
                    'alt="Logo">',
                config: const HtmlRenderConfig(
                  brightness: Brightness.dark,
                  enableTextSelection: false,
                  darkImageTreatment: HtmlDarkImageTreatment.recommended,
                ),
              ),
            ),
          ),
        ),
      );
      final plate = tester.widget<HtmlImageBackplate>(
        find.byType(HtmlImageBackplate),
      );
      // Black ink on the plate: 17.4:1; on the canvas it was 1.2:1.
      expect(_contrast(const Color(0xff000000), plate.color), greaterThan(15));
      expect(_contrast(const Color(0xff000000), _canvas), lessThan(1.3));
    });
  });
}

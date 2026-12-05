import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

const _remote = 'https://images.example.com/banner.png';

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 375,
  HtmlRenderConfig config = const HtmlRenderConfig(enableTextSelection: false),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: SingleChildScrollView(
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Finder get _placeholder => find.byType(HtmlImagePlaceholder);

RenderHtmlImagePlaceholder _placeholderBox(WidgetTester tester) =>
    tester.renderObject<RenderHtmlImagePlaceholder>(_placeholder);

double _viewHeight(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

const _longAlt =
    'Spring collection: new arrivals in outerwear, knitwear and accessories '
    'for the whole family';

void main() {
  group('declared box', () {
    testWidgets('honours the declared size exactly, without a minimum', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" width="20" height="10" alt="Arrow">'
        '<img src="$_remote" width="120" height="60" alt="Logo">',
      );
      final sizes = tester
          .renderObjectList<RenderBox>(_placeholder)
          .map((box) => box.size)
          .toList();
      expect(sizes, [const Size(20, 10), const Size(120, 60)]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shrinks a declared box to the container like the image', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" width="600" height="300" alt="Hero">',
        width: 300,
      );
      expect(tester.getSize(_placeholder), const Size(300, 150));
    });

    testWidgets('long alt text wraps and ellipsizes inside the declared box', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" width="120" height="40" alt="$_longAlt">',
      );
      expect(tester.getSize(_placeholder), const Size(120, 40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a width-less placeholder reports min-intrinsic width 0', (
      tester,
    ) async {
      await _pump(tester, '<img src="$_remote" alt="$_longAlt">');
      final box = _placeholderBox(tester);
      expect(box.getMinIntrinsicWidth(double.infinity), 0);
      // The alt text is capped instead of laid out as one 500+ px line.
      expect(box.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(240));
      expect(box.size.width, lessThanOrEqualTo(240));
      // Wraps onto several lines instead of shrinking to an unreadable size.
      expect(box.size.height, greaterThan(30));
    });

    testWidgets('a long alt does not widen a table past the viewport', (
      tester,
    ) async {
      await _pump(
        tester,
        '<table width="100%"><tr><td><img src="$_remote" alt="$_longAlt">'
        '</td></tr><tr><td>Order #1234 shipped</td></tr></table>',
        width: 150,
      );
      expect(tester.getRect(_placeholder).right, lessThanOrEqualTo(150));
      expect(
        tester.getRect(find.textContaining('Order #1234')).right,
        lessThanOrEqualTo(150),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('only a width keeps the width and sizes the height to fit', (
      tester,
    ) async {
      await _pump(tester, '<img src="$_remote" width="200" alt="Logo">');
      final size = tester.getSize(_placeholder);
      expect(size.width, 200);
      expect(size.height, lessThan(40));
    });
  });

  group('tracking pixels and spacers', () {
    testWidgets('a skipped 1x1 tracker lays out like the loaded pixel', (
      tester,
    ) async {
      // Trackers are skipped (HtmlRemoteImagePolicy.skipTrackers) and keep
      // the box the loaded image would take, painting nothing. In Chrome
      // the loaded pixels sit on a line of their own after the paragraph,
      // whose line box takes the strut height: the message gets taller by
      // one line, as it does here (the earlier "no space" rule made the
      // layout differ from the loaded message).
      await _pump(tester, '<p style="margin:0">Hello</p>');
      final textOnly = _viewHeight(tester);
      await _pump(
        tester,
        '<p style="margin:0">Hello</p>'
        '<img src="$_remote" width="1" height="1" alt="">'
        '<img src="$_remote" width="2" height="2">'
        '<img src="$_remote" width="1">',
      );
      expect(_placeholder, findsNothing);
      expect(_viewHeight(tester), greaterThan(textOnly));
      expect(_viewHeight(tester), lessThan(textOnly * 2 + 1));
    });

    testWidgets('hidden and decorative size-less images take no space', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" style="opacity:0">'
        '<img src="$_remote" style="visibility:hidden">'
        '<img src="$_remote" alt="">',
      );
      expect(_placeholder, findsNothing);
      expect(_viewHeight(tester), 0);
    });

    testWidgets('a spacer keeps its box but paints no placeholder', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" width="300" height="2" style="display:block">'
        '<p style="margin:0">Below</p>',
      );
      expect(_placeholder, findsNothing);
      expect(tester.getTopLeft(find.text('Below')).dy, 2);
    });

    testWidgets('an invisible image with a declared box keeps the box', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" width="100" height="40" style="display:block;'
        'visibility:hidden"><p style="margin:0">Below</p>',
      );
      expect(_placeholder, findsNothing);
      expect(tester.getTopLeft(find.text('Below')).dy, 40);
    });
  });

  group('appearance', () {
    testWidgets('colours follow the light or dark scheme', (tester) async {
      await _pump(
        tester,
        '<img src="$_remote" width="100" height="50" alt="Logo">',
        config: const HtmlRenderConfig(
          colorMode: HtmlEmailColorMode.original,
          enableTextSelection: false,
        ),
      );
      final light = _placeholderBox(tester);
      expect(light.foreground.computeLuminance(), lessThan(0.2));
      final lightFill = light.fillColor;

      await _pump(
        tester,
        '<img src="$_remote" width="100" height="50" alt="Logo">',
        config: const HtmlRenderConfig(
          colorMode: HtmlEmailColorMode.dark,
          enableTextSelection: false,
        ),
      );
      final dark = _placeholderBox(tester);
      expect(dark.foreground.computeLuminance(), greaterThan(0.6));
      // A translucent tint of the text colour: light on dark, dark on light.
      const darkCanvas = Color(0xff181818);
      expect(
        Color.alphaBlend(dark.fillColor, darkCanvas).computeLuminance(),
        lessThan(0.1),
      );
      expect(
        Color.alphaBlend(lightFill, const Color(0xFFFFFFFF)).computeLuminance(),
        greaterThan(0.8),
      );
    });

    testWidgets('draws its icon as vector paths, without an icon font', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$_remote" width="100" height="50" alt="Logo">',
      );
      expect(find.byType(Icon), findsNothing);
      final box = _placeholderBox(tester);
      expect(
        box,
        paints
          ..rrect(color: box.fillColor)
          ..rrect(color: box.borderColor)
          ..rrect(color: box.iconColor)
          ..path(color: box.iconColor),
      );
    });

    testWidgets('exposes the alt text to accessibility', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        '<img src="$_remote" width="100" height="50" alt="Company logo">',
      );
      expect(find.bySemanticsLabel('Company logo'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('placeholder modes', () {
    testWidgets('compact ignores the declared size', (tester) async {
      await _pump(
        tester,
        '<img src="$_remote" width="600" height="300" alt="$_longAlt">',
        config: const HtmlRenderConfig(
          blockedImagePlaceholder: HtmlBlockedImagePlaceholder.compact,
          enableTextSelection: false,
        ),
      );
      final size = tester.getSize(_placeholder);
      expect(size.width, lessThanOrEqualTo(160));
      expect(size.height, lessThan(30));
    });

    testWidgets('hidden takes no space', (tester) async {
      await _pump(
        tester,
        '<img src="$_remote" width="600" height="300" alt="Hero">',
        config: const HtmlRenderConfig(
          blockedImagePlaceholder: HtmlBlockedImagePlaceholder.hidden,
          enableTextSelection: false,
        ),
      );
      expect(_placeholder, findsNothing);
      expect(_viewHeight(tester), 0);
    });

    testWidgets('a custom builder takes precedence over the mode', (
      tester,
    ) async {
      const key = ValueKey('custom');
      await _pump(
        tester,
        '<img src="$_remote" width="80" height="40" alt="Hero">',
        config: HtmlRenderConfig(
          blockedImagePlaceholder: HtmlBlockedImagePlaceholder.hidden,
          blockedImageInfoBuilder: (_, _) =>
              const SizedBox(key: key, width: 80, height: 40),
          enableTextSelection: false,
        ),
      );
      expect(tester.getSize(find.byKey(key)), const Size(80, 40));
    });

    test('defaults to the declared box', () {
      expect(
        const HtmlRenderConfig().blockedImagePlaceholder,
        HtmlBlockedImagePlaceholder.declaredBox,
      );
      expect(
        const HtmlRenderConfig()
            .copyWith(
              blockedImagePlaceholder: HtmlBlockedImagePlaceholder.compact,
            )
            .blockedImagePlaceholder,
        HtmlBlockedImagePlaceholder.compact,
      );
    });
  });

  group('Gmail emoji images', () {
    String paragraphText(WidgetTester tester) => tester
        .widgetList<RichText>(find.byType(RichText))
        .map((text) => text.text.toPlainText())
        .join();

    testWidgets('render as their emoji text while blocked', (tester) async {
      await _pump(
        tester,
        '<p>Thanks <img data-emoji="😀" class="an1" alt="😀" '
        'aria-label="😀" src="https://fonts.gstatic.com/s/e/notoemoji/15.0/'
        '1f600/32.png"> and <img goomoji="1f389" alt="🎉" '
        'src="https://mail.google.com/mail/e/1f389"> again '
        '<img alt="👍" src="https://fonts.gstatic.com/s/e/notoemoji/15.0/'
        '1f44d/72.png"></p>',
      );
      expect(_placeholder, findsNothing);
      expect(paragraphText(tester), contains('Thanks 😀 and 🎉 again 👍'));
    });

    testWidgets('other images from those hosts keep the placeholder', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img alt="Logo" width="40" height="40" '
        'src="https://fonts.gstatic.com/s/e/notoemoji/15.0/logo.png">'
        '<img src="https://images.example.com/x.png" alt="😀" width="20" '
        'height="20">',
      );
      expect(_placeholder, findsNWidgets(2));
    });

    testWidgets('load as images once remote images are allowed', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img data-emoji="😀" alt="😀" src="https://fonts.gstatic.com/s/e/'
        'notoemoji/15.0/1f600/32.png" width="20" height="20">',
        config: const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(allowRemoteImages: true),
          enableTextSelection: false,
          pauseOffscreenImageAnimations: false,
        ),
      );
      expect(find.byType(Image), findsOneWidget);
    });
  });
}

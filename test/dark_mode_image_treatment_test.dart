// Images in a message adapted to the dark canvas: an optional light
// backplate behind images on darkened surfaces (transparent logos), optional
// dimming of photos, a per-image opt-out, and the colour context blocked
// image placeholders receive.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/html_image.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

const _png =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0l'
    'EQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
const _jpeg = 'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2w==';

const _forced = HtmlRenderConfig(
  colorMode: HtmlEmailColorMode.dark,
  enableTextSelection: false,
  darkImageTreatment: HtmlDarkImageTreatment.recommended,
);

Future<void> _pump(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = _forced,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(key: UniqueKey(), html: html, config: config),
          ),
        ),
      ),
    ),
  );
}

Finder get _plates => find.descendant(
  of: find.byType(HtmlEmailView),
  matching: find.byType(HtmlImageBackplate),
);

Iterable<RawImage> _images(WidgetTester tester) => tester.widgetList<RawImage>(
  find.descendant(
    of: find.byType(HtmlEmailView),
    matching: find.byType(RawImage),
  ),
);

void main() {
  group('backplate', () {
    testWidgets('a logo on the darkened page gets a light plate of its size', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p>Hello</p><img src="$_png" width="120" height="40" alt="Logo">',
      );
      expect(_plates, findsOneWidget);
      final plate = tester.widget<HtmlImageBackplate>(_plates);
      expect(plate.color, const Color(0xfff2f2f2));
      // The plate covers exactly the image's 120x40 box.
      expect(tester.getSize(_plates), const Size(120, 40));
    });

    testWidgets('an image that fails shows its alt text without a plate', (
      tester,
    ) async {
      // The alt text is drawn in the adapted (light) text colour: on the
      // light plate it would be unreadable (1.04:1).
      await _pump(
        tester,
        '<p>Thanks!</p><img src="data:image/png;base64,AAAAAAAAAAAAAAAA" '
        'width="160" height="40" alt="Example Ltd logo">',
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(find.byType(HtmlImageFailure), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(HtmlImageFailure),
          matching: find.byType(HtmlImageBackplate),
        ),
        findsNothing,
      );
    });

    testWidgets('an image on a surface that kept its colours has none', (
      tester,
    ) async {
      // A dark header band is a dark-mode surface already.
      await _pump(
        tester,
        '<p>Hello</p><div style="background:#000000">'
        '<img src="$_png" width="120" height="40" alt="Logo"></div>',
      );
      expect(_plates, findsNothing);
    });

    testWidgets('the opt-out attribute keeps the image as it is', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p>Hello</p><img src="$_png" width="120" height="40" alt="Logo" '
        'data-html-dark-image="original">',
      );
      expect(_plates, findsNothing);
    });

    testWidgets('no treatment by default or outside adapted builds', (
      tester,
    ) async {
      const html = '<p>Hello</p><img src="$_png" width="120" height="40">';
      await _pump(
        tester,
        html,
        config: const HtmlRenderConfig(colorMode: HtmlEmailColorMode.dark),
      );
      expect(_plates, findsNothing);
      await _pump(
        tester,
        html,
        config: _forced.copyWith(colorMode: HtmlEmailColorMode.original),
      );
      expect(_plates, findsNothing);
      // An author dark theme is never treated.
      await _pump(
        tester,
        '<meta name="color-scheme" content="light dark">$html',
        config: _forced,
      );
      expect(_plates, findsNothing);
    });
  });

  group('photo dimming', () {
    testWidgets('JPEG photos are dimmed, other images are not', (tester) async {
      await _pump(
        tester,
        '<p>Hello</p><img src="$_jpeg" width="200" height="100" alt="Photo">'
        '<img src="$_png" width="20" height="20" alt="Icon">',
      );
      final images = _images(tester).toList();
      expect(images, hasLength(2));
      final photo = images.firstWhere((i) => i.width == 200);
      final icon = images.firstWhere((i) => i.width == 20);
      expect(photo.colorBlendMode, BlendMode.modulate);
      // 15% darker: each channel multiplied by 0.85.
      expect(photo.color!.r, closeTo(0.85, 0.001));
      expect(icon.color, isNull);
    });
  });

  group('blocked image placeholders', () {
    testWidgets('a custom placeholder learns the colours around the image', (
      tester,
    ) async {
      final infos = <HtmlImageInfo>[];
      Widget builder(BuildContext context, HtmlImageInfo info) {
        infos.add(info);
        return const SizedBox(width: 10, height: 10);
      }

      const html =
          '<p style="color:#333">Hello</p>'
          '<img src="https://example.com/logo.png" width="120" height="40" '
          'alt="Logo">';
      await _pump(
        tester,
        html,
        config: _forced.copyWith(blockedImageInfoBuilder: builder),
      );
      expect(infos.last.onDarkBackdrop, isTrue);
      expect(infos.last.backdropColor, const Color(0xff181818));
      expect(infos.last.textColor!.computeLuminance(), greaterThan(0.4));
      await _pump(
        tester,
        html,
        config: _forced.copyWith(
          colorMode: HtmlEmailColorMode.original,
          blockedImageInfoBuilder: builder,
        ),
      );
      expect(infos.last.onDarkBackdrop, isFalse);
      expect(infos.last.backdropColor, const Color(0xffffffff));
    });

    testWidgets('the default placeholder follows the adapted text colour', (
      tester,
    ) async {
      await _pump(
        tester,
        '<p>Hello</p><img src="https://example.com/logo.png" width="120" '
        'height="40" alt="Logo">',
      );
      final placeholder = tester.widget<HtmlImagePlaceholder>(
        find.byType(HtmlImagePlaceholder),
      );
      expect(placeholder.foreground.computeLuminance(), greaterThan(0.4));
    });
  });

  test('treatments compare by value', () {
    expect(
      const HtmlDarkImageTreatment(photoDimming: 0.2),
      const HtmlDarkImageTreatment(photoDimming: 0.2),
    );
    expect(
      const HtmlDarkImageTreatment(photoDimming: 0.2).hashCode,
      const HtmlDarkImageTreatment(photoDimming: 0.2).hashCode,
    );
    expect(HtmlDarkImageTreatment.none.isNone, isTrue);
    expect(HtmlDarkImageTreatment.recommended.isNone, isFalse);
    const config = HtmlRenderConfig();
    expect(config.darkImageTreatment, HtmlDarkImageTreatment.none);
    final treated = config.copyWith(
      darkImageTreatment: HtmlDarkImageTreatment.recommended,
    );
    expect(treated, isNot(config));
    expect(treated.copyWith(), treated);
  });
}

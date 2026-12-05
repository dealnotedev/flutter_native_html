import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('an image-only link is tappable (click cursor)', (tester) async {
    // `<a href><img></a>` (a social icon) must be tappable — the recognizer
    // can't attach to an image span, so it gets a tap+cursor wrapper.
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://x.test"><img src="$png" width="12" height="12" alt="ic"></a>',
        width: 400,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final img = find.byWidgetPredicate((w) => w is Image && w.width == 12);
    final el = tester.element(img);
    var clickable = false;
    el.visitAncestorElements((a) {
      if (a.widget is MouseRegion &&
          (a.widget as MouseRegion).cursor == SystemMouseCursors.click) {
        clickable = true;
      }
      return !clickable;
    });
    expect(clickable, isTrue);
  });

  testWidgets(
    'an image wider than its container shrinks to fit (max-width:100%)',
    (tester) async {
      // The near-universal email `img { max-width: 100% }`: a 600px image in a
      // 300px container scales down to 300, keeping its aspect ratio (height
      // 100 -> 50), instead of overflowing.
      const png = kEncodedPixelPngbf780;
      await tester.pumpWidget(
        renderFixHost(
          '<table width="100%" cellpadding="0"><tbody><tr><td>'
          '<img src="$png" width="600" height="100" alt="">'
          '</td></tr></tbody></table>',
          width: 300,
        ),
      );
      await tester.pump();
      final img = find.byType(Image);
      final s = tester.getSize(img.first);
      expect(s.width, closeTo(300, 1));
      expect(s.height, closeTo(50, 1)); // aspect ratio preserved
    },
  );

  testWidgets('explicit image width:100% grows past its width attribute', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="max-width:200px;margin:0 auto">'
        '<img src="$png" alt="profile" width="112" height="112" '
        'style="display:block;width:100%;height:auto">'
        '</div>',
        width: 300,
      ),
    );
    await tester.pump();
    final image = tester
        .widgetList<Image>(find.byType(Image))
        .singleWhere((widget) => widget.semanticLabel == 'profile');
    expect(tester.getSize(find.byWidget(image)), const Size(200, 200));
  });

  testWidgets('percent padding offsets a linked image in a spanning cell', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table cellpadding="0" style="border-collapse:collapse;width:100%">'
        '<tr><td></td><td rowspan="2"><a href="https://example.test/video">'
        '<img src="$png" width="560" height="315" alt="Poster" '
        'style="max-width:100%;margin:auto"></a></td></tr>'
        '<tr><td colspan="2"><a href="https://example.test/video">'
        '<img src="$png" width="60" height="60" alt="Play" '
        'style="max-width:100%;margin:auto;padding-left:45%"></a></td></tr>'
        '</table>',
        width: 560,
      ),
    );
    await tester.pump();

    Rect imageRect(String label) => tester.getRect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == label,
      ),
    );

    final poster = imageRect('Poster');
    final play = imageRect('Play');
    expect(play.size, const Size(60, 60));
    expect(play.left - poster.left, closeTo(0.45 * 560, 1));
    expect(play.center.dy, closeTo(poster.center.dy, 1));
  });

  testWidgets('image width and calc padding use the containing block', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    for (final (blockWidth, padding, width) in [
      (300.0, 70.0, 120.0),
      (200.0, 50.0, 100.0),
    ]) {
      await tester.pumpWidget(
        renderFixHost(
          '<div style="width:${blockWidth}px">'
          '<img src="$png" style="display:block;width:50%;max-width:120px;'
          'margin:0 10px 0 15px;'
          'padding-left:calc(10px + 20%);padding-top:10%">'
          '</div>',
          width: 560,
        ),
      );
      await tester.pump();

      final host = tester.getRect(find.byType(HtmlEmailView));
      final image = tester.getRect(find.byType(Image));
      expect(image.left - host.left, closeTo(15 + padding, 0.01));
      expect(image.top - host.top, closeTo(blockWidth / 10, 0.01));
      expect(image.width, closeTo(width, 0.01));
    }
  });

  testWidgets('percentage padding does not consume the image minimum width', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:300px">'
        '<img src="$png" width="60" height="60" style="display:block;'
        'min-width:100px;padding-left:20%">'
        '</div>',
        width: 560,
      ),
    );
    await tester.pump();

    final host = tester.getRect(find.byType(HtmlEmailView));
    final image = tester.getRect(find.byType(Image));
    expect(image.left - host.left, closeTo(60, 0.01));
    expect(image.width, closeTo(100, 0.01));
  });

  testWidgets('relative padding stays inside a border-box image', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:300px">'
        '<img src="$png" width="120" height="80" style="display:block;'
        'box-sizing:border-box;border:2px solid black;'
        'padding-left:20%;padding-top:10%">'
        '</div>',
        width: 560,
      ),
    );
    await tester.pump();

    final host = tester.getRect(find.byType(HtmlEmailView));
    final image = tester.getRect(find.byType(Image));
    expect(image.left - host.left, closeTo(62, 0.01));
    expect(image.top - host.top, closeTo(32, 0.01));
    expect(image.size, const Size(56, 46));
  });

  testWidgets('inline link trims whitespace around an image (no dashes)', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a href="x">\n<img src="https://e/x.png" alt="L">\n</a>',
        width: 400,
      ),
    );
    var underlinedBlanks = 0;
    for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
      rt.text.visitChildren((s) {
        if (s is TextSpan) {
          final t = s.text ?? '';
          if (t.isNotEmpty &&
              t.trim().isEmpty &&
              s.style?.decoration == TextDecoration.underline) {
            underlinedBlanks++;
          }
        }
        return true;
      });
    }
    expect(underlinedBlanks, 0);
  });

  testWidgets('responsive image-only half-width cells wrap into a 2x2 grid', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    String cell(String label) =>
        '<td class="half" aria-label="$label" width="118" '
        'style="display:inline-block;width:118px;max-width:118px;'
        'padding:0 8px 16px;vertical-align:top">'
        '<table style="width:100%;background:#16161d;border-radius:16px">'
        '<tbody><tr><td style="padding:20px;text-align:center">'
        '<img width="56" height="56" src="$png"></td></tr></tbody></table>'
        '</td>';

    await tester.pumpWidget(
      renderFixHost(
        '<style>@media only screen and (max-width:599px){'
        '.half{width:50%!important;max-width:50%!important;'
        'padding-left:0!important;padding-right:0!important;'
        'display:inline-block!important}}</style>'
        '<table width="100%" style="max-width:536px;margin:0 auto;'
        'text-align:center"><tbody><tr>${cell('One')}${cell('Two')}'
        '${cell('Three')}${cell('Four')}</tr></tbody></table>',
        width: 390,
      ),
    );

    final images = tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => find.byWidget(image))
        .toList();
    expect(images, hasLength(4));

    final one = tester.getRect(images[0]);
    final two = tester.getRect(images[1]);
    final three = tester.getRect(images[2]);
    final four = tester.getRect(images[3]);
    expect(two.top, closeTo(one.top, 0.01));
    expect(three.top, greaterThan(one.bottom));
    expect(four.top, closeTo(three.top, 0.01));
    expect(three.left, closeTo(one.left, 0.01));
    expect(four.left, closeTo(two.left, 0.01));
  });

  testWidgets('responsive menu image cells stay in horizontal rows', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<style>@media only screen and (max-width:666px){'
        'table.body .container{width:100%!important}'
        '.large-offset-1{padding-left:0!important;padding-right:0!important}'
        'th.small-12{display:inline-block!important;width:100%!important}'
        'table.menu{width:100%!important}'
        'table.menu td,table.menu th{display:inline-block!important;'
        'width:auto!important;text-align:center}'
        '}</style>'
        '<table class="body"><tr><td>'
        '<table class="container" width="650"><tr><td style="padding:16px">'
        '<table class="row" style="width:100%"><tr>'
        '<th class="small-12 columns pad-bt large-offset-1" '
        'style="width:212px;padding-right:216px">'
        '<table class="menu" style="width:100%;text-align:center"><tr>'
        '<th title="App Store" style="padding:0;padding-right:8px">'
        '<img alt="App Store" width="102" height="32" src="$png" '
        'style="display:block;margin:0 auto;max-width:102px"></th>'
        '<th title="Google Play" style="padding:0">'
        '<img alt="Google Play" width="102" height="32" src="$png" '
        'style="display:block;margin:0 auto;max-width:102px"></th>'
        '</tr></table>'
        '</th>'
        '<th class="small-12 columns large-offset-1" style="width:184px">'
        '<table class="menu" style="width:100%;text-align:center"><tr>'
        '<th title="Facebook" style="width:24px;vertical-align:middle;padding-left:0">'
        '<img width="24" height="24" src="$png" '
        'style="display:block;margin:0 auto;max-width:24px"></th>'
        '<th title="Twitter" style="width:24px;vertical-align:middle;padding-left:8px">'
        '<img width="24" height="24" src="$png" '
        'style="display:block;margin:0 auto;max-width:24px"></th>'
        '<th title="YouTube" style="width:24px;vertical-align:middle;padding-left:8px">'
        '<img width="24" height="24" src="$png" '
        'style="display:block;margin:0 auto;max-width:24px"></th>'
        '<th title="Instagram" style="width:24px;vertical-align:middle;padding-left:8px">'
        '<img width="24" height="24" src="$png" '
        'style="display:block;margin:0 auto;max-width:24px"></th>'
        '<th title="Viber" style="width:24px;vertical-align:middle;padding-left:8px">'
        '<img width="24" height="24" src="$png" '
        'style="display:block;margin:0 auto;max-width:24px"></th>'
        '<th title="Telegram" style="width:24px;vertical-align:middle;padding-left:8px">'
        '<img width="24" height="24" src="$png" '
        'style="display:block;margin:0 auto;max-width:24px"></th>'
        '</tr></table>'
        '</th>'
        '</tr></table>'
        '</td></tr></table>'
        '</td></tr></table>',
        width: 390,
      ),
    );

    final images = tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => find.byWidget(image))
        .toList();
    expect(images, hasLength(8));

    final app = [tester.getRect(images[0]), tester.getRect(images[1])];
    expect(app[1].top, closeTo(app[0].top, 0.01));
    expect(app[1].left, greaterThan(app[0].right));

    final social = [for (final image in images.skip(2)) tester.getRect(image)];
    for (final rect in social.skip(1)) {
      expect(rect.top, closeTo(social.first.top, 0.01));
    }
    final socialCenter = (social.first.left + social.last.right) / 2;
    final viewCenter = tester.getRect(find.byType(HtmlEmailView)).center.dx;
    expect(socialCenter, closeTo(viewCenter, 2));
  });

  testWidgets('responsive mixed help row keeps image cell top aligned', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<style>@media only screen and (max-width:666px){'
        'th.small-12{display:inline-block!important;width:100%!important}'
        '}</style>'
        '<table style="width:100%"><tr><td style="padding:16px;'
        'background:rgba(242,201,76,0.2)">'
        '<table style="width:100%"><tr>'
        '<th class="small-12 columns" style="width:40px;vertical-align:middle">'
        '<img width="40" height="40" src="$png" '
        'style="display:block;margin:0 auto;max-width:40px"></th>'
        '<th style="vertical-align:middle;padding-left:16px;text-align:left">'
        '<span style="display:block;font-size:14px;line-height:20px;'
        'font-weight:700;padding-bottom:8px">Have any more questions?</span>'
        '<span style="display:block;font-size:14px;line-height:20px">'
        'Visit our <a>Help Center</a></span>'
        '</th>'
        '</tr></table>'
        '</td></tr></table>',
        width: 390,
      ),
    );

    final imageTop = tester.getRect(find.byType(Image).first).top;
    final titleTop = tester
        .getRect(find.byWidget(renderFixRichContaining(tester, 'Have any')!))
        .top;
    expect(imageTop, closeTo(titleTop, 2));
  });

  testWidgets('responsive full-width image cell stays intrinsic beside text', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost(
        '<style>@media (max-width:666px){th.small-12{'
        'display:inline-block!important;width:100%!important}}</style>'
        '<table style="width:100%"><tr>'
        '<th class="small-12" style="width:40px">'
        '<img width="40" src="$png"></th>'
        '<th style="padding-left:16px;text-align:left">Question text</th>'
        '</tr></table>',
        width: 320,
      ),
    );
    // The image cell is an inline-block (in an anonymous cell) at this
    // width; it keeps about its image's width and the text column takes
    // the rest of the row instead of the image column taking it all.
    final widths = tester
        .renderObject<RenderCssTable>(find.byType(CssTable))
        .debugColumnWidths;
    expect(widths, hasLength(2));
    expect(widths[0], lessThan(widths[1]));
    final image = tester.getRect(find.byType(Image));
    final text = tester.getRect(
      find.byWidget(renderFixRichContaining(tester, 'Question text')!),
    );
    expect(text.top, lessThan(image.bottom));
  });

  testWidgets(
    'percent-width avatar applies max-width after resolving its containing block',
    (tester) async {
      // Twitch-style hero: the profile is 37% of the 600px cell, capped at
      // 230px. The percentage must use the cell (222px), not the max-width
      // itself (37% of 230px = 85.1px).
      const png = kEncodedPixelPngbf780;
      await tester.pumpWidget(
        renderFixHost(
          '<table width="100%" cellspacing="0" cellpadding="0" '
          'style="background-image:url($png);background-size:100%">'
          '<tbody><tr><td style="padding:3% 0 10%;text-align:center">'
          '<div style="margin:0 auto;width:37%;max-width:230px">'
          '<img src="$png" alt="streamer" width="230" height="230" '
          'style="width:100%;max-width:230px;height:auto;display:block">'
          '</div></td></tr></tbody></table>',
          width: 600,
        ),
      );
      await tester.pump();

      final avatar = tester
          .widgetList<Image>(find.byType(Image))
          .singleWhere((image) => image.semanticLabel == 'streamer');
      final size = tester.getSize(find.byWidget(avatar));
      expect(size.width, closeTo(222, 0.01));
      expect(size.height, closeTo(222, 0.01));
      final avatarRect = tester.getRect(find.byWidget(avatar));
      final viewRect = tester.getRect(find.byType(HtmlEmailView));
      expect(avatarRect.center.dx, closeTo(viewRect.center.dx, 0.01));
      // 3% top + 10% bottom padding resolve against the 600px cell width.
      // Keeping the avatar at its proper size also restores the hero backdrop's
      // intended 300px box instead of collapsing it to about 163px.
      expect(viewRect.height, greaterThan(290));
    },
  );

  testWidgets('blocked-image placeholder in a tiny slot does not overflow', (
    tester,
  ) async {
    // A Row-based blocked placeholder dropped into a 12px inline icon slot must
    // not throw a RenderFlex overflow (it scales down to fit).
    final config = HtmlRenderConfig(
      pauseOffscreenImageAnimations: false,
      imageResolver: const DefaultHtmlImageResolver(allowRemoteImages: false),
      blockedImageBuilder: (context, src, attrs) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.image_not_supported_outlined, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(attrs['alt'] ?? '', overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      renderFixHost(
        'before <img src="http://example.com/arrow.png" width="12" alt="x"> after',
        width: 200,
        config: config,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  });

  testWidgets('display:block image centers via margin:0 auto', (tester) async {
    // A block image with `margin:0 auto` inside a left-aligned container must
    // centre (it's block-level), not flow inline and sit at the left — Apple's
    // App Store Connect / Xcode / Account icons.
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="text-align:left">'
        '<img src="$png" width="64" height="64" '
        'style="display:block;margin:0 auto" alt="icon"></div>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final img = tester.widgetList<Image>(find.byType(Image)).first;
    final f = find.byWidget(img);
    final imgCenter = tester.getTopLeft(f).dx + tester.getSize(f).width / 2;
    // Centre of the 400px host (minus the centering of the SizedBox in renderFixHost).
    final host = find.byType(HtmlEmailView);
    final hostCenter =
        tester.getTopLeft(host).dx + tester.getSize(host).width / 2;
    expect(imgCenter, closeTo(hostCenter, 1));
  });

  testWidgets('cell width wider than container is clamped (wide-image)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1820, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const png = kEncoded4By2Png;
    // Substack wide-image: an empty spacer cell + a content cell with a huge
    // width="1456" inside a 600px content column. The cell must clamp to the
    // column (not overflow off to the right).
    await tester.pumpWidget(
      renderFixHost(
        '<div style="max-width:600px;margin:0 auto">'
        '<table width="100%"><tbody><tr>'
        '<td></td>'
        '<td width="1456" align="left">'
        '<img width="550" height="100" '
        'style="display:block;width:auto;max-width:100%;margin:0 auto" src="$png">'
        '</td></tr></tbody></table></div>',
        width: 1820,
      ),
    );
    final imgRect = tester.getRect(find.byType(Image).first);
    // Centered within the 600px column (x 610..1210), not pushed right.
    expect(imgRect.left, greaterThan(590));
    expect(imgRect.right, lessThan(1230));
  });

  testWidgets('width-less inline-block image buttons sit side by side', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div>'
        '<a style="display:inline-block;margin:0 4px"><img width="131" height="40" src="$png"></a>'
        '<a style="display:inline-block;margin:0 4px"><img width="135" height="40" src="$png"></a>'
        '</div>',
        width: 600,
      ),
    );
    final imgs = tester.widgetList<Image>(find.byType(Image)).toList();
    final a = tester.getRect(find.byWidget(imgs[0]));
    final b = tester.getRect(find.byWidget(imgs[1]));
    expect(a.top, closeTo(b.top, 2)); // same row
    expect(b.left, greaterThan(a.right)); // side by side, not stacked
  });

  testWidgets('percent-width image fills its container width', (tester) async {
    const png = kEncodedPixelPnged357;
    // `width:100%` with no pixel width must fill the container, not sit at the
    // 1px natural bitmap width. A known height keeps the test deterministic.
    await tester.pumpWidget(
      renderFixHost(
        '<img src="$png" style="width:100%" height="40">',
        width: 300,
      ),
    );
    final size = tester.getSize(find.byType(Image));
    expect(size.width, closeTo(300, 1));
    expect(size.height, closeTo(40, 1));
  });

  testWidgets('percent-width image without height does not collapse', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    await tester.pumpWidget(
      renderFixHost('<img src="$png" style="width:100%">', width: 240),
    );
    await tester.pumpAndSettle();

    final imageSize = tester.getSize(find.byType(Image));
    expect(imageSize.width, closeTo(240, 1));
    // The wrapper, rather than the undecoded RenderImage, owns the provisional
    // height. Keeping the child loose is what lets a later decoded aspect ratio
    // replace the square fallback instead of being permanently cropped to it.
    expect(
      tester.getSize(find.byType(HtmlEmailView)).height,
      greaterThanOrEqualTo(240),
    );
  });

  testWidgets('async percent-width image adopts its decoded aspect ratio', (
    tester,
  ) async {
    const src = 'https://example.test/wide.png';
    final provider = RenderFixManualImageProvider();
    await tester.pumpWidget(
      renderFixHost(
        '<table width="600"><tr><td style="padding:0 15px">'
        '<img src="$src" width="570" style="width:100%;max-width:100%;'
        'object-fit:cover;display:block">'
        '</td></tr></table>',
        width: 600,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          imageResolver: RenderFixSingleImageResolver(src, provider),
        ),
      ),
    );
    await tester.pump();

    // Keep the row non-zero before decoding, then replace that provisional
    // square with the bitmap's real 400:153 aspect ratio. The pending image
    // is laid out in the box it reserves.
    expect(tester.getSize(find.byType(Image)), const Size(570, 570));
    expect(
      tester.getSize(find.byType(HtmlEmailView)).height,
      greaterThanOrEqualTo(570),
    );
    final frame = await tester.runAsync(
      () => createTestImage(width: 400, height: 153),
    );
    provider.completer.emit(frame!);
    await tester.pump();

    final decoded = tester.getSize(find.byType(Image));
    expect(decoded.width, closeTo(570, 0.01));
    expect(decoded.height, closeTo(570 * 153 / 400, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('linked image tap follows the anchor, not image tap', (
    tester,
  ) async {
    const png = kEncodedPixelPnged357;
    String? linkTap;
    String? imageTap;
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://example.test"><img src="$png" width="24" height="24"></a>',
        width: 120,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          onLinkTap: (url, _) => linkTap = url,
          onImageTap: (src, _) => imageTap = src,
        ),
      ),
    );

    await tester.tap(find.byType(Image));

    expect(linkTap, 'https://example.test');
    expect(imageTap, isNull);
  });
}

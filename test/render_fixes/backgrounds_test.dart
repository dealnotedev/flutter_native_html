import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/rendering/paint/css_box_decoration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_native_html/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('row background paints behind its cells', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table><tbody>'
        '<tr style="background:#eeeeee"><td>h</td></tr>'
        '</tbody></table>',
      ),
    );
    // Browsers paint a row's background behind each of its cells.
    final cell = tester
        .renderObjectList<RenderDecoratedBox>(find.byType(DecoratedBox))
        .where(
          (box) =>
              box.decoration is BoxDecoration &&
              (box.decoration as BoxDecoration).color ==
                  const Color(0xFFEEEEEE),
        )
        .single;
    expect(cell.size, tester.getSize(find.byType(CssTable)));
  });

  testWidgets('border-radius is applied to the background box', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-color:#a0d4b4;border-radius:8px;padding:10px">btn</div>',
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).borderRadius != null,
        );
    expect(
      (box.decoration as BoxDecoration).borderRadius,
      BorderRadius.circular(8),
    );
  });

  testWidgets('background-image renders a positioned (sprite) image', (
    tester,
  ) async {
    const png = kEncodedPixelPng;
    await tester.pumpWidget(
      renderFixHost(
        '<a href="x" style="display:inline-block;width:36px;height:36px;'
        'background:url($png) no-repeat;background-position:0 -112px">&nbsp;</a>',
        width: 400,
      ),
    );
    final found = renderFixBackgroundLayers(tester).single;
    expect(found.layer.layer.repeat, CssBackgroundRepeatStyle.noRepeat);
    // The sprite's top-left corner sits at background-position 0 -112px.
    final tiling = renderFixTiling(found);
    expect(tiling.origin - found.box.topLeft, const Offset(0, -112));
    expect(tiling.stepX, isNull);
    expect(tiling.stepY, isNull);
  });

  testWidgets('background repeat-y paints sliced email card middles', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="width:200px">'
        '<div style="background:url($png) no-repeat;width:100%;height:20px"></div>'
        '<div style="background:url($png) repeat-y;width:100%;height:120px">'
        'middle</div>'
        '<div style="background-image:url($png);background-repeat:repeat-y;'
        'width:100%;height:80px">longhand</div>'
        '</div>',
        width: 400,
      ),
    );
    await tester.pump();

    final layers = renderFixBackgroundLayers(tester);
    expect(layers, hasLength(3));
    final repeated = layers
        .where((found) => found.layer.layer.repeat.y == CssRepeat.repeat)
        .toList();
    expect(repeated, hasLength(2));
    // repeat-y tiles down the box but keeps one column.
    final tiling = renderFixTiling(repeated.first);
    expect(tiling.stepX, isNull);
    expect(tiling.stepY, 1);
  });

  testWidgets('background repeat paints through layout-neutral tiled layer', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-image:url($png);'
        'width:200px;height:80px">default</div>'
        '<div style="background-image:url($png);background-repeat:repeat;'
        'width:200px;height:80px">explicit</div>',
        width: 400,
      ),
    );
    await tester.pump();

    final tiled = renderFixBackgroundLayers(tester)
        .where(
          (found) =>
              found.layer.layer.repeat == CssBackgroundRepeatStyle.repeat,
        )
        .toList();
    expect(tiled, hasLength(2));
  });

  testWidgets('tiled background freezes animated image streams', (
    tester,
  ) async {
    final provider = RenderFixManualImageProvider();
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-image:url(manual:animated);'
        'background-repeat:repeat;width:200px;height:80px">tile</div>',
        width: 400,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          imageResolver: RenderFixSingleImageResolver(
            'manual:animated',
            provider,
          ),
        ),
      ),
    );

    final listenerCountBeforeFirstFrame = provider.completer.listenerCount;
    expect(listenerCountBeforeFirstFrame, greaterThan(0));

    final frame = await tester.runAsync(
      () => createTestImage(width: 1, height: 1),
    );
    expect(frame, isNotNull);
    provider.completer.emit(frame!);
    await tester.pump();

    expect(provider.completer.removeCount, greaterThan(0));
    expect(
      provider.completer.listenerCount,
      lessThan(listenerCountBeforeFirstFrame),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('background-image stays at the edge while padding offsets text', (
    tester,
  ) async {
    // A `padding-left` must offset the content but NOT the background image
    // (the star bullet stays at the left edge, not pushed onto the text).
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background-image:url($png);background-size:16px;'
        'background-position:left;padding-left:35px">Title text</div>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final found = renderFixBackgroundLayers(tester).single;
    final star = renderFixTiling(found);
    final text = find.byWidget(renderFixRichContaining(tester, 'Title text')!);
    // Star at the left edge (of the padding box), text padded ~35px to its
    // right (no overlap).
    expect(star.origin.dx, found.box.left);
    expect(
      star.origin.dx + 16,
      lessThanOrEqualTo(tester.getTopLeft(text).dx + 1),
    );
  });

  testWidgets('scaled background honors background-position (center top)', (
    tester,
  ) async {
    // A header backdrop with `background-position:center top` must sit at the
    // top (behind a logo), not be vertically centred — Google Developer
    // newsletter header.
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table style="background-image:url($png);background-size:cover;'
        'background-position:center top;width:200px"><tbody><tr><td>hi</td>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final found = renderFixBackgroundLayers(tester).single;
    expect(found.layer.layer.size, CssBackgroundSize.cover);
    expect(found.layer.layer.position.alignment, Alignment.topCenter);
    // A wide image covering a taller box overflows sideways, centred, and
    // starts at the top.
    final tiling = renderFixTiling(found, const Size(400, 100));
    expect(tiling.origin.dy, found.box.top);
    expect(
      tiling.origin.dx + tiling.tile.width / 2,
      closeTo(found.box.center.dx, 0.01),
    );
  });

  testWidgets('background-image with border-radius rounds its corners', (
    tester,
  ) async {
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<table style="background-image:url($png);background-size:cover;'
        'border-radius:16px;width:200px"><tbody><tr><td>hi</td></tr></tbody></table>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    // The decoration clips its layers to the rounded border box.
    final decoration = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((box) => box.decoration)
        .whereType<CssBoxDecoration>()
        .single;
    expect(decoration.layers, hasLength(1));
    expect(decoration.borderRadius, BorderRadius.circular(16));
  });

  testWidgets('hr honors CSS height and background color', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<hr style="border:none;height:4px;background:#ff0000">',
        width: 400,
      ),
    );
    // The rule's box is 4px tall and painted red (its background; the rule
    // is an empty box drawn by its borders and background).
    final box = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFFF0000),
        );
    expect(tester.getSize(find.byWidget(box)).height, closeTo(4, 0.5));
  });

  testWidgets('gradient background keeps its first color as a fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="background:#3a9bed;'
        'background:linear-gradient(to right,#3a9bed 0%,#235ecf 100%)">'
        '<tr><td>View your Wishlist</td></tr></table>',
        width: 400,
      ),
    );

    expect(
      tester.widgetList<Container>(find.byType(Container)).any((container) {
        final decoration = container.decoration;
        return decoration is BoxDecoration &&
            decoration.color == const Color(0xFF3A9BED);
      }),
      isTrue,
    );
  });
}

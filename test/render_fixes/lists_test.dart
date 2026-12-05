import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('manual email bullet column keeps its padding before text', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:600px;max-width:600px"><tr>'
        '<td style="padding:8px 10px 0 24px;font-size:18px;line-height:28px;'
        'vertical-align:top;width:10px">•</td>'
        '<td style="padding:8px 24px 0 0"><div style="font-size:18px;'
        'line-height:28px">Bullet item text that wraps onto another line</div>'
        '</td></tr></table>',
        width: 360,
      ),
    );
    final bullet = renderFixRichContaining(tester, '•')!;
    final text = renderFixRichContaining(tester, 'Bullet item text')!;
    final bulletRect = tester.getRect(find.byWidget(bullet));
    final textRect = tester.getRect(find.byWidget(text));
    expect(textRect.left - bulletRect.right, greaterThanOrEqualTo(9));
  });

  testWidgets('floated list social icons stay in one row', (tester) async {
    const png = kEncodedPixelPnged357;
    String item(String title) =>
        '<li style="float:left;width:48px;padding-left:0;margin-left:0">'
        '<a title="$title" style="display:inline-block;width:32px">'
        '<img width="32" height="32" src="$png"></a></li>';

    await tester.pumpWidget(
      renderFixHost(
        '<div style="background:#06160e;padding:48px 40px">'
        '<ul style="list-style-type:none;overflow:hidden;padding:0;margin:0">'
        '${item('facebook')}'
        '${item('x')}'
        '${item('tiktok')}'
        '${item('instagram')}'
        '${item('linkedin')}'
        '</ul>'
        '</div>',
        width: 390,
      ),
    );

    final images = tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => find.byWidget(image))
        .toList();
    expect(images, hasLength(5));

    final rects = images.map(tester.getRect).toList();
    for (final rect in rects.skip(1)) {
      expect(rect.top, closeTo(rects.first.top, 0.01));
    }
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].left, greaterThan(rects[i - 1].right));
    }
  });

  testWidgets('image-list li renders its background-image bullet (sized)', (
    tester,
  ) async {
    // An "image list" uses a `background-image` (sized with `background-size`)
    // as the bullet — the star in the FAST FIVE section.
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<ul style="list-style-type:none">'
        '<li style="background-image:url($png);background-size:16px;'
        'background-position:left 6px;padding-left:35px;list-style-type:none">'
        'Android CLI reaches 1.0.</li></ul>',
        width: 400,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final found = renderFixBackgroundLayers(tester).single;
    expect(
      renderFixTiling(found).tile,
      const Size(16, 16),
      reason: 'the 16px star bullet should render',
    );
  });

  testWidgets('list-style none inline-block list items wrap as tag chips', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<ul style="list-style:none;margin:0;padding:0">'
        '<li style="display:inline-block;margin-right:5px;margin-bottom:10px;'
        'border-radius:3px;background-color:#f4f5f6;padding:5px 10px 6px">'
        'browser = Chrome</li>'
        '<li style="display:inline-block;margin-right:5px;margin-bottom:10px;'
        'border-radius:3px;background-color:#f4f5f6;padding:5px 10px 6px">'
        'browser.name = Chrome</li>'
        '<li style="display:inline-block;margin-right:5px;margin-bottom:10px;'
        'border-radius:3px;background-color:#f4f5f6;padding:5px 10px 6px">'
        'environment = production</li>'
        '</ul>',
        width: 600,
      ),
    );

    final first = tester.getRect(find.text('browser = Chrome'));
    final second = tester.getRect(find.text('browser.name = Chrome'));

    expect((first.top - second.top).abs(), lessThan(2));
    expect(second.left, greaterThan(first.right));
    expect(find.text('\u2022'), findsNothing);
  });

  testWidgets('list keeps non-<li> children (nested list, stray block)', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<ul><li>one</li><div>stray</div><ul><li>nested</li></ul></ul>',
        width: 400,
      ),
    );
    expect(renderFixRichContaining(tester, 'one'), isNotNull);
    expect(renderFixRichContaining(tester, 'stray'), isNotNull);
    expect(renderFixRichContaining(tester, 'nested'), isNotNull);
  });

  testWidgets('ol with list-style:none renders no numbers', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<ol style="list-style:none"><li>alpha</li><li>beta</li></ol>',
        width: 400,
      ),
    );
    expect(renderFixRichContaining(tester, 'alpha'), isNotNull);
    expect(renderFixRichContaining(tester, '1.'), isNull);
    expect(renderFixRichContaining(tester, '2.'), isNull);
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// The intrinsic sizing keywords of `width`, `min-width` and `max-width`
// (`fit-content`, `min-content`, `max-content`, `stretch` and the
// `-webkit-` forms Chrome accepts) size boxes as Chrome does. The Chrome
// values in the comments were measured with the Ahem font at 14px, whose
// glyphs are 1em wide like the test font's; the measured box has the
// background #0000ff.

const _blue = Color(0xff0000ff);

Future<void> _pump(
  WidgetTester tester,
  String html, {
  double width = 400,
}) async {
  debugCheckIntrinsicSizes = true;
  try {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(html: html),
          ),
        ),
      ),
    );
  } finally {
    debugCheckIntrinsicSizes = false;
  }
  expect(tester.takeException(), isNull);
}

/// The global rectangle of the box drawn with the background #0000ff.
Rect _blueBox(WidgetTester tester) => tester.getRect(
  find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).color == _blue,
  ),
);

void _expectRect(Rect actual, Rect chrome) {
  expect(actual.left, closeTo(chrome.left, 0.5), reason: '$actual');
  expect(actual.top, closeTo(chrome.top, 0.5), reason: '$actual');
  expect(actual.width, closeTo(chrome.width, 0.5), reason: '$actual');
  expect(actual.height, closeTo(chrome.height, 0.5), reason: '$actual');
}

void main() {
  group('width: fit-content', () {
    testWidgets('a button block with margin:0 auto shrink-wraps and is '
        'centred', (tester) async {
      // Chrome: 180 x 34 at x=110 ("Click here", 140px, and 20px padding
      // on each side, centred in 400px). It took the whole 400px.
      await _pump(
        tester,
        '<div style="width:400px"><a href="https://example.com/b" '
        'style="display:block;width:fit-content;margin:0 auto;padding:10px '
        '20px;background:#0000ff;color:#ffffff">Click here</a></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(110, 0, 180, 34));
    });

    testWidgets('is kept to the containing block', (tester) async {
      // Chrome: 200 x 42 in a 200px div (the text wraps on three lines).
      await _pump(
        tester,
        '<div style="width:200px"><div style="width:fit-content;'
        'background:#0000ff">aaa bbb ccc ddd eee fff ggg</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 200, 42));
    });

    testWidgets('the -webkit- form, and as max-width', (tester) async {
      // Chrome: 98px ("aaa bbb"); with max-width and margin:0 auto it is
      // centred at x=151.
      await _pump(
        tester,
        '<div style="width:400px"><div style="width:-webkit-fit-content;'
        'background:#0000ff">aaa bbb</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 98, 14));
      await _pump(
        tester,
        '<div style="width:400px"><div style="max-width:fit-content;'
        'margin:0 auto;background:#0000ff">aaa bbb</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(151, 0, 98, 14));
    });

    testWidgets('a table with margin:0 auto is centred', (tester) async {
      // Chrome: 98px at x=151.
      await _pump(
        tester,
        '<table style="width:fit-content;margin:0 auto;background:#0000ff" '
        'cellspacing="0" cellpadding="0"><tr><td>aaa bbb</td></tr></table>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(151, 0, 98, 14));
    });
  });

  group('width: min-content and max-content', () {
    testWidgets('a min-content block is as wide as its longest word', (
      tester,
    ) async {
      // Chrome: 70 x 42 ("bbbbb").
      await _pump(
        tester,
        '<div style="width:400px"><div style="width:min-content;'
        'background:#0000ff">aaa bbbbb cc</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 70, 42));
    });

    testWidgets('a max-content block overflows its containing block', (
      tester,
    ) async {
      // Chrome: 322 x 14 in a 200px div.
      await _pump(
        tester,
        '<div style="width:200px"><div style="width:max-content;'
        'background:#0000ff">aaa bbb ccc ddd eee fff</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 322, 14));
    });

    testWidgets('a max-content inline-block takes a line of its own', (
      tester,
    ) async {
      // Chrome: 266 x 14 at (0, 14), overflowing the 200px div; "x" and
      // "y" on the lines before and after it.
      await _pump(
        tester,
        '<div style="width:200px">x <span style="display:inline-block;'
        'width:max-content;background:#0000ff">aaa bbb ccc ddd eee</span> y'
        '</div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 14, 266, 14));
      expect(tester.getSize(find.byType(HtmlEmailView)).height, 42);
    });

    testWidgets('min-width: min-content and max-width: max-content', (
      tester,
    ) async {
      // Chrome: 140px (the 10-letter word) in a 100px div; 98px ("aaa
      // bbb") in a 400px one.
      await _pump(
        tester,
        '<div style="width:100px"><div style="min-width:min-content;'
        'background:#0000ff">aaaaaaaaaa b</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 140, 28));
      await _pump(
        tester,
        '<div style="width:400px"><div style="max-width:max-content;'
        'background:#0000ff">aaa bbb</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 98, 14));
    });

    testWidgets('a max-content table overflows its containing block', (
      tester,
    ) async {
      // Chrome: 322px in a 200px div.
      await _pump(
        tester,
        '<div style="width:200px"><table style="width:max-content;'
        'background:#0000ff" cellspacing="0" cellpadding="0"><tr><td>aaa '
        'bbb ccc ddd eee fff</td></tr></table></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 322, 14));
    });
  });

  group('a table cell', () {
    testWidgets('with width:min-content is sized like an auto cell', (
      tester,
    ) async {
      // Chrome treats the keyword on a cell as auto: in a 400px table the
      // cell takes 369.2px (the columns share the width by their
      // max-content widths, 168 and 14), also over a 60px fallback; in an
      // auto table it is its max-content width, 168px.
      for (final width in [
        'width:min-content',
        'width:60px;width:min-content',
      ]) {
        await _pump(
          tester,
          '<table style="width:400px" cellspacing="0" cellpadding="0"><tr>'
          '<td style="$width;background:#0000ff">aaa bbbbb cc</td><td>x</td>'
          '</tr></table>',
        );
        _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 369.2, 14));
      }
      await _pump(
        tester,
        '<table cellspacing="0" cellpadding="0"><tr><td style="width:'
        'min-content;background:#0000ff">aaa bbbbb cc</td><td>xx yy</td></tr>'
        '</table>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 168, 14));
    });

    testWidgets('with height:min-content is as tall as its content', (
      tester,
    ) async {
      // Chrome: the keyword overrides the height attribute: 14px, not 50.
      await _pump(
        tester,
        '<table cellspacing="0" cellpadding="0"><tr><td height="50" '
        'style="height:min-content;background:#0000ff">aaa</td></tr></table>',
      );
      expect(_blueBox(tester).height, closeTo(14, 0.5));
    });
  });

  group('width: -webkit-fill-available and stretch', () {
    testWidgets('after a px fallback fill a 375px view', (tester) async {
      // Chrome: 375px, not 600px; with 10px side margins 355px at x=10.
      await _pump(
        tester,
        '<div style="width:600px;width:-webkit-fill-available;'
        'background:#0000ff">x</div>',
        width: 375,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 375, 14));
      await _pump(
        tester,
        '<div style="width:600px;width:-webkit-fill-available;margin:0 10px;'
        'background:#0000ff">x</div>',
        width: 375,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(10, 0, 355, 14));
    });

    testWidgets('an inline-block and a float fill the line', (tester) async {
      // Chrome: 375px for the inline-block (both spellings); 360px for the
      // float with a 15px right margin.
      for (final value in ['-webkit-fill-available', 'stretch']) {
        await _pump(
          tester,
          '<span style="display:inline-block;width:$value;'
          'background:#0000ff">x</span>',
          width: 375,
        );
        _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 375, 14));
      }
      await _pump(
        tester,
        '<div style="float:left;width:-webkit-fill-available;'
        'margin-right:15px;background:#0000ff">x</div>',
        width: 375,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 360, 14));
    });
  });

  testWidgets('height: fit-content after a px fallback is the auto height', (
    tester,
  ) async {
    // Chrome: 14px (the content), not 100px.
    await _pump(
      tester,
      '<div style="height:100px;height:fit-content;background:#0000ff">aaa '
      'bbb</div>',
    );
    _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 400, 14));
  });

  group('a keyword with a length on another width', () {
    // 'Hello world' is 154px, 'Hello' 70px.
    for (final (name, html, chrome) in [
      (
        'width:300px; max-width:max-content',
        '<div style="width:300px;max-width:max-content;background:#0000ff">'
            'Hello world</div>',
        const Rect.fromLTWH(0, 0, 154, 14),
      ),
      (
        'width:300px; max-width:fit-content',
        '<div style="width:300px;max-width:fit-content;background:#0000ff">'
            'Hello world</div>',
        const Rect.fromLTWH(0, 0, 154, 14),
      ),
      (
        'width:50px; min-width:max-content (one line)',
        '<div style="width:50px;min-width:max-content;background:#0000ff">'
            'Hello world</div>',
        const Rect.fromLTWH(0, 0, 154, 14),
      ),
      (
        'max-width:50%; width:max-content (two lines)',
        '<div style="max-width:50%;width:max-content;background:#0000ff">'
            'Hello world Hello world</div>',
        const Rect.fromLTWH(0, 0, 200, 28),
      ),
      (
        'an inline-block with width:40px; min-width:max-content',
        '<span style="display:inline-block;width:40px;min-width:max-content;'
            'background:#0000ff">Hello world</span>',
        const Rect.fromLTWH(0, 0, 154, 14),
      ),
      (
        'a float with width:40px; min-width:max-content',
        '<div style="float:left;width:40px;min-width:max-content;'
            'background:#0000ff">Hello world</div>',
        const Rect.fromLTWH(0, 0, 154, 14),
      ),
      (
        'width:100%; max-width:min-content',
        '<div style="width:100%;max-width:min-content;background:#0000ff">'
            'Hello world</div>',
        const Rect.fromLTWH(0, 0, 70, 28),
      ),
    ]) {
      testWidgets(name, (tester) async {
        await _pump(tester, html);
        _expectRect(_blueBox(tester), chrome);
      });
    }

    testWidgets('width:max-content; max-width:100% wraps in its column', (
      tester,
    ) async {
      // Chrome and b87e732: 200px wide, 'EEEE' on the second line at 70.
      await _pump(
        tester,
        '<div style="width:max-content;max-width:100%;background:#0000ff">'
        'AAAA BBBB CCCC DDDD EEEE</div>',
        width: 200,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 200, 28));
    });

    testWidgets('a max-content flex item still shrinks', (tester) async {
      // Chrome and b87e732: the item's max-content width is its flex basis;
      // it shrinks to the 200px line and wraps.
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:max-content;'
        'background:#0000ff">AAAA BBBB CCCC DDDD EEEE</div></div>',
        width: 200,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 200, 28));
    });

    testWidgets('a max-content item of a column is not stretched', (
      tester,
    ) async {
      // Chrome and eb510a4: 154 x 14 ("Hello world", 11 glyphs); the
      // keyword is a definite cross size, so the item does not stretch.
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column"><div style="'
        'width:max-content;background:#0000ff">Hello world</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 154, 14));
    });

    testWidgets('min-width: max-content keeps a flex item from shrinking', (
      tester,
    ) async {
      // Chrome and eb510a4: 336 x 14, overflowing the 200px container.
      await _pump(
        tester,
        '<div style="display:flex"><div style="min-width:max-content;'
        'background:#0000ff">AAAA BBBB CCCC DDDD EEEE</div></div>',
        width: 200,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 336, 14));
    });

    testWidgets('a min-content flex item has that flex basis', (tester) async {
      // Chrome and eb510a4: 56 x 70, one word on each line.
      await _pump(
        tester,
        '<div style="display:flex"><div style="width:min-content;'
        'background:#0000ff">AAAA BBBB CCCC DDDD EEEE</div></div>',
        width: 200,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 56, 70));
    });

    testWidgets('fit-content and stretch items of a column', (tester) async {
      // Chrome: a fit-content item of a column is its content's width, a
      // stretch item of a centred column fills the line.
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column"><div style="'
        'width:fit-content;background:#0000ff">Hello world</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 154, 14));
      await _pump(
        tester,
        '<div style="display:flex;flex-direction:column;align-items:center">'
        '<div style="width:-webkit-fill-available;background:#0000ff">'
        'Hello world</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 400, 14));
    });
  });

  group('stretch on tables, images and heights', () {
    testWidgets('a table after a width fallback fills its containing block', (
      tester,
    ) async {
      // Chrome and b87e732: 375px wide.
      for (final table in [
        '<table style="width:100%;width:-webkit-fill-available;'
            'background:#0000ff" cellspacing=0 cellpadding=0>',
        '<table width=600 style="width:-webkit-fill-available;'
            'background:#0000ff" cellspacing=0 cellpadding=0>',
        '<table align=center style="width:100%;'
            'width:-webkit-fill-available;max-width:600px;background:#0000ff" '
            'cellspacing=0 cellpadding=0>',
      ]) {
        await _pump(tester, '$table<tr><td>abc</td></tr></table>', width: 375);
        _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 375, 14));
      }
      // Less its margins.
      await _pump(
        tester,
        '<table style="width:-webkit-fill-available;margin:0 10px;'
        'background:#0000ff" cellspacing=0 cellpadding=0><tr><td>abc</td>'
        '</tr></table>',
        width: 375,
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(10, 0, 355, 14));
    });

    testWidgets('an image after a width fallback fills its line', (
      tester,
    ) async {
      // b87e732 (the fallback) and Chrome: 300px wide. The height keeps
      // the ratio of the declared size, as this renderer sizes a
      // `width:100%` image (Chrome keeps the 20px height attribute).
      const png =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJ'
          'AAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
      for (final style in [
        'width:100%;width:-webkit-fill-available',
        'width:stretch',
      ]) {
        await _pump(
          tester,
          '<img width=100 height=20 src="$png" style="$style">',
          width: 300,
        );
        await tester.pump();
        expect(
          tester.allRenderObjects.whereType<RenderImage>().first.size,
          const Size(300, 60),
        );
      }
    });

    testWidgets('height: stretch fills a definite height', (tester) async {
      // Chrome: the inner box is 100px tall.
      await _pump(
        tester,
        '<div style="height:100px"><div style="height:-webkit-fill-available;'
        'background:#0000ff">x</div></div>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 400, 100));
    });

    testWidgets('height: stretch fills a table cell', (tester) async {
      // Chrome: the box fills the cell's 100px, less its margins.
      await _pump(
        tester,
        '<table cellpadding=0 cellspacing=0><tr><td style="height:100px">'
        '<div style="height:-webkit-fill-available;background:#0000ff">x'
        '</div></td></tr></table>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 14, 100));
      await _pump(
        tester,
        '<table cellpadding=0 cellspacing=0><tr><td style="height:100px;'
        'vertical-align:top"><div style="height:stretch;margin:10px;'
        'padding:5px;background:#0000ff">x</div></td></tr></table>',
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(10, 10, 24, 80));
    });

    testWidgets('height: stretch of a body child is its auto height', (
      tester,
    ) async {
      // Chrome: the body's height is indefinite, so the keyword is `auto`,
      // also in a view that is offered a bounded height.
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: 400,
                maxWidth: 400,
                maxHeight: 300,
              ),
              child: const HtmlEmailView(
                html: '<div style="height:stretch;background:#0000ff">x</div>',
              ),
            ),
          ),
        ),
      );
      _expectRect(_blueBox(tester), const Rect.fromLTWH(0, 0, 400, 14));
    });
  });
}

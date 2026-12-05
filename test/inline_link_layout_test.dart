import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

// Geometry of links laid out like the inline, inline-block and floated
// elements they are, measured against Chrome with a 14px Ahem-like font
// (the test font: ascent 10.5px, descent 3.5px at 14px).

final _taps = <String>[];

Future<void> _pump(WidgetTester tester, String html, {double width = 400}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(
                links: HtmlLinkCallbacks(onTap: (link) => _taps.add(link.url)),
              ),
            ),
          ),
        ),
      ),
    );

/// The global box of the first glyphs of [text].
Rect _glyphs(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + text.length),
    );
    if (boxes.isEmpty) continue;
    final box = boxes.first;
    final origin = paragraph.localToGlobal(Offset(box.left, box.top));
    return Rect.fromLTWH(
      origin.dx,
      origin.dy,
      box.right - box.left,
      box.bottom - box.top,
    );
  }
  throw StateError('no $text');
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView)).height;

void main() {
  setUp(_taps.clear);

  group('inline-block links sit on the baseline', () {
    testWidgets('a top-padded button lowers the line text to its baseline', (
      tester,
    ) async {
      // Chrome: "x" at y=20, on the baseline of the button's text.
      await _pump(
        tester,
        '<p style="margin:0">x<a href="https://example.com/go" '
        'style="display:inline-block;padding:20px 5px 0">Go</a></p>',
      );
      expect(_glyphs(tester, 'x').top, closeTo(20, 0.6));
      expect(_glyphs(tester, 'Go').top, closeTo(20, 0.6));
    });

    testWidgets('a small button in large text is not centred', (tester) async {
      // Chrome: the 14px button's baseline on the 28px line's baseline
      // (21px): its box starts at 21 - 4 - 10.5 = 6.5 and the line is
      // 28.5px tall.
      await _pump(
        tester,
        '<p style="margin:0;font-size:28px">x<a href="https://example.com" '
        'style="display:inline-block;padding:4px 8px;font-size:14px">Go</a>'
        '</p><p style="margin:0">after</p>',
      );
      final x = _glyphs(tester, 'x');
      final go = _glyphs(tester, 'Go');
      expect(go.top - 4 - x.top, closeTo(6.5, 0.6));
      expect(_glyphs(tester, 'after').top - x.top, closeTo(28.5, 0.6));
    });
  });

  group('inline links with padding, borders or a background', () {
    testWidgets('wrap inside the paragraph like a span', (tester) async {
      // Chrome: three 14px lines, the link's text wrapping inside them.
      await _pump(
        tester,
        '<p style="width:200px;margin:0">Run <a href="https://example.com" '
        'style="background:#eee;padding:2px 4px">some long link text wraps'
        '</a> after</p><p style="margin:0">end</p>',
      );
      expect(_glyphs(tester, 'some').top, closeTo(0, 0.01));
      expect(_glyphs(tester, 'some').left, closeTo(60, 0.01));
      expect(_glyphs(tester, 'wraps').top, closeTo(28, 0.01));
      expect(_glyphs(tester, 'after').top, closeTo(28, 0.01));
      expect(_glyphs(tester, 'end').top, closeTo(42, 0.01));
    });

    testWidgets('keep their link on every line', (tester) async {
      await _pump(
        tester,
        '<p style="width:200px;margin:0">Run <a href="https://example.com/w" '
        'style="background:#eee;padding:2px 4px">some long link text wraps'
        '</a> after</p>',
      );
      await tester.tapAt(_glyphs(tester, 'wraps').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_taps, ['https://example.com/w']);
    });

    testWidgets('are tapped anywhere in their padding', (tester) async {
      // Chrome (and 2681559): the anchor is hit in its padding left of,
      // above (outside the paragraph, in its top margin) and right of the
      // glyphs; the text before and after is not the link.
      Future<List<String>> tap(Offset position) async {
        _taps.clear();
        await tester.tapAt(position);
        await tester.pump(const Duration(milliseconds: 500));
        return List.of(_taps);
      }

      await _pump(
        tester,
        '<p style="margin:30px 0 0">Run <a href="https://example.com/a" '
        'style="padding:10px 20px;background:#eee">link</a> after</p>',
      );
      final link = _glyphs(tester, 'link');
      expect(link.top, closeTo(30, 0.01));
      for (final point in [
        link.centerLeft - const Offset(10, 0),
        link.topCenter - const Offset(0, 5),
        link.centerRight + const Offset(10, 0),
        link.center,
      ]) {
        expect(await tap(point), ['https://example.com/a'], reason: '$point');
      }
      expect(await tap(_glyphs(tester, 'Run').center), isEmpty);
      expect(await tap(_glyphs(tester, 'after').center), isEmpty);

      // The padding of a span around a link is the span's, not the link's.
      await _pump(
        tester,
        '<p style="margin:30px 0 0">Run <span style="padding:10px 20px;'
        'background:#eee"><a href="https://example.com/a">link</a></span> '
        'after</p>',
      );
      final inner = _glyphs(tester, 'link');
      expect(await tap(inner.centerLeft - const Offset(10, 0)), isEmpty);
      expect(await tap(inner.center), ['https://example.com/a']);
      // A padded span inside a link is part of the link.
      await _pump(
        tester,
        '<p style="margin:30px 0 0">Run <a href="https://example.com/a">x '
        '<span style="padding:10px 20px;background:#eee">link</span></a> '
        'after</p>',
      );
      final span = _glyphs(tester, 'link');
      expect(await tap(span.topCenter - const Offset(0, 5)), [
        'https://example.com/a',
      ]);
    });

    testWidgets('block boxes of a link are tapped in their padding', (
      tester,
    ) async {
      // Chrome: the padding of a block link, and of a block inside a
      // display:contents link (in a flex container too), is the link.
      for (final html in [
        '<a href="https://example.com/a" style="display:block;padding:10px">'
            'Cd</a>',
        '<div><a href="https://example.com/a" style="display:contents"><div '
            'style="padding:10px">Cd</div></a></div>',
        '<div style="display:flex"><a href="https://example.com/a" '
            'style="display:contents"><div>Ab</div><div style="padding:10px">'
            'Cd</div></a></div>',
      ]) {
        await _pump(tester, html);
        _taps.clear();
        await tester.tapAt(
          _glyphs(tester, 'Cd').centerLeft - const Offset(5, 0),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(_taps, ['https://example.com/a'], reason: html);
      }
    });

    testWidgets('margin-right adds a horizontal gap', (tester) async {
      await _pump(
        tester,
        '<p style="margin:0"><a href="https://example.com/a" '
        'style="margin-right:12px">one</a><a href="https://example.com/b">'
        'two</a></p>',
      );
      expect(
        _glyphs(tester, 'two').left - _glyphs(tester, 'one').right,
        closeTo(12, 0.01),
      );
    });
  });

  group('an inline link holding a block is split around it', () {
    testWidgets('the text before and after joins the surrounding lines', (
      tester,
    ) async {
      // Chrome: three lines [Before lead], [block], [trail after].
      await _pump(
        tester,
        '<div>Before <a href="https://example.com/s">lead <div>block</div> '
        'trail</a> after</div>',
      );
      expect(_glyphs(tester, 'lead').top, closeTo(0, 0.01));
      expect(_glyphs(tester, 'block').top, closeTo(14, 0.01));
      expect(_glyphs(tester, 'trail').top, closeTo(28, 0.01));
      expect(_glyphs(tester, 'after').top, closeTo(28, 0.01));
      expect(_height(tester), closeTo(42, 0.01));
    });

    testWidgets('its block stays part of the link', (tester) async {
      await _pump(
        tester,
        '<div>Before <a href="https://example.com/s">lead <div>block</div> '
        'trail</a> after</div>',
      );
      await tester.tapAt(_glyphs(tester, 'block').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_taps, ['https://example.com/s']);
    });

    testWidgets('a faded span is split the same way and fades its block', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div>Before <span style="opacity:.5">lead <div>block</div> '
        'trail</span> after</div>',
      );
      expect(_glyphs(tester, 'lead').top, closeTo(0, 0.01));
      expect(_glyphs(tester, 'trail').top, closeTo(28, 0.01));
      expect(_glyphs(tester, 'after').top, closeTo(28, 0.01));
      final block = find.byWidgetPredicate(
        (widget) =>
            widget is RichText &&
            widget.text.toPlainText(includeSemanticsLabels: false) == 'block',
      );
      final opacity = find.ancestor(of: block, matching: find.byType(Opacity));
      expect(
        tester.widgetList<Opacity>(opacity).map((o) => o.opacity),
        contains(0.5),
      );
    });
  });

  group('floated links', () {
    testWidgets('float beside the text', (tester) async {
      // Chrome: Alpha at the right edge (320 + 80 - 70 = 330 with 14px
      // glyphs), the text from the left.
      await _pump(
        tester,
        '<a href="https://example.com/f" style="float:right">Alpha</a>'
        'Bravo Charlie Delta',
      );
      expect(_glyphs(tester, 'Alpha').left, closeTo(330, 0.01));
      expect(_glyphs(tester, 'Alpha').top, closeTo(0, 0.01));
      expect(_glyphs(tester, 'Bravo').topLeft, const Offset(0, 0));
      await tester.tapAt(_glyphs(tester, 'Alpha').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_taps, ['https://example.com/f']);
    });

    testWidgets('a floated button beside a paragraph', (tester) async {
      // Chrome: the button at the right, the paragraph from the top left.
      await _pump(
        tester,
        '<a href="https://example.com/b" style="float:right;padding:5px 10px;'
        'background:#000;color:#fff">Alpha</a><p style="margin:0">Bravo '
        'Charlie Delta Echo</p>',
      );
      expect(_glyphs(tester, 'Alpha').left, closeTo(400 - 10 - 70, 0.01));
      expect(_glyphs(tester, 'Alpha').top, closeTo(5, 0.01));
      expect(_glyphs(tester, 'Bravo').topLeft, const Offset(0, 0));
      // The 310px beside the 90px button hold "Bravo Charlie Delta".
      expect(_glyphs(tester, 'Echo').topLeft, const Offset(0, 14));
      expect(_height(tester), closeTo(28, 0.01));
    });
  });
}

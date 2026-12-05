import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/widget/html_ink_overflow.dart';
import 'package:flutter_test/flutter_test.dart';

// The ink of inline link boxes at the view's top and bottom edges: Chrome
// draws a padded link on the last line past the end of the page content
// (into the body's margin) and follows the link there. The view keeps its
// layout size, draws that ink and, where the host offers the space, taps
// on it reach the link. Measured with the 14px test font at 400px.

const _html =
    '<p style="margin:30px 0 0">Run <a href="https://example.com/run" '
    'style="padding:10px 20px;background:#eee">link</a> after</p>';

final _taps = <HtmlLinkInfo>[];

HtmlRenderConfig _config({HtmlZoomConfig? zoom}) => HtmlRenderConfig(
  enableTextSelection: false,
  zoom: zoom,
  links: HtmlLinkCallbacks(onTap: _taps.add),
);

/// The view in a host that leaves [bottomSpace] below it.
Future<void> _pump(
  WidgetTester tester, {
  String html = _html,
  double? bottomSpace = 16,
  HtmlRenderConfig? config,
}) {
  Widget view = HtmlEmailView(html: html, config: config ?? _config());
  if (bottomSpace != null) {
    view = Padding(
      padding: EdgeInsets.only(bottom: bottomSpace),
      child: view,
    );
  }
  return tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 400, child: view),
      ),
    ),
  );
}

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
    return MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      boxes.first.toRect(),
    );
  }
  throw StateError('no $text');
}

Future<String?> _tapAt(WidgetTester tester, Offset position) async {
  _taps.clear();
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 500));
  return _taps.isEmpty ? null : _taps.single.url;
}

void main() {
  setUp(_taps.clear);

  testWidgets('the view keeps its layout height', (tester) async {
    await _pump(tester);
    // Chrome: the 30px margin and one 14px line; the link's 10px bottom
    // padding is ink overflow, not layout.
    expect(tester.getSize(find.byType(HtmlEmailView)).height, 44);
    expect(_glyphs(tester, 'link').bottom, 44);
  });

  testWidgets('a tap in the strip below the view reaches the link', (
    tester,
  ) async {
    await _pump(tester);
    final link = _glyphs(tester, 'link');
    final run = _glyphs(tester, 'Run');
    // Chrome follows the link 5px below its glyphs (in its padding); below
    // 'Run' there is only the body margin.
    expect(
      await _tapAt(tester, Offset(link.center.dx, link.bottom + 5)),
      'https://example.com/run',
    );
    expect(await _tapAt(tester, Offset(run.center.dx, run.bottom + 5)), isNull);
    // Inside the view the link's padding works as before.
    expect(
      await _tapAt(tester, Offset(link.left - 10, link.center.dy)),
      'https://example.com/run',
    );
    // Below the ink nothing is hit.
    expect(
      await _tapAt(tester, Offset(link.center.dx, link.bottom + 12)),
      isNull,
    );
  });

  testWidgets('the clip extends 10px below the view, not sideways', (
    tester,
  ) async {
    await _pump(tester);
    final clip = tester.renderObject<RenderHtmlInkOverflowClip>(
      find.byType(HtmlInkOverflowClip),
    );
    expect(clip.size.height, 44);
    expect(clip.clipRect, const Rect.fromLTRB(0, 0, 400, 54));

    // fitToWidth uses the same clip.
    await _pump(
      tester,
      config: _config().copyWith(overflow: HtmlOverflowStrategy.fitToWidth),
    );
    expect(
      tester
          .renderObject<RenderHtmlInkOverflowClip>(
            find.byType(HtmlInkOverflowClip),
          )
          .clipRect,
      const Rect.fromLTRB(0, 0, 400, 54),
    );
  });

  testWidgets('a tightly sized host never offers the strip', (tester) async {
    // Documented limitation: Flutter routes a pointer only through boxes
    // whose bounds contain it. With no space below the view (a SizedBox,
    // a list item), the strip is drawn but taps there reach nothing; hosts
    // give the view bottom space (Chrome's 8px body margin) instead.
    await _pump(tester, bottomSpace: null);
    final link = _glyphs(tester, 'link');
    expect(
      await _tapAt(tester, Offset(link.center.dx, link.bottom + 5)),
      isNull,
    );
    expect(
      tester
          .renderObject<RenderHtmlInkOverflowClip>(
            find.byType(HtmlInkOverflowClip),
          )
          .clipRect
          .bottom,
      54,
    );
  });

  testWidgets('an overflow:hidden ancestor clips the strip', (tester) async {
    await _pump(tester, html: '<div style="overflow:hidden">$_html</div>');
    final link = _glyphs(tester, 'link');
    expect(
      await _tapAt(tester, Offset(link.center.dx, link.bottom + 5)),
      isNull,
    );
    expect(
      tester
          .renderObject<RenderHtmlInkOverflowClip>(
            find.byType(HtmlInkOverflowClip),
          )
          .clipRect,
      const Rect.fromLTRB(0, 0, 400, 44),
    );
  });

  testWidgets('with zoom nothing is extended', (tester) async {
    await _pump(tester, config: _config(zoom: const HtmlZoomConfig()));
    expect(find.byType(HtmlInkOverflowScope), findsNothing);
    final link = _glyphs(tester, 'link');
    expect(
      await _tapAt(tester, Offset(link.center.dx, link.bottom + 5)),
      isNull,
    );
  });
}

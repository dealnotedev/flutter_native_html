import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/zoom_input.dart';

void main() {
  testWidgets('a padded inline-block link keeps its click cursor', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView(
          html:
              '<a style="display:inline-block;padding:8px" '
              'href="https://example.test/route">Open route</a>',
          config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {})),
        ),
      ),
    );
    expect(
      await mouseCursorAt(tester, tester.getCenter(find.text('Open route'))),
      SystemMouseCursors.click,
    );
  });

  testWidgets('selectable glyphs have a text cursor and links keep the hand', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: HtmlEmailView(
            html:
                '<p>Hello world</p><p><a href="https://example.test/">Link</a></p>',
            config: HtmlRenderConfig(onLinkTap: (_, _) {}),
          ),
        ),
      ),
    );
    final first =
        tester.getTopLeft(find.text('Hello world')) + const Offset(8, 8);
    final link = tester.getTopLeft(find.text('Link')) + const Offset(8, 8);
    expect(await mouseCursorAt(tester, first), SystemMouseCursors.text);
    expect(await mouseCursorAt(tester, link), SystemMouseCursors.click);
    expect(
      await mouseCursorAt(tester, const Offset(300, 150)),
      SystemMouseCursors.basic,
    );
  });

  testWidgets('a mouse drag selects zoomed text without panning', (
    tester,
  ) async {
    final email = HtmlEmailController();
    addTearDown(email.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: HtmlEmailView(
            html: '<p>Hello world with words to select</p>',
            controller: email,
            config: const HtmlRenderConfig(zoom: HtmlZoomConfig()),
          ),
        ),
      ),
    );
    await email.zoom.zoomTo(2);
    await tester.pumpAndSettle();
    final start = tester.getTopLeft(
      find.text('Hello world with words to select'),
    );
    final gesture = await tester.startGesture(
      start + const Offset(10, 15),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(120, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(email.selectedText, isNotEmpty);
    expect(email.zoom.offsetX, 0);
  });

  testWidgets('selection outside the viewport scrolls until release', (
    tester,
  ) async {
    final email = HtmlEmailController();
    final scroll = ScrollController();
    addTearDown(email.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 350,
              child: SingleChildScrollView(
                controller: scroll,
                child: HtmlEmailView(html: zoomMessage, controller: email),
              ),
            ),
          ),
        ),
      ),
    );
    final line = find.text('First line with enough words to select');
    final start = tester.getTopLeft(line) + const Offset(8, 8);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 20));
    await tester.pump();
    await gesture.moveTo(const Offset(140, 475));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.offset, greaterThan(30));
    await gesture.up();
    final atRelease = scroll.offset;
    await tester.pumpAndSettle();
    expect(email.selectedText, contains('Paragraph 20'));
    expect(scroll.offset, lessThanOrEqualTo(atRelease + 20));
  });
}

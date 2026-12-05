import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final forward in [true, false]) {
    testWidgets('entry Tab finds an unbuilt ${forward ? 'first' : 'last'} link', (
      tester,
    ) async {
      final activated = <String>[];
      final header = FocusNode();
      final footer = FocusNode();
      addTearDown(header.dispose);
      addTearDown(footer.dispose);
      final paragraphs = List.generate(60, (i) => '<p>Paragraph $i</p>').join();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextButton(
                  focusNode: header,
                  onPressed: () {},
                  child: const Text('Before message'),
                ),
                SizedBox(
                  height: 200,
                  child: CustomScrollView(
                    scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(
                      0,
                    ),
                    slivers: [
                      SliverHtmlEmail(
                        html:
                            '$paragraphs'
                            '<p><a href="https://example.test/first">First</a></p>'
                            '$paragraphs'
                            '<p><a href="https://example.test/last">Last</a></p>'
                            '$paragraphs',
                        config: HtmlRenderConfig(
                          links: HtmlLinkCallbacks(
                            onTap: (link) => activated.add(link.uri!.path),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  focusNode: footer,
                  onPressed: () {},
                  child: const Text('After message'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('First', findRichText: true), findsNothing);
      expect(find.text('Last', findRichText: true), findsNothing);
      (forward ? header : footer).requestFocus();
      await tester.pumpAndSettle();
      if (!forward) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (!forward) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(activated, [forward ? '/first' : '/last']);
    });
  }

  testWidgets('Tab reaches a link in an unbuilt chunk', (tester) async {
    final activated = <String>[];
    final paragraphs = List.generate(60, (i) => '<p>Paragraph $i</p>').join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 200,
            child: CustomScrollView(
              scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
              slivers: [
                SliverHtmlEmail(
                  html:
                      '<p><a href="https://example.test/first">First</a></p>'
                      '$paragraphs'
                      '<p><a href="https://example.test/last">Last</a></p>',
                  config: HtmlRenderConfig(
                    autoLinkify: false,
                    links: HtmlLinkCallbacks(
                      onTap: (link) => activated.add(link.uri!.path),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Last', findRichText: true), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(activated, ['/first', '/last']);
  });
}

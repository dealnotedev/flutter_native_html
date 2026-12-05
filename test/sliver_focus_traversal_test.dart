import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Tab reaches a link in an unbuilt chunk', (tester) async {
    final activated = <String>[];
    final paragraphs = List.generate(60, (i) => '<p>Paragraph $i</p>').join();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 200,
            child: CustomScrollView(
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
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

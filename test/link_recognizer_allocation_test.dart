import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// The recognizers one build of [html] creates.
Future<int> _recognizerCount(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig? config,
}) async {
  var count = -1;
  final effective =
      config ?? HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: (_) {}));
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          final parsed = HtmlEmailParser().parse(html);
          final rootStyle = HtmlStyle(fontSize: effective.baseFontSize);
          final builder = HtmlTreeBuilder(
            config: effective,
            buildContext: context,
            rootStyle: rootStyle,
            resolver: StyleResolver(
              stylesheet: parsed.stylesheet,
              rootStyle: rootStyle,
              availableWidth: 400,
            ),
          );
          final root = builder.buildRoot(parsed.root);
          count = builder.recognizers.length;
          for (final recognizer in builder.recognizers) {
            recognizer.dispose();
          }
          return root;
        },
      ),
    ),
  );
  return count;
}

void main() {
  testWidgets('a text link gets one recognizer for all its pieces', (
    tester,
  ) async {
    expect(
      await _recognizerCount(
        tester,
        '<p><a href="https://example.com">one <b>two</b> three</a></p>',
      ),
      1,
    );
  });

  testWidgets('links without text spans allocate no recognizer', (
    tester,
  ) async {
    // An image-only link reports gestures through its link box; a block
    // link and an inline-block button use link boxes too; an empty link has
    // nothing to tap.
    expect(
      await _recognizerCount(
        tester,
        '<p><a href="https://example.com/i"><img src="https://example.com/i.png" '
        'width="20" height="20"></a></p>'
        '<a href="https://example.com/b" style="display:block">Block</a>'
        '<p><a href="https://example.com/c" style="display:inline-block;'
        'padding:4px;background:#ccc">Button</a></p>'
        '<p>x <a href="https://example.com/e"> </a> y</p>',
      ),
      0,
    );
  });

  testWidgets('without link handlers nothing is allocated', (tester) async {
    expect(
      await _recognizerCount(
        tester,
        '<p><a href="https://example.com">text</a> and www.example.com</p>',
        config: const HtmlRenderConfig(),
      ),
      0,
    );
  });

  testWidgets('each auto-detected link gets its own recognizer', (
    tester,
  ) async {
    expect(
      await _recognizerCount(
        tester,
        '<p>Write to someone@example.com or visit www.example.com.</p>',
      ),
      2,
    );
  });
}

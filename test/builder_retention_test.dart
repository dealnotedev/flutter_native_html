import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_native_html/src/rendering/link_gestures.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds [html] with a builder that nothing but the returned widget tree
/// can reach, and reports the builder through [onBuilder] as a weak
/// reference only.
Widget _build(
  BuildContext context,
  String html,
  HtmlRenderConfig config,
  void Function(WeakReference<HtmlTreeBuilder>) onBuilder,
  List<Object> recognizers,
) {
  final parsed = HtmlEmailParser().parse(html);
  final rootStyle = HtmlStyle(fontSize: config.baseFontSize, lineHeight: 1.35);
  final builder = HtmlTreeBuilder(
    config: config,
    buildContext: context,
    rootStyle: rootStyle,
    resolver: StyleResolver(
      stylesheet: parsed.stylesheet,
      rootStyle: rootStyle,
      availableWidth: 400,
    ),
  );
  final root = builder.buildRoot(parsed.root);
  recognizers.addAll(builder.recognizers);
  onBuilder(WeakReference(builder));
  return root;
}

/// Allocates until [control] is collected (so a full collection has run),
/// then a little more.
void _collectGarbage(WeakReference<Object> control) {
  var extra = 8;
  for (var i = 0; i < 4096 && extra > 0; i++) {
    // Large typed lists live in old space: allocating them drives the
    // old-generation collections that clear weak references.
    Uint8List(1 << 20)[0] = i;
    if (control.target == null) extra--;
  }
  expect(control.target, isNull, reason: 'no full garbage collection ran');
}

const _document = '''
<p>Inline <a href="https://example.com/a">link <b>with bold</b></a> and
  an address someone@example.com or www.example.com in text.</p>
<p><a href="https://example.com/b" style="display:block;padding:4px">A block
  link</a></p>
<p><a href="https://example.com/c"
  style="display:inline-block;padding:6px 10px;background:#0a5">Button</a>
  <a href="https://example.com/d" style="margin:0 8px">spaced</a></p>
<div style="white-space:pre-wrap"><a href="https://example.com/e">  pre  wrap  </a></div>
''';

void main() {
  testWidgets('link callbacks do not keep the tree builder alive', (
    tester,
  ) async {
    final config = HtmlRenderConfig(
      links: HtmlLinkCallbacks(onTap: (_) {}, onHover: (_) {}),
    );
    WeakReference<HtmlTreeBuilder>? subject;
    WeakReference<HtmlTreeBuilder>? control;
    final recognizers = <Object>[];
    Widget? retained;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: Builder(
              builder: (context) {
                // A second build whose tree is dropped at once: once it is
                // collected, a full collection has run.
                _build(
                  context,
                  _document,
                  config,
                  (ref) => control ??= ref,
                  [],
                );
                return retained ??= _build(
                  context,
                  _document,
                  config,
                  (ref) => subject ??= ref,
                  recognizers,
                );
              },
            ),
          ),
        ),
      ),
    );
    // The retained tree really holds links: recognizers on its text spans
    // and link boxes around its block and button links.
    expect(recognizers, isNotEmpty);
    expect(find.byType(HtmlLinkBox), findsWidgets);
    final linkSpans = <InlineSpan>[];
    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      paragraph.text.visitChildren((span) {
        if (span is TextSpan && span.recognizer != null) linkSpans.add(span);
        return true;
      });
    }
    expect(linkSpans, isNotEmpty);

    _collectGarbage(control!);
    expect(
      subject!.target,
      isNull,
      reason:
          'a widget, span or link callback of the built tree still '
          'references the HtmlTreeBuilder',
    );
    // The tree is still mounted and its links still work.
    expect(find.byType(HtmlLinkBox), findsWidgets);
    expect(retained, isNotNull);
  });
}

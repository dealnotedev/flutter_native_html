import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_native_html/src/rendering/builder/fragment_registry.dart';
import 'package:flutter_native_html/src/rendering/link_gestures.dart';
import 'package:flutter_native_html/src/widget/controller/image_consent.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_images.dart';

/// Builds [html] with a builder that nothing but the returned widget tree
/// can reach, and reports the builder through [onBuilder] as a weak
/// reference only.
Widget _build(
  BuildContext context,
  String html,
  HtmlRenderConfig config,
  void Function(WeakReference<HtmlTreeBuilder>) onBuilder,
  List<Object> recognizers, {
  List<Object>? fragments,
}) {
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
  if (fragments != null) {
    // The view's fragment registry, kept like the view keeps it.
    final registry = HtmlFragmentRegistry.forRoot(parsed.root);
    builder.session.fragmentTargets = registry;
    if (registry != null) fragments.add(registry);
  }
  final root = builder.buildRoot(parsed.root);
  recognizers.addAll(builder.recognizers);
  onBuilder(WeakReference(builder));
  return root;
}

/// Allocates until [control] is collected (so a collection has run), then
/// until [subject] is collected too or a generous allowance more ran out.
///
/// The control may die in a young-generation scavenge while the subject was
/// promoted; the allowance lets old-generation collections (whose marking
/// runs concurrently and is slower under load) finish before the subject is
/// judged retained.
void _collectGarbage(
  WeakReference<Object> control,
  WeakReference<Object> subject,
) {
  var extra = 256;
  for (var i = 0; i < 4096 && extra > 0; i++) {
    // Large typed lists live in old space: allocating them drives the
    // old-generation collections that clear weak references.
    Uint8List(1 << 20)[0] = i;
    if (control.target == null) {
      if (subject.target == null) break;
      extra--;
    }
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
  setUpAll(FakeImages.init);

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

    _collectGarbage(control!, subject!);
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

  testWidgets('consent slots and fragment targets do not keep the builder '
      'alive', (tester) async {
    const html =
        '<h2 id="top-title">Title</h2><p>Text <span id="s">inline</span> '
        '<a name="n"></a>more</p>'
        '<p><img src="https://example.com/a.png" width="40" height="20" '
        'alt="a"> <a href="https://example.com/x"><img '
        'src="https://example.com/b.png" alt="b"></a></p>'
        '<div style="background:#eee url(https://example.com/bg.png);'
        'padding:10px">over a background</div>'
        '<ul style="list-style-image:url(https://example.com/m.png)">'
        '<li>item</li></ul>';
    const config = HtmlRenderConfig(imageResolver: FakeRemoteResolver());
    final consent = HtmlImageConsent();
    addTearDown(consent.dispose);
    WeakReference<HtmlTreeBuilder>? subject;
    WeakReference<HtmlTreeBuilder>? control;
    final fragments = <Object>[];
    Widget? retained;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: HtmlImageConsentScope(
            consent: consent,
            child: SingleChildScrollView(
              child: Builder(
                builder: (context) {
                  consent.beginBuild(config.imageResolver);
                  _build(context, html, config, (ref) => control ??= ref, []);
                  return retained ??= _build(
                    context,
                    html,
                    config,
                    (ref) => subject ??= ref,
                    [],
                    fragments: fragments,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    // The retained tree really holds consent slots and fragment targets.
    expect(find.byType(HtmlImageConsentSlot), findsWidgets);
    expect(consent.deferred, isNotEmpty);
    expect(fragments, isNotEmpty);

    _collectGarbage(control!, subject!);
    expect(
      subject!.target,
      isNull,
      reason:
          'a consent slot, consent layer or the fragment registry still '
          'references the HtmlTreeBuilder',
    );
    // Consent still switches the retained tree in place.
    consent.grant(
      const FakeRemoteResolver(allowed: true),
      includeTrackers: false,
    );
    await tester.pump();
    expect(find.byType(RawImage), findsWidgets);
    expect(retained, isNotNull);
  });
}

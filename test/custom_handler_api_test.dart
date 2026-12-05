import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

// The extension surface HtmlRenderContext offers custom element handlers.

/// `<x-text>`: its text as a link span made with linkRecognizer.
class _TextLinkHandler extends HtmlElementHandler {
  const _TextLinkHandler();

  @override
  Set<String> get tags => const {'x-text'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final link = HtmlLinkInfo.fromHref(
      'https://example.com/text',
      text: element.text,
    );
    return [
      InlineResult(
        TextSpan(
          text: element.text,
          style: context.style.toTextStyle(),
          recognizer: context.linkRecognizer(link),
        ),
      ),
    ];
  }
}

/// `<x-box>`: a 40px box made a link with linkBox.
class _BoxLinkHandler extends HtmlElementHandler {
  const _BoxLinkHandler();

  static const key = ValueKey('box');

  @override
  Set<String> get tags => const {'x-box'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final link = HtmlLinkInfo.fromHref('https://example.com/box', text: 'Box');
    return [
      context.decorateBlock(
        context.linkBox(
          link,
          const ColoredBox(
            color: Color(0xff00aa55),
            child: SizedBox(key: key, height: 40),
          ),
        ),
      ),
    ];
  }
}

/// `<x-probe>`: records what the context reports, renders its children as a
/// collapsible block.
class _ProbeHandler extends HtmlElementHandler {
  _ProbeHandler(this.onBuild);

  final void Function(dom.Element element, HtmlRenderContext context) onBuild;

  @override
  Set<String> get tags => const {'x-probe'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    onBuild(element, context);
    return [context.flowBlock(context.buildChildren(element))];
  }
}

Future<void> _pump(
  WidgetTester tester,
  String html,
  HtmlRenderConfig config,
) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(html: html, config: config),
          ),
        ),
      ),
    ),
  );
}

/// Allocates until [control] is collected (so a full collection has run),
/// then a little more.
void _collectGarbage(WeakReference<Object> control) {
  // The two builders can end up in different GC generations during layout.
  // Keep applying pressure briefly after the control has been collected.
  var extra = 128;
  for (var i = 0; i < 4096 && extra > 0; i++) {
    Uint8List(1 << 20)[0] = i;
    if (control.target == null) extra--;
  }
  expect(control.target, isNull, reason: 'no full garbage collection ran');
}

void main() {
  group('linkRecognizer', () {
    testWidgets('reports taps on a custom text link', (tester) async {
      final taps = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<p>Read <x-text>the guide</x-text> now</p>',
        HtmlRenderConfig(
          enableTextSelection: false,
          handlers: const [_TextLinkHandler()],
          links: HtmlLinkCallbacks(onTap: taps.add),
        ),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText).first,
      );
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 5, extentOffset: 14),
      );
      await tester.tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
      expect(taps, hasLength(1));
      expect(taps.single.url, 'https://example.com/text');
      expect(taps.single.text, 'the guide');
      expect(taps.single.globalRect, isNotNull);
    });

    testWidgets('is null without link callbacks', (tester) async {
      GestureRecognizer? recognizer;
      var built = false;
      await _pump(
        tester,
        '<x-probe>Text</x-probe>',
        HtmlRenderConfig(
          handlers: [
            _ProbeHandler((element, context) {
              built = true;
              recognizer = context.linkRecognizer(
                HtmlLinkInfo.fromHref('https://example.com/', text: 'Text'),
              );
            }),
          ],
        ),
      );
      expect(built, isTrue);
      expect(recognizer, isNull);
    });
  });

  testWidgets('linkBox reports taps on a custom block', (tester) async {
    final semantics = tester.ensureSemantics();
    final taps = <HtmlLinkInfo>[];
    await _pump(
      tester,
      '<x-box></x-box>',
      HtmlRenderConfig(
        handlers: const [_BoxLinkHandler()],
        links: HtmlLinkCallbacks(onTap: taps.add),
      ),
    );
    await tester.tap(find.byKey(_BoxLinkHandler.key));
    expect(taps.single.url, 'https://example.com/box');
    final links = find.semantics
        .byFlag(SemanticsFlag.isLink)
        .evaluate()
        .where((node) => !node.isMergedIntoParent);
    expect(links, hasLength(1));
    semantics.dispose();
  });

  testWidgets('styles, authored values and the available width', (
    tester,
  ) async {
    HtmlStyle? childStyle;
    String? aspectRatio;
    String? childColor;
    double? width;
    await _pump(
      tester,
      '<style>.note b { color: #c00 }</style>'
      '<x-probe class="note" style="aspect-ratio:16/9;font-size:20px">'
      '<b style="text-transform:uppercase">Bold</b></x-probe>',
      HtmlRenderConfig(
        handlers: [
          _ProbeHandler((element, context) {
            final bold = element.children.single;
            childStyle = context.styleFor(bold);
            aspectRatio = context.authoredValue('aspect-ratio');
            childColor = context.authoredValue('color', of: bold);
            width = context.availableWidth;
          }),
        ],
      ),
    );
    expect(childStyle!.color, const Color(0xffcc0000));
    // The child inherits the probe's font size.
    expect(childStyle!.resolvedFontSize, 20);
    expect(aspectRatio, '16/9');
    expect(childColor, '#c00');
    expect(width, 400);
  });

  testWidgets('flowBlock lets child margins collapse with the siblings', (
    tester,
  ) async {
    // Chrome (the custom element as a block): the probe has no padding, so
    // the 30px paragraph margin inside it collapses with the 16px one
    // before it: 30.
    await _pump(
      tester,
      '<div style="font-size:16px;line-height:20px"><p>Alpha</p>'
      '<x-probe style="display:block"><p style="margin-top:30px">Bravo</p>'
      '</x-probe></div>',
      HtmlRenderConfig(
        enableTextSelection: false,
        handlers: [_ProbeHandler((_, _) {})],
      ),
    );
    final alpha = tester.getRect(find.text('Alpha'));
    final bravo = tester.getRect(find.text('Bravo'));
    expect(bravo.top - alpha.bottom, closeTo(30, 0.5));
  });

  testWidgets('custom link gestures do not keep the tree builder alive', (
    tester,
  ) async {
    final config = HtmlRenderConfig(
      handlers: const [_TextLinkHandler(), _BoxLinkHandler()],
      links: HtmlLinkCallbacks(onTap: (_) {}, onHover: (_) {}),
    );
    const html = '<p>A <x-text>text link</x-text></p><x-box></x-box>';
    WeakReference<HtmlTreeBuilder>? subject;
    WeakReference<HtmlTreeBuilder>? control;
    Widget? retained;
    Widget build(BuildContext context, void Function(HtmlTreeBuilder) seen) {
      final parsed = HtmlEmailParser().parse(html);
      final rootStyle = HtmlStyle(fontSize: config.baseFontSize);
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
      seen(builder);
      return root;
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: Builder(
              builder: (context) {
                build(context, (b) => control ??= WeakReference(b));
                return retained ??= build(
                  context,
                  (b) => subject ??= WeakReference(b),
                );
              },
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(_BoxLinkHandler.key), findsOneWidget);
    var recognizers = 0;
    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    )) {
      paragraph.text.visitChildren((span) {
        if (span is TextSpan && span.recognizer != null) recognizers++;
        return true;
      });
    }
    expect(recognizers, 1);

    _collectGarbage(control!);
    expect(
      subject!.target,
      isNull,
      reason: 'a custom link gesture still references the HtmlTreeBuilder',
    );
    expect(retained, isNotNull);
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

import 'support/hosts.dart';

class _RenderContextProbe extends HtmlElementHandler {
  const _RenderContextProbe(this.probe);

  final List<HtmlBuildResult> Function(dom.Element, HtmlRenderContext) probe;

  @override
  Set<String> get tags => const {'x-card'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      probe(element, context);
}

void main() {
  testWidgets(
    'inline helpers preserve styles and fall back for block children',
    (tester) async {
      final inline = <InlineSpan?>[];
      final config = HtmlRenderConfig(
        handlers: [
          _RenderContextProbe((element, context) {
            final span = context.buildInline(element);
            inline.add(span);
            if (span != null) return [InlineResult(span)];
            return [
              context.decorateBlock(
                context.flow(context.buildChildren(element)),
              ),
            ];
          }),
        ],
      );
      await pumpHtmlEmail(tester, '''
<p><x-card style="color:#234567">Inline <b>detail</b></x-card></p>
<x-card style="display:block"><p>Block fallback</p></x-card>
''', config: config);
      expect(inline, contains(isNotNull));
      expect(inline, contains(null));
      expect(renderedText(tester), contains('Inline detail'));
      expect(renderedText(tester), contains('Block fallback'));
    },
  );

  testWidgets('buildBlock lays out the handler box like a div', (tester) async {
    const css =
        'display:block;padding:8px;margin:10px;border:2px solid #235762;background:#edfdff';
    final config = HtmlRenderConfig(
      handlers: [
        _RenderContextProbe(
          (element, context) => [BlockResult(context.buildBlock(element))],
        ),
      ],
    );
    await pumpHtmlEmail(
      tester,
      '<x-card style="$css">Measured card</x-card>',
      config: config,
    );
    final actual = textRect(tester, 'Measured card');
    await pumpHtmlEmail(tester, '<div style="$css">Measured card</div>');
    expect(textRect(tester, 'Measured card'), actual);
  });

  testWidgets('descendant contexts retain middle ancestors and resolve links', (
    tester,
  ) async {
    HtmlStyle? descendant;
    HtmlRenderContext? current;
    HtmlLinkInfo? link;
    final config = HtmlRenderConfig(
      baseUri: Uri.parse('https://example.test/a/'),
      handlers: [
        _RenderContextProbe((element, context) {
          descendant = context
              .contextFor(element.querySelector('#target')!)
              .style;
          current = context;
          link = context.linkInfo('#target', text: 'Card destination');
          return context.buildChildren(element);
        }),
      ],
    );
    await pumpHtmlEmail(
      tester,
      '<base href="b/"><x-card><span style="color:#734253"><b id="target">Card destination</b></span></x-card>',
      config: config,
    );
    expect(descendant?.toTextStyle().color, const Color(0xff734253));
    expect(current?.baseUri, Uri.parse('https://example.test/a/b/'));
    expect(current?.config, config);
    expect(link?.fragment, 'target');
    expect(link?.hasFragmentTarget, isTrue);
    expect(link?.text, 'Card destination');
  });
}

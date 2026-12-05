import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_native_html/src/rendering/builder/subtree_facts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

/// Builds [html] and hands the builder, the body and the body's context to
/// [check].
Future<void> _withBuild(
  WidgetTester tester,
  String html,
  void Function(
    HtmlTreeBuilder builder,
    dom.Element body,
    HtmlRenderContext root,
  )
  check,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          final parsed = HtmlEmailParser().parse(html);
          const config = HtmlRenderConfig();
          final rootStyle = HtmlStyle(fontSize: config.baseFontSize);
          final resolver = StyleResolver(
            stylesheet: parsed.stylesheet,
            rootStyle: rootStyle,
            availableWidth: 400,
          );
          final builder = HtmlTreeBuilder(
            config: config,
            buildContext: context,
            rootStyle: rootStyle,
            resolver: resolver,
          );
          final widget = builder.buildRoot(parsed.root);
          final body = parsed.root;
          final root = builder.contextFor(
            body,
            resolver.documentParentStyle(body).inheritedOnly(),
          );
          check(builder, body, root);
          return SingleChildScrollView(child: widget);
        },
      ),
    ),
  );
}

List<dom.Element> _descendants(dom.Element root) => [
  root,
  for (final child in root.children) ..._descendants(child),
];

void main() {
  testWidgets('facts describe the visible subtree', (tester) async {
    await _withBuild(
      tester,
      '<div id="all"><p>Hello <img src="https://example.com/a.png"></p>'
      '<table><tr><td>cell</td></tr></table>'
      '<div style="display:none"><img src="https://example.com/b.png">'
      'hidden text</div>'
      '<a href="https://example.com/">link</a>'
      '<div style="float:left;width:50%">float</div>'
      '<button>Go</button></div>'
      '<div id="plain"><span>  only <b>inline</b>  </span></div>'
      '<div id="blank">  \n  </div>',
      (builder, body, root) {
        ElementFacts facts(String id) {
          final element = body.querySelector('#$id')!;
          return root.contextFor(element).subtreeFacts;
        }

        final all = facts('all');
        expect(all.hasVisibleText, isTrue);
        // "Hello" + "cell" + "link" + "float" + "Go"; the hidden text and
        // white space do not count.
        expect(all.textLength, 5 + 4 + 4 + 5 + 2);
        expect(all.hasImage, isTrue);
        expect(all.hasTable, isTrue);
        expect(all.hasLink, isTrue);
        expect(all.hasFloat, isTrue);
        expect(all.hasFormControl, isTrue);
        expect(all.hasPercentWidth, isTrue);
        expect(all.hasBlockChild, isTrue);
        expect(all.dependsOnAvailableWidth, isTrue);

        final plain = facts('plain');
        expect(plain.textLength, 'onlyinline'.length);
        expect(plain.hasBlockChild, isFalse);
        expect(plain.dependsOnAvailableWidth, isFalse);
        expect(plain.elementCount, 3);

        final blank = facts('blank');
        expect(blank.hasVisibleText, isFalse);
        expect(blank.blockLevel, isTrue);
      },
    );
  });

  group('every element is visited once', () {
    // A per-element walk of the subtree (what the predicates used to do at
    // every nesting level) costs n·depth/2 visits on a deep document:
    // 125k for 500 levels, against 501 here.
    const depth = 500;
    // Text at every level, so every level asks the ancestor questions.
    final deep =
        '${'<div>level ' * depth}<a href="https://example.com/">deep</a> '
        'text www.example.com${'</div>' * depth}';
    const width = 2000;
    final wide = [
      for (var i = 0; i < width; i++) '<p>item <b>$i</b> www.example.com</p>',
    ].join();

    for (final (name, html) in [('deep', deep), ('wide', wide)]) {
      testWidgets('$name document, top-down requests', (tester) async {
        await _withBuild(tester, html, (builder, body, root) {
          final facts = builder.session.facts;
          final elements = _descendants(body);
          for (final element in elements) {
            root.contextFor(element).subtreeFacts;
          }
          // Each element of the body was computed exactly once.
          expect(facts.visits, elements.length);
          // Auto-linking asks every text node whether it is inside a link
          // or code: each element (the body's and <html>) answers each
          // question at most once. Walking up from every text node instead
          // costs depth²/2 = 125k steps on the deep document.
          expect(
            facts.ancestorVisits,
            lessThanOrEqualTo(2 * (elements.length + 1)),
          );
        });
      });

      testWidgets('$name document, bottom-up requests', (tester) async {
        await _withBuild(tester, html, (builder, body, root) {
          final facts = builder.session.facts;
          final elements = _descendants(body).reversed.toList();
          final contexts = [
            for (final element in elements) root.contextFor(element),
          ];
          for (final context in contexts) {
            context.subtreeFacts;
          }
          for (final context in contexts.reversed) {
            context.subtreeFacts;
          }
          expect(facts.visits, elements.length);
        });
      });
    }
  });
}

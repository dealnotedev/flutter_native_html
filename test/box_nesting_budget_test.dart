import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(String html, {HtmlRenderConfig? config, double width = 320}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(
            child: HtmlEmailView(
              html: html,
              config: config ?? const HtmlRenderConfig(),
            ),
          ),
        ),
      ),
    );

String _nest(String open, String close, int levels, String inner) =>
    '${open * levels}$inner${close * levels}';

/// Containers that paint a border, i.e. boxes that kept their decoration.
int _borderedBoxes(WidgetTester tester) => tester
    .widgetList<Container>(find.byType(Container))
    .where(
      (container) =>
          container.decoration is BoxDecoration &&
          (container.decoration! as BoxDecoration).border != null,
    )
    .length;

void main() {
  // Each level of these used to add a WidgetSpan, RichText and decoration
  // stack; Flutter's recursive build and layout overflowed the stack at
  // 120-150 levels, far below maxDomDepth (512). 505 levels is as deep as
  // the default maxDomDepth lets markup nest inside <html><body>.
  const depth = 505;
  final deepBoxes = <String, String>{
    'inline-blocks': _nest(
      '<div style="display:inline-block;border:1px solid #f00;padding:1px">',
      '</div>',
      depth,
      'deep text',
    ),
    'bordered spans': _nest(
      '<span style="border:1px solid #f00">',
      '</span>',
      depth,
      'deep text',
    ),
    'padded background spans': _nest(
      '<span style="padding:2px;background:#eeeeee">',
      '</span>',
      depth,
      'deep text',
    ),
    // Plain inline padding is drawn with spacer placeholders around the
    // text, one TextSpan level per span: 500 levels overflowed the stack
    // (or took 18 s to build) before these counted against the budget.
    'padded spans': _nest(
      '<span style="padding:1px">',
      '</span>',
      depth,
      'deep text',
    ),
    'bordered padded spans': _nest(
      '<span style="border:1px solid red;padding:1px">',
      '</span>',
      depth,
      'deep text',
    ),
    'nowrap spans': _nest(
      '<span style="white-space:nowrap">',
      '</span>',
      depth,
      'deep text',
    ),
    'flex rows': _nest(
      '<div style="display:flex">',
      '</div>',
      depth,
      'deep text',
    ),
    'css tables': _nest(
      '<div style="display:table"><div style="display:table-cell">',
      '</div></div>',
      depth,
      'deep text',
    ),
    'floats': _nest('<div style="float:left">', '</div>', depth, 'deep text'),
    'decorated blocks': _nest(
      '<div style="border-left:2px solid #00f;padding-left:2px">',
      '</div>',
      depth,
      'deep text',
    ),
    'mixed boxes': _nest(
      '<span style="border:1px solid #f00">'
          '<div style="display:inline-block;border:1px solid #0f0">'
          '<div style="display:flex"><blockquote><sup>',
      '</sup></blockquote></div></div></span>',
      depth ~/ 5,
      'deep text',
    ),
  };

  for (final MapEntry(key: name, value: html) in deepBoxes.entries) {
    for (final fit in [false, true]) {
      testWidgets('$depth nested $name render flat past the budget '
          '(fitToWidth: $fit)', (tester) async {
        await tester.pumpWidget(
          _host(html, config: HtmlRenderConfig(fitToWidth: fit)),
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('deep text'), findsOneWidget);
      });
    }
  }

  testWidgets('padded spans keep their padding up to maxBoxNesting', (
    tester,
  ) async {
    // Every padded span adds a letter-spaced word joiner on each side.
    int spacers() {
      var count = 0;
      tester
          .renderObject<RenderParagraph>(find.byType(RichText).first)
          .text
          .visitChildren((span) {
            if (span is TextSpan &&
                span.text == '\u2060' &&
                (span.style?.letterSpacing ?? 0) > 0) {
              count++;
            }
            return true;
          });
      return count;
    }

    const span = '<span style="padding:0 2px">';
    await tester.pumpWidget(
      _host(
        _nest(span, '</span>', 10, 'x'),
        config: const HtmlRenderConfig(maxBoxNesting: 4),
      ),
    );
    expect(spacers(), 8);

    await tester.pumpWidget(_host(_nest(span, '</span>', 10, 'x')));
    expect(spacers(), 20);

    await tester.pumpWidget(_host(_nest(span, '</span>', depth, 'x')));
    expect(tester.takeException(), isNull);
    expect(spacers(), 2 * const HtmlRenderConfig().maxBoxNesting);
    expect(find.textContaining('x'), findsOneWidget);

    // Padding adds inline space where the budget allows it.
    double lineWidth() => tester
        .renderObject<RenderParagraph>(find.byType(RichText).first)
        .getMaxIntrinsicWidth(double.infinity);
    await tester.pumpWidget(_host('<p>a<span>b</span>c</p>'));
    final plain = lineWidth();
    await tester.pumpWidget(
      _host('<p>a<span style="padding:0 20px">b</span>c</p>'),
    );
    expect(lineWidth(), closeTo(plain + 40, 0.01));
  });

  testWidgets('boxes keep their decoration up to maxBoxNesting', (
    tester,
  ) async {
    const box = '<div style="display:inline-block;border:1px solid #f00">';
    await tester.pumpWidget(
      _host(
        _nest(box, '</div>', 10, 'x'),
        config: const HtmlRenderConfig(maxBoxNesting: 4),
      ),
    );
    expect(_borderedBoxes(tester), 4);
    expect(find.textContaining('x'), findsOneWidget);

    // The default budget leaves ordinary nesting untouched.
    await tester.pumpWidget(_host(_nest(box, '</div>', 10, 'x')));
    expect(_borderedBoxes(tester), 10);

    // 300 levels: decorated up to the default budget, flat below it.
    await tester.pumpWidget(_host(_nest(box, '</div>', 300, 'x')));
    expect(tester.takeException(), isNull);
    expect(_borderedBoxes(tester), const HtmlRenderConfig().maxBoxNesting);
  });

  testWidgets('a zero budget renders every box flat', (tester) async {
    await tester.pumpWidget(
      _host(
        '<p style="border:1px solid #000">a '
        '<span style="border:1px solid #f00">b</span> '
        '<span style="display:inline-block;border:1px solid #0f0">c</span></p>',
        config: const HtmlRenderConfig(maxBoxNesting: 0),
      ),
    );
    expect(_borderedBoxes(tester), 0);
    expect(find.textContaining('a'), findsOneWidget);
    expect(find.textContaining('b'), findsOneWidget);
    expect(find.textContaining('c'), findsOneWidget);
  });

  testWidgets('a custom handler can use the box budget', (tester) async {
    final depths = <int>[];
    await tester.pumpWidget(
      _host(
        _nest('<x-box>', '</x-box>', 6, 'inner'),
        config: HtmlRenderConfig(
          maxBoxNesting: 3,
          handlers: [_BoxHandler(depths)],
        ),
      ),
    );
    expect(depths, [0, 1, 2, 3, 3, 3]);
    expect(find.textContaining('inner'), findsOneWidget);
  });

  test('maxBoxNesting is part of the config and copyWith', () {
    expect(const HtmlRenderConfig().maxBoxNesting, 64);
    expect(
      const HtmlRenderConfig().copyWith(maxBoxNesting: 8).maxBoxNesting,
      8,
    );
    expect(
      const HtmlRenderConfig(maxBoxNesting: 8).copyWith().maxBoxNesting,
      8,
    );
  });
}

/// Records the box depth at each `<x-box>` and nests only while the budget
/// allows, like the built-in handlers.
class _BoxHandler extends HtmlElementHandler {
  const _BoxHandler(this.depths);

  final List<int> depths;

  @override
  Set<String> get tags => const {'x-box'};

  @override
  List<HtmlBuildResult> build(element, context) {
    final builder = context.builder;
    depths.add(builder.boxDepth);
    if (!builder.canNestBox) return context.buildChildren(element);
    final children = builder.nestBox(() => context.buildChildren(element));
    return [BlockResult(builder.flow(children, context.style))];
  }
}

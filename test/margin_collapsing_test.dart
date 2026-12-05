import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

// Vertical margin collapsing (CSS 2.1 §8.3.1). The expected values are what
// Chrome lays out for the same markup; every text line is 20px tall
// (`line-height:20px`), so the gaps are the collapsed margins alone.

Future<void> _pump(WidgetTester tester, String html) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Material(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html:
                  '<div style="font-family:Arial;font-size:16px;'
                  'line-height:20px">$html</div>',
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      ),
    ),
  );
}

Rect _rect(WidgetTester tester, String text) =>
    tester.getRect(find.textContaining(text));

/// The space between the bottom of the line "Alpha" and the top of the line
/// "Bravo".
Future<double> _gap(WidgetTester tester, String html) async {
  await _pump(tester, html);
  return _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom;
}

/// A [StyleResolver] that counts style resolutions.
class _CountingResolver extends StyleResolver {
  _CountingResolver({
    required super.stylesheet,
    required super.rootStyle,
    required super.availableWidth,
  });

  int resolutions = 0;

  @override
  HtmlStyle resolve(dom.Element element, HtmlStyle inherited) {
    resolutions++;
    return super.resolve(element, inherited);
  }
}

void main() {
  group('HtmlCollapsedMargin', () {
    test('keeps the largest positive and the most negative margin', () {
      const a = HtmlCollapsedMargin(20);
      const b = HtmlCollapsedMargin(-5);
      const c = HtmlCollapsedMargin(30);
      const d = HtmlCollapsedMargin(-8);
      final all = a.collapseWith(b).collapseWith(c).collapseWith(d);
      expect(all.positive, 30);
      expect(all.negative, -8);
      expect(all.size, 22);
      expect(a.collapseWith(b).size, 15);
      // Collapsing is commutative and zero is neutral.
      expect(d.collapseWith(c).collapseWith(b).collapseWith(a), all);
      expect(a.collapseWith(HtmlCollapsedMargin.zero), a);
      expect(const HtmlCollapsedMargin(0), HtmlCollapsedMargin.zero);
    });

    test('block margins compare by value', () {
      const through = HtmlBlockMargins.collapsedThrough(
        HtmlCollapsedMargin(12),
      );
      expect(through.top, through.bottom);
      expect(through.collapsesThrough, isTrue);
      expect(
        through,
        isNot(
          const HtmlBlockMargins(
            top: HtmlCollapsedMargin(12),
            bottom: HtmlCollapsedMargin(12),
          ),
        ),
      );
      expect(HtmlBlockMargins.none.isZero, isTrue);
    });

    testWidgets('BlockResult.widget includes the reported margins', (
      tester,
    ) async {
      const box = SizedBox(key: ValueKey('box'), height: 10);
      final block = BlockResult.collapsible(
        box,
        margins: const HtmlBlockMargins(
          top: HtmlCollapsedMargin(7),
          bottom: HtmlCollapsedMargin(-3),
        ),
      );
      expect(block.box, same(box));
      await tester.pumpWidget(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 100, child: block.widget),
        ),
      );
      // A negative margin draws as none.
      expect(tester.getRect(find.byKey(const ValueKey('box'))).top, 7);
      expect(tester.getSize(find.byWidget(block.widget)).height, 17);
      const plain = BlockResult(box);
      expect(plain.box, same(plain.widget));
      expect(plain.margins, HtmlBlockMargins.none);
    });
  });

  group('handler-built blocks', () {
    testWidgets('an hr margin collapses with paragraph margins', (
      tester,
    ) async {
      // Chrome: 16 (p) + 2 (rule) + 16 (p) = 34; the rule's 8px margins
      // collapse into the paragraphs' 16px ones.
      await _pump(
        tester,
        '<p>Alpha</p><hr style="border:0;height:2px;background:#ccc;'
        'margin:8px 0"><p>Bravo</p>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom,
        closeTo(34, 0.5),
      );
    });

    testWidgets('a larger hr margin wins over the paragraph margins', (
      tester,
    ) async {
      // Chrome: 30 + 2 + 30 = 62.
      expect(
        await _gap(
          tester,
          '<p>Alpha</p><hr style="border:0;height:2px;margin:30px 0">'
          '<p>Bravo</p>',
        ),
        closeTo(62, 0.5),
      );
    });

    testWidgets('the default hr margin is half an em of its font size', (
      tester,
    ) async {
      // Chrome: `hr{margin:0.5em auto}` at 40px is 20px on each side of a
      // 2px rule between margin-less paragraphs: 20 + 2 + 20 = 42.
      expect(
        await _gap(
          tester,
          '<p style="margin:0">Alpha</p><hr style="border:0;height:2px;'
          'font-size:40px"><p style="margin:0">Bravo</p>',
        ),
        closeTo(42, 0.5),
      );
    });

    testWidgets('a table margin collapses with paragraph margins', (
      tester,
    ) async {
      // Chrome: max(16, 24) = 24 between the paragraph and the cell text.
      expect(
        await _gap(
          tester,
          '<p>Alpha</p><table cellpadding="0" cellspacing="0" '
          'style="margin:24px 0"><tr><td>Bravo</td></tr></table>',
        ),
        closeTo(24, 0.5),
      );
    });

    testWidgets('a table margin collapses with the next paragraph', (
      tester,
    ) async {
      // Chrome: max(10, 16) = 16 below the table.
      expect(
        await _gap(
          tester,
          '<table cellpadding="0" cellspacing="0" style="margin:10px 0">'
          '<tr><td>Alpha</td></tr></table><p>Bravo</p>',
        ),
        closeTo(16, 0.5),
      );
    });

    testWidgets('a table margin leaves a margin-less parent div', (
      tester,
    ) async {
      // Chrome: the table's 30px top margin collapses through the div with
      // the paragraph's 16px: 30.
      expect(
        await _gap(
          tester,
          '<p>Alpha</p><div><table cellpadding="0" cellspacing="0" '
          'style="margin-top:30px"><tr><td>Bravo</td></tr></table></div>',
        ),
        closeTo(30, 0.5),
      );
    });

    testWidgets('a list margin collapses with an hr margin', (tester) async {
      // Chrome: max(16, 8) = 16 between the rule and the item.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p>'
        '<hr style="border:0;height:2px;margin:8px 0">'
        '<ul><li>Bravo</li></ul>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom,
        closeTo(8 + 2 + 16, 0.5),
      );
    });

    testWidgets('a flex container margin collapses with its siblings', (
      tester,
    ) async {
      // Chrome: max(20, 12) = 20.
      expect(
        await _gap(
          tester,
          '<p style="margin:0 0 20px">Alpha</p>'
          '<div style="display:flex;margin-top:12px"><div>Bravo</div></div>',
        ),
        closeTo(20, 0.5),
      );
    });

    testWidgets('a display:table margin collapses with its siblings', (
      tester,
    ) async {
      // Chrome: max(20, 30) = 30.
      expect(
        await _gap(
          tester,
          '<p style="margin:0 0 20px">Alpha</p>'
          '<div style="display:table;margin-top:30px">'
          '<div style="display:table-cell">Bravo</div></div>',
        ),
        closeTo(30, 0.5),
      );
    });

    for (final horizontal in ['0', 'auto']) {
      testWidgets('a block image margin collapses (margin:24px $horizontal)', (
        tester,
      ) async {
        // Chrome: max(16, 24) = 24 above the 20px image and 24 below it:
        // 24 + 20 + 24 = 68.
        expect(
          await _gap(
            tester,
            '<p>Alpha</p><img src="https://example.com/a.png" width="20" '
            'height="20" alt="" style="display:block;margin:24px $horizontal">'
            '<p>Bravo</p>',
          ),
          closeTo(68, 0.5),
        );
      });
    }

    testWidgets('a custom handler block reports collapsible margins', (
      tester,
    ) async {
      // A host handler that builds through decorateBlock takes part in
      // collapsing like a built-in block: max(16, 10) = 16.
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Material(
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<div style="font-size:16px;line-height:20px">'
                    '<p>Alpha</p><x-card style="margin:10px 0"></x-card>'
                    '<p>Bravo</p></div>',
                config: HtmlRenderConfig(
                  enableTextSelection: false,
                  handlers: [_CardHandler()],
                ),
              ),
            ),
          ),
        ),
      );
      final alpha = _rect(tester, 'Alpha');
      final card = tester.getRect(find.byKey(_CardHandler.key));
      final bravo = _rect(tester, 'Bravo');
      expect(card.top - alpha.bottom, closeTo(16, 0.5));
      expect(bravo.top - card.bottom, closeTo(16, 0.5));
    });
  });

  group('siblings', () {
    testWidgets('positive and negative margins add up', (tester) async {
      // Chrome: 20 + (-5) = 15.
      expect(
        await _gap(
          tester,
          '<p style="margin:0 0 20px">Alpha</p>'
          '<p style="margin:-5px 0 0">Bravo</p>',
        ),
        closeTo(15, 0.5),
      );
    });

    testWidgets('the most negative and the largest positive combine', (
      tester,
    ) async {
      // Chrome: max(10, 30) + min(-4, -8) = 22.
      expect(
        await _gap(
          tester,
          '<p style="margin:0 0 10px">Alpha</p>'
          '<div style="margin:-4px 0 30px"></div>'
          '<div style="margin:-8px 0 0"><p style="margin:0">Bravo</p></div>',
        ),
        closeTo(22, 0.5),
      );
    });

    testWidgets('a line of text separates margins', (tester) async {
      // Chrome: 16 above and 16 below the text line between the blocks.
      await _pump(
        tester,
        '<p style="margin:0 0 16px">Alpha</p>Charlie'
        '<p style="margin:16px 0 0">Bravo</p>',
      );
      final alpha = _rect(tester, 'Alpha');
      final charlie = _rect(tester, 'Charlie');
      final bravo = _rect(tester, 'Bravo');
      expect(charlie.top - alpha.bottom, closeTo(16, 0.5));
      expect(bravo.top - charlie.bottom, closeTo(16, 0.5));
    });
  });

  group('parent and child', () {
    testWidgets('a negative parent margin combines with the child margin', (
      tester,
    ) async {
      // Chrome: max(20, 30) + (-10) = 20.
      expect(
        await _gap(
          tester,
          '<p style="margin:0 0 20px">Alpha</p>'
          '<div style="margin-top:-10px"><p style="margin:30px 0 0">Bravo</p>'
          '</div>',
        ),
        closeTo(20, 0.5),
      );
    });

    testWidgets('the last child margin leaves an auto-height parent', (
      tester,
    ) async {
      // Chrome: max(10, 25, 5) = 25.
      expect(
        await _gap(
          tester,
          '<div style="margin-bottom:10px"><p style="margin:0 0 25px">Alpha'
          '</p></div><p style="margin:5px 0 0">Bravo</p>',
        ),
        closeTo(25, 0.5),
      );
    });

    testWidgets('a fixed height keeps the last child margin inside', (
      tester,
    ) async {
      // Chrome: the paragraph's 25px margin overflows the 40px box without
      // effect; the box's 10px margin and the 5px one collapse to 10, so
      // Bravo starts 40 + 10 = 50px below the top of Alpha.
      await _pump(
        tester,
        '<div style="height:40px;margin-bottom:10px">'
        '<p style="margin:0 0 25px">Alpha</p></div>'
        '<p style="margin:5px 0 0">Bravo</p>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').top,
        closeTo(50, 0.5),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the first child margin stays below a top border', (
      tester,
    ) async {
      // Chrome: 10 (div) + 1 (border) + 12 (p) = 23.
      expect(
        await _gap(
          tester,
          '<p style="margin:0">Alpha</p><div style="margin-top:10px;'
          'border-top:1px solid #000"><p style="margin:12px 0 0">Bravo</p>'
          '</div>',
        ),
        closeTo(23, 0.5),
      );
    });

    testWidgets('a background does not stop the collapse', (tester) async {
      // Chrome: the paragraph margin leaves the coloured div: the div starts
      // 16px below Alpha and Bravo is at its top edge.
      await _pump(
        tester,
        '<p>Alpha</p><div style="background:#eee"><p>Bravo</p></div>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom,
        closeTo(16, 0.5),
      );
      final box = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).color ==
                    const Color(0xffeeeeee),
          )
          .single;
      final rect = tester.getRect(find.byWidget(box));
      expect(rect.top, closeTo(_rect(tester, 'Bravo').top, 0.5));
      // The trailing paragraph margin leaves the div too: it ends with the
      // text line.
      expect(rect.bottom, closeTo(_rect(tester, 'Bravo').bottom, 0.5));
    });

    testWidgets('margins inside a flex item stay inside it', (tester) async {
      // Chrome: a flex item is a formatting context of its own; its
      // paragraph's 10px margins are inside the 40px row.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p><div style="display:flex">'
        '<div><p style="margin:10px 0">Bravo</p></div></div>'
        '<p style="margin:0">Charlie</p>',
      );
      final alpha = _rect(tester, 'Alpha');
      final bravo = _rect(tester, 'Bravo');
      final charlie = _rect(tester, 'Charlie');
      expect(bravo.top - alpha.bottom, closeTo(10, 0.5));
      expect(charlie.top - bravo.bottom, closeTo(10, 0.5));
    });

    testWidgets('overflow:hidden keeps child margins but collapses its own', (
      tester,
    ) async {
      // Chrome: max(20, 10) = 20 outside the box, then the paragraph's 15px
      // inside it: 35.
      expect(
        await _gap(
          tester,
          '<p style="margin:0 0 20px">Alpha</p>'
          '<div style="overflow:hidden;margin-top:10px">'
          '<p style="margin:15px 0 0">Bravo</p></div>',
        ),
        closeTo(35, 0.5),
      );
    });
  });

  testWidgets('the body background covers its children\'s margins', (
    tester,
  ) async {
    // Chrome propagates the body background to the canvas, margins
    // included: the colour starts at the top, 16px above the paragraph,
    // and ends 16px below it.
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<html><body style="background:#123456;margin:0">'
                    '<p style="margin:16px 0;line-height:20px">Alpha</p>'
                    '</body></html>',
                config: HtmlRenderConfig(enableTextSelection: false),
              ),
            ),
          ),
        ),
      ),
    );
    final body = tester
        .widgetList<Container>(find.byType(Container))
        .where(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration! as BoxDecoration).color == const Color(0xff123456),
        )
        .single;
    final rect = tester.getRect(find.byWidget(body));
    final alpha = _rect(tester, 'Alpha');
    expect(alpha.top - rect.top, closeTo(16, 0.5));
    expect(rect.bottom - alpha.bottom, closeTo(16, 0.5));
  });

  group('inline boxes split by blocks', () {
    testWidgets('block margins collapse across an inline wrapper', (
      tester,
    ) async {
      // Chrome: the <span> breaks around the paragraph into empty anonymous
      // blocks, so the two paragraph margins adjoin: 16.
      expect(
        await _gap(tester, '<p>Alpha</p><span><p>Bravo</p></span>'),
        closeTo(16, 0.5),
      );
    });

    testWidgets('block margins collapse across a link around blocks', (
      tester,
    ) async {
      // Chrome: 16, as for the span.
      expect(
        await _gap(
          tester,
          '<p>Alpha</p><a href="https://example.com/"><p>Bravo</p></a>',
        ),
        closeTo(16, 0.5),
      );
    });

    testWidgets('vertical margins of an inline wrapper do not apply', (
      tester,
    ) async {
      // Chrome ignores margin-top on a non-replaced inline box: 16.
      expect(
        await _gap(
          tester,
          '<p>Alpha</p><font style="margin-top:40px"><p>Bravo</p></font>',
        ),
        closeTo(16, 0.5),
      );
    });
  });

  group('empty blocks', () {
    testWidgets('an empty block between paragraphs is one margin', (
      tester,
    ) async {
      // Chrome: max(16, 40, 16) = 40.
      expect(
        await _gap(
          tester,
          '<p>Alpha</p><div style="margin:40px 0 10px"></div><p>Bravo</p>',
        ),
        closeTo(40, 0.5),
      );
    });

    testWidgets('an empty paragraph in a table cell is one margin', (
      tester,
    ) async {
      // Chrome: the empty paragraph's 10px and 20px margins collapse into
      // 20px inside the cell, which a table cell keeps: 20.
      await _pump(
        tester,
        '<p style="margin:0">Alpha</p><table cellpadding="0" cellspacing="0">'
        '<tr><td><p style="margin:10px 0 20px"></p></td></tr></table>'
        '<p style="margin:0">Bravo</p>',
      );
      expect(
        _rect(tester, 'Bravo').top - _rect(tester, 'Alpha').bottom,
        closeTo(20, 0.5),
      );
    });
  });

  testWidgets('margin collapsing resolves each element once', (tester) async {
    // The margins are collapsed from the built results in one pass. The old
    // pre-walks resolved the first-child chain again below every level,
    // about depth²/2 resolutions for this 150-level nest.
    const depth = 150;
    final html =
        '${'<div style="margin:2px 0">' * depth}<p>Text</p>'
        '${'</div>' * depth}<p>After</p>';
    late _CountingResolver resolver;
    late int elements;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            final parsed = HtmlEmailParser().parse(html);
            const config = HtmlRenderConfig();
            final rootStyle = HtmlStyle(fontSize: config.baseFontSize);
            resolver = _CountingResolver(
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
            elements = parsed.root.querySelectorAll('*').length + 1;
            return SingleChildScrollView(child: widget);
          },
        ),
      ),
    );
    expect(elements, greaterThan(depth));
    expect(resolver.resolutions, lessThanOrEqualTo(2 * elements));
  });
}

/// A host handler for `<x-card>`: a 30px box whose margins collapse.
class _CardHandler extends HtmlElementHandler {
  const _CardHandler();

  static const key = ValueKey('card');

  @override
  Set<String> get tags => const {'x-card'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [context.decorateBlock(const SizedBox(key: key, height: 30))];
}

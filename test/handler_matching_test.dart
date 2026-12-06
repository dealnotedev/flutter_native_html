import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// Handlers chosen per element (HtmlElementHandler.matches and '*'),
// HtmlSelector, wrapping the default rendering (buildDefault, mapBox) and
// the analyses that only count elements a handler actually renders.

Future<void> _pump(
  WidgetTester tester,
  String html, {
  List<HtmlElementHandler> handlers = const [],
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        child: HtmlEmailView(
          html: html,
          config: config.copyWith(
            enableTextSelection: false,
            handlers: handlers,
          ),
        ),
      ),
    ),
  ),
);

/// The global box of the first glyphs of [text].
Rect _glyphs(WidgetTester tester, String text) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final index = plain.indexOf(text);
    if (index < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + text.length),
    );
    if (boxes.isEmpty) continue;
    return MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      boxes.first.toRect(),
    );
  }
  throw StateError('no $text');
}

/// The positions of [texts] in [html] built with [handlers].
Future<List<Rect>> _layout(
  WidgetTester tester,
  String html,
  List<String> texts, {
  List<HtmlElementHandler> handlers = const [],
}) async {
  await _pump(tester, html, handlers: handlers);
  return [for (final text in texts) _glyphs(tester, text)];
}

/// Renders the elements [selector] matches as a fixed label.
class _Replace extends HtmlElementHandler {
  _Replace(this.tagSet, String selector, this.label)
    : selector = HtmlSelector(selector);

  final Set<String> tagSet;
  final HtmlSelector selector;
  final String label;

  @override
  Set<String> get tags => tagSet;

  @override
  bool matches(dom.Element element) => selector.matches(element);

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [BlockResult(Text(label))];
}

/// Declines every element.
class _Decline extends HtmlElementHandler {
  const _Decline();

  @override
  Set<String> get tags => const {'div'};

  @override
  bool matches(dom.Element element) => false;

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      throw StateError('never built');
}

/// Wraps the default rendering of `.gmail_quote` blocks in a keyed box.
class _WrapQuote extends HtmlElementHandler {
  const _WrapQuote(this.key);

  final Key key;

  static final _quote = HtmlSelector('.gmail_quote');

  @override
  Set<String> get tags => const {'div', 'blockquote'};

  @override
  bool matches(dom.Element element) => _quote.matches(element);

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [
        for (final result in context.buildDefault(element))
          result is BlockResult
              ? result.mapBox((box) => KeyedSubtree(key: key, child: box))
              : result,
      ];
}

/// A handler for every element that only passes its default rendering on
/// (td cells and anchors here).
class _PassThrough extends HtmlElementHandler {
  const _PassThrough(this.tagSet);

  final Set<String> tagSet;

  @override
  Set<String> get tags => tagSet;

  @override
  bool matches(dom.Element element) => element.classes.contains('x');

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      context.buildDefault(element);
}

class _Foreign extends HtmlElementHandler {
  const _Foreign();

  @override
  Set<String> get tags => const {'div'};

  @override
  bool matches(dom.Element element) => element.classes.contains('x');

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      context.buildDefault(element.parent!);
}

class _ThrowingMatch extends HtmlElementHandler {
  const _ThrowingMatch();

  @override
  Set<String> get tags => const {'div'};

  @override
  bool matches(dom.Element element) => throw StateError('matches failed');

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      const [];
}

/// Edge-to-edge or light-only content for `.wide` divs.
class _Opinionated extends HtmlElementHandler {
  const _Opinionated();

  @override
  Set<String> get tags => const {'div'};

  @override
  bool matches(dom.Element element) => element.classes.contains('wide');

  @override
  bool get allowsFallbackPadding => false;

  @override
  bool get supportsAutoDarkMode => false;

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      [const BlockResult(SizedBox(height: 20, child: Text('Wide')))];
}

const _layouts =
    '<div style="float:left;width:80px">Float</div>'
    '<div style="display:flex"><div>FlexA</div><div>FlexB</div></div>'
    '<p>Text <span style="display:inline-block;padding:4px">Inline</span></p>'
    '<div>Plain</div><div class="callout">Callout</div>';

const _texts = ['Float', 'FlexA', 'FlexB', 'Inline', 'Plain'];

void main() {
  group('matches', () {
    testWidgets('a declining handler leaves other elements as built-in', (
      tester,
    ) async {
      final plain = await _layout(tester, _layouts, _texts);
      final handled = await _layout(
        tester,
        _layouts,
        _texts,
        handlers: [
          _Replace(const {'div'}, '.callout', 'CALLOUT'),
        ],
      );
      expect(handled, plain);
      expect(find.text('CALLOUT'), findsOneWidget);
      expect(find.textContaining('Callout', findRichText: true), findsNothing);
    });

    testWidgets('the next handler gets an element the first declines', (
      tester,
    ) async {
      await _pump(
        tester,
        '<div class="callout">Callout</div>',
        handlers: [
          const _Decline(),
          _Replace(const {'div'}, '.callout', 'SECOND'),
        ],
      );
      expect(find.text('SECOND'), findsOneWidget);
    });

    testWidgets("a '*' handler sees every element", (tester) async {
      await _pump(
        tester,
        '<p>Keep <span data-x="1">this</span> and <b data-x>that</b></p>'
        '<div>Plain</div>',
        handlers: [
          _Replace(const {'*'}, '[data-x]', 'X'),
        ],
      );
      expect(find.text('X'), findsNWidgets(2));
      expect(find.textContaining('Keep', findRichText: true), findsOneWidget);
      expect(find.textContaining('Plain', findRichText: true), findsOneWidget);
    });

    testWidgets('display:contents and table cells honour matches', (
      tester,
    ) async {
      const html =
          '<div style="display:contents" class="c">Contents</div>'
          '<div style="display:contents">Open</div>'
          '<table><tr><td class="c">Cell</td><td>Other</td></tr></table>';
      await _pump(
        tester,
        html,
        handlers: [
          _Replace(const {'div'}, '.c', 'DIV'),
          _Replace(const {'td'}, '.c', 'TD'),
        ],
      );
      expect(find.text('DIV'), findsOneWidget);
      expect(find.text('TD'), findsOneWidget);
      expect(find.textContaining('Open', findRichText: true), findsOneWidget);
      expect(find.textContaining('Other', findRichText: true), findsOneWidget);
      expect(find.textContaining('Cell', findRichText: true), findsNothing);
    });

    testWidgets('a throwing matches is handled like a throwing build', (
      tester,
    ) async {
      final errors = <Object>[];
      await _pump(
        tester,
        '<p>Hello there</p><div>World</div>',
        handlers: const [_ThrowingMatch()],
        config: HtmlRenderConfig(onError: (error, _) => errors.add(error)),
      );
      expect(tester.takeException(), isA<StateError>());
      expect(errors, [isA<StateError>()]);
      final text = tester.widget<Text>(
        find.descendant(
          of: find.byType(HtmlEmailView),
          matching: find.byType(Text),
        ),
      );
      expect(text.data, contains('Hello there'));
    });
  });

  group('HtmlSelector', () {
    final document = html_parser.parse(
      '<div class="gmail_quote" id="q"><blockquote type="cite">'
      '<p class="a b">x</p></blockquote></div><a href="#">y</a>',
    );
    dom.Element select(String css) => document.querySelector(css)!;

    test('matches classes, attributes, :not, :is and combinators', () {
      final p = select('p');
      expect(HtmlSelector('p.a.b').matches(p), isTrue);
      expect(HtmlSelector('div.gmail_quote p').matches(p), isTrue);
      expect(HtmlSelector('blockquote[type=cite] > p').matches(p), isTrue);
      expect(HtmlSelector('#q > p').matches(p), isFalse);
      expect(HtmlSelector('p:not(.c)').matches(p), isTrue);
      expect(HtmlSelector(':is(h1, p):where(.a)').matches(p), isTrue);
      expect(HtmlSelector('h1, .b').matches(p), isTrue);
      expect(HtmlSelector('div + a').matches(select('a')), isTrue);
    });

    test('dynamic pseudo-classes never match', () {
      final a = select('a');
      expect(HtmlSelector('a:hover').matches(a), isFalse);
      expect(HtmlSelector('a:focus').matches(a), isFalse);
      expect(HtmlSelector('a:visited').matches(a), isFalse);
    });

    test('invalid input throws, tryParse returns null', () {
      expect(() => HtmlSelector('p[['), throwsFormatException);
      expect(() => HtmlSelector(''), throwsFormatException);
      expect(() => HtmlSelector('p,'), throwsFormatException);
      expect(HtmlSelector.tryParse('p[['), isNull);
      expect(HtmlSelector.tryParse('.ok')!.source, '.ok');
    });

    test('compares by source', () {
      expect(HtmlSelector('p.a'), HtmlSelector('p.a'));
      expect(HtmlSelector('p.a').hashCode, HtmlSelector('p.a').hashCode);
      expect(HtmlSelector('p.a'), isNot(HtmlSelector('p.b')));
    });
  });

  group('buildDefault and mapBox', () {
    const quote =
        '<p>Before</p>'
        '<div class="gmail_quote" style="margin:20px 0;display:flex">'
        '<span>QA</span><span>QB</span></div>'
        '<div class="gmail_quote" style="float:left;width:60px">QF</div>'
        '<p>After</p>';
    const texts = ['Before', 'QA', 'QB', 'QF', 'After'];

    testWidgets('a wrapped quote keeps its layout and margin collapsing', (
      tester,
    ) async {
      final plain = await _layout(tester, quote, texts);
      final wrapped = await _layout(
        tester,
        quote,
        texts,
        handlers: const [_WrapQuote(ValueKey('quote'))],
      );
      // Chrome: the 20px quote margin collapses with the 14px margins of
      // the paragraphs around it.
      expect(wrapped, plain);
      expect(plain[1].top - plain[0].bottom, 20);
      // The flex quote is a block and is wrapped; the floated one stays a
      // float (a FloatResult, which the handler passes on unchanged).
      expect(find.byKey(const ValueKey('quote')), findsOneWidget);
    });

    testWidgets('wrapping handlers chain in config order', (tester) async {
      await _pump(
        tester,
        '<blockquote class="gmail_quote">Quoted</blockquote>',
        handlers: const [
          _WrapQuote(ValueKey('outer')),
          _WrapQuote(ValueKey('inner')),
        ],
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('outer')),
          matching: find.byKey(const ValueKey('inner')),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Quoted', findRichText: true), findsOneWidget);
    });

    testWidgets('buildDefault in a cell override builds the cell content', (
      tester,
    ) async {
      const html =
          '<table><tr><td class="x" style="padding:6px">Cell</td>'
          '<td>Next</td></tr></table>';
      final plain = await _layout(tester, html, ['Cell', 'Next']);
      final passed = await _layout(
        tester,
        html,
        ['Cell', 'Next'],
        handlers: const [
          _PassThrough({'td'}),
        ],
      );
      expect(passed, plain);
    });

    testWidgets('a wrapped flex or grid item keeps its box', (tester) async {
      for (final (html, texts) in [
        (
          '<div style="display:flex"><div class="gmail_quote" style="padding:'
              '10px;margin:5px;background:#eee;border:2px solid red">Quote'
              '</div><div>Beside</div></div><p>After</p>',
          ['Quote', 'Beside', 'After'],
        ),
        (
          '<div style="display:grid;grid-template-columns:1fr 1fr"><div '
              'class="gmail_quote" style="padding:10px;background:#eee">G1</div>'
              '<div>G2</div></div><p>After</p>',
          ['G1', 'G2', 'After'],
        ),
      ]) {
        final plain = await _layout(tester, html, texts);
        final wrapped = await _layout(
          tester,
          html,
          texts,
          handlers: const [_WrapQuote(ValueKey('quote'))],
        );
        expect(wrapped, plain, reason: html);
        expect(find.byKey(const ValueKey('quote')), findsOneWidget);
      }
    });

    testWidgets('buildDefault on a link keeps it tappable', (tester) async {
      final taps = <HtmlLinkInfo>[];
      await _pump(
        tester,
        '<p><a class="x" href="https://example.com/a">Link</a></p>',
        handlers: const [
          _PassThrough({'a'}),
        ],
        config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: taps.add)),
      );
      await tester.tapAt(_glyphs(tester, 'Link').center);
      await tester.pump(const Duration(milliseconds: 500));
      expect(taps.single.url, 'https://example.com/a');
    });

    testWidgets('buildDefault of another element is an ArgumentError', (
      tester,
    ) async {
      final errors = <Object>[];
      await _pump(
        tester,
        '<div><div class="x">Inner</div></div>',
        handlers: const [_Foreign()],
        config: HtmlRenderConfig(onError: (error, _) => errors.add(error)),
      );
      expect(tester.takeException(), isArgumentError);
      expect(errors, [isArgumentError]);
    });

    test('mapBox keeps margins, clears and the clear side', () {
      final block = BlockResult.collapsible(
        const SizedBox(height: 10),
        margins: const HtmlBlockMargins(
          top: HtmlCollapsedMargin(5),
          bottom: HtmlCollapsedMargin(7),
        ),
        clears: true,
        clearSide: 'left',
      );
      final mapped = block.mapBox((box) => KeyedSubtree(child: box));
      expect(mapped.margins, block.margins);
      expect(mapped.clears, isTrue);
      expect(mapped.clearSide, 'left');
      expect(mapped.box, isA<KeyedSubtree>());
      final plain = const BlockResult(
        SizedBox(),
      ).mapBox((box) => KeyedSubtree(child: box));
      expect(plain.widget, isA<KeyedSubtree>());
    });
  });

  group('analyses count only rendered elements', () {
    const padded = HtmlRenderConfig(fallbackHorizontalPadding: 16);

    testWidgets('an opt-out handler withholds gutters only when it renders', (
      tester,
    ) async {
      // Absent tag: the gutters stay.
      await _pump(
        tester,
        '<p>Hello</p>',
        handlers: const [_Opinionated()],
        config: padded,
      );
      expect(_glyphs(tester, 'Hello').left, 16);
      // The tag is there but matches declines: the gutters stay.
      await _pump(
        tester,
        '<p>Hello</p><div class="narrow">Box</div>',
        handlers: const [_Opinionated()],
        config: padded,
      );
      expect(_glyphs(tester, 'Hello').left, 16);
      // A hidden matching element does not count.
      await _pump(
        tester,
        '<p>Hello</p><div class="wide" style="display:none"></div>',
        handlers: const [_Opinionated()],
        config: padded,
      );
      expect(_glyphs(tester, 'Hello').left, 16);
      // A visible matching element removes them.
      await _pump(
        tester,
        '<p>Hello</p><div class="wide"></div>',
        handlers: const [_Opinionated()],
        config: padded,
      );
      expect(_glyphs(tester, 'Hello').left, 0);
    });

    Future<HtmlEmailColorDecision> decide(
      WidgetTester tester,
      String html,
    ) async {
      HtmlEmailColorDecision? decision;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: SizedBox(
            width: 400,
            child: HtmlEmailView(
              key: UniqueKey(),
              html: html,
              config: HtmlRenderConfig(
                brightness: Brightness.dark,
                handlers: const [_Opinionated()],
                onColorDecision: (value) => decision = value,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return decision!;
    }

    testWidgets('a light-only handler keeps light only what it renders', (
      tester,
    ) async {
      expect((await decide(tester, '<p>Plain text</p>')).isDark, isTrue);
      expect(
        (await decide(
          tester,
          '<p>Plain text</p><div class="narrow">Box</div>',
        )).isDark,
        isTrue,
      );
      final used = await decide(
        tester,
        '<p>Plain text</p><div class="wide"></div>',
      );
      expect(used.isDark, isFalse);
      expect(used.reason, HtmlEmailColorReason.customHandler);
    });
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

final dom.Document _document = html_parser.parse('''
<html lang="en-US"><body>
<ul id="list">
  <li id="l1" class="x">1</li><li id="l2">2</li><li id="l3" class="x">3</li>
  <li id="l4" class="x">4</li><li id="l5">5</li><li id="l6" class="x">6</li>
</ul>
<div id="mixed"><span id="s1"></span><em id="e1">a</em><span id="s2"></span><em id="e2"></em><b id="b1"> </b></div>
<p id="only"><i id="i1">only</i></p>
<div id="card"><img id="img" src="a.png"><p id="caption" class="c">text</p></div>
<div id="plain"><p id="para">text</p></div>
<section id="sec" lang="fr"><p id="fr">bonjour</p><p id="de" lang="de-CH">hallo</p></section>
<div id="rtl" dir="rtl"><p id="inherits">x</p><p id="ltr" dir="ltr">y</p></div>
<div id="auto" dir="auto">שלום</div>
<a id="link" href="https://example.com/">link</a><a id="anchor" name="top">top</a>
<form><input id="text" type="TEXT" required><input id="box" type="checkbox" checked disabled></form>
<p id="tabs" class="foo\tbar\nbaz">tabs</p>
<p id="escaped" class="sm:hidden">escaped</p>
</body></html>
''');

/// The ids of the elements [selector] matches, in document order.
List<String> _ids(String selector) {
  final parsed = CssSelector.tryParse(selector);
  expect(parsed, isNotNull, reason: selector);
  final context = CssMatchContext();
  return [
    for (final element in _document.querySelectorAll('*'))
      if (element.id.isNotEmpty && parsed!.matches(element, context))
        element.id,
  ];
}

void main() {
  group('structural pseudo-classes', () {
    for (final (selector, expected) in <(String, List<String>)>[
      ('li:first-child', ['l1']),
      ('li:last-child', ['l6']),
      ('#only > :only-child', ['i1']),
      ('li:nth-child(odd)', ['l1', 'l3', 'l5']),
      ('li:nth-child(even)', ['l2', 'l4', 'l6']),
      ('li:nth-child(-n+3)', ['l1', 'l2', 'l3']),
      ('li:nth-child(n+5)', ['l5', 'l6']),
      ('li:nth-child(+n)', ['l1', 'l2', 'l3', 'l4', 'l5', 'l6']),
      ('li:nth-child(3n - 1)', ['l2', 'l5']),
      ('li:nth-child(2n- 1)', ['l1', 'l3', 'l5']),
      ('li:nth-child(-2n+5)', ['l1', 'l3', 'l5']),
      ('li:nth-child(0n+4)', ['l4']),
      ('li:nth-child(4)', ['l4']),
      ('li:nth-last-child(2)', ['l5']),
      ('li:nth-child(2 of .x)', ['l3']),
      ('li:nth-last-child(1 of .x)', ['l6']),
      ('li:nth-child(odd of :not(.x))', ['l2']),
      ('#mixed > :first-of-type', ['s1', 'e1', 'b1']),
      ('#mixed > :last-of-type', ['s2', 'e2', 'b1']),
      ('#mixed > :only-of-type', ['b1']),
      ('#mixed > :nth-of-type(2)', ['s2', 'e2']),
      ('#mixed > :nth-last-of-type(2)', ['s1', 'e1']),
      // Whitespace text breaks :empty in Chrome.
      ('#mixed > :empty', ['s1', 's2', 'e2']),
    ]) {
      test(selector, () => expect(_ids(selector), expected));
    }

    test(':root matches the document element only', () {
      final root = CssSelector.tryParse(':root')!;
      expect(root.matches(_document.documentElement!), isTrue);
      expect(root.matches(_document.body!), isFalse);
    });
  });

  group('logical pseudo-classes', () {
    for (final (selector, expected) in <(String, List<String>)>[
      (':is(#l1, #l2)', ['l1', 'l2']),
      ('li:where(.x):not(:first-child)', ['l3', 'l4', 'l6']),
      ('li:not(.x, :last-child)', ['l2', 'l5']),
      ('li:not(#list > :nth-child(-n+4))', ['l5', 'l6']),
      // :is() and :where() forgive invalid arguments.
      ('li:is(#l2, :unknown, ::before)', ['l2']),
      (':where(:bogus)', []),
      ('div:has(> img)', ['card']),
      ('div:has(.c)', ['card']),
      ('div:has(p):not(:has(img))', ['plain', 'rtl']),
      ('img:has(+ p)', ['img']),
      ('li:has(~ #l6)', ['l1', 'l2', 'l3', 'l4', 'l5']),
      ('ul:has(> li.x + li:not(.x))', ['list']),
      ('section:has(p[lang|=de])', ['sec']),
    ]) {
      test(selector, () => expect(_ids(selector), expected));
    }
  });

  group('attribute selectors', () {
    for (final (selector, expected) in <(String, List<String>)>[
      // `type` values compare case-insensitively in HTML.
      ('input[type="text"]', ['text']),
      ('input[type="TEXT" s]', ['text']),
      ('input[type="text" s]', []),
      ('[id="LINK"]', []),
      ('[id="LINK" i]', ['link']),
      ('a[href^="https:"]', ['link']),
      (r'a[href$="/"]', ['link']),
      ('a[href*="example"]', ['link']),
      ('a[href*=""]', []),
      ('[class~="bar"]', ['tabs']),
      ('[class~="foo bar"]', []),
      ('[lang|=de]', ['de']),
      ('[*|lang|="fr"]', ['sec']),
    ]) {
      test(selector, () => expect(_ids(selector), expected));
    }
  });

  group('links, states, languages and directions', () {
    for (final (selector, expected) in <(String, List<String>)>[
      (':link', ['link']),
      (':any-link', ['link']),
      // Valid, but a static message has no history, pointer or focus.
      (':visited', []),
      ('a:hover', []),
      ('a:active', []),
      ('input:focus', []),
      ('form:focus-within', []),
      (':target', []),
      (':checked', ['box']),
      ('input:disabled', ['box']),
      ('input:enabled', ['text']),
      ('input:required', ['text']),
      ('input:read-write', ['text']),
      // :lang() inherits from ancestors and matches subtags.
      (
        'p:lang(en)',
        [
          'only', 'caption', 'para', 'inherits', 'ltr', 'tabs', 'escaped', //
        ],
      ),
      ('p:lang(fr)', ['fr']),
      ('p:lang(de, "*-CH")', ['de']),
      (':dir(rtl)', ['rtl', 'inherits', 'auto']),
      (
        'p:dir(ltr)',
        [
          'only', 'caption', 'para', 'fr', 'de', 'ltr', 'tabs', 'escaped', //
        ],
      ),
    ]) {
      test(selector, () => expect(_ids(selector), expected));
    }
  });

  group('identifiers', () {
    test('classes are split on any ASCII whitespace', () {
      expect(_ids('.foo.bar.baz'), ['tabs']);
    });

    test('escapes resolve in class and id selectors', () {
      expect(_ids(r'.sm\:hidden'), ['escaped']);
      expect(_ids(r'#\6C ink'), ['link']);
    });
  });

  group('invalid selectors drop the whole rule', () {
    for (final list in [
      'p, .1a',
      'p, > .a',
      'p, .a >',
      'p, a:unknown',
      'p, ::-moz-selection',
      'p, a::before.x',
      'p, ns|a',
      'p, :has(:has(a))',
      'p, :not()',
      'p, :nth-child(2n of)',
      'p, :nth-of-type(2 of p)',
      'p, a||b',
      'p, [x=]',
      'p, :dir()',
    ]) {
      test(list, () {
        final sheet = CssParser.parseStylesheet('$list { color: red }');
        expect(sheet.rules, isEmpty);
        expect(CssSelector.tryParseList(list), isNull);
      });
    }

    test('never-matching selectors keep their list valid', () {
      final sheet = CssParser.parseStylesheet(
        'p::before, a:hover, li::-webkit-scrollbar, #list { color: red }',
      );
      // Only #list can match; the others are valid but never match.
      expect(sheet.rules.length, 1);
      final list = _document.getElementById('list')!;
      expect(sheet.declarationsFor(list, 600).values['color'], 'red');
    });
  });

  group('specificity (Selectors Level 4)', () {
    for (final (selector, expected) in <(String, (int, int, int))>[
      ('li', (0, 0, 1)),
      ('#a.b c', (1, 1, 1)),
      (':is(#a, .b) p', (1, 0, 1)),
      (':where(#a, .b) p', (0, 0, 1)),
      (':not(#a, .b)', (1, 0, 0)),
      (':has(> .x, #y)', (1, 0, 0)),
      ('li:nth-child(2 of .x)', (0, 2, 1)),
      ('li:first-child', (0, 1, 1)),
      ('[x="y" i]', (0, 1, 0)),
      ('p::before', (0, 0, 2)),
      ('*', (0, 0, 0)),
    ]) {
      test(selector, () {
        expect(CssSelector.tryParse(selector)!.specificity, expected);
      });
    }

    test(':where() loses to a later plain type selector', () {
      final p = _document.getElementById('para')!;
      final where = CssParser.parseStylesheet(
        ':where(#plain) p { color: red } p { color: blue }',
      );
      expect(where.declarationsFor(p, 600).values['color'], 'blue');
      final isAny = CssParser.parseStylesheet(
        ':is(#plain) p { color: red } p { color: blue }',
      );
      expect(isAny.declarationsFor(p, 600).values['color'], 'red');
    });
  });

  testWidgets('Level 4 selectors style a rendered message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: HtmlEmailView(
              html: r'''
<style>
  .sm\:hidden { display: none }
  li:nth-child(2 of .row) { height: 40px; background: #ff0000 }
  ul:has(> .row) li:not(.row) { display: none }
</style>
<p class="sm:hidden">Hidden text</p>
<ul><li class="row">A</li><li>Gone</li><li class="row">B</li></ul>''',
              config: const HtmlRenderConfig(enableTextSelection: false),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('Hidden text'), findsNothing);
    expect(find.textContaining('Gone'), findsNothing);
    expect(find.textContaining('B'), findsOneWidget);
    // Chrome: the second `.row` item (B) is 40px tall with a red background.
    final red = tester.getRect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xffff0000),
      ),
    );
    expect(red.height, 40);
  });
}

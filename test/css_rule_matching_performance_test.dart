import 'dart:ui' show Brightness;

import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_native_html/src/css/css_stylesheet.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'support/perf_budget.dart';

/// Every element below `<body>`, in document order.
List<dom.Element> _elements(dom.Document document) =>
    document.body!.querySelectorAll('*');

/// The selector-match steps charged while cascading every element of
/// [document] against [sheet].
int _visitsFor(CssStylesheet sheet, dom.Document document) {
  final context = CssMatchContext(maxVisits: 1 << 40);
  const environment = CssMediaEnvironment(width: 600);
  for (final element in _elements(document)) {
    sheet.declarationsIn(element, environment, matchContext: context);
  }
  return context.visits;
}

/// [depth] nested `<div class="d">`, each with a `<span>` leaf beside the
/// next level.
dom.Document _deep(int depth) {
  final html = StringBuffer('<div class="root">');
  for (var i = 0; i < depth; i++) {
    html.write('<div class="d l${i % 7}"><span class="leaf">x</span>');
  }
  html
    ..write('</div>' * depth)
    ..write('</div>');
  return html_parser.parse(html.toString());
}

/// Descendant and child selectors that real templates use. None needs a
/// walk to the top of the tree: either the ancestor filter rejects them or
/// a nearby ancestor completes the match.
const _deepSheet = '''
.missing .d { color: red }
section div { color: red }
.missing span.leaf { color: red }
table td .leaf { color: red }
.d > .leaf { font-weight: bold }
div.d div.d { margin-top: 1px }
.l3 + .d { padding: 1px }
.l1 .l2 .l3 .missing { color: red }
.d .d .d > .leaf { font-style: italic }
.l0 ~ .d { color: blue }
:not(.missing) > span { color: green }
''';

void main() {
  test('5k rules x 5k elements resolve within budget', () {
    final css = StringBuffer();
    for (var i = 0; i < 5000; i++) {
      css.write(switch (i ~/ 1000) {
        0 || 1 =>
          '.c$i { color: #${(i * 2654435761 % 0xffffff).toRadixString(16).padLeft(6, '0')} }\n',
        2 => '#e${i - 2000} { margin-top: 1px }\n',
        3 => '.c${i - 3000} .s${i % 50} { font-weight: bold }\n',
        _ =>
          i < 4900
              ? '.wrap > p.c${i - 4000} { padding: 1px }\n'
              : '[data-k="$i"] { color: red }\n',
      });
    }
    final html = StringBuffer('<div class="wrap">');
    for (var i = 0; i < 2500; i++) {
      html.write(
        '<p id="e$i" class="c$i k" data-k="${4900 + i % 200}">'
        '<span class="s${i % 50}">x</span></p>',
      );
    }
    html.write('</div>');
    final document = html_parser.parse(html.toString());

    final watch = Stopwatch()..start();
    final sheet = CssParser.parseStylesheet(css.toString());
    final parsed = watch.elapsed;
    expect(sheet.rules, hasLength(5000));
    final context = CssMatchContext(maxVisits: 1 << 40);
    final resolver = StyleResolver(
      stylesheet: sheet,
      rootStyle: const HtmlStyle(fontSize: 16),
      availableWidth: 600,
      brightness: Brightness.light,
      matchContext: context,
    );
    final elements = _elements(document);
    expect(elements.length, greaterThanOrEqualTo(5000));
    void visit(dom.Element element, HtmlStyle inherited) {
      final style = resolver.resolve(element, inherited);
      for (final child in element.children) {
        visit(child, style.inheritedOnly());
      }
    }

    visit(document.body!, const HtmlStyle(fontSize: 16));
    watch.stop();
    // Each element only tries the rules of its own id, classes and tag plus
    // the 100 universal attribute rules, two steps each (the candidate and
    // its compound selector): about 220 steps, not 10000.
    expect(context.visits, lessThan(elements.length * 240));
    expect(
      watch.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 1500))),
      reason:
          'parse ${parsed.inMilliseconds} ms, total '
          '${watch.elapsedMilliseconds} ms',
    );
    // Spot-check the cascade.
    final p = document.getElementById('e7')!;
    final decls = sheet.declarationsFor(p, 600).values;
    expect(decls['margin-top'], '1px');
    expect(decls['padding-top'], '1px');
  }, tags: [perfTag]);

  test('descendant matching in a deep document stays linear', () {
    final sheet = CssParser.parseStylesheet(_deepSheet);
    final small = _visitsFor(sheet, _deep(400));
    final large = _visitsFor(sheet, _deep(800));
    // Walking every ancestor per element (no ancestor filter) would make
    // the larger document cost about four times as much.
    expect(large / small, lessThan(2.2), reason: '$small -> $large');
    // A small constant number of steps per element and rule.
    expect(large, lessThan(1600 * 20));
  });

  test('a deep document resolves within budget', () {
    final sheet = CssParser.parseStylesheet(_deepSheet);
    final document = _deep(3000);
    final watch = Stopwatch()..start();
    final visits = _visitsFor(sheet, document);
    watch.stop();
    expect(visits, lessThan(6000 * 20));
    expect(
      watch.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 1500))),
    );
  }, tags: [perfTag]);

  test('structural pseudo-classes on 5k siblings stay linear', () {
    final html = StringBuffer('<ul>');
    for (var i = 0; i < 5000; i++) {
      html.write('<li class="${i.isEven ? 'x' : 'y'}">$i</li>');
    }
    html.write('</ul>');
    final document = html_parser.parse(html.toString());
    final sheet = CssParser.parseStylesheet('''
li:first-child { color: red }
li:last-child { color: red }
li:only-child { color: red }
li:nth-child(3n+1) { color: red }
li:nth-last-child(2) { color: red }
li:nth-of-type(2n) { color: red }
li:last-of-type { color: red }
li:only-of-type { color: red }
li:nth-child(2n of .x) { color: red }
li:nth-last-child(1 of .y) { color: red }
li:empty { color: red }
''');
    final watch = Stopwatch()..start();
    final visits = _visitsFor(sheet, document);
    watch.stop();
    // Sibling positions, type counts and `of S` positions are computed once
    // per parent: two steps per rule and element, plus the `of S` tests.
    expect(visits, lessThan(5000 * 30));
    expect(
      watch.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 1000))),
    );
  }, tags: [perfTag]);

  test(':has() costs O(document) for descendant arguments', () {
    int visits(int depth) => _visitsFor(
      CssParser.parseStylesheet(
        'div:has(.leaf) { color: red } div:has(.missing) { color: blue } '
        'div:has(> span) { margin: 0 }',
      ),
      _deep(depth),
    );
    final small = visits(400);
    final large = visits(800);
    // Without the per-element memo every div would search its whole
    // subtree: quadratic in the depth.
    expect(large / small, lessThan(2.2), reason: '$small -> $large');
  });

  test('elements with many classes are matched without re-splitting', () {
    final classes = [for (var i = 0; i < 60; i++) 'k$i'].join('\t');
    final html = StringBuffer();
    for (var i = 0; i < 2000; i++) {
      html.write('<p class="$classes\nlast">x</p>');
    }
    final document = html_parser.parse(html.toString());
    final css = StringBuffer();
    for (var i = 0; i < 60; i++) {
      css.write('.k$i.k${59 - i}.last { margin-top: ${i}px }\n');
    }
    final sheet = CssParser.parseStylesheet(css.toString());
    final watch = Stopwatch()..start();
    final visits = _visitsFor(sheet, document);
    watch.stop();
    // Each element tries each rule once, through the bucket of its first
    // class: two steps (the candidate and its compound selector).
    expect(visits, 2000 * 60 * 2);
    expect(
      watch.elapsed,
      lessThan(perfBudget(const Duration(milliseconds: 1000))),
    );
    expect(
      sheet.declarationsFor(document.querySelector('p')!, 600).values,
      containsPair('margin-top', '59px'),
    );
  }, tags: [perfTag]);

  group('dark-scheme styles', () {
    final document = _deep(300);

    test('cost nothing when the stylesheet has no dark rules', () {
      final sheet = CssParser.parseStylesheet(
        '$_deepSheet @media (max-width: 600px) { .d { color: red } }',
      );
      final context = CssMatchContext();
      final resolver = StyleResolver(
        stylesheet: sheet,
        rootStyle: const HtmlStyle(fontSize: 16),
        availableWidth: 500,
        brightness: Brightness.dark,
        matchContext: context,
      );
      for (final element in _elements(document)) {
        expect(resolver.hasDarkStylesFor(element), isFalse);
      }
      expect(context.visits, 0);
    });

    test('cost nothing when dark rules apply in both schemes', () {
      final sheet = CssParser.parseStylesheet(
        '@media (prefers-color-scheme: dark), (prefers-color-scheme: light) '
        '{ .d { color: red } }',
      );
      final context = CssMatchContext();
      for (final element in _elements(document)) {
        expect(
          sheet.hasDarkStylesFor(element, 500, matchContext: context),
          isFalse,
        );
      }
      expect(context.visits, 0);
    });

    test('only try the dark-only rules', () {
      final sheet = CssParser.parseStylesheet(
        '$_deepSheet @media (prefers-color-scheme: dark) '
        '{ .leaf { color: white } }',
      );
      final context = CssMatchContext();
      var dark = 0;
      final elements = _elements(document);
      for (final element in elements) {
        if (sheet.hasDarkStylesFor(element, 500, matchContext: context)) {
          dark++;
        }
      }
      expect(dark, 300);
      // One candidate rule per leaf; the divs have no candidate.
      expect(context.visits, lessThan(300 * 3));
    });
  });
}

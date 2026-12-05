import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_native_html/src/css/css_stylesheet.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'support/perf_budget.dart';

// The style resolver's caches, measured with deterministic counters
// (StyleResolverStats). Each expectation is one the previous single-slot,
// match-every-element resolver exceeded by far more than 10x.

StyleResolver _resolver(
  CssStylesheet sheet, {
  double width = 400,
  int maxVisits = 2000000,
}) => StyleResolver(
  stylesheet: sheet,
  rootStyle: const HtmlStyle(fontSize: 16),
  availableWidth: width,
  matchContext: CssMatchContext(maxVisits: maxVisits),
  media: CssMediaEnvironment.fallback(width),
);

/// Resolves every element of [root]'s subtree as the builder does.
void _resolveTree(StyleResolver resolver, dom.Element root) {
  void visit(dom.Element element, HtmlStyle inherited) {
    final style = resolver.resolve(element, inherited);
    for (final child in element.children) {
      visit(child, style.inheritedOnly());
    }
  }

  visit(root, resolver.rootStyle.inheritedOnly());
}

/// The `<body>` and `<html>` the parser adds: the custom properties of the
/// resolved elements inherit from them, so they are matched too.
const _ancestors = 2;

String _list(int items, {String attributes = 'class="item"'}) =>
    '<ul>${List.filled(items, '<li $attributes>Item</li>').join()}</ul>';

void main() {
  group('memo', () {
    test('equal inherited styles hit the cache', () {
      final document = html_parser.parse('<p class="a">x</p>');
      final p = document.querySelector('p')!;
      final resolver = _resolver(CssParser.parseStylesheet('.a{color:red}'));
      // Handlers derive inherited styles of their own: equal values in new
      // objects. The old cache compared identities and recomputed each.
      for (var i = 0; i < 1000; i++) {
        final inherited = HtmlStyle(
          fontSize: 16,
          color: const Color(0xff333333),
          margin: CssEdges(top: CssLength(i.toDouble(), CssLengthUnit.px)),
        ).inheritedOnly();
        resolver.resolve(p, inherited);
      }
      expect(resolver.stats.computedStyles, 1);
      expect(resolver.stats.cacheHits, 999);
    });

    test('alternating inherited styles keep their entries', () {
      final document = html_parser.parse('<p>x</p>');
      final p = document.querySelector('p')!;
      final resolver = _resolver(CssParser.parseStylesheet(''));
      const a = HtmlStyle(fontSize: 16);
      const b = HtmlStyle(fontSize: 20);
      final results = <double?>[];
      for (var i = 0; i < 1000; i++) {
        results.add(resolver.resolve(p, i.isEven ? a : b).fontSize);
      }
      // The single slot thrashed: 1000 computations.
      expect(resolver.stats.computedStyles, 2);
      expect(results.take(2), [16, 20]);
      expect(results.toSet(), {16.0, 20.0});
    });

    test('computed declarations are memoized per element', () {
      final document = html_parser.parse(
        '<p style="--c:#ff0000;color:var(--c)">x</p>',
      );
      final p = document.querySelector('p')!;
      final resolver = _resolver(CssParser.parseStylesheet(''));
      final first = resolver.computedDeclarationsFor(p);
      expect(first['color'], '#ff0000');
      expect(identical(resolver.computedDeclarationsFor(p), first), isTrue);
      expect(() => first['color'] = 'blue', throwsUnsupportedError);
    });
  });

  group('style sharing', () {
    final sheet = CssParser.parseStylesheet(
      'ul .item{color:#123456} li{padding:2px} '
      '${List.generate(200, (i) => '.unused$i{color:red}').join(' ')}',
    );

    test('identical siblings share one match and one computation', () {
      final document = html_parser.parse(_list(2000));
      final resolver = _resolver(sheet);
      _resolveTree(resolver, document.querySelector('ul')!);
      // One match for the list, one for the 2000 items.
      expect(resolver.stats.selectorMatches, 2 + _ancestors);
      expect(resolver.stats.computedStyles, 2);
      expect(resolver.stats.sharedStyles, 1999);
      final items = document.querySelectorAll('li');
      // A handler asking for an item's declarations gets the shared match.
      expect(
        resolver.sheetDeclarationsFor(items[7]).values['color'],
        '#123456',
      );
      expect(resolver.stats.sharedDeclarations, 1);
      expect(resolver.stats.selectorMatches, 2 + _ancestors);
      final last = resolver.resolve(
        items.last,
        resolver
            .resolve(document.querySelector('ul')!, const HtmlStyle())
            .inheritedOnly(),
      );
      expect(last.color, const Color(0xff123456));
    });

    test('siblings with other attributes or an id are matched alone', () {
      final document = html_parser.parse(
        '<ul>${List.generate(50, (i) => '<li class="item" data-i="$i">x</li>').join()}'
        '${List.generate(50, (i) => '<li class="item" id="i$i">x</li>').join()}</ul>',
      );
      final resolver = _resolver(sheet);
      _resolveTree(resolver, document.querySelector('ul')!);
      expect(resolver.stats.selectorMatches, 101 + _ancestors);
      expect(resolver.stats.sharedDeclarations, 0);
    });

    test('positional selectors turn sharing off', () {
      final positional = CssParser.parseStylesheet(
        'li:nth-child(2n){color:#ff0000} li{color:#0000ff}',
      );
      expect(positional.dependsOnPositionOrContent, isTrue);
      expect(sheet.dependsOnPositionOrContent, isFalse);
      for (final css in [
        'li + li{color:red}',
        'li ~ li{color:red}',
        'li:first-child{color:red}',
        'li:not(:last-child){color:red}',
        'li:empty{color:red}',
        'ul:has(> li){color:red}',
        'li:only-of-type{color:red}',
      ]) {
        expect(
          CssParser.parseStylesheet(css).dependsOnPositionOrContent,
          isTrue,
          reason: css,
        );
      }
      final document = html_parser.parse(_list(10, attributes: ''));
      final resolver = _resolver(positional);
      _resolveTree(resolver, document.querySelector('ul')!);
      expect(resolver.stats.selectorMatches, 11 + _ancestors);
      final items = document.querySelectorAll('li');
      final ul = resolver.resolve(
        document.querySelector('ul')!,
        const HtmlStyle(),
      );
      expect(
        resolver.resolve(items[1], ul.inheritedOnly()).color,
        const Color(0xffff0000),
      );
      expect(
        resolver.resolve(items[2], ul.inheritedOnly()).color,
        const Color(0xff0000ff),
      );
    });

    test('dir=auto siblings are styled from their own text', () {
      final document = html_parser.parse(
        '<div><p dir="auto">Hello</p><p dir="auto">שלום</p></div>',
      );
      final resolver = _resolver(CssParser.parseStylesheet('p{margin:0}'));
      final div = resolver.resolve(
        document.querySelector('div')!,
        const HtmlStyle(),
      );
      final ps = document.querySelectorAll('p');
      expect(
        resolver.resolve(ps[0], div.inheritedOnly()).textDirection,
        TextDirection.ltr,
      );
      expect(
        resolver.resolve(ps[1], div.inheritedOnly()).textDirection,
        TextDirection.rtl,
      );
    });

    test('a large list resolves within a time budget', () {
      final document = html_parser.parse(_list(20000));
      final resolver = _resolver(sheet);
      final watch = Stopwatch()..start();
      _resolveTree(resolver, document.querySelector('ul')!);
      watch.stop();
      // Matching 202 rules for each of 20000 items took seconds in debug
      // mode; sharing leaves a cache lookup per item.
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 3000)).inMilliseconds),
      );
      expect(resolver.stats.selectorMatches, 2 + _ancestors);
    }, tags: [perfTag]);
  });

  group('cascade reuse across builds', () {
    const css =
        '.a{color:#111111} @media (max-width: 500px){.a{color:#222222}}';

    test('a width in the same breakpoint interval matches nothing', () {
      final sheet = CssParser.parseStylesheet(css);
      final document = html_parser.parse(
        '<div>${List.generate(300, (i) => '<p class="a" data-i="$i">x</p>').join()}</div>',
      );
      final root = document.querySelector('div')!;
      final first = _resolver(sheet, width: 400);
      _resolveTree(first, root);
      expect(first.stats.selectorMatches, 301 + _ancestors);
      // 401px selects the same @media rules: the cascade is reused.
      final second = _resolver(sheet, width: 401);
      _resolveTree(second, root);
      expect(second.stats.selectorMatches, 0);
      expect(second.stats.reusedCascades, 301 + _ancestors);
      final p = document.querySelector('p')!;
      final style = second.resolve(
        p,
        second.resolve(root, const HtmlStyle()).inheritedOnly(),
      );
      expect(style.color, const Color(0xff222222));
    });

    test('crossing a breakpoint matches again', () {
      final sheet = CssParser.parseStylesheet(css);
      final document = html_parser.parse('<div><p class="a">x</p></div>');
      final root = document.querySelector('div')!;
      _resolveTree(_resolver(sheet, width: 400), root);
      final wide = _resolver(sheet, width: 600);
      _resolveTree(wide, root);
      expect(wide.stats.selectorMatches, 2 + _ancestors);
      final style = wide.resolve(
        document.querySelector('p')!,
        wide.resolve(root, const HtmlStyle()).inheritedOnly(),
      );
      expect(style.color, const Color(0xff111111));
      // And back inside the first interval: still remembered.
      final narrow = _resolver(sheet, width: 450);
      _resolveTree(narrow, root);
      expect(narrow.stats.selectorMatches, 0);
    });
  });

  group('match budget', () {
    test('elements styled before the budget ran out keep their rules', () {
      final sheet = CssParser.parseStylesheet(
        'p{color:#ff0000} ${List.generate(50, (i) => 'p[data-x="$i"]{color:blue}').join(' ')}',
      );
      final document = html_parser.parse(
        '<div>${List.generate(40, (i) => '<p class="k$i" style="font-size:${10 + i}px">x</p>').join()}</div>',
      );
      final resolver = _resolver(sheet, maxVisits: 300);
      final root = document.querySelector('div')!;
      final div = resolver.resolve(root, const HtmlStyle());
      final styles = [
        for (final p in document.querySelectorAll('p'))
          resolver.resolve(p, div.inheritedOnly()),
      ];
      expect(resolver.matchLimitReached, isA<CssMatchLimitException>());
      final styled = styles.where((s) => s.color == const Color(0xffff0000));
      // Some paragraphs were matched before the limit, the rest were not,
      // and every paragraph kept its inline font size.
      expect(styled, isNotEmpty);
      expect(styled.length, lessThan(styles.length));
      expect(styles.first.color, const Color(0xffff0000));
      expect(styles.last.color, isNot(const Color(0xffff0000)));
      for (var i = 0; i < styles.length; i++) {
        expect(styles[i].fontSize, 10.0 + i);
      }
    });

    test('a resolver that must not degrade throws', () {
      final sheet = CssParser.parseStylesheet('p{color:red}');
      final document = html_parser.parse('<p>x</p><p class="y">y</p>');
      final resolver = StyleResolver(
        stylesheet: sheet,
        rootStyle: const HtmlStyle(),
        availableWidth: 400,
        matchContext: CssMatchContext(maxVisits: 1),
        degradeOnMatchLimit: false,
      );
      expect(() {
        for (final p in document.querySelectorAll('p')) {
          resolver.resolve(p, const HtmlStyle());
        }
      }, throwsA(isA<CssMatchLimitException>()));
    });

    testWidgets('the view keeps early rules and reports the limit', (
      tester,
    ) async {
      final errors = <Object>[];
      final rows = List.generate(
        60,
        (i) => '<p class="r$i" style="font-size:12px">Row $i</p>',
      ).join();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(
              child: HtmlEmailView(
                html:
                    '<style>p{color:#ff0000} '
                    '${List.generate(40, (i) => 'p[data-z="$i"]{color:blue}').join(' ')}'
                    '</style>$rows',
                config: HtmlRenderConfig(
                  enableTextSelection: false,
                  maxCssMatchVisits: 600,
                  onError: (error, _) => errors.add(error),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(errors.whereType<CssMatchLimitException>(), isNotEmpty);
      TextStyle styleOf(String text) {
        TextStyle? found;
        for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
          rich.text.visitChildren((span) {
            if (span is TextSpan && span.text == text) found = span.style;
            return true;
          });
        }
        return found!;
      }

      // Chrome would colour every row; past the budget the later rows keep
      // only their inline style.
      expect(styleOf('Row 0').color, const Color(0xffff0000));
      expect(styleOf('Row 59').color, isNot(const Color(0xffff0000)));
      expect(styleOf('Row 59').fontSize, 12);
    });

    testWidgets('a degraded message looks the same on every rebuild', (
      tester,
    ) async {
      final errors = <Object>[];
      final rows = List.generate(
        60,
        (i) => '<p class="r$i" style="font-size:12px">Row $i</p>',
      ).join();
      Widget view(Color linkColor) => MaterialApp(
        home: Material(
          child: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: HtmlEmailView(
                html:
                    '<style>p{color:#ff0000} '
                    '${List.generate(40, (i) => 'p[data-z="$i"]{color:blue}').join(' ')}'
                    '</style>$rows',
                config: HtmlRenderConfig(
                  enableTextSelection: false,
                  maxCssMatchVisits: 600,
                  linkColor: linkColor,
                  onError: (error, _) => errors.add(error),
                ),
              ),
            ),
          ),
        ),
      );
      int redRows() {
        var count = 0;
        for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
          rich.text.visitChildren((span) {
            if (span is TextSpan &&
                (span.text ?? '').startsWith('Row ') &&
                span.style?.color == const Color(0xffff0000)) {
              count++;
            }
            return true;
          });
        }
        return count;
      }

      await tester.pumpWidget(view(const Color(0xff000001)));
      final first = redRows();
      expect(first, inInclusiveRange(1, 59));
      for (var i = 2; i <= 4; i++) {
        await tester.pumpWidget(view(Color(0xff000000 + i)));
        expect(redRows(), first, reason: 'build $i');
      }
      expect(errors.whereType<CssMatchLimitException>(), hasLength(4));
    });
  });
}

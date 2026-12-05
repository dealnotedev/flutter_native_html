import 'package:flutter_native_html/src/css/css_parser.dart';
import 'package:flutter_native_html/src/css/css_selector.dart';
import 'package:flutter_native_html/src/css/css_variables.dart';
import 'package:flutter_native_html/src/css/html_style.dart';
import 'package:flutter_native_html/src/css/style_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'support/perf_budget.dart';

/// A font stack of exactly [length] characters.
String _stack(int length) {
  final buffer = StringBuffer('"Example Sans"');
  while (buffer.length < length) {
    buffer.write(', f${buffer.length}');
  }
  return buffer.toString().substring(0, length);
}

({
  StyleResolver resolver,
  List<dom.Element> paragraphs,
  CssMatchContext context,
})
_document(String css, int paragraphs) {
  final document = html_parser.parse('<div>${'<p>x</p>' * paragraphs}</div>');
  final context = CssMatchContext();
  final resolver = StyleResolver(
    stylesheet: CssParser.parseStylesheet(css),
    rootStyle: const HtmlStyle(),
    matchContext: context,
  );
  final result = (
    resolver: resolver,
    paragraphs: document.querySelectorAll('p'),
    context: context,
  );
  // Selector matching is not what these tests measure.
  for (final p in result.paragraphs) {
    resolver.sheetDeclarationsFor(p);
  }
  return result;
}

/// Runs [css] over a smaller document first, so a timed run measures the
/// substitution work rather than JIT warm-up.
void _warmUp(String css) {
  final doc = _document(css, 1000);
  doc.paragraphs.forEach(doc.resolver.computedDeclarationsFor);
}

void main() {
  test('values without var( are returned untouched and uncharged', () {
    final variables = CssVariables({'--a': 'red'});
    final value = 'x' * 50000;
    expect(identical(variables.resolve(value), value), isTrue);
    expect(variables.budget.spentCharacters, 0);
  });

  test('a custom property longer than maxValueLength is invalid', () {
    final long = 'a' * (CssVariables.maxValueLength + 1);
    final atLimit = 'b' * CssVariables.maxValueLength;
    final variables = CssVariables({'--long': long, '--ok': atLimit});
    expect(variables.lookup('--long'), isNull);
    // Invalid at computed-value time: var() falls back.
    expect(variables.resolve('var(--long, serif)'), ' serif');
    expect(variables.resolve('var(--long)'), isNull);
    expect(variables.lookup('--ok'), atLimit);
  });

  test('a substitution that grows past maxValueLength is invalid', () {
    final half = 'c' * (CssVariables.maxValueLength ~/ 2 + 1);
    final variables = CssVariables({
      '--half': half,
      '--double': 'var(--half)var(--half)',
    });
    expect(variables.lookup('--half'), half);
    expect(variables.lookup('--double'), isNull);
  });

  test('the budget is charged once per distinct value and scope', () {
    final root = CssVariables({'--c': 'blue'});
    final child = CssVariables(const {}, root);
    expect(child.budget, same(root.budget));
    expect(child.resolve('var(--c)'), 'blue');
    final spent = root.budget.spentCharacters;
    expect(spent, greaterThan(0));
    // Same scope (the child declares nothing): served from the cache.
    expect(root.resolve('var(--c)'), 'blue');
    expect(child.resolve('var(--c)'), 'blue');
    expect(root.budget.spentCharacters, spent);
  });

  test('a spent budget drops further substitutions', () {
    final budget = CssSubstitutionBudget(maxCharacters: 10);
    final variables = CssVariables({'--c': '12345', '--d': '1'}, null, budget);
    expect(variables.resolve('a var(--c)'), 'a 12345');
    expect(budget.spentCharacters, 7);
    expect(variables.resolve('b var(--c)'), isNull);
    expect(budget.spentCharacters, 7);
    // A refused charge leaves room for a smaller value.
    expect(variables.resolve('var(--d)'), '1');
    expect(budget.spentCharacters, 8);
  });

  test('10k elements sharing one var() substitute it once', () {
    final stack = _stack(4000);
    final css = ':root{--stack:$stack} p{font-family:Example, var(--stack)}';
    _warmUp(css);
    final doc = _document(css, 10000);
    final watch = Stopwatch()..start();
    final families = [
      for (final p in doc.paragraphs)
        doc.resolver.computedDeclarationsFor(p)['font-family'],
    ];
    watch.stop();
    expect(families.toSet(), {'Example, $stack'});
    // Substituting per element, as before, charged 10k × ~4 KB = ~40M
    // characters; the scope cache charges the value once.
    expect(
      doc.context.substitutionBudget.spentCharacters,
      lessThan(2 * (stack.length + 20)),
    );
    expect(
      watch.elapsedMilliseconds,
      lessThan(perfBudget(const Duration(milliseconds: 200)).inMilliseconds),
    );
  }, tags: [perfTag]);

  test('per-document budget bounds 10k elements that each declare tokens', () {
    final stack = _stack(4000);
    final css = ':root{--stack:$stack} p{--own:1; font-family:var(--stack)}';
    _warmUp(css);
    final doc = _document(css, 10000);
    final watch = Stopwatch()..start();
    var resolved = 0;
    for (final p in doc.paragraphs) {
      if (doc.resolver.computedDeclarationsFor(p)['font-family'] == stack) {
        resolved++;
      }
    }
    watch.stop();
    final budget = doc.context.substitutionBudget;
    expect(budget.spentCharacters, lessThanOrEqualTo(budget.maxCharacters));
    // Early elements substitute normally; the rest are dropped once the
    // document budget (8M characters) is spent instead of building ~40M.
    expect(resolved, greaterThan(1000));
    expect(resolved, lessThan(10000));
    expect(
      resolved,
      CssSubstitutionBudget.defaultMaxCharacters ~/ stack.length,
    );
    expect(
      watch.elapsedMilliseconds,
      lessThan(perfBudget(const Duration(milliseconds: 200)).inMilliseconds),
    );
  }, tags: [perfTag]);

  test('elements repeating their parent’s tokens share its substitutions', () {
    // Utility frameworks put the same custom properties on every element
    // (`*{--tw-…}`); each element then resolves exactly like its parent.
    final doc = _document(
      '*{--tw-a:1;--tw-b:red;--tw-c:var(--tw-b)} p{color:var(--tw-c)}',
      10000,
    );
    final colors = {
      for (final p in doc.paragraphs)
        doc.resolver.computedDeclarationsFor(p)['color'],
    };
    expect(colors, {'red'});
    // `--tw-c` once (3) and `color` once (3), not once per element.
    expect(doc.context.substitutionBudget.spentCharacters, 6);
  });

  test('shared scopes keep inherit and override semantics', () {
    final root = CssVariables({'--a': 'blue', '--b': 'var(--a)'});
    final same = CssVariables({'--a': 'blue', '--b': 'var(--a)'}, root);
    final inherit = CssVariables({'--a': 'inherit'}, same);
    final inheritAgain = CssVariables({'--a': 'inherit'}, inherit);
    final override = CssVariables({'--a': 'red'}, inheritAgain);
    expect(same.lookup('--b'), 'blue');
    expect(inheritAgain.lookup('--a'), 'blue');
    expect(inheritAgain.resolve('var(--b) var(--a)'), 'blue blue');
    expect(override.resolve('var(--a) var(--b)'), 'red blue');
    expect(
      CssVariables({'--b': 'var(--a)'}, override).resolve('var(--b)'),
      'red',
    );
  });

  test('resolvers sharing a match context share its budget', () {
    final document = html_parser.parse('<p class="a">x</p><p class="b">y</p>');
    final context = CssMatchContext(maxSubstitutedCharacters: 6);
    final stylesheet = CssParser.parseStylesheet(
      ':root{--c:red} .a{color:var(--c)} .b{background-color:var(--c)}',
    );
    StyleResolver resolver() => StyleResolver(
      stylesheet: stylesheet,
      rootStyle: const HtmlStyle(),
      matchContext: context,
    );
    final first = resolver();
    final second = resolver();
    expect(
      first.computedDeclarationsFor(document.querySelector('.a')!)['color'],
      'red',
    );
    expect(context.substitutionBudget.spentCharacters, 3);
    expect(
      second.computedDeclarationsFor(
        document.querySelector('.b')!,
      )['background-color'],
      'red',
    );
    expect(context.substitutionBudget.spentCharacters, 6);
    // The shared budget is spent: a third substitution is dropped.
    final third = CssParser.parseStylesheet(
      ':root{--d:blue} p{color:var(--d)}',
    );
    final dropped = StyleResolver(
      stylesheet: third,
      rootStyle: const HtmlStyle(),
      matchContext: context,
    );
    // A refused substitution is invalid at computed-value time, so the
    // property is `unset` (inherited for color), not the UA value.
    expect(
      dropped.computedDeclarationsFor(document.querySelector('.a')!)['color'],
      'unset',
    );
  });
}

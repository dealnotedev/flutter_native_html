import 'package:html/dom.dart' as dom;

import '../parsing/html_content_limit.dart';
import 'css_scanner.dart';
import 'css_variables.dart';

/// Combinator between two compound selectors.
enum CssCombinator { descendant, child, adjacentSibling, generalSibling }

/// An attribute selector operator. `[attr]` is [exists]; the rest take a value.
enum CssAttrOp {
  exists,
  equals,
  includesWord,
  dashMatch,
  prefix,
  suffix,
  contains,
}

/// A single attribute selector, e.g. `[class="cell"]` or `[data-x^="on"]`.
class CssAttrSelector {
  CssAttrSelector(this.name, this.op, this.value);

  final String name; // lower-cased attribute name
  final CssAttrOp op;
  final String? value;

  bool matches(dom.Element element) {
    final actual = element.attributes[name];
    if (actual == null) return false;
    final v = value ?? '';
    switch (op) {
      case CssAttrOp.exists:
        return true;
      case CssAttrOp.equals:
        return actual == v;
      case CssAttrOp.includesWord:
        return v.isNotEmpty && _containsWord(actual, v);
      case CssAttrOp.dashMatch:
        return actual == v || actual.startsWith('$v-');
      case CssAttrOp.prefix:
        return v.isNotEmpty && actual.startsWith(v);
      case CssAttrOp.suffix:
        return v.isNotEmpty && actual.endsWith(v);
      case CssAttrOp.contains:
        return v.isNotEmpty && actual.contains(v);
    }
  }

  /// Whether [word] is one of the whitespace-separated words of [list],
  /// without allocating the split list on every match.
  static bool _containsWord(String list, String word) {
    final n = list.length;
    var i = 0;
    while (i < n) {
      while (i < n && isRegExpSpace(list.codeUnitAt(i))) {
        i++;
      }
      final start = i;
      while (i < n && !isRegExpSpace(list.codeUnitAt(i))) {
        i++;
      }
      if (i - start == word.length && list.startsWith(word, start)) return true;
    }
    return false;
  }
}

/// A compound selector: an optional type/`*`, optional id, zero or more
/// classes, and zero or more attribute selectors — e.g. `td.cell[class="x"]`.
class CssCompoundSelector {
  CssCompoundSelector({
    this.tag,
    this.id,
    Set<String>? classes,
    List<CssAttrSelector>? attrs,
    this.firstChild = false,
    this.lastChild = false,
    this.link = false,
    this.root = false,
    this.nthChild,
    this.not,
    List<CssCompoundSelector>? nots,
  }) : classes = classes ?? <String>{},
       attrs = attrs ?? const [],
       nots = nots ?? (not == null ? const [] : [not]);

  final String? tag; // lowercase, or null / '*' for universal
  final String? id;
  final Set<String> classes;
  final List<CssAttrSelector> attrs;
  final bool firstChild;
  final bool lastChild;
  final bool link;
  final bool root;
  final String? nthChild;

  /// The first `:not()` argument, or null; see [nots] for all of them.
  final CssCompoundSelector? not;

  /// Every `:not()` argument (`p:not(.a):not(.b)`); a matching element must
  /// match none of them.
  final List<CssCompoundSelector> nots;

  /// [nthChild] parsed once into its `(a, b)` terms, or null when invalid.
  late final (int, int)? _nthTerms = nthChild == null
      ? null
      : _parseNth(nthChild!);

  bool matches(dom.Element element, [CssMatchContext? context]) {
    context?.visit();
    if (root && element.parent != null) return false;
    if (tag != null && tag != '*') {
      if ((element.localName ?? '').toLowerCase() != tag) return false;
    }
    if (id != null && element.id != id) return false;
    // Email rendering has no visited-history state. Hyperlinks use :link;
    // hover/active/visited selectors remain outside this static subset.
    if (link &&
        (!(const {'a', 'area'}.contains(element.localName)) ||
            !element.attributes.containsKey('href'))) {
      return false;
    }
    for (final c in classes) {
      if (!element.classes.contains(c)) return false;
    }
    for (final a in attrs) {
      if (!a.matches(element)) return false;
    }
    final siblings = element.parent?.children;
    if (firstChild &&
        (siblings == null || siblings.isEmpty || siblings.first != element)) {
      return false;
    }
    if (lastChild &&
        (siblings == null || siblings.isEmpty || siblings.last != element)) {
      return false;
    }
    if (nthChild != null) {
      if (siblings == null) return false;
      final terms = _nthTerms;
      if (terms == null) return false;
      final index = context?.position(element) ?? siblings.indexOf(element) + 1;
      if (!_matchesNth(terms, index)) return false;
    }
    for (final excluded in nots) {
      if (excluded.matches(element, context)) return false;
    }
    return true;
  }

  /// Parses a CSS `An+B` micro-syntax expression (`2n`, `2n+1`, `odd`,
  /// `even`, `3`, `-n+3`, …) into its `(a, b)` terms, or null when invalid.
  static (int, int)? _parseNth(String raw) {
    final expr = raw.trim().toLowerCase().replaceAll(' ', '');
    int a;
    int b;
    if (expr == 'odd') {
      a = 2;
      b = 1;
    } else if (expr == 'even') {
      a = 2;
      b = 0;
    } else if (expr.contains('n')) {
      final parts = expr.split('n');
      final left = parts[0];
      final right = parts.length > 1 ? parts[1] : '';
      if (left.isEmpty || left == '+') {
        a = 1;
      } else if (left == '-') {
        a = -1;
      } else {
        final pa = int.tryParse(left);
        if (pa == null) return null;
        a = pa;
      }
      if (right.isEmpty) {
        b = 0;
      } else {
        final pb = int.tryParse(right);
        if (pb == null) return null;
        b = pb;
      }
    } else {
      final exact = int.tryParse(expr);
      if (exact == null) return null;
      a = 0;
      b = exact;
    }
    return (a, b);
  }

  /// Whether the 1-based [index] equals `a*n + b` for some non-negative
  /// integer `n`.
  static bool _matchesNth((int, int) terms, int index) {
    final (a, b) = terms;
    final diff = index - b;
    if (a == 0) return diff == 0;
    if (diff == 0) return true; // n == 0
    // n = diff / a must be a positive integer.
    return diff.remainder(a) == 0 && (diff > 0) == (a > 0);
  }

  /// Specificity contribution as (#id, #class, #type). Attribute selectors
  /// count at the class level, like CSS.
  (int, int, int) get specificity {
    var ids = id != null ? 1 : 0;
    var classLevel =
        classes.length +
        attrs.length +
        (firstChild ? 1 : 0) +
        (lastChild ? 1 : 0) +
        (link ? 1 : 0) +
        (root ? 1 : 0) +
        (nthChild == null ? 0 : 1);
    var types = (tag != null && tag != '*') ? 1 : 0;
    for (final excluded in nots) {
      final (i, c, t) = excluded.specificity;
      ids += i;
      classLevel += c;
      types += t;
    }
    return (ids, classLevel, types);
  }
}

class _SeqItem {
  _SeqItem(this.compound, this.comboBefore);
  final CssCompoundSelector compound;
  final CssCombinator? comboBefore; // null for the first item
}

/// A full complex selector (a chain of compound selectors joined by
/// combinators), e.g. `table.body td > a`.
class CssSelector {
  CssSelector(this._items);

  final List<_SeqItem> _items;

  bool get isEmpty => _items.isEmpty;

  String? get targetId => _items.isEmpty ? null : _items.last.compound.id;
  String? get targetTag => _items.isEmpty ? null : _items.last.compound.tag;
  Set<String> get targetClasses =>
      _items.isEmpty ? const {} : _items.last.compound.classes;

  /// Tests whether [element] matches this selector, walking ancestors for
  /// descendant/child combinators (matched right-to-left, like browsers).
  bool matches(dom.Element element, [CssMatchContext? context]) {
    if (_items.isEmpty) return false;
    final last = _items.length - 1;
    if (!_items[last].compound.matches(element, context)) return false;
    // Keep every viable ancestor/sibling, not only the nearest match. A later
    // child combinator can reject the nearest while an earlier one succeeds.
    // Deduplicate each frontier and shared walks to avoid exponential paths
    // and recursion for long selectors.
    var candidates = <dom.Element>{element};
    for (var j = last; j > 0; j--) {
      final combo = _items[j].comboBefore ?? CssCombinator.descendant;
      final comp = _items[j - 1].compound;
      final next = <dom.Element>{};
      final visited = <dom.Element>{};
      final sibling =
          combo == CssCombinator.adjacentSibling ||
          combo == CssCombinator.generalSibling;
      final single =
          combo == CssCombinator.child ||
          combo == CssCombinator.adjacentSibling;
      for (final candidate in candidates) {
        dom.Element? previous(dom.Element element) => context == null
            ? element.previousElementSibling
            : context.previous(element);
        var node = sibling ? previous(candidate) : candidate.parent;
        while (node != null && visited.add(node)) {
          if (comp.matches(node, context)) next.add(node);
          if (single) break;
          node = sibling ? previous(node) : node.parent;
        }
      }
      if (next.isEmpty) return false;
      candidates = next;
    }
    return true;
  }

  late final (int, int, int) specificity = _computeSpecificity();

  (int, int, int) _computeSpecificity() {
    var ids = 0, classes = 0, types = 0;
    for (final item in _items) {
      final s = item.compound.specificity;
      ids += s.$1;
      classes += s.$2;
      types += s.$3;
    }
    return (ids, classes, types);
  }

  /// Longest selector, after trimming, that [tryParse] accepts. Longer ones
  /// are dropped like any other unsupported selector, which bounds parsing
  /// work no matter how large the stylesheet is.
  static const int maxLength = 1024;

  /// Most compound selectors (`a`, `.b`, `td[x]` …) in one complex selector.
  static const int maxCompounds = 32;

  /// Most simple selectors (classes, ids, attribute selectors and
  /// pseudo-classes) after the type selector of one compound selector.
  static const int maxSimpleSelectors = 32;

  /// Deepest `:not()` nesting accepted.
  static const int maxNotDepth = 4;

  /// Parses a single complex selector. Returns `null` when it contains tokens
  /// outside the supported subset (unsupported pseudo-classes, pseudo-elements,
  /// escapes, namespaces …) or exceeds [maxLength], [maxCompounds],
  /// [maxSimpleSelectors] or [maxNotDepth], so the caller can skip it rather
  /// than mis-apply it. Never throws.
  ///
  /// Parsing is a single linear scan: the regular expressions it replaces
  /// backtracked quadratically on inputs such as a long run of `[` or an
  /// attribute selector padded with whitespace.
  static CssSelector? tryParse(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.length > maxLength) return null;
    // Attribute selectors ARE supported — common in responsive email, e.g.
    // `table[class="table"]{width:100%}` — and a `:` inside an attribute value
    // like `[href="https://…"]` is part of that value, not a pseudo-class.
    final items = <_SeqItem>[];
    CssCombinator? pendingCombo;
    for (final token in _tokenize(text)) {
      switch (token) {
        case '>':
          pendingCombo = CssCombinator.child;
          continue;
        case '+':
          pendingCombo = CssCombinator.adjacentSibling;
          continue;
        case '~':
          pendingCombo = CssCombinator.generalSibling;
          continue;
      }
      if (items.length >= maxCompounds) return null;
      final compound = _parseCompound(token, 0);
      if (compound == null) return null;
      items.add(
        _SeqItem(
          compound,
          items.isEmpty ? null : (pendingCombo ?? CssCombinator.descendant),
        ),
      );
      pendingCombo = null;
    }
    return items.isEmpty ? null : CssSelector(items);
  }

  /// Parses one compound selector: an optional type selector (`td`, `*`)
  /// followed by `.class`, `#id`, `[attr…]` and supported `:pseudo`
  /// selectors in any order.
  static CssCompoundSelector? _parseCompound(String token, int notDepth) {
    final n = token.length;
    var i = 0;
    String? tag;
    String? id;
    final classes = <String>{};
    final attrs = <CssAttrSelector>[];
    final nots = <CssCompoundSelector>[];
    var firstChild = false;
    var lastChild = false;
    var link = false;
    var root = false;
    String? nthChild;

    if (n > 0 && token.codeUnitAt(0) == 0x2a) {
      tag = '*';
      i = 1;
    } else {
      final end = _nameEnd(token, 0);
      if (end > 0) {
        tag = token.substring(0, end).toLowerCase();
        i = end;
      }
    }

    var simpleSelectors = 0;
    while (i < n) {
      if (++simpleSelectors > maxSimpleSelectors) return null;
      final c = token.codeUnitAt(i);
      switch (c) {
        case 0x2e || 0x23: // . #
          final end = _nameEnd(token, i + 1);
          if (end == i + 1) return null;
          final name = token.substring(i + 1, end);
          if (c == 0x2e) {
            classes.add(name);
          } else {
            // `#a#b` can never match: an element has a single id.
            if (id != null && id != name) return null;
            id = name;
          }
          i = end;
        case 0x5b: // [
          final close = _closingBracket(token, i + 1, 0x5b, 0x5d);
          if (close < 0) return null;
          final attr = _parseAttr(token.substring(i + 1, close));
          if (attr == null) return null;
          attrs.add(attr);
          i = close + 1;
        case 0x3a: // :
          final end = _nameEnd(token, i + 1);
          // A bare `:` or a `::pseudo-element`.
          if (end == i + 1) return null;
          final name = token.substring(i + 1, end).toLowerCase();
          i = end;
          String? argument;
          if (i < n && token.codeUnitAt(i) == 0x28) {
            final close = _closingBracket(token, i + 1, 0x28, 0x29);
            if (close < 0) return null;
            argument = token.substring(i + 1, close);
            i = close + 1;
          }
          switch (name) {
            case 'first-child' when argument == null:
              firstChild = true;
            case 'last-child' when argument == null:
              lastChild = true;
            case 'link' when argument == null:
              link = true;
            case 'root' when argument == null:
              root = true;
            case 'nth-child' when argument != null:
              nthChild = argument;
            case 'not' when argument != null && notDepth < maxNotDepth:
              // Only a single compound selector is supported as the argument.
              if (_tokenize(argument).length != 1) return null;
              final excluded = _parseCompound(argument.trim(), notDepth + 1);
              if (excluded == null) return null;
              nots.add(excluded);
            default:
              return null;
          }
        default:
          return null;
      }
    }

    final hasPseudo =
        firstChild ||
        lastChild ||
        link ||
        root ||
        nthChild != null ||
        nots.isNotEmpty;
    if (tag == null &&
        id == null &&
        classes.isEmpty &&
        attrs.isEmpty &&
        !hasPseudo) {
      return null;
    }
    return CssCompoundSelector(
      tag: tag,
      id: id,
      classes: classes,
      attrs: attrs,
      firstChild: firstChild,
      lastChild: lastChild,
      link: link,
      root: root,
      nthChild: nthChild,
      not: nots.isEmpty ? null : nots.first,
      nots: nots,
    );
  }

  /// End of the name (`[A-Za-z0-9_-]` or any non-ASCII code unit) starting at
  /// [start]; equals [start] when there is none.
  static int _nameEnd(String text, int start) {
    var i = start;
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (c != 0x2d && c < 0x80 && !isAsciiWordChar(c)) break;
      i++;
    }
    return i;
  }

  /// Index of the [close] bracket that balances an already consumed [open]
  /// bracket, scanning from [from]; quoted strings and backslash escapes are
  /// skipped. Returns -1 when unbalanced.
  static int _closingBracket(String text, int from, int open, int close) {
    final n = text.length;
    var depth = 0;
    for (var i = from; i < n; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x5c) {
        i++;
      } else if (c == 0x22 || c == 0x27) {
        for (i++; i < n && text.codeUnitAt(i) != c; i++) {
          if (text.codeUnitAt(i) == 0x5c) i++;
        }
        if (i >= n) return -1;
      } else if (c == open) {
        depth++;
      } else if (c == close) {
        if (depth == 0) return i;
        depth--;
      }
    }
    return -1;
  }

  static int _skipSpaces(String text, int from) {
    var i = from;
    while (i < text.length && isRegExpSpace(text.codeUnitAt(i))) {
      i++;
    }
    return i;
  }

  /// Parses the inside of an attribute selector (`class="cell"`, `id`,
  /// `data-x^="on"`). Returns null when it isn't a shape we understand
  /// (including case-sensitivity flags such as `[x="a" i]`).
  static CssAttrSelector? _parseAttr(String inner) {
    final n = inner.length;
    var i = _skipSpaces(inner, 0);
    final nameStart = i;
    if (i >= n) return null;
    final first = inner.codeUnitAt(i);
    if (first == 0x2d || (first >= 0x30 && first <= 0x39)) return null;
    while (i < n) {
      final c = inner.codeUnitAt(i);
      if (c != 0x2d && !isAsciiWordChar(c)) break;
      i++;
    }
    if (i == nameStart) return null;
    final name = inner.substring(nameStart, i).toLowerCase();
    i = _skipSpaces(inner, i);
    if (i == n) return CssAttrSelector(name, CssAttrOp.exists, null);

    CssAttrOp? op;
    final c = inner.codeUnitAt(i);
    if (c == 0x3d) {
      op = CssAttrOp.equals;
      i++;
    } else if (i + 1 < n && inner.codeUnitAt(i + 1) == 0x3d) {
      op = switch (c) {
        0x7e => CssAttrOp.includesWord, // ~=
        0x7c => CssAttrOp.dashMatch, // |=
        0x5e => CssAttrOp.prefix, // ^=
        0x24 => CssAttrOp.suffix, // $=
        0x2a => CssAttrOp.contains, // *=
        _ => null,
      };
      i += 2;
    }
    if (op == null) return null;

    i = _skipSpaces(inner, i);
    if (i >= n) return null;
    final String value;
    final quote = inner.codeUnitAt(i);
    if (quote == 0x22 || quote == 0x27) {
      final end = inner.indexOf(String.fromCharCode(quote), i + 1);
      if (end < 0) return null;
      value = inner.substring(i + 1, end);
      i = end + 1;
    } else {
      final start = i;
      while (i < n) {
        final d = inner.codeUnitAt(i);
        if (d == 0x5d || isRegExpSpace(d)) break;
        i++;
      }
      value = inner.substring(start, i);
    }
    return _skipSpaces(inner, i) == n ? CssAttrSelector(name, op, value) : null;
  }

  /// Splits a complex selector into compound tokens and `>`/`+`/`~`
  /// combinators, without breaking inside `[...]`, `(...)`, quotes or after a
  /// backslash escape.
  static List<String> _tokenize(String text) {
    final tokens = <String>[];
    var start = 0;
    var depth = 0;
    int? quote;
    void flush(int end) {
      if (end > start) tokens.add(text.substring(start, end));
    }

    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x5c) {
        i++;
        continue;
      }
      if (quote != null) {
        if (c == quote) quote = null;
        continue;
      }
      switch (c) {
        case 0x22 || 0x27: // " '
          quote = c;
        case 0x5b || 0x28: // [ (
          depth++;
        case 0x5d || 0x29: // ] )
          if (depth > 0) depth--;
        case 0x3e || 0x2b || 0x7e when depth == 0: // > + ~
          flush(i);
          tokens.add(String.fromCharCode(c));
          start = i + 1;
        case _ when depth == 0 && isCssWhitespace(c):
          flush(i);
          start = i + 1;
      }
    }
    flush(text.length);
    return tokens;
  }
}

/// Per-resolution sibling index and work budgets for authored styles: one
/// for selector matching and one for custom-property (`var()`) substitution.
class CssMatchContext {
  /// Creates a context allowing [maxVisits] selector-match steps and
  /// [maxSubstitutedCharacters] characters of `var()` substitution.
  CssMatchContext({
    int maxVisits = 2000000,
    int maxSubstitutedCharacters = CssSubstitutionBudget.defaultMaxCharacters,
  }) : _remaining = maxVisits,
       _maxVisits = maxVisits,
       substitutionBudget = CssSubstitutionBudget(
         maxCharacters: maxSubstitutedCharacters,
       );

  /// Shared by every style resolver using this context, so `var()`
  /// substitution across a whole render pass is bounded.
  final CssSubstitutionBudget substitutionBudget;

  int _remaining;
  final int _maxVisits;
  final _siblings = <dom.Element, (int, dom.Element?)>{};
  final _indexedParents = <dom.Element>{};

  void visit() {
    if (--_remaining < 0) {
      throw CssMatchLimitException(
        observed: _maxVisits + 1,
        allowed: _maxVisits,
      );
    }
  }

  void _index(dom.Element element) {
    final parent = element.parent;
    if (parent == null || !_indexedParents.add(parent)) return;
    dom.Element? previous;
    var position = 0;
    for (final sibling in parent.children) {
      _siblings[sibling] = (++position, previous);
      previous = sibling;
    }
  }

  int position(dom.Element element) {
    _index(element);
    return _siblings[element]?.$1 ?? 0;
  }

  dom.Element? previous(dom.Element element) {
    _index(element);
    return _siblings[element]?.$2;
  }
}

/// Selector matching exceeded its work budget
/// ([HtmlContentLimit.selectorBudget]).
class CssMatchLimitException extends HtmlContentLimitException {
  const CssMatchLimitException({super.observed = 0, super.allowed = 0})
    : super(HtmlContentLimit.selectorBudget);
}

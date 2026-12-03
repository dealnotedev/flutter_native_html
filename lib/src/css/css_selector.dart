/// Selectors Level 4 parsing and matching for author stylesheets.
///
/// Selectors are parsed from CSS Syntax tokens ([CssTokenList]), so escapes,
/// strings and comments read exactly as in a browser. A selector list is
/// all-or-nothing: one invalid selector drops the whole rule, except inside
/// the forgiving lists of `:is()` and `:where()`. Valid selectors that can
/// never match a static message (`:hover`, `:visited`, pseudo-elements) are
/// parsed and then never match, without invalidating their list.
///
/// Supported: type, universal (with `*|` namespace prefixes), id, class and
/// attribute selectors (`=`, `~=`, `|=`, `^=`, `$=`, `*=`, with the `i` and
/// `s` flags and HTML's case-insensitive attribute values); the four
/// combinators; `:is()`, `:where()`, `:not()` with selector lists, `:has()`
/// with relative selectors; the structural pseudo-classes (`:first-child`,
/// `:last-child`, `:only-child`, `:nth-child(An+B [of S])`,
/// `:nth-last-child()`, the `-of-type` family, `:empty`, `:root`);
/// `:link`/`:any-link`, `:lang()`, `:dir()`, `:defined` and the simple form
/// states (`:checked`, `:disabled`, …).
///
/// Matching runs right to left. Rules are indexed by their rightmost
/// compound selector (see [CssStylesheet]), every element's tag, id and
/// class set are read once per [CssMatchContext], and an ancestor Bloom
/// filter rejects most descendant and child combinators without walking the
/// ancestors.
library;

import 'dart:collection';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;

import '../parsing/html_content_limit.dart';
import 'css_tokenizer.dart';
import 'css_variables.dart';

/// Combinator between two compound selectors.
enum CssCombinator {
  /// Whitespace: any ancestor.
  descendant,

  /// `>`: the parent.
  child,

  /// `+`: the previous element sibling.
  adjacentSibling,

  /// `~`: any previous element sibling.
  generalSibling,
}

/// A complex selector (compound selectors joined by combinators), such as
/// `table.body td > a`.
final class CssSelector {
  CssSelector._(this._compounds, this._combinators)
    : neverMatches = _compounds.any((c) => c.neverMatches),
      specificity = _sum(_compounds.map((c) => c.specificity)),
      _ancestorBits = _collectAncestorBits(_compounds, _combinators);

  final List<_Compound> _compounds;

  /// `_combinators[i]` joins `_compounds[i]` and `_compounds[i + 1]`.
  final List<CssCombinator> _combinators;

  /// Whether the selector can never match a static message: it uses a
  /// pseudo-element, a user-action pseudo-class such as `:hover`, or a
  /// combination no element satisfies.
  final bool neverMatches;

  /// The specificity as (ids, classes, types), per Selectors Level 4:
  /// `:is()`, `:not()` and `:has()` count their most specific argument and
  /// `:where()` counts nothing.
  final (int, int, int) specificity;

  /// Bloom filter bits of the tags, ids and classes the subject's ancestors
  /// must carry.
  final Int32List _ancestorBits;

  /// Whether the selector can match one of two siblings with the same tag,
  /// attributes and parent but not the other: it uses a sibling combinator
  /// or a pseudo-class that depends on the element's position or content
  /// (`:nth-*`, `:first-*`, `:last-*`, `:only-*`, `:empty`, `:has()`).
  /// Style sharing between such siblings is safe only without them.
  late final bool dependsOnPositionOrContent =
      _combinators.any(
        (c) =>
            c == CssCombinator.adjacentSibling ||
            c == CssCombinator.generalSibling,
      ) ||
      _compounds.any((c) => c.rest.any((s) => s.dependsOnPositionOrContent));

  /// Whether a compound of this selector (outside `:is()`, `:not()` and
  /// the like) tests an attribute named in [names].
  bool testsAttribute(Set<String> names) => _compounds.any(
    (compound) => compound.rest.any(
      (simple) => simple is _Attr && names.contains(simple.name),
    ),
  );

  /// The specificity packed into one comparable integer.
  late final int specificityKey =
      (specificity.$1.clamp(0, 1023) << 20) |
      (specificity.$2.clamp(0, 1023) << 10) |
      specificity.$3.clamp(0, 1023);

  /// Longest selector, after trimming, that is parsed. Longer ones are
  /// dropped like other unsupported selectors (leaving the rest of their
  /// selector list), which bounds parsing work however large the stylesheet
  /// is.
  static const int maxLength = 1024;

  /// Most compound selectors (`a`, `.b`, `td[x]` …) in one complex selector.
  static const int maxCompounds = 32;

  /// Most simple selectors (classes, ids, attribute selectors and
  /// pseudo-classes) after the type selector of one compound selector.
  static const int maxSimpleSelectors = 32;

  /// Deepest nesting of selector-taking pseudo-classes (`:not()`, `:is()`,
  /// `:where()`, `:has()`, `:nth-child(… of S)`) accepted.
  static const int maxNotDepth = 4;

  /// Whether the selector has no compound selectors (never true for a parsed
  /// selector).
  bool get isEmpty => _compounds.isEmpty;

  /// The id the subject must have, if any.
  String? get targetId => _compounds.last.id;

  /// The subject's type selector (lower case), or null for any type.
  String? get targetTag => _compounds.last.tag;

  /// One class the subject must have, if any.
  String? get targetClass {
    final classes = _compounds.last.classes;
    return classes.isEmpty ? null : classes.first;
  }

  /// Every class the subject must have.
  Set<String> get targetClasses => _compounds.last.classes.toSet();

  /// Parses a single complex selector. Returns null when it is invalid, has
  /// more than one selector, or exceeds [maxLength], [maxCompounds],
  /// [maxSimpleSelectors] or [maxNotDepth]. Never throws.
  static CssSelector? tryParse(String raw) {
    final tokens = CssTokenList(raw);
    return _SelectorParser(tokens).complex(0, tokens.length);
  }

  /// Parses one complex selector in tokens `[start, end)` (see [tryParse]).
  ///
  /// When [strict], the selector lists of `:is()` and `:where()` are not
  /// forgiving: one invalid entry makes the selector invalid, as
  /// `@supports selector()` requires (CSS Conditional Rules 4).
  static CssSelector? parseComplex(
    CssTokenList tokens,
    int start,
    int end, {
    bool strict = false,
  }) => _SelectorParser(tokens, strict: strict).complex(start, end);

  /// Parses a selector list (`h1, h2.title`): null when any selector is
  /// invalid, so the whole rule is dropped as in a browser. A selector that
  /// only exceeds a size limit is left out without dropping the others.
  static List<CssSelector>? tryParseList(String raw) {
    final tokens = CssTokenList(raw);
    return parseList(tokens, 0, tokens.length);
  }

  /// Parses the selector list in tokens `[start, end)` (see [tryParseList]).
  static List<CssSelector>? parseList(CssTokenList tokens, int start, int end) {
    final parser = _SelectorParser(tokens);
    final result = <CssSelector>[];
    var partStart = start;
    while (true) {
      var j = partStart;
      while (j < end && tokens[j].type != CssTokenType.comma) {
        j = tokens.skip(j);
      }
      parser._overLimit = false;
      final selector = parser.complex(partStart, j < end ? j : end);
      if (selector != null) {
        result.add(selector);
      } else if (!parser._overLimit) {
        return null;
      }
      if (j >= end) break;
      partStart = j + 1;
    }
    return result;
  }

  /// Whether [element] matches, matched right to left like browsers do.
  /// [context] caches per-element data and charges the work budget; pass
  /// the render pass's context.
  bool matches(dom.Element element, [CssMatchContext? context]) {
    final c = context ?? CssMatchContext();
    return matchesElement(c._data(element), c);
  }

  /// [matches] for the cached data of an element.
  bool matchesElement(CssElementData element, CssMatchContext context) {
    if (neverMatches) return false;
    final bits = _ancestorBits;
    if (bits.isNotEmpty) {
      final filter = context._ancestorFilter(element);
      for (var k = 0; k < bits.length; k++) {
        final bit = bits[k];
        if (filter[bit >> 5] & (1 << (bit & 31)) == 0) return false;
      }
    }
    return _match(_compounds.length - 1, element, context) == _Result.matches;
  }

  /// Matches `_compounds[0..index]` with `_compounds[index]` on [element].
  /// The failure kinds stop hopeless backtracking: once no ancestor (or no
  /// previous sibling) can complete the match, outer loops stop too, so a
  /// match costs about one walk up the tree per compound selector.
  _Result _match(int index, CssElementData element, CssMatchContext c) {
    if (!_compounds[index].matches(element, c)) return _Result.failsLocally;
    if (index == 0) return _Result.matches;
    switch (_combinators[index - 1]) {
      case CssCombinator.child:
        final parent = c._parent(element);
        if (parent == null) return _Result.failsCompletely;
        return _match(index - 1, parent, c);
      case CssCombinator.descendant:
        for (var p = c._parent(element); p != null; p = c._parent(p)) {
          final result = _match(index - 1, p, c);
          if (result == _Result.matches || result == _Result.failsCompletely) {
            return result;
          }
        }
        return _Result.failsCompletely;
      case CssCombinator.adjacentSibling:
        final previous = c._previous(element);
        if (previous == null) return _Result.failsAllSiblings;
        return _match(index - 1, previous, c);
      case CssCombinator.generalSibling:
        for (var s = c._previous(element); s != null; s = c._previous(s)) {
          final result = _match(index - 1, s, c);
          if (result != _Result.failsLocally) return result;
        }
        return _Result.failsAllSiblings;
    }
  }

  static Int32List _collectAncestorBits(
    List<_Compound> compounds,
    List<CssCombinator> combinators,
  ) {
    final bits = <int>{};
    // A compound followed by a descendant or child combinator matches a
    // strict ancestor of the subject (possibly through siblings of the
    // subject's ancestors, whose parents are ancestors too).
    for (var i = 0; i < combinators.length && bits.length < 32; i++) {
      final combinator = combinators[i];
      if (combinator != CssCombinator.descendant &&
          combinator != CssCombinator.child) {
        continue;
      }
      final compound = compounds[i];
      if (compound.anchor) continue;
      if (compound.tag case final tag?) _addBits(bits, _tagKey(tag));
      if (compound.id case final id?) _addBits(bits, _idKey(id));
      for (final name in compound.classes) {
        _addBits(bits, _classKey(name));
      }
    }
    return Int32List.fromList(bits.toList());
  }

  @override
  String toString() => 'CssSelector(${_compounds.length} compounds)';
}

enum _Result { matches, failsLocally, failsAllSiblings, failsCompletely }

(int, int, int) _sum(Iterable<(int, int, int)> parts) {
  var ids = 0, classes = 0, types = 0;
  for (final (i, c, t) in parts) {
    ids += i;
    classes += c;
    types += t;
  }
  return (ids, classes, types);
}

int _compareSpecificity((int, int, int) a, (int, int, int) b) {
  if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
  if (a.$2 != b.$2) return a.$2.compareTo(b.$2);
  return a.$3.compareTo(b.$3);
}

(int, int, int) _maxSpecificity(List<CssSelector> selectors) {
  var best = (0, 0, 0);
  for (final selector in selectors) {
    if (_compareSpecificity(selector.specificity, best) > 0) {
      best = selector.specificity;
    }
  }
  return best;
}

// --- Bloom filter keys ---

/// Bits in an ancestor filter: 512, two per key.
const int _filterWords = 16;

int _mix(int h) {
  h &= 0x3fffffff;
  h = ((h ^ (h >> 15)) * 0x2c1b3c6d) & 0x3fffffff;
  return h ^ (h >> 13);
}

int _tagKey(String tag) => _mix(tag.hashCode * 3 + 1);
int _idKey(String id) => _mix(id.hashCode * 3 + 2);
int _classKey(String name) => _mix(name.hashCode * 3);

void _addBits(Set<int> bits, int key) {
  bits
    ..add(key & 511)
    ..add((key >> 9) & 511);
}

/// Sets the two bits of [key] in [filter]; returns whether one was clear.
bool _setBits(Uint32List filter, int key) {
  final a = key & 511;
  final b = (key >> 9) & 511;
  final maskA = 1 << (a & 31);
  final maskB = 1 << (b & 31);
  final changed = filter[a >> 5] & maskA == 0 || filter[b >> 5] & maskB == 0;
  filter[a >> 5] |= maskA;
  filter[b >> 5] |= maskB;
  return changed;
}

// --- Compound and simple selectors ---

/// A compound selector: optional type, ids, classes and other simple
/// selectors, all of which an element must match.
final class _Compound {
  _Compound({
    this.tag,
    this.id,
    this.classes = const [],
    this.rest = const [],
    this.anchor = false,
    this.neverMatches = false,
    this.pseudoElement = false,
    this.specificity = (0, 0, 0),
  });

  /// The `:has()` anchor: matches only the element `:has()` is tested on.
  static final _Compound hasAnchor = _Compound(anchor: true);

  final String? tag;
  final String? id;
  final List<String> classes;
  final List<_Simple> rest;
  final bool anchor;
  final bool neverMatches;
  final bool pseudoElement;
  final (int, int, int) specificity;

  bool matches(CssElementData e, CssMatchContext c) {
    c.visit();
    if (anchor) return identical(e.element, c._hasAnchor);
    final tag = this.tag;
    if (tag != null && e.tag != tag) return false;
    final id = this.id;
    if (id != null && e.id != id) return false;
    final classes = this.classes;
    for (var k = 0; k < classes.length; k++) {
      if (!e.hasClass(classes[k])) return false;
    }
    final rest = this.rest;
    for (var k = 0; k < rest.length; k++) {
      if (!rest[k].matches(e, c)) return false;
    }
    return true;
  }
}

/// A simple selector other than type, id and class.
sealed class _Simple {
  const _Simple();

  bool matches(CssElementData e, CssMatchContext c);

  (int, int, int) get specificity => (0, 1, 0);

  /// See [CssSelector.dependsOnPositionOrContent].
  bool get dependsOnPositionOrContent => false;
}

/// A valid pseudo-class or pseudo-element that a static message never
/// matches (`:hover`, `::before`, …).
final class _Never extends _Simple {
  const _Never(this.specificity);

  @override
  final (int, int, int) specificity;

  @override
  bool matches(CssElementData e, CssMatchContext c) => false;
}

enum _AttrOp { exists, equals, includes, dash, prefix, suffix, substring }

/// Whether [element] is the root (`html`) or its `body`.
bool _isRoot(dom.Element element) {
  final parent = element.parent;
  return parent == null ||
      (element.localName == 'body' && parent.localName == 'html');
}

/// Attribute values HTML compares ASCII case-insensitively in selectors
/// (HTML, "Case-sensitivity of selectors").
const _caseInsensitiveAttributes = {
  'accept', 'accept-charset', 'align', 'alink', 'axis', 'bgcolor', //
  'charset', 'checked', 'clear', 'codetype', 'color', 'compact', 'declare',
  'defer', 'dir', 'direction', 'disabled', 'enctype', 'face', 'frame',
  'hreflang', 'http-equiv', 'lang', 'language', 'link', 'media', 'method',
  'multiple', 'nohref', 'noresize', 'noshade', 'nowrap', 'readonly', 'rel',
  'rev', 'rules', 'scope', 'scrolling', 'selected', 'shape', 'target',
  'text', 'type', 'valign', 'valuetype', 'vlink',
};

final class _Attr extends _Simple {
  _Attr(this.name, this.op, this.value, this.caseInsensitive)
    : lowerValue = cssAsciiLowerCase(value);

  final String name;
  final _AttrOp op;
  final String value;
  final String lowerValue;

  /// The `i` (true) or `s` (false) flag, or null for HTML's default.
  final bool? caseInsensitive;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    final actual =
        e.element.attributes[name] ??
        (c.emulatedRootAttributes.contains(name) && _isRoot(e.element)
            ? ''
            : null);
    if (actual == null) return false;
    if (op == _AttrOp.exists) return true;
    final insensitive =
        caseInsensitive ?? _caseInsensitiveAttributes.contains(name);
    final a = insensitive ? cssAsciiLowerCase(actual) : actual;
    final v = insensitive ? lowerValue : value;
    switch (op) {
      case _AttrOp.exists:
        return true;
      case _AttrOp.equals:
        return a == v;
      case _AttrOp.includes:
        return v.isNotEmpty && !_hasAsciiWhitespace(v) && _containsWord(a, v);
      case _AttrOp.dash:
        return a == v || (a.length > v.length && a.startsWith('$v-'));
      case _AttrOp.prefix:
        return v.isNotEmpty && a.startsWith(v);
      case _AttrOp.suffix:
        return v.isNotEmpty && a.endsWith(v);
      case _AttrOp.substring:
        return v.isNotEmpty && a.contains(v);
    }
  }

  static bool _hasAsciiWhitespace(String value) {
    for (var i = 0; i < value.length; i++) {
      if (_isAsciiWhitespace(value.codeUnitAt(i))) return true;
    }
    return false;
  }

  /// Whether [word] is one of the ASCII-whitespace-separated words of
  /// [list], without allocating the split list.
  static bool _containsWord(String list, String word) {
    final n = list.length;
    var i = 0;
    while (i < n) {
      while (i < n && _isAsciiWhitespace(list.codeUnitAt(i))) {
        i++;
      }
      final start = i;
      while (i < n && !_isAsciiWhitespace(list.codeUnitAt(i))) {
        i++;
      }
      if (i - start == word.length && list.startsWith(word, start)) return true;
    }
    return false;
  }
}

bool _isAsciiWhitespace(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0c || c == 0x0d;

enum _LogicalKind { isAny, where, not }

/// `:is()`, `:where()` and `:not()`.
final class _Logical extends _Simple {
  _Logical(this.kind, this.selectors);

  final _LogicalKind kind;
  final List<CssSelector> selectors;

  @override
  late final (int, int, int) specificity = kind == _LogicalKind.where
      ? (0, 0, 0)
      : _maxSpecificity(selectors);

  @override
  late final bool dependsOnPositionOrContent = selectors.any(
    (s) => s.dependsOnPositionOrContent,
  );

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    var any = false;
    for (final selector in selectors) {
      if (selector.matchesElement(e, c)) {
        any = true;
        break;
      }
    }
    return kind == _LogicalKind.not ? !any : any;
  }
}

/// `:has()` with relative selectors.
///
/// Cost bound: each (argument, element) pair is evaluated once per
/// [CssMatchContext] and cached. An argument that is a single compound
/// selector after a descendant combinator (`:has(img)`, `:has(.x)`) is
/// answered from a per-element "some descendant matches" memo filled
/// bottom-up, so it costs O(document) in total however many elements test
/// it. `:has(> x)` looks at children only. Any other argument searches the
/// element's subtree (or its following siblings and their subtrees), which
/// costs O(subtree) per element. Every step is charged to the match budget
/// ([CssMatchContext.visit]).
final class _Has extends _Simple {
  _Has(this.selectors);

  final List<CssSelector> selectors;

  @override
  late final (int, int, int) specificity = _maxSpecificity(selectors);

  @override
  bool get dependsOnPositionOrContent => true;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    for (final selector in selectors) {
      if (c._hasMatches(selector, e)) return true;
    }
    return false;
  }
}

enum _NthKind { child, lastChild, ofType, lastOfType }

/// `:nth-child()` and its relatives, and the `:first-`/`:last-` forms.
final class _Nth extends _Simple {
  _Nth(this.a, this.b, this.kind, [this.of]);

  final int a;
  final int b;
  final _NthKind kind;
  final List<CssSelector>? of;

  @override
  late final (int, int, int) specificity = switch (of) {
    final of? => _sum([(0, 1, 0), _maxSpecificity(of)]),
    null => (0, 1, 0),
  };

  @override
  bool get dependsOnPositionOrContent => true;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    final index = c._nthIndex(e, kind, of);
    if (index <= 0) return false;
    final diff = index - b;
    if (a == 0) return diff == 0;
    // index = a*n + b for some n >= 0.
    return diff.remainder(a) == 0 && (diff == 0 || (diff > 0) == (a > 0));
  }
}

/// `:only-child` and `:only-of-type`.
final class _Only extends _Simple {
  const _Only(this.ofType);

  final bool ofType;

  @override
  bool get dependsOnPositionOrContent => true;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    final siblings = c._siblings(e);
    return ofType ? siblings.typeCounts[e.tag] == 1 : siblings.list.length == 1;
  }
}

final class _Empty extends _Simple {
  const _Empty();

  @override
  bool get dependsOnPositionOrContent => true;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    for (final node in e.element.nodes) {
      if (node is dom.Element) return false;
      if (node is dom.Text && node.data.isNotEmpty) return false;
    }
    return true;
  }
}

final class _Root extends _Simple {
  const _Root();

  @override
  bool matches(CssElementData e, CssMatchContext c) =>
      e.element.parentNode is dom.Document;
}

final class _Link extends _Simple {
  const _Link();

  @override
  bool matches(CssElementData e, CssMatchContext c) =>
      (e.tag == 'a' || e.tag == 'area') &&
      e.element.attributes.containsKey('href');
}

final class _Defined extends _Simple {
  const _Defined();

  // Custom elements are never defined: a message runs no scripts.
  @override
  bool matches(CssElementData e, CssMatchContext c) => !e.tag.contains('-');
}

final class _Lang extends _Simple {
  _Lang(this.ranges);

  /// Language ranges, lower case.
  final List<String> ranges;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    final lang = c._langOf(e);
    if (lang == null || lang.isEmpty) return false;
    for (final range in ranges) {
      if (range == '*') return true;
      if (range.startsWith('*-')) {
        // Extended filtering with a wildcard primary subtag.
        final rest = range.substring(1);
        if (lang.endsWith(rest) || lang.contains('$rest-')) return true;
        continue;
      }
      if (lang == range ||
          (lang.length > range.length && lang.startsWith('$range-'))) {
        return true;
      }
    }
    return false;
  }
}

final class _Dir extends _Simple {
  const _Dir(this.rtl);

  final bool rtl;

  @override
  bool matches(CssElementData e, CssMatchContext c) => c._isRtl(e) == rtl;
}

enum _FormKind {
  checked,
  disabled,
  enabled,
  required,
  optional,
  readOnly,
  readWrite,
  placeholderShown,
  isDefault,
  indeterminate,
  valid,
  invalid,
  inRange,
  outOfRange,
}

const _formControls = {
  'button',
  'input',
  'select',
  'textarea',
  'optgroup',
  'option',
  'fieldset',
};

const _textInputTypes = {
  '',
  'text',
  'search',
  'url',
  'tel',
  'email',
  'password',
  'date',
  'month',
  'week',
  'time',
  'datetime-local',
  'number',
};

final class _FormState extends _Simple {
  const _FormState(this.kind);

  final _FormKind kind;

  @override
  bool matches(CssElementData e, CssMatchContext c) {
    final attributes = e.element.attributes;
    final tag = e.tag;
    final type = cssAsciiLowerCase(attributes['type'] ?? '');
    switch (kind) {
      case _FormKind.checked:
        return (tag == 'input' &&
                (type == 'checkbox' || type == 'radio') &&
                attributes.containsKey('checked')) ||
            (tag == 'option' && attributes.containsKey('selected'));
      case _FormKind.disabled:
        return _formControls.contains(tag) &&
            attributes.containsKey('disabled');
      case _FormKind.enabled:
        return _formControls.contains(tag) &&
            !attributes.containsKey('disabled');
      case _FormKind.required:
        return _isField(tag) && attributes.containsKey('required');
      case _FormKind.optional:
        return _isField(tag) && !attributes.containsKey('required');
      case _FormKind.readWrite:
        return _isEditable(e);
      case _FormKind.readOnly:
        return !_isEditable(e);
      case _FormKind.placeholderShown:
        if (!attributes.containsKey('placeholder')) return false;
        if (tag == 'input') return (attributes['value'] ?? '').isEmpty;
        return tag == 'textarea' && e.element.text.isEmpty;
      case _FormKind.isDefault:
        return _isDefault(e.element, tag, type);
      case _FormKind.indeterminate:
        return _isIndeterminate(e.element, tag, type);
      case _FormKind.valid:
        return _validity(e.element, tag, type) == true;
      case _FormKind.invalid:
        return _validity(e.element, tag, type) == false;
      case _FormKind.inRange:
        return _inRange(e.element, tag, type) == true;
      case _FormKind.outOfRange:
        return _inRange(e.element, tag, type) == false;
    }
  }

  /// `:default` on a static form: a checked checkbox or radio button, a
  /// selected option, and the form's first submit button.
  static bool _isDefault(dom.Element element, String tag, String type) {
    final attributes = element.attributes;
    if (tag == 'input' && (type == 'checkbox' || type == 'radio')) {
      return attributes.containsKey('checked');
    }
    if (tag == 'option') return attributes.containsKey('selected');
    if (!_isSubmitButton(element, tag, type)) return false;
    final form = _formOf(element);
    if (form == null) return false;
    for (final candidate in _descendants(form)) {
      final candidateTag = candidate.localName ?? '';
      final candidateType = cssAsciiLowerCase(
        candidate.attributes['type'] ?? '',
      );
      if (_isSubmitButton(candidate, candidateTag, candidateType)) {
        return identical(candidate, element);
      }
    }
    return false;
  }

  static bool _isSubmitButton(dom.Element element, String tag, String type) =>
      (tag == 'button' && (type.isEmpty || type == 'submit')) ||
      (tag == 'input' && (type == 'submit' || type == 'image'));

  /// `:indeterminate` on a static form: a radio button whose group has no
  /// checked button, and a `<progress>` without a value.
  static bool _isIndeterminate(dom.Element element, String tag, String type) {
    if (tag == 'progress') return !element.attributes.containsKey('value');
    if (tag != 'input' || type != 'radio') return false;
    if (element.attributes.containsKey('checked')) return false;
    final name = element.attributes['name'] ?? '';
    if (name.isEmpty) return true;
    final scope = _formOf(element) ?? _rootOf(element);
    for (final other in _descendants(scope)) {
      if (other.localName == 'input' &&
          cssAsciiLowerCase(other.attributes['type'] ?? '') == 'radio' &&
          other.attributes['name'] == name &&
          other.attributes.containsKey('checked') &&
          identical(_formOf(other), _formOf(element))) {
        return false;
      }
    }
    return true;
  }

  /// Whether [element] satisfies its constraints (`:valid`), fails them
  /// (`:invalid`), or is not validated (null), from its attributes alone: a
  /// static message has no user input. A `<form>` or `<fieldset>` is
  /// invalid when a control in it is.
  static bool? _validity(dom.Element element, String tag, String type) {
    if (tag == 'form' || tag == 'fieldset') {
      for (final control in _descendants(element)) {
        final controlTag = control.localName ?? '';
        final controlType = cssAsciiLowerCase(control.attributes['type'] ?? '');
        if (_controlValidity(control, controlTag, controlType) == false) {
          return false;
        }
      }
      return true;
    }
    return _controlValidity(element, tag, type);
  }

  static bool? _controlValidity(dom.Element element, String tag, String type) {
    final attributes = element.attributes;
    switch (tag) {
      case 'input':
        if (const {'hidden', 'reset', 'button'}.contains(type)) return null;
        if (attributes.containsKey('readonly')) return null;
      case 'button':
        if (type == 'reset' || type == 'button') return null;
        return _barred(element) ? null : true;
      case 'select' || 'textarea':
        break;
      default:
        return null;
    }
    if (_barred(element)) return null;
    if (tag == 'textarea') {
      return !(attributes.containsKey('required') && element.text.isEmpty);
    }
    if (tag == 'select') {
      return !(attributes.containsKey('required') && _selectIsEmpty(element));
    }
    if (type == 'submit' || type == 'image') return true;
    final value = attributes['value'] ?? '';
    if (type == 'checkbox' || type == 'radio') {
      if (!attributes.containsKey('required')) return true;
      if (type == 'checkbox') return attributes.containsKey('checked');
      return !_isIndeterminate(element, tag, type);
    }
    if (value.isEmpty) return !attributes.containsKey('required');
    switch (type) {
      case 'email':
        final addresses = attributes.containsKey('multiple')
            ? value.split(',').map((part) => part.trim())
            : [value];
        if (!addresses.every(_email.hasMatch)) return false;
      case 'url':
        final uri = Uri.tryParse(value);
        if (uri == null || !uri.hasScheme) return false;
      case 'number' || 'range':
        final number = double.tryParse(value);
        if (number == null || !number.isFinite) return type == 'range';
    }
    if (_inRange(element, tag, type) == false) return false;
    final pattern = attributes['pattern'];
    if (pattern != null && _textPatternTypes.contains(type)) {
      try {
        final regex = RegExp('^(?:$pattern)\$', unicode: true);
        if (!regex.hasMatch(value)) return false;
      } on FormatException {
        // An invalid pattern is ignored.
      }
    }
    return true;
  }

  static const _textPatternTypes = {
    '',
    'text',
    'search',
    'url',
    'tel',
    'email',
    'password',
  };

  static final RegExp _email = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}"
    r'[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$',
  );

  /// Whether constraint validation skips [element]: disabled (itself or by
  /// a disabled fieldset outside its first legend) or inside a `<datalist>`.
  static bool _barred(dom.Element element) {
    if (element.attributes.containsKey('disabled')) return true;
    dom.Element? child = element;
    for (var node = element.parent; node != null; node = node.parent) {
      if (node.localName == 'datalist') return true;
      if (node.localName == 'fieldset' &&
          node.attributes.containsKey('disabled')) {
        dom.Element? legend;
        for (final candidate in node.children) {
          if (candidate.localName == 'legend') {
            legend = candidate;
            break;
          }
        }
        if (!identical(legend, child)) return true;
      }
      child = node;
    }
    return false;
  }

  static bool _selectIsEmpty(dom.Element select) {
    final options = [
      for (final node in _descendants(select))
        if (node.localName == 'option') node,
    ];
    if (options.isEmpty) return true;
    final selected = options.where(
      (option) => option.attributes.containsKey('selected'),
    );
    final multiple = select.attributes.containsKey('multiple');
    if (multiple) return selected.isEmpty;
    final size = int.tryParse(select.attributes['size'] ?? '') ?? 1;
    // The selected option, else the first one for a drop-down list.
    final dom.Element? chosen = selected.isNotEmpty
        ? selected.last
        : size <= 1
        ? options.first
        : null;
    if (chosen == null) return true;
    // A placeholder label option: the first option, empty value, in the
    // select itself.
    return identical(chosen, options.first) &&
        identical(chosen.parent, select) &&
        size <= 1 &&
        _optionValue(chosen).isEmpty;
  }

  static String _optionValue(dom.Element option) =>
      option.attributes['value'] ?? option.text.trim();

  /// Whether an input with a range limitation (`min`/`max`, or a range
  /// input) has its value within it (null: no limitation or no value).
  static bool? _inRange(dom.Element element, String tag, String type) {
    if (tag != 'input' || _barred(element)) return null;
    final attributes = element.attributes;
    if (attributes.containsKey('readonly')) return null;
    final value = attributes['value'] ?? '';
    switch (type) {
      case 'number' || 'range':
        final min =
            double.tryParse(attributes['min'] ?? '') ??
            (type == 'range' ? 0 : null);
        final max =
            double.tryParse(attributes['max'] ?? '') ??
            (type == 'range' ? 100 : null);
        if (min == null && max == null) return null;
        // A range input's value is clamped into its range.
        if (type == 'range') return true;
        final number = double.tryParse(value);
        if (number == null) return true;
        return (min == null || number >= min) && (max == null || number <= max);
      case 'date' || 'month' || 'week' || 'time' || 'datetime-local':
        final min = attributes['min'];
        final max = attributes['max'];
        if (min == null && max == null) return null;
        if (value.isEmpty) return true;
        // These formats compare in order as strings of the same shape.
        return (min == null ||
                min.length != value.length ||
                value.compareTo(min) >= 0) &&
            (max == null ||
                max.length != value.length ||
                value.compareTo(max) <= 0);
    }
    return null;
  }

  static dom.Element? _formOf(dom.Element element) {
    for (var node = element.parent; node != null; node = node.parent) {
      if (node.localName == 'form') return node;
    }
    return null;
  }

  static dom.Element _rootOf(dom.Element element) {
    var node = element;
    while (node.parent != null) {
      node = node.parent!;
    }
    return node;
  }

  static Iterable<dom.Element> _descendants(dom.Element root) sync* {
    final pending = [...root.children.reversed];
    while (pending.isNotEmpty) {
      final element = pending.removeLast();
      yield element;
      pending.addAll(element.children.reversed);
    }
  }

  /// The validity of a form or fieldset, the default button and the
  /// radio-group pseudo-classes depend on other elements.
  @override
  bool get dependsOnPositionOrContent => switch (kind) {
    _FormKind.isDefault ||
    _FormKind.indeterminate ||
    _FormKind.valid ||
    _FormKind.invalid => true,
    _ => false,
  };

  static bool _isField(String tag) =>
      tag == 'input' || tag == 'select' || tag == 'textarea';

  static bool _isEditable(CssElementData e) {
    final attributes = e.element.attributes;
    final editable = attributes['contenteditable'];
    if (editable != null) {
      final value = cssAsciiLowerCase(editable);
      if (value == '' || value == 'true' || value == 'plaintext-only') {
        return true;
      }
    }
    if (attributes.containsKey('readonly') ||
        attributes.containsKey('disabled')) {
      return false;
    }
    if (e.tag == 'textarea') return true;
    return e.tag == 'input' &&
        _textInputTypes.contains(
          cssAsciiLowerCase(attributes['type'] ?? '').trim(),
        );
  }
}

// --- Parser ---

/// Pseudo-classes that are valid but never match a static message.
const _neverPseudoClasses = {
  'hover', 'active', 'focus', 'focus-within', 'focus-visible', 'visited', //
  'target', 'past', 'future', 'playing',
  'paused', 'seeking', 'buffering', 'stalled', 'muted', 'volume-locked',
  'fullscreen', 'modal', 'picture-in-picture', 'popover-open', 'open',
  'closed', 'autofill', '-webkit-autofill', 'user-invalid', 'user-valid',
  'host', 'state', 'xr-overlay',
  'active-view-transition', '-webkit-full-screen',
  '-webkit-full-screen-ancestor', '-webkit-full-page-media',
};

/// Pseudo-classes that may follow a pseudo-element (`::before:hover`).
const _userActionPseudoClasses = {
  'hover',
  'active',
  'focus',
  'focus-within',
  'focus-visible',
};

/// Pseudo-elements written with one colon for compatibility.
const _legacyPseudoElements = {'before', 'after', 'first-line', 'first-letter'};

const _pseudoElements = {
  'before', 'after', 'first-line', 'first-letter', 'selection', //
  'placeholder', 'marker', 'backdrop', 'file-selector-button', 'cue',
  'grammar-error', 'spelling-error', 'target-text', 'search-text',
  'details-content', 'scroll-marker', 'scroll-marker-group', 'column',
  'view-transition', 'checkmark', 'picker-icon',
};

const _functionalPseudoElements = {
  'part', 'slotted', 'highlight', 'cue', 'picker', 'scroll-button', //
  'view-transition-group', 'view-transition-image-pair',
  'view-transition-old', 'view-transition-new',
};

final class _CompoundBuilder {
  _CompoundBuilder(this.tag, {this.neverMatches = false, this.types = 0});

  final String? tag;
  String? id;
  final classes = <String>[];
  final rest = <_Simple>[];
  bool neverMatches;
  bool pseudoElement = false;
  int _ids = 0;
  int _classes = 0;

  /// Type-level specificity so far (the type selector, pseudo-elements).
  int types;

  void addId(String value) {
    _ids++;
    // `#a#b` is valid but never matches: an element has one id.
    if (id != null && id != value) neverMatches = true;
    id ??= value;
  }

  void addClass(String value) {
    _classes++;
    if (!classes.contains(value)) classes.add(value);
  }

  void add(_Simple simple) {
    final (i, c, t) = simple.specificity;
    _ids += i;
    _classes += c;
    types += t;
    if (simple is _Never) {
      neverMatches = true;
    } else {
      rest.add(simple);
    }
  }

  void addPseudoElement() {
    pseudoElement = true;
    neverMatches = true;
    types++;
  }

  _Compound build() {
    // Cheap tests first: attributes before structural and logical ones.
    rest.sort((a, b) => _cost(a).compareTo(_cost(b)));
    return _Compound(
      tag: tag,
      id: id,
      classes: classes.isEmpty ? const [] : List.unmodifiable(classes),
      rest: rest.isEmpty ? const [] : List.unmodifiable(rest),
      neverMatches: neverMatches,
      pseudoElement: pseudoElement,
      specificity: (_ids, _classes, types),
    );
  }

  static int _cost(_Simple simple) => switch (simple) {
    _Attr() || _Root() || _Link() || _Defined() || _FormState() => 0,
    _Nth() || _Only() || _Empty() || _Lang() || _Dir() => 1,
    _Logical() => 2,
    _Has() => 3,
    _Never() => 0,
  };
}

final class _SelectorParser {
  _SelectorParser(this.t, {this.strict = false});

  final CssTokenList t;

  /// Whether forgiving selector lists are parsed like plain ones.
  final bool strict;

  /// Nesting of selector-taking pseudo-classes around the current position.
  int _depth = 0;
  bool _inHas = false;

  /// Set when the selector being parsed exceeds a size limit.
  bool _overLimit = false;

  bool _isDelim(int i, String value) {
    final token = t[i];
    return token is CssDelimToken && token.value == value;
  }

  /// A selector list; invalid entries make it null unless [forgiving].
  List<CssSelector>? list(
    int start,
    int end, {
    bool forgiving = false,
    bool relative = false,
  }) {
    final result = <CssSelector>[];
    var partStart = start;
    while (true) {
      var j = partStart;
      while (j < end && t[j].type != CssTokenType.comma) {
        j = t.skip(j);
      }
      final selector = complex(
        partStart,
        j < end ? j : end,
        relative: relative,
      );
      if (selector != null) {
        result.add(selector);
      } else if (!forgiving || _overLimit) {
        return null;
      }
      if (j >= end) break;
      partStart = j + 1;
    }
    return result;
  }

  /// One complex selector in `[start, end)`, or null.
  CssSelector? complex(int start, int end, {bool relative = false}) {
    final s = t.skipWhitespace(start, end);
    final e = t.trimEnd(s, end);
    if (s >= e) return null;
    if (_depth == 0 && t[e - 1].end - t[s].start > CssSelector.maxLength) {
      _overLimit = true;
      return null;
    }
    final compounds = <_Compound>[];
    final combinators = <CssCombinator>[];
    var i = s;
    if (relative) {
      compounds.add(_Compound.hasAnchor);
      final leading = _combinator(i);
      if (leading != null) {
        combinators.add(leading);
        i = t.skipWhitespace(i + 1, e);
        if (i >= e) return null;
      } else {
        combinators.add(CssCombinator.descendant);
      }
    }
    while (true) {
      if (compounds.length >= CssSelector.maxCompounds) {
        _overLimit = true;
        return null;
      }
      final parsed = _compound(i, e);
      if (parsed == null) return null;
      final (compound, next) = parsed;
      compounds.add(compound);
      i = next;
      if (i >= e) break;
      // Nothing may follow a pseudo-element.
      if (compound.pseudoElement) return null;
      final afterSpace = t.skipWhitespace(i, e);
      final combinator = _combinator(afterSpace);
      if (combinator != null) {
        i = t.skipWhitespace(afterSpace + 1, e);
        if (i >= e) return null;
        combinators.add(combinator);
      } else if (afterSpace > i) {
        combinators.add(CssCombinator.descendant);
        i = afterSpace;
      } else {
        return null;
      }
    }
    return CssSelector._(
      List.unmodifiable(compounds),
      List.unmodifiable(combinators),
    );
  }

  CssCombinator? _combinator(int i) {
    final token = t[i];
    if (token is! CssDelimToken) return null;
    return switch (token.value) {
      '>' => CssCombinator.child,
      '+' => CssCombinator.adjacentSibling,
      '~' => CssCombinator.generalSibling,
      _ => null,
    };
  }

  bool _isTypeName(int i) => t[i] is CssIdentToken || _isDelim(i, '*');

  (_Compound, int)? _compound(int start, int end) {
    var i = start;
    String? tag;
    var neverMatches = false;
    var types = 0;
    // A type selector, with an optional namespace prefix.
    if (_isDelim(i, '|')) {
      // `|name`: elements without a namespace; HTML elements have one.
      if (i + 1 >= end || !_isTypeName(i + 1)) return null;
      neverMatches = true;
      final name = t[i + 1];
      if (name is CssIdentToken) types++;
      i += 2;
    } else if (_isTypeName(i)) {
      if (i + 2 < end && _isDelim(i + 1, '|') && _isTypeName(i + 2)) {
        // `ns|name` needs an @namespace declaration, which is unsupported;
        // `*|name` is any namespace.
        if (t[i] is CssIdentToken) return null;
        i += 2;
      }
      final name = t[i];
      if (name is CssIdentToken) {
        tag = cssAsciiLowerCase(name.value);
        types++;
      }
      i++;
    }
    final compound = _CompoundBuilder(
      tag,
      neverMatches: neverMatches,
      types: types,
    );
    var simple = 0;
    var afterPseudoElement = false;
    while (i < end) {
      final token = t[i];
      if (token.isWhitespace) break;
      final isSubclass =
          token is CssHashToken ||
          token.type == CssTokenType.leftBracket ||
          token.type == CssTokenType.colon ||
          _isDelim(i, '.');
      if (!isSubclass) break;
      if (++simple > CssSelector.maxSimpleSelectors) {
        _overLimit = true;
        return null;
      }
      if (token is CssHashToken) {
        if (!token.isId || afterPseudoElement) return null;
        compound.addId(token.value);
        i++;
      } else if (token.type == CssTokenType.leftBracket) {
        final close = t.closeOf(i);
        if (afterPseudoElement || close >= end) return null;
        final attribute = _attribute(i + 1, close);
        if (attribute == null) return null;
        compound.add(attribute);
        i = close + 1;
      } else if (token.type == CssTokenType.colon) {
        final next = _pseudo(i, end, compound, afterPseudoElement);
        if (next == null) return null;
        afterPseudoElement = compound.pseudoElement;
        i = next;
      } else {
        // `.` followed by an identifier.
        if (afterPseudoElement || i + 1 >= end) return null;
        final name = t[i + 1];
        if (name is! CssIdentToken) return null;
        compound.addClass(name.value);
        i += 2;
      }
    }
    if (i == start) return null;
    return (compound.build(), i);
  }

  int? _pseudo(
    int i,
    int end,
    _CompoundBuilder compound,
    bool afterPseudoElement,
  ) {
    var j = i + 1;
    if (j >= end) return null;
    if (t[j].type == CssTokenType.colon) {
      j++;
      if (j >= end || afterPseudoElement || _depth > 0) return null;
      return _pseudoElement(j, end, compound);
    }
    final token = t[j];
    if (token is CssIdentToken) {
      final name = cssAsciiLowerCase(token.value);
      if (_legacyPseudoElements.contains(name)) {
        if (afterPseudoElement || _depth > 0) return null;
        compound.addPseudoElement();
        return j + 1;
      }
      if (afterPseudoElement && !_userActionPseudoClasses.contains(name)) {
        return null;
      }
      final simple = _pseudoClass(name);
      if (simple == null) return null;
      compound.add(simple);
      return j + 1;
    }
    if (token is CssFunctionToken) {
      final close = t.closeOf(j);
      if (afterPseudoElement || close >= end) return null;
      final simple = _functionalPseudoClass(
        cssAsciiLowerCase(token.name),
        j + 1,
        close,
      );
      if (simple == null) return null;
      compound.add(simple);
      return close + 1;
    }
    return null;
  }

  int? _pseudoElement(int j, int end, _CompoundBuilder compound) {
    final token = t[j];
    if (token is CssIdentToken) {
      final name = cssAsciiLowerCase(token.value);
      // Blink accepts any `::-webkit-` pseudo-element and matches nothing.
      if (!_pseudoElements.contains(name) && !name.startsWith('-webkit-')) {
        return null;
      }
      compound.addPseudoElement();
      return j + 1;
    }
    if (token is CssFunctionToken) {
      final close = t.closeOf(j);
      if (close >= end ||
          !_functionalPseudoElements.contains(cssAsciiLowerCase(token.name))) {
        return null;
      }
      compound.addPseudoElement();
      return close + 1;
    }
    return null;
  }

  _Simple? _pseudoClass(String name) => switch (name) {
    'root' || 'scope' => const _Root(),
    'empty' => const _Empty(),
    'first-child' => _Nth(0, 1, _NthKind.child),
    'last-child' => _Nth(0, 1, _NthKind.lastChild),
    'only-child' => const _Only(false),
    'first-of-type' => _Nth(0, 1, _NthKind.ofType),
    'last-of-type' => _Nth(0, 1, _NthKind.lastOfType),
    'only-of-type' => const _Only(true),
    'link' || 'any-link' || '-webkit-any-link' => const _Link(),
    'defined' => const _Defined(),
    'checked' => const _FormState(_FormKind.checked),
    'disabled' => const _FormState(_FormKind.disabled),
    'enabled' => const _FormState(_FormKind.enabled),
    'required' => const _FormState(_FormKind.required),
    'optional' => const _FormState(_FormKind.optional),
    'read-only' => const _FormState(_FormKind.readOnly),
    'read-write' => const _FormState(_FormKind.readWrite),
    'placeholder-shown' => const _FormState(_FormKind.placeholderShown),
    'default' => const _FormState(_FormKind.isDefault),
    'indeterminate' => const _FormState(_FormKind.indeterminate),
    'valid' => const _FormState(_FormKind.valid),
    'invalid' => const _FormState(_FormKind.invalid),
    'in-range' => const _FormState(_FormKind.inRange),
    'out-of-range' => const _FormState(_FormKind.outOfRange),
    _ when _neverPseudoClasses.contains(name) => const _Never((0, 1, 0)),
    _ => null,
  };

  _Simple? _functionalPseudoClass(String name, int start, int end) {
    switch (name) {
      // Chrome never shipped the unprefixed `:matches()` alias of `:is()`.
      case 'not' || 'is' || 'where' || '-webkit-any':
        if (_depth >= CssSelector.maxNotDepth) {
          _overLimit = true;
          return null;
        }
        final kind = switch (name) {
          'not' => _LogicalKind.not,
          'where' => _LogicalKind.where,
          _ => _LogicalKind.isAny,
        };
        _depth++;
        final selectors = list(
          start,
          end,
          forgiving: !strict && kind != _LogicalKind.not,
        );
        _depth--;
        if (selectors == null) return null;
        if (kind == _LogicalKind.not && selectors.isEmpty) return null;
        return _Logical(kind, selectors);
      case 'has':
        if (_inHas) return null;
        if (_depth >= CssSelector.maxNotDepth) {
          _overLimit = true;
          return null;
        }
        _inHas = true;
        _depth++;
        final selectors = list(start, end, relative: true);
        _depth--;
        _inHas = false;
        if (selectors == null || selectors.isEmpty) return null;
        return _Has(selectors);
      case 'nth-child' || 'nth-last-child' || 'nth-of-type':
      case 'nth-last-of-type':
        return _nth(name, start, end);
      case 'lang':
        return _lang(start, end);
      case 'dir':
        final s = t.skipWhitespace(start, end);
        final e = t.trimEnd(s, end);
        if (e - s != 1) return null;
        final token = t[s];
        if (token is! CssIdentToken) return null;
        return switch (cssAsciiLowerCase(token.value)) {
          'ltr' => const _Dir(false),
          'rtl' => const _Dir(true),
          _ => const _Never((0, 1, 0)),
        };
      case 'host' || 'host-context' || 'state':
        return const _Never((0, 1, 0));
    }
    return null;
  }

  _Simple? _lang(int start, int end) {
    final ranges = <String>[];
    var partStart = start;
    while (true) {
      var j = partStart;
      while (j < end && t[j].type != CssTokenType.comma) {
        j = t.skip(j);
      }
      final s = t.skipWhitespace(partStart, j);
      final e = t.trimEnd(s, j);
      if (e - s != 1) return null;
      final token = t[s];
      final value = switch (token) {
        CssIdentToken(:final value) || CssStringToken(:final value) => value,
        _ => null,
      };
      if (value == null) return null;
      ranges.add(cssAsciiLowerCase(value));
      if (j >= end) break;
      partStart = j + 1;
    }
    return _Lang(ranges);
  }

  _Simple? _nth(String name, int start, int end) {
    final ofType = name.endsWith('of-type');
    final kind = switch (name) {
      'nth-child' => _NthKind.child,
      'nth-last-child' => _NthKind.lastChild,
      'nth-of-type' => _NthKind.ofType,
      _ => _NthKind.lastOfType,
    };
    var anEnd = end;
    int? ofStart;
    for (var k = start; k < end; k = t.skip(k)) {
      final token = t[k];
      if (token is CssIdentToken && cssEqualsIgnoreCase(token.value, 'of')) {
        anEnd = k;
        ofStart = k + 1;
        break;
      }
    }
    if (ofStart != null && ofType) return null;
    final terms = _anPlusB(start, anEnd);
    if (terms == null) return null;
    List<CssSelector>? of;
    if (ofStart != null) {
      // `of` must be separated from An+B by whitespace.
      if (anEnd == start || !t[anEnd - 1].isWhitespace) return null;
      if (_depth >= CssSelector.maxNotDepth) {
        _overLimit = true;
        return null;
      }
      _depth++;
      of = list(ofStart, end);
      _depth--;
      if (of == null || of.isEmpty) return null;
    }
    return _Nth(terms.$1, terms.$2, kind, of);
  }

  /// The An+B microsyntax (CSS Syntax Level 3, §6.2).
  (int, int)? _anPlusB(int start, int end) {
    final s = t.skipWhitespace(start, end);
    final e = t.trimEnd(s, end);
    if (s >= e) return null;
    final first = t[s];
    switch (first) {
      case CssIdentToken(:final value):
        final lower = cssAsciiLowerCase(value);
        if (s + 1 == e && lower == 'odd') return (2, 1);
        if (s + 1 == e && lower == 'even') return (2, 0);
        if (lower.startsWith('-')) {
          return _nForm(-1, lower.substring(1), s + 1, e);
        }
        return _nForm(1, lower, s + 1, e);
      case CssNumberToken(:final value, :final isInteger):
        if (s + 1 != e || !isInteger) return null;
        return (0, _clampInt(value));
      case CssDimensionToken(:final value, :final unit, :final isInteger):
        if (!isInteger) return null;
        return _nForm(_clampInt(value), cssAsciiLowerCase(unit), s + 1, e);
      case CssDelimToken(value: '+'):
        // `+n…`: the `+` must touch the `n`.
        if (s + 1 >= e) return null;
        final next = t[s + 1];
        if (next is! CssIdentToken) return null;
        final lower = cssAsciiLowerCase(next.value);
        if (lower.startsWith('-')) return null;
        return _nForm(1, lower, s + 2, e);
      default:
        return null;
    }
  }

  /// The rest of An+B after `A` and an `n`-unit ([unit] is `n`, `n-` or
  /// `n-<digits>`); `[from, end)` holds the B part.
  (int, int)? _nForm(int a, String unit, int from, int end) {
    final rest = <CssToken>[
      for (var k = from; k < end; k++)
        if (!t[k].isWhitespace) t[k],
    ];
    if (unit == 'n') {
      if (rest.isEmpty) return (a, 0);
      if (rest.length == 1) {
        final b = rest[0];
        if (b is CssNumberToken && b.isInteger && b.hasSign) {
          return (a, _clampInt(b.value));
        }
        return null;
      }
      if (rest.length == 2) {
        final sign = rest[0];
        final b = rest[1];
        if (sign is CssDelimToken &&
            (sign.value == '+' || sign.value == '-') &&
            b is CssNumberToken &&
            b.isInteger &&
            !b.hasSign) {
          final value = _clampInt(b.value);
          return (a, sign.value == '-' ? -value : value);
        }
      }
      return null;
    }
    if (unit == 'n-') {
      if (rest.length != 1) return null;
      final b = rest[0];
      if (b is CssNumberToken && b.isInteger && !b.hasSign) {
        return (a, -_clampInt(b.value));
      }
      return null;
    }
    if (unit.length > 2 && unit.startsWith('n-') && rest.isEmpty) {
      final digits = unit.substring(2);
      for (var k = 0; k < digits.length; k++) {
        final c = digits.codeUnitAt(k);
        if (c < 0x30 || c > 0x39) return null;
      }
      final value = digits.length > 9 ? _maxNth : int.parse(digits);
      return (a, -value);
    }
    return null;
  }

  static const int _maxNth = 1 << 30;

  static int _clampInt(double value) {
    if (value.isNaN) return 0;
    if (value >= _maxNth) return _maxNth;
    if (value <= -_maxNth) return -_maxNth;
    return value.toInt();
  }

  /// The inside of an attribute selector, `[start, end)`.
  _Simple? _attribute(int start, int end) {
    var i = t.skipWhitespace(start, end);
    final e = t.trimEnd(i, end);
    if (i >= e) return null;
    // Namespace prefixes: `*|name` (any) and `|name` (none) only.
    if (_isDelim(i, '*') && i + 1 < e && _isDelim(i + 1, '|')) {
      i += 2;
    } else if (_isDelim(i, '|') && i + 1 < e && t[i + 1] is CssIdentToken) {
      i += 1;
    }
    if (i >= e) return null;
    final nameToken = t[i];
    if (nameToken is! CssIdentToken) return null;
    if (i + 2 < e && _isDelim(i + 1, '|') && t[i + 2] is CssIdentToken) {
      return null; // an undeclared namespace prefix
    }
    final name = cssAsciiLowerCase(nameToken.value);
    i = t.skipWhitespace(i + 1, e);
    if (i >= e) return _Attr(name, _AttrOp.exists, '', null);
    final _AttrOp op;
    final matcher = t[i];
    if (matcher is! CssDelimToken) return null;
    if (matcher.value == '=') {
      op = _AttrOp.equals;
      i++;
    } else {
      if (i + 1 >= e || !_isDelim(i + 1, '=')) return null;
      final parsed = switch (matcher.value) {
        '~' => _AttrOp.includes,
        '|' => _AttrOp.dash,
        '^' => _AttrOp.prefix,
        r'$' => _AttrOp.suffix,
        '*' => _AttrOp.substring,
        _ => null,
      };
      if (parsed == null) return null;
      op = parsed;
      i += 2;
    }
    i = t.skipWhitespace(i, e);
    if (i >= e) return null;
    final value = switch (t[i]) {
      CssIdentToken(:final value) || CssStringToken(:final value) => value,
      _ => null,
    };
    if (value == null) return null;
    i = t.skipWhitespace(i + 1, e);
    bool? caseInsensitive;
    if (i < e) {
      final flag = t[i];
      if (flag is! CssIdentToken) return null;
      switch (cssAsciiLowerCase(flag.value)) {
        case 'i':
          caseInsensitive = true;
        case 's':
          caseInsensitive = false;
        default:
          return null;
      }
      if (t.skipWhitespace(i + 1, e) < e) return null;
    }
    return _Attr(name, op, value, caseInsensitive);
  }
}

// --- Per-element data and the match context ---

/// What selector matching reads from one element, computed once per
/// [CssMatchContext]: its lower-case tag, id, class set (split on ASCII
/// whitespace), sibling positions, ancestor filter, language and direction.
final class CssElementData {
  CssElementData._(this.element, this.tag, this.id, this.classes);

  /// The element.
  final dom.Element element;

  /// The local name, ASCII lower case.
  final String tag;

  /// The `id` attribute, or empty.
  final String id;

  /// The distinct classes of the `class` attribute.
  final List<String> classes;

  Set<String>? _classSet;

  CssElementData? _parent;
  bool _parentKnown = false;

  _Siblings? _siblings;
  int _index = 0;
  int _typeIndex = 0;
  CssElementData? _previous;
  CssElementData? _next;
  List<CssElementData>? _children;

  Uint32List? _filter;

  String? _lang;
  bool _langKnown = false;
  bool? _rtl;

  /// Whether the element has the class [name] (case-sensitive).
  bool hasClass(String name) {
    final classes = this.classes;
    if (classes.length <= 8) {
      for (var k = 0; k < classes.length; k++) {
        if (classes[k] == name) return true;
      }
      return false;
    }
    return (_classSet ??= classes.toSet()).contains(name);
  }
}

/// The element children of one parent node.
final class _Siblings {
  _Siblings(this.list, this.typeCounts);

  final List<CssElementData> list;
  final Map<String, int> typeCounts;
}

final class _Frame {
  _Frame(this.element);

  final CssElementData element;
  int next = 0;
  bool found = false;
}

/// Per-resolution element data and work budgets for authored styles: one
/// for selector matching and one for custom-property (`var()`)
/// substitution.
///
/// The DOM must not change while a context is in use.
class CssMatchContext {
  /// Creates a context allowing [maxVisits] selector-match steps and
  /// [maxSubstitutedCharacters] characters of `var()` substitution.
  CssMatchContext({
    int maxVisits = 2000000,
    int maxSubstitutedCharacters = CssSubstitutionBudget.defaultMaxCharacters,
    this.emulatedRootAttributes = const {},
  }) : _remaining = maxVisits,
       _maxVisits = maxVisits,
       substitutionBudget = CssSubstitutionBudget(
         maxCharacters: maxSubstitutedCharacters,
       );

  /// Attributes that attribute selectors see, with an empty value, on the
  /// root (`html`) and `body` elements although the message does not have
  /// them: the markers a mail client adds in its dark mode (Outlook's
  /// `data-ogsc`), so that rules written for it match.
  final Set<String> emulatedRootAttributes;

  /// Shared by every style resolver using this context, so `var()`
  /// substitution across a whole render pass is bounded.
  final CssSubstitutionBudget substitutionBudget;

  int _remaining;
  final int _maxVisits;

  final _elements = HashMap<dom.Element, CssElementData>.identity();
  final _siblingsOf = HashMap<dom.Node, _Siblings>.identity();
  final _nthOf =
      HashMap<List<CssSelector>, HashMap<dom.Node, Int32List>>.identity();
  final _hasResults =
      HashMap<CssSelector, HashMap<CssElementData, bool>>.identity();
  dom.Element? _hasAnchor;

  /// The number of match steps charged so far.
  int get visits => _maxVisits - (_remaining < 0 ? 0 : _remaining);

  /// Charges one match step; throws [CssMatchLimitException] once the
  /// budget is spent.
  void visit() {
    if (--_remaining < 0) {
      throw CssMatchLimitException(
        observed: _maxVisits + 1,
        allowed: _maxVisits,
      );
    }
  }

  /// The cached data of [element].
  CssElementData dataOf(dom.Element element) => _data(element);

  CssElementData _data(dom.Element element) =>
      _elements[element] ??= CssElementData._(
        element,
        cssAsciiLowerCase(element.localName ?? ''),
        element.attributes['id'] ?? '',
        _splitClasses(element.attributes['class']),
      );

  static List<String> _splitClasses(String? value) {
    if (value == null || value.isEmpty) return const [];
    List<String>? classes;
    final n = value.length;
    var i = 0;
    while (i < n) {
      while (i < n && _isAsciiWhitespace(value.codeUnitAt(i))) {
        i++;
      }
      final start = i;
      while (i < n && !_isAsciiWhitespace(value.codeUnitAt(i))) {
        i++;
      }
      if (i > start) {
        final name = i - start == n ? value : value.substring(start, i);
        classes ??= <String>[];
        if (!classes.contains(name)) classes.add(name);
      }
    }
    return classes ?? const [];
  }

  /// The 1-based position of [element] among its parent's element children
  /// (1 for an element without a parent).
  int position(dom.Element element) {
    final data = _data(element);
    _siblings(data);
    return data._index;
  }

  /// The previous element sibling of [element].
  dom.Element? previous(dom.Element element) =>
      _previous(_data(element))?.element;

  CssElementData? _parent(CssElementData e) {
    if (e._parentKnown) return e._parent;
    e._parentKnown = true;
    final parent = e.element.parent;
    return e._parent = parent == null ? null : _data(parent);
  }

  _Siblings _siblings(CssElementData e) {
    final known = e._siblings;
    if (known != null) return known;
    final parentNode = e.element.parentNode;
    if (parentNode != null) {
      final siblings = _siblingsOf[parentNode] ??= _indexChildren(parentNode);
      if (e._siblings != null) return siblings;
    }
    // Detached (or not among its parent's nodes): an only child.
    e
      .._index = 1
      .._typeIndex = 1;
    return e._siblings = _Siblings([e], {e.tag: 1});
  }

  _Siblings _indexChildren(dom.Node parent) {
    final list = <CssElementData>[];
    final counts = <String, int>{};
    final siblings = _Siblings(list, counts);
    CssElementData? previous;
    for (final node in parent.nodes) {
      if (node is! dom.Element) continue;
      final data = _data(node);
      final typeIndex = (counts[data.tag] ?? 0) + 1;
      counts[data.tag] = typeIndex;
      data
        .._siblings = siblings
        .._index = list.length + 1
        .._typeIndex = typeIndex
        .._previous = previous;
      previous?._next = data;
      previous = data;
      list.add(data);
    }
    return siblings;
  }

  CssElementData? _previous(CssElementData e) {
    _siblings(e);
    return e._previous;
  }

  CssElementData? _nextSibling(CssElementData e) {
    _siblings(e);
    return e._next;
  }

  List<CssElementData> _childrenOf(CssElementData e) {
    final known = e._children;
    if (known != null) return known;
    for (final node in e.element.nodes) {
      if (node is dom.Element) {
        return e._children = _siblings(_data(node)).list;
      }
    }
    return e._children = const [];
  }

  int _nthIndex(CssElementData e, _NthKind kind, List<CssSelector>? of) {
    final siblings = _siblings(e);
    if (of != null) {
      final parent = e.element.parentNode;
      final positions = parent == null
          ? null
          : (_nthOf[of] ??= HashMap.identity())[parent] ??= _positionsOf(
              siblings,
              of,
            );
      if (positions == null) {
        final matches = of.any((s) => s.matchesElement(e, this));
        return matches ? 1 : 0;
      }
      final position = positions[e._index - 1];
      if (position == 0) return 0;
      return kind == _NthKind.child
          ? position
          : positions[siblings.list.length] - position + 1;
    }
    return switch (kind) {
      _NthKind.child => e._index,
      _NthKind.lastChild => siblings.list.length - e._index + 1,
      _NthKind.ofType => e._typeIndex,
      _NthKind.lastOfType =>
        (siblings.typeCounts[e.tag] ?? 1) - e._typeIndex + 1,
    };
  }

  /// For each sibling, its 1-based position among the siblings matching
  /// [of] (0 when it does not match); the last slot holds their count.
  Int32List _positionsOf(_Siblings siblings, List<CssSelector> of) {
    final positions = Int32List(siblings.list.length + 1);
    var count = 0;
    for (var k = 0; k < siblings.list.length; k++) {
      final sibling = siblings.list[k];
      if (of.any((s) => s.matchesElement(sibling, this))) {
        positions[k] = ++count;
      }
    }
    positions[siblings.list.length] = count;
    return positions;
  }

  /// The Bloom filter of the tags, ids and classes of [e]'s ancestors.
  Uint32List _ancestorFilter(CssElementData e) {
    final known = e._filter;
    if (known != null) return known;
    final chain = <CssElementData>[];
    for (CssElementData? cur = e; cur != null && cur._filter == null;) {
      chain.add(cur);
      cur = _parent(cur);
    }
    for (var k = chain.length - 1; k >= 0; k--) {
      final element = chain[k];
      final parent = _parent(element);
      if (parent == null) {
        element._filter = _emptyFilter;
        continue;
      }
      final inherited = parent._filter!;
      // Copy on write: a parent whose keys are all present already shares
      // its own filter with its children.
      var filter = inherited;
      var copied = false;
      void add(int key) {
        final a = key & 511;
        final b = (key >> 9) & 511;
        if (filter[a >> 5] & (1 << (a & 31)) != 0 &&
            filter[b >> 5] & (1 << (b & 31)) != 0) {
          return;
        }
        if (!copied) {
          filter = Uint32List.fromList(inherited);
          copied = true;
        }
        _setBits(filter, key);
      }

      if (parent.tag.isNotEmpty) add(_tagKey(parent.tag));
      if (parent.id.isNotEmpty) add(_idKey(parent.id));
      for (final name in parent.classes) {
        add(_classKey(name));
      }
      element._filter = filter;
    }
    return e._filter!;
  }

  static final Uint32List _emptyFilter = Uint32List(_filterWords);

  String? _langOf(CssElementData e) {
    if (e._langKnown) return e._lang;
    final chain = <CssElementData>[];
    String? found;
    for (CssElementData? cur = e; cur != null; cur = _parent(cur)) {
      if (cur._langKnown) {
        found = cur._lang;
        break;
      }
      chain.add(cur);
      final attributes = cur.element.attributes;
      final lang = attributes['lang'] ?? attributes['xml:lang'];
      if (lang != null) {
        found = cssAsciiLowerCase(lang.trim());
        break;
      }
    }
    for (final element in chain) {
      element
        .._lang = found
        .._langKnown = true;
    }
    return e._lang;
  }

  bool _isRtl(CssElementData e) {
    final known = e._rtl;
    if (known != null) return known;
    final chain = <CssElementData>[];
    bool? found;
    for (CssElementData? cur = e; cur != null; cur = _parent(cur)) {
      if (cur._rtl != null) {
        found = cur._rtl;
        break;
      }
      chain.add(cur);
      final dir = cssAsciiLowerCase(
        (cur.element.attributes['dir'] ?? '').trim(),
      );
      if (dir == 'rtl' || dir == 'ltr') {
        found = dir == 'rtl';
        break;
      }
      if (dir == 'auto' || (dir.isEmpty && cur.tag == 'bdi')) {
        found = _autoDirectionIsRtl(cur.element);
        break;
      }
    }
    found ??= false;
    for (final element in chain) {
      element._rtl = found;
    }
    return found;
  }

  /// The direction of the first strong character of [element]'s text (HTML
  /// `dir=auto`), skipping descendants with their own direction.
  static bool _autoDirectionIsRtl(dom.Element element) {
    final pending = <dom.Node>[...element.nodes.reversed];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is dom.Text) {
        final data = node.data;
        for (var i = 0; i < data.length; i++) {
          final strong = _strongDirection(data.codeUnitAt(i));
          if (strong != 0) return strong == 1;
        }
      } else if (node is dom.Element) {
        final tag = node.localName;
        if (tag == 'script' ||
            tag == 'style' ||
            tag == 'textarea' ||
            tag == 'bdi') {
          continue;
        }
        final dir = cssAsciiLowerCase(node.attributes['dir'] ?? '');
        if (dir == 'ltr' || dir == 'rtl' || dir == 'auto') continue;
        pending.addAll(node.nodes.reversed);
      }
    }
    return false;
  }

  /// 1 for a strong right-to-left character, 2 for a strong left-to-right
  /// one, 0 otherwise (an approximation of the Unicode bidi classes).
  static int _strongDirection(int c) {
    if ((c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a)) return 2;
    if (c < 0xc0 || c == 0xd7 || c == 0xf7) return 0;
    if (c >= 0x0590 && c <= 0x08ff) return 1;
    if (c >= 0xfb1d && c <= 0xfdff) return 1;
    if (c >= 0xfe70 && c <= 0xfefe) return 1;
    if (c >= 0x2000 && c <= 0x2bff) return 0;
    if (c >= 0x3000 && c <= 0x303f) return 0;
    if (c >= 0xd800 && c <= 0xdfff) return 0;
    if (c >= 0xfe00 && c <= 0xfe6f) return 0;
    if (c >= 0xff00 && c <= 0xff20) return 0;
    return 2;
  }

  bool _hasMatches(CssSelector relative, CssElementData subject) {
    final cache = _hasResults[relative] ??= HashMap.identity();
    final cached = cache[subject];
    if (cached != null) return cached;
    final saved = _hasAnchor;
    _hasAnchor = subject.element;
    try {
      return cache[subject] = _searchHas(relative, subject);
    } finally {
      _hasAnchor = saved;
    }
  }

  bool _searchHas(CssSelector relative, CssElementData subject) {
    final compounds = relative._compounds;
    final combinators = relative._combinators;
    final leading = combinators[0];
    if (compounds.length == 2 && !relative.neverMatches) {
      final compound = compounds[1];
      if (leading == CssCombinator.descendant) {
        return _descendantMatches(relative, compound, subject);
      }
      if (leading == CssCombinator.child) {
        for (final child in _childrenOf(subject)) {
          if (compound.matches(child, this)) return true;
        }
        return false;
      }
    }
    if (leading == CssCombinator.descendant || leading == CssCombinator.child) {
      final childOnly = combinators.every((c) => c == CssCombinator.child);
      return _searchSubtree(
        relative,
        subject,
        childOnly ? compounds.length - 1 : null,
      );
    }
    // A sibling combinator leads: search the following siblings, and their
    // subtrees when a later combinator descends.
    final descends = combinators
        .skip(1)
        .any((c) => c == CssCombinator.descendant || c == CssCombinator.child);
    final adjacentOnly = combinators.every(
      (c) =>
          c == CssCombinator.adjacentSibling ||
          c == CssCombinator.descendant ||
          c == CssCombinator.child,
    );
    var steps = 0;
    for (var s = _nextSibling(subject); s != null; s = _nextSibling(s)) {
      steps++;
      if (relative.matchesElement(s, this)) return true;
      if (descends && _searchSubtree(relative, s, null)) return true;
      // `+ a + b` reaches at most as many siblings as it has compounds.
      if (adjacentOnly && steps >= compounds.length - 1 && !descends) break;
    }
    return false;
  }

  /// Whether a strict descendant of [root] matches [relative], searching
  /// at most [maxDepth] levels.
  bool _searchSubtree(
    CssSelector relative,
    CssElementData root,
    int? maxDepth,
  ) {
    final pending = <(CssElementData, int)>[];
    for (final child in _childrenOf(root).reversed) {
      pending.add((child, 1));
    }
    while (pending.isNotEmpty) {
      final (element, depth) = pending.removeLast();
      visit();
      if (relative.matchesElement(element, this)) return true;
      if (maxDepth != null && depth >= maxDepth) continue;
      for (final child in _childrenOf(element).reversed) {
        pending.add((child, depth + 1));
      }
    }
    return false;
  }

  /// Whether some strict descendant of [root] matches [compound], memoized
  /// per element for [relative] (filled bottom-up, so linear in total).
  bool _descendantMatches(
    CssSelector relative,
    _Compound compound,
    CssElementData root,
  ) {
    final memo = _hasResults[relative]!;
    final stack = [_Frame(root)];
    while (stack.isNotEmpty) {
      final frame = stack.last;
      final children = _childrenOf(frame.element);
      if (frame.found || frame.next >= children.length) {
        memo[frame.element] = frame.found;
        stack.removeLast();
        if (frame.found && stack.isNotEmpty) stack.last.found = true;
        continue;
      }
      final child = children[frame.next++];
      if (compound.matches(child, this)) {
        frame.found = true;
        continue;
      }
      final known = memo[child];
      if (known != null) {
        if (known) frame.found = true;
        continue;
      }
      stack.add(_Frame(child));
    }
    return memo[root]!;
  }
}

/// Selector matching exceeded its work budget
/// ([HtmlContentLimit.selectorBudget]).
class CssMatchLimitException extends HtmlContentLimitException {
  /// Creates the exception.
  const CssMatchLimitException({super.observed = 0, super.allowed = 0})
    : super(HtmlContentLimit.selectorBudget);
}

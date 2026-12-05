import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;

import 'css_declaration_expander.dart';
import 'css_property_registry.dart';
import 'css_selector.dart';
import 'css_stylesheet.dart';
import 'css_tokenizer.dart';
import 'css_values.dart';

/// The stylesheet and declaration parser: CSS Syntax Level 3 rule and
/// declaration parsing on the tokens of [CssTokenizer].
///
/// Error recovery follows the specification and browsers:
///
/// * A bad string (a newline inside quotes) or a bad URL invalidates only
///   the declaration it is in; the rest of the block and the stylesheet
///   still apply.
/// * An invalid declaration is skipped up to the next `;`; something that
///   is not a declaration (a nested rule, an IE hack such as `*zoom:1`) is
///   skipped up to the next `;` or past its first `{}` block.
/// * A rule whose selector list is invalid is dropped with its block;
///   unknown at-rules are skipped with their block; blocks still open at
///   the end of the input are closed there.
///
/// `@media` (nested anywhere), `@supports`, `@layer` (cascade layers) and
/// `@font-face` (collected for a font loader) and width-based
/// `@container` queries are understood; `@import`, `@namespace`, `@charset`, `@page`,
/// `@keyframes` and unknown at-rules are consumed without effect.
class CssParser {
  const CssParser._();

  /// Parses the concatenated text of all `<style>` blocks into a stylesheet.
  static CssStylesheet parseStylesheet(String css) =>
      parseStyleBlocks([(css, null)]);

  /// Parses `<style>` blocks, each with its `media` attribute, into one
  /// stylesheet. Parsing stops once more than [maxRules] rules exist.
  ///
  /// [diagnostics], when given, collects what the renderer ignores
  /// (unknown properties, rejected values, at-rules without effect).
  static CssStylesheet parseStyleBlocks(
    Iterable<(String, String?)> blocks, {
    int? maxRules,
    CssParseDiagnostics? diagnostics,
  }) {
    final builder = _StylesheetBuilder(maxRules, diagnostics);
    for (final (css, media) in blocks) {
      final query = media == null || media.trim().isEmpty
          ? null
          : CssMediaQuery.parse(media);
      builder.parse(css, query);
      if (builder.full) break;
    }
    return builder.build();
  }

  /// Parses a declaration block (`color:red; font-weight:bold !important`,
  /// a `style` attribute) into values and the set of `!important`
  /// properties.
  ///
  /// [diagnostics], when given, collects unknown properties and rejected
  /// values.
  static CssDecls parseInlineDeclarations(
    String text, {
    CssParseDiagnostics? diagnostics,
  }) {
    if (text.isEmpty) return CssDecls.empty;
    final tokens = CssTokenList(text);
    return declarationBlock(tokens, 0, tokens.length, diagnostics: diagnostics);
  }

  /// Parses [text] into component values (see [parseComponentValues] in
  /// `css_tokenizer.dart`), the input of the value parsers.
  static List<CssComponentValue> componentValues(String text) =>
      parseComponentValues(text);

  /// Parses the declarations in tokens `[start, end)`.
  static CssDecls declarationBlock(
    CssTokenList tokens,
    int start,
    int end, {
    CssParseDiagnostics? diagnostics,
  }) {
    final entries = <_Declaration>[];
    _declarationList(tokens, start, end, entries.add);
    return _expand(entries, diagnostics);
  }

  /// Expands shorthands, validates values and applies `!important` within
  /// one block.
  static CssDecls _expand(
    List<_Declaration> entries, [
    CssParseDiagnostics? diagnostics,
  ]) {
    if (entries.isEmpty) return CssDecls.empty;
    final values = <String, String>{};
    final important = <String>{};
    final pending = <String, String>{};
    for (final (:name, :value, important: hadImportant) in entries) {
      final lower = name.startsWith('--') ? name : cssAsciiLowerCase(name);
      final prop = lower == 'word-wrap' ? 'overflow-wrap' : lower;
      // Shorthands expand to longhands here; a value that does not match its
      // property's grammar (registry) is dropped, so an earlier valid value
      // still applies. A value with `var()` is checked after substitution:
      // a shorthand is then kept whole for each longhand and expanded later.
      final Map<String, String>? declarations;
      var deferred = false;
      if (!prop.startsWith('--') && CssValues.hasVar(value)) {
        final longhands = prop == 'all'
            ? CssPropertyRegistry.allLonghands
            : CssPropertyRegistry.lookup(prop)?.longhands ?? const <String>[];
        deferred = longhands.isNotEmpty;
        declarations = deferred
            ? {for (final longhand in longhands) longhand: value}
            : {prop: value};
      } else {
        declarations = CssDeclarationExpander.expand(prop, value);
        diagnostics?._declaration(prop, accepted: declarations != null);
      }
      if (declarations == null) continue;
      // Within one block, `!important` beats a later normal declaration of the
      // same property regardless of source order (`color:red!important;
      // color:blue` stays red), matching the cascade.
      for (final entry in declarations.entries) {
        if (!hadImportant && important.contains(entry.key)) continue;
        // Reinsertion also preserves order for overlapping supported properties
        // that haven't been expanded (for example font and font-size).
        values.remove(entry.key);
        values[entry.key] = entry.value;
        if (deferred) {
          pending[entry.key] = prop;
        } else {
          pending.remove(entry.key);
        }
        if (hadImportant) important.add(entry.key);
      }
    }
    return CssDecls(values, important, pending);
  }
}

/// One declaration as written: its name, value text (without `!important`)
/// and importance.
typedef _Declaration = ({String name, String value, bool important});

/// Consumes the declarations of a block (CSS Syntax "consume a block's
/// contents"), handing each valid one to [add].
void _declarationList(
  CssTokenList t,
  int start,
  int end,
  void Function(_Declaration) add,
) {
  var i = start;
  // The next top-level `;` (or [end]) at or after [i]. Every position the
  // loop visits is a top-level token, so the `;` found from one of them is
  // the next one for all positions up to it: remembering it keeps a run of
  // junk without semicolons (`a{} a{} ...`) linear.
  var semicolon = start - 1;
  while (i < end) {
    final token = t[i];
    final type = token.type;
    if (type == CssTokenType.whitespace || type == CssTokenType.semicolon) {
      i++;
      continue;
    }
    if (type == CssTokenType.atKeyword) {
      i = _skipAtRule(t, i, end);
      continue;
    }
    if (token is CssIdentToken) {
      if (semicolon < i) {
        semicolon = i;
        while (semicolon < end && t[semicolon].type != CssTokenType.semicolon) {
          semicolon = t.skip(semicolon);
        }
      }
      final j = semicolon;
      final declaration = _declaration(t, i, math.min(j, end));
      if (declaration != null) {
        add(declaration);
        i = j + 1;
        continue;
      }
    }
    // Not a declaration: a nested rule or junk, which ends at a top-level
    // `;` (left for the loop to discard) or after its first `{}` block.
    var k = i;
    while (k < end) {
      final kind = t[k].type;
      if (kind == CssTokenType.semicolon) break;
      k = t.skip(k);
      if (kind == CssTokenType.leftBrace) break;
    }
    i = k;
  }
}

/// The end of the at-rule at [i]: past its `;` or its block.
int _skipAtRule(CssTokenList t, int i, int end) {
  var j = i + 1;
  while (j < end &&
      t[j].type != CssTokenType.semicolon &&
      t[j].type != CssTokenType.leftBrace) {
    j = t.skip(j);
  }
  if (j < end && t[j].type == CssTokenType.leftBrace) {
    return math.min(t.skip(j), end);
  }
  return math.min(j + 1, end);
}

/// The declaration in `[start, end)` (which starts with an identifier), or
/// null when it is invalid.
_Declaration? _declaration(CssTokenList t, int start, int end) {
  final name = (t[start] as CssIdentToken).value;
  final colon = t.skipWhitespace(start + 1, end);
  if (colon >= end || t[colon].type != CssTokenType.colon) return null;
  final valueStart = t.skipWhitespace(colon + 1, end);
  var valueEnd = t.trimEnd(valueStart, end);
  var important = false;
  final last = valueEnd - 1;
  if (last > valueStart) {
    final flag = t[last];
    if (flag is CssIdentToken && cssEqualsIgnoreCase(flag.value, 'important')) {
      final bang = t.trimEnd(valueStart, last);
      final mark = bang > valueStart ? t[bang - 1] : null;
      if (mark is CssDelimToken && mark.value == '!') {
        important = true;
        valueEnd = t.trimEnd(valueStart, bang - 1);
      }
    }
  }
  if (valueStart >= valueEnd) {
    // A custom property may be empty (`--on: ;`, the "space toggle"
    // idiom): `var(--on)` then substitutes nothing.
    return name.startsWith('--')
        ? (name: name, value: '', important: important)
        : null;
  }
  if (!name.startsWith('--')) {
    // A `{}` block is never part of a supported property's value. Checked
    // first, so junk such as `a:b{} a:b{} ...` fails at its first block
    // instead of after scanning to the next `;`.
    for (var k = valueStart; k < valueEnd; k = t.skip(k)) {
      if (t[k].type == CssTokenType.leftBrace) return null;
    }
  }
  for (var k = valueStart; k < valueEnd; k++) {
    switch (t[k].type) {
      // A bad string or URL can never be part of a valid value.
      case CssTokenType.badString || CssTokenType.badUrl:
        return null;
      case CssTokenType.rightParen ||
              CssTokenType.rightBracket ||
              CssTokenType.rightBrace
          when t.matching[k] < 0:
        return null;
      default:
        break;
    }
  }
  return (
    name: name,
    value: t.text(valueStart, valueEnd),
    important: important,
  );
}

/// A cascade layer (CSS Cascade 5 `@layer`), with its sublayers in the
/// order they were first declared.
final class _Layer {
  _Layer(this._all) : id = _all.length {
    _all.add(this);
  }

  /// Every layer of the stylesheet, by [id].
  final List<_Layer> _all;

  /// The layer's index in [_all]; the root is 0.
  final int id;

  final children = <_Layer>[];
  final _named = <String, _Layer>{};

  /// Every declaration of a sublayer, in source order, with the `@media`
  /// condition around it (null when unconditional).
  final events = <(_Layer, CssMediaQuery?)>[];
  int rank = 0;

  _Layer named(String name, CssMediaQuery? media) {
    final existing = _named[name];
    if (existing != null) {
      _declared(existing, media);
      return existing;
    }
    return _named[name] = anonymous(media);
  }

  _Layer anonymous(CssMediaQuery? media) {
    final child = _Layer(_all);
    children.add(child);
    _declared(child, media);
    return child;
  }

  void _declared(_Layer child, CssMediaQuery? media) {
    final last = events.isEmpty ? null : events.last;
    // Repeating the last declaration changes nothing.
    if (last != null && identical(last.$1, child) && last.$2 == media) return;
    events.add((child, media));
  }
}

typedef _PendingRule = ({
  CssSelector selector,
  CssDecls declarations,
  int order,
  CssMediaQuery? media,
  List<CssContainerQuery> containers,
  _Layer layer,
});

final class _StylesheetBuilder {
  _StylesheetBuilder(this.maxRules, this.diagnostics);

  final int? maxRules;
  final CssParseDiagnostics? diagnostics;
  final _rules = <_PendingRule>[];
  final _fontFaces = <CssFontFaceRule>[];
  List<CssContainerQuery> _containers = const [];
  final _layers = <_Layer>[];
  late final _root = _Layer(_layers);
  var _order = 0;
  late CssTokenList _t;

  /// Deepest nesting of conditional at-rules that is parsed.
  static const int _maxDepth = 32;

  /// Most dot-separated parts of one layer name.
  static const int _maxLayerNameParts = 32;

  bool get full => maxRules != null && _rules.length > maxRules!;

  void parse(String css, CssMediaQuery? media) {
    _t = CssTokenList(css);
    _ruleList(0, _t.length, media, _root, 0, topLevel: true);
  }

  CssStylesheet build() {
    // Sublayers come before their parent's own rules, layers in the order
    // they were first declared, and unlayered rules last.
    var rank = 0;
    final pending = <(_Layer, bool)>[(_root, false)];
    while (pending.isNotEmpty) {
      final (layer, visited) = pending.removeLast();
      if (visited) {
        layer.rank = rank++;
        continue;
      }
      pending.add((layer, true));
      for (final child in layer.children.reversed) {
        pending.add((child, false));
      }
    }
    _root.rank = CssRule.unlayered;
    // A layer declared under a `@media` condition makes the order depend on
    // the media environment; the stylesheet then ranks the layers per
    // environment.
    final conditional = _layers.any(
      (layer) => layer.events.any((event) => event.$2 != null),
    );
    return CssStylesheet(
      [
        for (final rule in _rules)
          CssRule(
            selector: rule.selector,
            declarations: rule.declarations,
            order: rule.order,
            media: rule.media,
            containers: rule.containers,
            layer: rule.layer.rank,
            layerId: identical(rule.layer, _root) ? -1 : rule.layer.id,
          ),
      ],
      fontFaces: List.unmodifiable(_fontFaces),
      layerOrder: conditional
          ? CssLayerOrder([
              for (final layer in _layers)
                [for (final (child, media) in layer.events) (child.id, media)],
            ])
          : null,
    );
  }

  /// Consumes a list of rules in tokens `[start, end)`.
  void _ruleList(
    int start,
    int end,
    CssMediaQuery? media,
    _Layer layer,
    int depth, {
    bool topLevel = false,
  }) {
    var i = start;
    while (i < end && !full) {
      switch (_t[i].type) {
        case CssTokenType.whitespace:
          i++;
        // `<!--` and `-->` around a stylesheet are ignored at the top level.
        case CssTokenType.cdo || CssTokenType.cdc when topLevel:
          i++;
        case CssTokenType.atKeyword:
          i = _atRule(i, end, media, layer, depth);
        default:
          i = _qualifiedRule(i, end, media, layer);
      }
    }
  }

  int _qualifiedRule(int start, int end, CssMediaQuery? media, _Layer layer) {
    var j = start;
    while (j < end && _t[j].type != CssTokenType.leftBrace) {
      j = _t.skip(j);
    }
    // A prelude without a block is dropped.
    if (j >= end) return end;
    final blockEnd = math.min(_t.closeOf(j), end);
    final next = math.min(blockEnd + 1, end);
    final selectors = CssSelector.parseList(_t, start, j);
    if (selectors == null || selectors.isEmpty) return next;
    final declarations = CssParser.declarationBlock(
      _t,
      j + 1,
      blockEnd,
      diagnostics: diagnostics,
    );
    if (declarations.isEmpty) return next;
    for (final selector in selectors) {
      // Valid but never matching (`a:hover`, `p::before`): nothing to apply.
      if (selector.neverMatches) continue;
      _rules.add((
        selector: selector,
        declarations: declarations,
        order: _order++,
        media: media,
        containers: _containers,
        layer: layer,
      ));
      if (full) return end;
    }
    return next;
  }

  int _atRule(
    int start,
    int end,
    CssMediaQuery? media,
    _Layer layer,
    int depth,
  ) {
    final name = cssAsciiLowerCase((_t[start] as CssAtKeywordToken).value);
    var j = start + 1;
    while (j < end &&
        _t[j].type != CssTokenType.semicolon &&
        _t[j].type != CssTokenType.leftBrace) {
      j = _t.skip(j);
    }
    final preludeEnd = math.min(j, end);
    final hasBlock = j < end && _t[j].type == CssTokenType.leftBrace;
    diagnostics?._atRule(name);
    if (!hasBlock) {
      // Statement at-rules: `@layer a, b;` declares layer order; `@import`,
      // `@namespace` and `@charset` have no effect here.
      if (name == 'layer') {
        _declareLayers(start + 1, preludeEnd, layer, media);
      }
      return math.min(j + 1, end);
    }
    final blockStart = j + 1;
    final blockEnd = math.min(_t.closeOf(j), end);
    final next = math.min(blockEnd + 1, end);
    if (depth >= _maxDepth) return next;
    switch (name) {
      case 'media':
        final query = CssMediaQueryList.parseTokens(_t, start + 1, preludeEnd);
        _ruleList(
          blockStart,
          blockEnd,
          media == null ? query : media.and(query),
          layer,
          depth + 1,
        );
      case 'supports':
        if (_supports(start + 1, preludeEnd)) {
          _ruleList(blockStart, blockEnd, media, layer, depth + 1);
        }
      case 'layer':
        final target = _blockLayer(start + 1, preludeEnd, layer, media);
        if (target != null) {
          _ruleList(blockStart, blockEnd, media, target, depth + 1);
        }
      case 'font-face':
        if (_containers.isNotEmpty) break;
        final descriptors = <String, String>{};
        _declarationList(_t, blockStart, blockEnd, (declaration) {
          descriptors[cssAsciiLowerCase(declaration.name)] = declaration.value;
        });
        if (descriptors.isNotEmpty) {
          _fontFaces.add(
            CssFontFaceRule(Map.unmodifiable(descriptors), media: media),
          );
        }
      case 'container':
        var from = _t.skipWhitespace(start + 1, preludeEnd);
        if (from >= preludeEnd) break;
        final String? containerName;
        if (_t[from] case CssIdentToken(
          :final value,
        ) when !cssEqualsIgnoreCase(value, 'not')) {
          containerName = value;
          from = _t.skipWhitespace(from + 1, preludeEnd);
        } else {
          containerName = null;
        }
        final query = CssMediaQueryList.parseTokens(_t, from, preludeEnd);
        if (query.dependencies != CssMediaDependency.width) break;
        final enclosing = _containers;
        _containers = [...enclosing, CssContainerQuery(containerName, query)];
        try {
          _ruleList(blockStart, blockEnd, media, layer, depth + 1);
        } finally {
          _containers = enclosing;
        }
      default:
        break;
    }
    return next;
  }

  // --- @layer ---

  /// The dot-separated layer name in `[start, end)`, or null when invalid.
  List<String>? _layerName(int start, int end) {
    final s = _t.skipWhitespace(start, end);
    final e = _t.trimEnd(s, end);
    if (s >= e) return null;
    final parts = <String>[];
    for (var i = s; i < e; i += 2) {
      final part = _t[i];
      if (part is! CssIdentToken) return null;
      parts.add(part.value);
      if (parts.length > _maxLayerNameParts) return null;
      if (i + 1 < e) {
        final dot = _t[i + 1];
        if (dot is! CssDelimToken || dot.value != '.' || i + 2 >= e) {
          return null;
        }
      }
    }
    return parts;
  }

  _Layer _descend(_Layer layer, List<String> path, CssMediaQuery? media) {
    var current = layer;
    for (final part in path) {
      current = current.named(part, media);
    }
    return current;
  }

  /// The layer of an `@layer` block: a named one, or a new anonymous one.
  _Layer? _blockLayer(int start, int end, _Layer parent, CssMediaQuery? media) {
    if (_t.skipWhitespace(start, end) >= end) return parent.anonymous(media);
    final path = _layerName(start, end);
    return path == null ? null : _descend(parent, path, media);
  }

  void _declareLayers(int start, int end, _Layer parent, CssMediaQuery? media) {
    final paths = <List<String>>[];
    var partStart = start;
    while (true) {
      var j = partStart;
      while (j < end && _t[j].type != CssTokenType.comma) {
        j = _t.skip(j);
      }
      final path = _layerName(partStart, math.min(j, end));
      if (path == null) return; // an invalid statement declares nothing
      paths.add(path);
      if (j >= end) break;
      partStart = j + 1;
    }
    for (final path in paths) {
      _descend(parent, path, media);
    }
  }

  // --- @supports ---

  bool _supports(int start, int end) {
    final units = _units(start, end);
    return _supportsCondition(units, 0) ?? false;
  }

  List<int> _units(int start, int end) => [
    for (var i = start; i < end; i = _t.skip(i))
      if (!_t[i].isWhitespace) i,
  ];

  String? _ident(int index) {
    final token = _t[index];
    return token is CssIdentToken ? cssAsciiLowerCase(token.value) : null;
  }

  /// A `<supports-condition>`, or null on a syntax error.
  bool? _supportsCondition(List<int> units, int depth) {
    if (units.isEmpty) return null;
    if (_ident(units[0]) == 'not') {
      if (units.length != 2) return null;
      final inner = _supportsInParens(units[1], depth);
      return inner == null ? null : !inner;
    }
    final first = _supportsInParens(units[0], depth);
    if (first == null) return null;
    if (units.length == 1) return first;
    final op = _ident(units[1]);
    if (op != 'and' && op != 'or') return null;
    var result = first;
    for (var k = 1; k < units.length; k += 2) {
      if (k + 1 >= units.length || _ident(units[k]) != op) return null;
      final next = _supportsInParens(units[k + 1], depth);
      if (next == null) return null;
      result = op == 'and' ? result && next : result || next;
    }
    return result;
  }

  bool? _supportsInParens(int index, int depth) {
    final token = _t[index];
    if (token is CssFunctionToken) {
      if (!cssEqualsIgnoreCase(token.name, 'selector')) return false;
      final close = _t.closeOf(index);
      return CssSelector.parseComplex(
            _t,
            index + 1,
            math.min(close, _t.length),
            strict: true,
          ) !=
          null;
    }
    if (token.type != CssTokenType.leftParen) return null;
    if (depth >= _maxDepth) return false;
    final close = math.min(_t.closeOf(index), _t.length);
    final inner = _units(index + 1, close);
    if (inner.isEmpty) return false;
    if (_t[inner[0]].type == CssTokenType.leftParen ||
        _t[inner[0]].type == CssTokenType.function ||
        _ident(inner[0]) == 'not') {
      final condition = _supportsCondition(inner, depth + 1);
      if (condition != null) return condition;
    }
    // A declaration test: `(property: value)`.
    if (_t[inner[0]] is CssIdentToken) {
      final declaration = _declaration(_t, inner[0], close);
      if (declaration != null) {
        return CssPropertyRegistry.isValidValue(
              declaration.name,
              declaration.value,
            ) &&
            (cssAsciiLowerCase(declaration.name) != 'display' ||
                CssValues.renderedAsDisplayed(declaration.value));
      }
    }
    // Anything else is general-enclosed: not supported.
    return false;
  }
}

/// Collects what a stylesheet or declaration block uses that the renderer
/// ignores: unknown properties, values a supported property rejected, and
/// at-rules without effect. Vendor-prefixed, `mso-` and custom names are
/// never recorded. Internal to the package.
@internal
final class CssParseDiagnostics {
  /// Unknown property names (lower case) with their counts.
  final Map<String, int> unknownProperties = {};

  /// Supported properties whose value was rejected, with their counts.
  final Map<String, int> rejectedValues = {};

  /// At-rules without effect (names without `@`, lower case), with their
  /// counts.
  final Map<String, int> atRules = {};

  /// Properties the renderer reads without validating them through the
  /// property registry, so they are not unknown.
  static const Set<String> _readUnregistered = {
    'text-indent',
    'word-spacing',
    'position',
    'top',
    'right',
    'bottom',
    'left',
    'inset',
    'z-index',
    'unicode-bidi',
    'columns',
    'contain',
    'quotes',
    'content',
    'grid-auto-flow',
    'grid-template',
    'grid-template-areas',
    'grid-template-columns',
  };

  /// At-rules that take effect.
  static const Set<String> _effective = {
    'media',
    'supports',
    'layer',
    'charset',
  };

  static bool _exempt(String name) =>
      name.startsWith('-') || name.startsWith('mso-');

  void _declaration(String property, {required bool accepted}) {
    if (_exempt(property) || property == 'all') return;
    if (!CssPropertyRegistry.isSupported(property)) {
      if (_readUnregistered.contains(property)) return;
      unknownProperties[property] = (unknownProperties[property] ?? 0) + 1;
    } else if (!accepted) {
      rejectedValues[property] = (rejectedValues[property] ?? 0) + 1;
    }
  }

  void _atRule(String name) {
    if (_effective.contains(name) || _exempt(name)) return;
    atRules[name] = (atRules[name] ?? 0) + 1;
  }
}

import 'css_scanner.dart';

/// Work budget for custom-property (`var()`) substitution.
///
/// Substitution runs per declaration per element, so one large custom
/// property referenced from a universal rule could multiply into hundreds of
/// megabytes of string building. Every character a substitution produces is
/// charged here; once the remaining budget cannot cover a value, that value is
/// treated as invalid at computed-value time and dropped, as browsers do for
/// overly long substitutions.
class CssSubstitutionBudget {
  /// Creates a budget allowing [maxCharacters] substituted characters.
  CssSubstitutionBudget({this.maxCharacters = defaultMaxCharacters})
    : assert(maxCharacters >= 0),
      _remaining = maxCharacters;

  /// Default budget for one render pass: about eight million characters,
  /// far above what real token-based emails substitute.
  static const int defaultMaxCharacters = 1 << 23;

  /// Characters this budget allows in total.
  final int maxCharacters;

  int _remaining;

  /// Characters charged so far; never more than [maxCharacters].
  int get spentCharacters => maxCharacters - _remaining;

  /// Charges [characters] if the remaining budget covers them and reports
  /// whether it did. A refused charge leaves the budget unchanged, so smaller
  /// values can still be substituted afterwards.
  bool trySpend(int characters) {
    if (characters > _remaining) return false;
    _remaining -= characters;
    return true;
  }
}

/// Computed custom properties for one element. Inherited values are already
/// substituted, so a child's overrides cannot rewrite a parent's token aliases.
class CssVariables {
  /// Creates the custom properties declared on one element ([local]) over
  /// those inherited from [parent]. [budget] defaults to the parent's, so a
  /// whole document shares one.
  CssVariables(this.local, [this.parent, CssSubstitutionBudget? budget])
    : budget = budget ?? parent?.budget ?? CssSubstitutionBudget(),
      _inheritedScope =
          parent != null &&
              (local.isEmpty || _sameDeclarations(local, parent.local))
          ? parent._scope
          : null;

  /// Longest computed custom-property value. A longer one is invalid at
  /// computed-value time, like a dependency cycle, so `var()` falls back.
  static const int maxValueLength = 4096;

  /// Longest value [resolve] accepts or produces.
  static const int maxResolvedLength = 65536;

  static const int _maxDepth = 32;

  final Map<String, String> local;
  final CssVariables? parent;

  /// Substitution budget charged by this element's custom properties.
  final CssSubstitutionBudget budget;

  /// The ancestor whose computed custom properties this element shares, or
  /// null when it computes its own.
  ///
  /// An element that declares no custom properties, or exactly the same
  /// declarations as its parent (a universal `*{--token:…}` rule puts the
  /// same ones on every element), resolves every name and value like its
  /// parent: each local value is substituted against the same references,
  /// and `inherit` reaches the same ancestor value. It therefore reuses that
  /// scope's caches instead of substituting, and charging [budget], again.
  final CssVariables? _inheritedScope;

  CssVariables get _scope => _inheritedScope ?? this;

  static bool _sameDeclarations(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (b[key] != value) return false;
    }
    return true;
  }

  final Map<String, String?> _computed = {};
  final Map<String, String?> _resolved = {};
  final List<String> _pending = [];
  late final Set<String> _dependencyCycles = _findCycles();

  /// The computed value of the custom property [name] on this element, or
  /// null when it is undefined or invalid at computed-value time (a
  /// dependency cycle, too deep, or longer than [maxValueLength]).
  String? lookup(String name) {
    final shared = _inheritedScope;
    if (shared != null) return shared.lookup(name);
    if (_computed.containsKey(name)) return _computed[name];
    final raw = local[name];
    if (raw == null) return parent?.lookup(name);
    if (raw.length > maxValueLength || _dependencyCycles.contains(name)) {
      return _computed[name] = null;
    }
    if (_pending.length >= _maxDepth || _pending.contains(name)) return null;
    _pending.add(name);
    var result = switch (raw.trim()) {
      'inherit' || 'unset' => parent?.lookup(name),
      'initial' => null,
      _ => _substitute(raw, 0),
    };
    if (result != null && result.length > maxValueLength) result = null;
    _pending.removeLast();
    return _computed[name] = result;
  }

  // The dependency graph includes references in fallbacks, even when
  // substitution would never select them. Only local definitions form cycles.
  Set<String> _findCycles() {
    final forward = <String, Set<String>>{};
    final reverse = <String, List<String>>{};
    for (final MapEntry(key: name, value: value) in local.entries) {
      // Over-long values are invalid anyway; don't scan them.
      final edges = value.length > maxValueLength
          ? <String>{}
          : <String>{
              for (final target in _references(value))
                if (local.containsKey(target)) target,
            };
      forward[name] = edges;
      for (final target in edges) {
        (reverse[target] ??= []).add(name);
      }
    }

    final visited = <String>{};
    final order = <String>[];
    for (final name in forward.keys) {
      if (!visited.add(name)) continue;
      final stack = [(name, forward[name]!.iterator)];
      while (stack.isNotEmpty) {
        final (current, children) = stack.last;
        if (!children.moveNext()) {
          order.add(current);
          stack.removeLast();
        } else if (visited.add(children.current)) {
          stack.add((children.current, forward[children.current]!.iterator));
        }
      }
    }

    visited.clear();
    final cycles = <String>{};
    for (final name in order.reversed) {
      if (!visited.add(name)) continue;
      final pending = [name];
      final group = <String>[];
      while (pending.isNotEmpty) {
        final current = pending.removeLast();
        group.add(current);
        for (final parent in reverse[current] ?? const <String>[]) {
          if (visited.add(parent)) pending.add(parent);
        }
      }
      if (group.length > 1 || forward[name]!.contains(name)) {
        cycles.addAll(group);
      }
    }
    return cycles;
  }

  /// Every custom property named by a `var(--name` followed by `,` or `)` in
  /// [value], fallbacks included; escapes and quoted strings are skipped.
  ///
  /// A linear scan with the same results as the former expression
  /// `\\.|"…"|'…'|var\(\s*(--[\w-]+)\s*[,)]`, except that an unterminated
  /// quote now hides the rest of the value, as it does during substitution.
  static Iterable<String> _references(String value) sync* {
    final n = value.length;
    var i = 0;
    while (i < n) {
      final c = value.codeUnitAt(i);
      if (c == 0x5c) {
        i += 2;
        continue;
      }
      if (c == 0x22 || c == 0x27) {
        for (i++; i < n; i++) {
          final d = value.codeUnitAt(i);
          if (d == 0x5c) {
            i++;
          } else if (d == c) {
            break;
          }
        }
        i++;
        continue;
      }
      if (c != 0x76 || !value.startsWith('var(', i)) {
        i++;
        continue;
      }
      i += 4;
      var j = i;
      while (j < n && isRegExpSpace(value.codeUnitAt(j))) {
        j++;
      }
      if (!value.startsWith('--', j)) continue;
      var k = j + 2;
      while (k < n) {
        final d = value.codeUnitAt(k);
        if (d != 0x2d && !isAsciiWordChar(d)) break;
        k++;
      }
      if (k == j + 2) continue;
      var m = k;
      while (m < n && isRegExpSpace(value.codeUnitAt(m))) {
        m++;
      }
      if (m < n &&
          (value.codeUnitAt(m) == 0x2c || value.codeUnitAt(m) == 0x29)) {
        yield value.substring(j, k);
        i = m + 1;
      }
    }
  }

  /// Substitutes every `var()` in [value], or returns null when a reference
  /// is invalid, the result is too long or the [budget] is spent.
  ///
  /// A value without `var(` is returned itself (the identical instance),
  /// uncopied and uncharged. Substituted results are cached per element
  /// scope, so cascading the same declaration onto many elements costs one
  /// substitution and then a map lookup per element.
  String? resolve(String value, [int depth = 0]) {
    if (depth >= _maxDepth || value.length > maxResolvedLength) return null;
    if (!containsVar(value)) return value;
    final scope = _scope;
    if (depth > 0) return scope._substitute(value, depth);
    final cache = scope._resolved;
    final cached = cache[value];
    if (cached != null || cache.containsKey(value)) return cached;
    return cache[value] = scope._substitute(value, 0);
  }

  String? _substitute(String value, int depth) {
    if (depth >= _maxDepth || value.length > maxResolvedLength) return null;
    if (!containsVar(value)) return value;
    final n = value.length;
    final output = StringBuffer();
    var literalStart = 0;
    int? quote;
    var i = 0;
    while (i < n) {
      final c = value.codeUnitAt(i);
      if (c == 0x5c && i + 1 < n) {
        i += 2;
        continue;
      }
      if (quote != null) {
        if (c == quote) quote = null;
        i++;
        continue;
      }
      if (c == 0x22 || c == 0x27) {
        quote = c;
        i++;
        continue;
      }
      if (c != 0x76 || !value.startsWith('var(', i)) {
        i++;
        continue;
      }
      var nesting = 1;
      int? comma;
      var end = i + 4;
      int? innerQuote;
      for (; end < n; end++) {
        final d = value.codeUnitAt(end);
        if (d == 0x5c) {
          end++;
          continue;
        }
        if (innerQuote != null) {
          if (d == innerQuote) innerQuote = null;
        } else if (d == 0x22 || d == 0x27) {
          innerQuote = d;
        } else if (d == 0x28) {
          nesting++;
        } else if (d == 0x29) {
          if (--nesting == 0) break;
        } else if (d == 0x2c && nesting == 1 && comma == null) {
          comma = end;
        }
      }
      if (end >= n) return null;
      final name = value.substring(i + 4, comma ?? end).trim();
      if (!isCustomPropertyName(name)) return null;
      final replacement =
          lookup(name) ??
          (comma == null
              ? null
              : resolve(value.substring(comma + 1, end), depth + 1));
      if (replacement == null) return null;
      if (!budget.trySpend(i - literalStart + replacement.length)) return null;
      output
        ..write(value.substring(literalStart, i))
        ..write(replacement);
      if (output.length > maxResolvedLength) return null;
      i = end + 1;
      literalStart = i;
    }
    if (!budget.trySpend(n - literalStart)) return null;
    output.write(value.substring(literalStart));
    return output.length > maxResolvedLength ? null : output.toString();
  }
}

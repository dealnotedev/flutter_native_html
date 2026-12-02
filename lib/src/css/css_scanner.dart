/// Linear-time scanners for the CSS engine's hot paths.
///
/// Several declaration helpers used regular expressions whose backtracking
/// grows quadratically (or worse) on long whitespace or token runs, which a
/// malformed or hostile email could use to stall the UI isolate. Each helper
/// here walks its input a bounded number of times instead and, unless its
/// documentation says otherwise, keeps the matching semantics of the
/// expression it replaces.
///
/// These are deliberately small: a full CSS Syntax tokenizer is expected to
/// replace them later.
library;

/// Whether [codeUnit] is matched by `\s` in a Dart [RegExp].
///
/// That set is wider than CSS whitespace; the scanners use it where they
/// replace an expression built on `\s`, so behaviour does not change.
bool isRegExpSpace(int codeUnit) {
  if (codeUnit == 0x20) return true;
  if (codeUnit < 0x09) return false;
  if (codeUnit <= 0x0d) return true;
  if (codeUnit < 0xa0) return false;
  return codeUnit == 0xa0 ||
      codeUnit == 0x1680 ||
      (codeUnit >= 0x2000 && codeUnit <= 0x200a) ||
      codeUnit == 0x2028 ||
      codeUnit == 0x2029 ||
      codeUnit == 0x202f ||
      codeUnit == 0x205f ||
      codeUnit == 0x3000 ||
      codeUnit == 0xfeff;
}

/// Whether [codeUnit] is CSS whitespace (space, tab, LF, CR or FF).
bool isCssWhitespace(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0a ||
    codeUnit == 0x0d ||
    codeUnit == 0x0c;

/// Whether [codeUnit] is an ASCII word character (`[A-Za-z0-9_]`).
bool isAsciiWordChar(int codeUnit) =>
    (codeUnit >= 0x61 && codeUnit <= 0x7a) ||
    (codeUnit >= 0x41 && codeUnit <= 0x5a) ||
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    codeUnit == 0x5f;

bool _isHexDigit(int codeUnit) =>
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    (codeUnit >= 0x61 && codeUnit <= 0x66) ||
    (codeUnit >= 0x41 && codeUnit <= 0x46);

/// Whether [name] is a custom property name (`--` followed by one or more
/// `[A-Za-z0-9_-]`), the shape `^--[\w-]+$` accepted.
bool isCustomPropertyName(String name) {
  if (name.length < 3 || !name.startsWith('--')) return false;
  for (var i = 2; i < name.length; i++) {
    final c = name.codeUnitAt(i);
    if (c != 0x2d && !isAsciiWordChar(c)) return false;
  }
  return true;
}

/// Whether [value] contains `var(`, with the same result as
/// `value.contains('var(')`.
///
/// It jumps between `(` characters with [String.indexOf], which is several
/// times faster than a substring search on long values. That matters because
/// custom-property substitution checks every declaration of every element.
bool containsVar(String value) {
  if (value.length < 4) return false;
  for (var i = value.indexOf('(', 3); i >= 0; i = value.indexOf('(', i + 1)) {
    if (value.codeUnitAt(i - 1) == 0x72 && // r
        value.codeUnitAt(i - 2) == 0x61 && // a
        value.codeUnitAt(i - 3) == 0x76) {
      // v
      return true;
    }
  }
  return false;
}

/// Returns [value] without a trailing `!important` flag, trimmed, or `null`
/// when it has no such flag.
///
/// Equivalent to removing a case-insensitive `\s*!\s*important\s*$` match,
/// which backtracked quadratically on long interior whitespace runs.
String? withoutImportant(String value) {
  const word = 'important';
  var end = value.length;
  while (end > 0 && isRegExpSpace(value.codeUnitAt(end - 1))) {
    end--;
  }
  if (end <= word.length) return null;
  final wordStart = end - word.length;
  for (var k = 0; k < word.length; k++) {
    // `| 0x20` folds ASCII upper case only: no other code unit maps onto a
    // lower-case letter of "important".
    if ((value.codeUnitAt(wordStart + k) | 0x20) != word.codeUnitAt(k)) {
      return null;
    }
  }
  var bang = wordStart;
  while (bang > 0 && isRegExpSpace(value.codeUnitAt(bang - 1))) {
    bang--;
  }
  if (bang == 0 || value.codeUnitAt(bang - 1) != 0x21) return null;
  return value.substring(0, bang - 1).trim();
}

/// A `url(...)` function found by [findCssUrl]: [start] is the index of the
/// `u`, [end] the index just past the closing `)`, and [argument] the
/// trimmed text between the parentheses (quotes kept).
typedef CssUrlMatch = ({int start, int end, String argument});

/// Finds the first `url(` function (ASCII case-insensitive) at or after
/// [from] and the `)` that closes it.
///
/// A quoted argument (`url("a).png")`) is skipped as a string, honouring
/// backslash escapes; an unquoted one ends at the first unescaped `)`. A
/// `url()` with nothing inside is skipped, as the expression this replaces
/// (`url\(\s*([^)]+?)\s*\)`) did. Each character is visited a bounded number
/// of times, so the search is linear even on `url(` followed by a long run of
/// whitespace and no closing parenthesis.
CssUrlMatch? findCssUrl(String value, [int from = 0]) {
  var i = from;
  while (i < value.length) {
    final paren = value.indexOf('(', i);
    if (paren < 0) return null;
    final start = paren - 3;
    if (start < from || !_isUrlName(value, start)) {
      i = paren + 1;
      continue;
    }
    final close = _urlClose(value, paren + 1);
    // An unclosed argument runs to the end of the value, so no later `url(`
    // can close either.
    if (close < 0) return null;
    if (close > paren + 1) {
      return (
        start: start,
        end: close + 1,
        argument: value.substring(paren + 1, close).trim(),
      );
    }
    i = close + 1;
  }
  return null;
}

bool _isUrlName(String value, int start) =>
    start >= 0 &&
    (value.codeUnitAt(start) | 0x20) == 0x75 && // u
    (value.codeUnitAt(start + 1) | 0x20) == 0x72 && // r
    (value.codeUnitAt(start + 2) | 0x20) == 0x6c; // l

int _urlClose(String value, int from) {
  final n = value.length;
  var i = from;
  while (i < n && isRegExpSpace(value.codeUnitAt(i))) {
    i++;
  }
  if (i < n) {
    final quote = value.codeUnitAt(i);
    if (quote == 0x22 || quote == 0x27) {
      for (i++; ; i++) {
        if (i >= n) return -1;
        final c = value.codeUnitAt(i);
        if (c == 0x5c) {
          i++;
        } else if (c == quote) {
          i++;
          break;
        }
      }
    }
  }
  for (; i < n; i++) {
    final c = value.codeUnitAt(i);
    if (c == 0x5c) {
      i++;
    } else if (c == 0x29) {
      return i;
    }
  }
  return -1;
}

/// The URL inside the first `url(...)` of [value], without surrounding quotes,
/// or `null` when there is none or it is empty.
String? cssUrlArgument(String value) {
  final match = findCssUrl(value);
  if (match == null) return null;
  var url = match.argument;
  if (url.length >= 2 &&
      ((url.startsWith('"') && url.endsWith('"')) ||
          (url.startsWith("'") && url.endsWith("'")))) {
    url = url.substring(1, url.length - 1);
  }
  return url.isEmpty ? null : url;
}

/// Replaces every `url(...)` function found by [findCssUrl] with
/// [replacement].
String replaceCssUrls(String value, [String replacement = ' ']) {
  StringBuffer? out;
  var last = 0;
  for (var m = findCssUrl(value); m != null; m = findCssUrl(value, m.end)) {
    (out ??= StringBuffer())
      ..write(value.substring(last, m.start))
      ..write(replacement);
    last = m.end;
  }
  if (out == null) return value;
  out.write(value.substring(last));
  return out.toString();
}

/// The leftmost colour token in [value]: a `#` followed by 3–8 hex digits and
/// no further word character, or an `rgb(`, `rgba(`, `hsl(` or `hsla(` call up
/// to its first `)` (ASCII case-insensitive).
///
/// Same result as `#[0-9a-f]{3,8}\b|(?:rgb|rgba|hsl|hsla)\([^)]*\)`, which
/// rescanned to the end of the value from every unclosed function name.
String? firstColorToken(String value) {
  final n = value.length;
  var closable = true;
  for (var i = 0; i < n; i++) {
    final c = value.codeUnitAt(i);
    if (c == 0x23) {
      var j = i + 1;
      while (j < n && j - i <= 9 && _isHexDigit(value.codeUnitAt(j))) {
        j++;
      }
      final digits = j - i - 1;
      if (digits >= 3 &&
          digits <= 8 &&
          (j == n || !isAsciiWordChar(value.codeUnitAt(j)))) {
        return value.substring(i, j);
      }
      continue;
    }
    if (!closable) continue;
    final name = _colorFunctionLength(value, i);
    if (name == 0) continue;
    final close = value.indexOf(')', i + name);
    if (close < 0) {
      // No `)` remains, so no later function can match either.
      closable = false;
      continue;
    }
    return value.substring(i, close + 1);
  }
  return null;
}

/// Length of `rgb(`, `rgba(`, `hsl(` or `hsla(` at [i], or 0.
int _colorFunctionLength(String value, int i) {
  if (i + 4 > value.length) return 0;
  final first = value.codeUnitAt(i) | 0x20;
  final String rest;
  if (first == 0x72) {
    rest = 'gb';
  } else if (first == 0x68) {
    rest = 'sl';
  } else {
    return 0;
  }
  if ((value.codeUnitAt(i + 1) | 0x20) != rest.codeUnitAt(0) ||
      (value.codeUnitAt(i + 2) | 0x20) != rest.codeUnitAt(1)) {
    return 0;
  }
  final next = value.codeUnitAt(i + 3);
  if (next == 0x28) return 4;
  if ((next | 0x20) == 0x61 &&
      i + 4 < value.length &&
      value.codeUnitAt(i + 4) == 0x28) {
    return 5;
  }
  return 0;
}

/// Removes whitespace around every `/` (`14px / 20px` becomes `14px/20px`).
///
/// Same result as replacing `\s*/\s*` with `/`, which backtracked
/// quadratically on long whitespace runs without a slash.
String joinSlashes(String value) {
  if (!value.contains('/')) return value;
  final n = value.length;
  final out = StringBuffer();
  var i = 0;
  while (i < n) {
    final c = value.codeUnitAt(i);
    if (c == 0x2f) {
      out.write('/');
      i++;
      while (i < n && isRegExpSpace(value.codeUnitAt(i))) {
        i++;
      }
      continue;
    }
    var j = i + 1;
    if (isRegExpSpace(c)) {
      while (j < n && isRegExpSpace(value.codeUnitAt(j))) {
        j++;
      }
      // Whitespace directly before a slash is dropped.
      if (j < n && value.codeUnitAt(j) == 0x2f) {
        i = j;
        continue;
      }
    } else {
      while (j < n) {
        final d = value.codeUnitAt(j);
        if (d == 0x2f || isRegExpSpace(d)) break;
        j++;
      }
    }
    out.write(value.substring(i, j));
    i = j;
  }
  return out.toString();
}

/// The `(`…`)` groups of [text] as `(open, close)` index pairs: each group
/// runs from a `(` to the first `)` after it, and the next group starts after
/// that `)`.
///
/// Same spans as `\(([^)]*)\)`, which rescanned to the end of the text from
/// every `(` once no `)` was left.
List<(int, int)> parenthesizedGroups(String text) {
  final groups = <(int, int)>[];
  var from = 0;
  while (true) {
    final open = text.indexOf('(', from);
    if (open < 0) break;
    final close = text.indexOf(')', open + 1);
    if (close < 0) break;
    groups.add((open, close));
    from = close + 1;
  }
  return groups;
}

/// Replaces each [parenthesizedGroups] span of [text] with [replacement].
String replaceParenthesizedGroups(String text, [String replacement = ' ']) {
  final groups = parenthesizedGroups(text);
  if (groups.isEmpty) return text;
  final out = StringBuffer();
  var last = 0;
  for (final (open, close) in groups) {
    out
      ..write(text.substring(last, open))
      ..write(replacement);
    last = close + 1;
  }
  out.write(text.substring(last));
  return out.toString();
}

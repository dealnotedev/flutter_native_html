import 'package:flutter/foundation.dart';

/// An authored URL (for example an `href`) cleaned up the way a browser's URL
/// parser (the WHATWG URL Standard) does before it navigates.
///
/// Email markup often carries hrefs that browsers silently repair: leading or
/// trailing spaces and newlines, tabs or line breaks inside the URL (from
/// quoted-printable soft wrapping), protocol-relative `//host/path` links,
/// backslashes in place of slashes, and Unicode host names. [Uri.parse] does
/// not repair these and throws on several of them. [HtmlNormalizedUrl.parse]
/// applies the browser repairs, keeps the authored form in [raw], and exposes
/// the result both as a string ([value]) and as a parsed [uri].
///
/// ```dart
/// final url = HtmlNormalizedUrl.parse('  //example.com/a\n/b ');
/// url.value; // 'https://example.com/a/b'
/// url.uri;   // Uri for https://example.com/a/b
/// ```
@immutable
class HtmlNormalizedUrl {
  const HtmlNormalizedUrl._(this.raw, this.value, this.uri);

  /// Normalizes [raw] like a browser's URL parser:
  ///
  /// * leading and trailing C0 control characters and spaces are removed;
  /// * every ASCII tab, line feed and carriage return is removed;
  /// * the scheme is lower-cased;
  /// * a protocol-relative `//host/path` URL is resolved to `https:` (an email
  ///   has no base URL to take the scheme from);
  /// * for `http`, `https`, `ftp`, `ws` and `wss`, any run of slashes or
  ///   backslashes after the scheme becomes `//`, and backslashes before the
  ///   query become slashes;
  /// * a Unicode host name is converted to its ASCII (punycode) form.
  ///
  /// Relative and fragment-only values (`page.html`, `#top`) are kept as
  /// they are; see [isRelative] and [isFragment].
  factory HtmlNormalizedUrl.parse(String raw) {
    final value = _normalize(raw);
    return HtmlNormalizedUrl._(raw, value, _parse(value));
  }

  /// The value exactly as authored.
  final String raw;

  /// The normalized URL string. When [uri] is not null, `Uri.parse(value)`
  /// does not throw.
  final String value;

  /// [value] parsed into a [Uri], or null when it is not a valid URL even
  /// after normalization (for example an invalid port or a host containing
  /// spaces). A browser does not navigate such links either.
  final Uri? uri;

  /// Whether the value is a same-document fragment link such as `#top`.
  bool get isFragment => value.startsWith('#');

  /// Whether the value has no scheme (a relative path or a fragment). An email
  /// has no base URL, so a relative link has no destination of its own.
  bool get isRelative => _schemeEnd(value) < 0;

  /// Whether the normalized value is empty (for example `href=" "`).
  bool get isEmpty => value.isEmpty;

  /// This URL resolved against the absolute [base], the way a browser
  /// resolves a link against the document's base URL (WHATWG URL parsing):
  /// a relative path, query or `//host` reference becomes absolute, and an
  /// absolute URL is kept. [raw] stays as authored.
  ///
  /// An empty value and a fragment-only value (`#top`) are returned
  /// unchanged, and so is everything when [base] has no scheme. Resolving
  /// never fetches anything.
  ///
  /// ```dart
  /// HtmlNormalizedUrl.parse('issue.html')
  ///     .resolveAgainst(Uri.parse('https://news.example/2026/'))
  ///     .value; // 'https://news.example/2026/issue.html'
  /// ```
  HtmlNormalizedUrl resolveAgainst(Uri base) {
    if (!base.hasScheme || value.isEmpty || isFragment) return this;
    final baseScheme = base.scheme.toLowerCase();
    String resolved;
    if (isRelative) {
      var reference = value;
      if (_specialSchemes.contains(baseScheme)) {
        // Backslashes count as slashes before the query and fragment.
        final queryAt = reference.indexOf(RegExp('[?#]'));
        final head = queryAt < 0 ? reference : reference.substring(0, queryAt);
        if (head.contains('\\')) {
          reference =
              head.replaceAll('\\', '/') +
              (queryAt < 0 ? '' : reference.substring(queryAt));
        }
      }
      try {
        resolved = base.resolve(reference).toString();
      } on FormatException {
        return this;
      }
    } else if (_isProtocolRelative(raw) &&
        _specialSchemes.contains(baseScheme)) {
      // `//host/path` takes the base's scheme, not the `https:` assumed
      // without a base.
      resolved = '$baseScheme${value.substring(value.indexOf(':'))}';
    } else {
      return this;
    }
    final normalized = _normalize(resolved);
    return HtmlNormalizedUrl._(raw, normalized, _parse(normalized));
  }

  static bool _isProtocolRelative(String raw) {
    final value = raw.replaceAll(_tabOrNewline, '').trimLeft();
    return value.length > 1 &&
        _isSlash(value.codeUnitAt(0)) &&
        _isSlash(value.codeUnitAt(1));
  }

  /// Converts a host name to its ASCII form: each label with non-ASCII
  /// characters becomes `xn--` + its punycode encoding (RFC 3492). The host
  /// is lower-cased and the ideographic full stops `。`, `．` and `｡` are
  /// treated as dots, as browsers do.
  ///
  /// ```dart
  /// HtmlNormalizedUrl.hostToAscii('Bücher.example'); // 'xn--bcher-kva.example'
  /// ```
  static String hostToAscii(String host) {
    final mapped = host
        .replaceAll('。', '.')
        .replaceAll('．', '.')
        .replaceAll('｡', '.')
        .toLowerCase();
    if (_isAscii(mapped)) return mapped;
    return mapped
        .split('.')
        .map((label) => _isAscii(label) ? label : 'xn--${_punycode(label)}')
        .join('.');
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlNormalizedUrl && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => 'HtmlNormalizedUrl($value)';

  // --- Normalization ---

  static final RegExp _tabOrNewline = RegExp('[\t\n\r]');

  static const Set<String> _specialSchemes = {
    'http',
    'https',
    'ftp',
    'ws',
    'wss',
  };

  static String _normalize(String raw) {
    var start = 0;
    var end = raw.length;
    while (start < end && raw.codeUnitAt(start) <= 0x20) {
      start++;
    }
    while (end > start && raw.codeUnitAt(end - 1) <= 0x20) {
      end--;
    }
    var value = raw.substring(start, end);
    if (value.contains(_tabOrNewline)) {
      value = value.replaceAll(_tabOrNewline, '');
    }
    if (value.isEmpty) return value;

    final colon = _schemeEnd(value);
    if (colon < 0) {
      // Protocol-relative: `//host/path` (or with backslashes).
      if (value.length > 1 &&
          _isSlash(value.codeUnitAt(0)) &&
          _isSlash(value.codeUnitAt(1))) {
        return _normalizeSpecial('https', value);
      }
      return value;
    }
    final scheme = value.substring(0, colon).toLowerCase();
    final rest = value.substring(colon + 1);
    if (_specialSchemes.contains(scheme)) {
      return _normalizeSpecial(scheme, rest);
    }
    return '$scheme:$rest';
  }

  /// [rest] is everything after `scheme:`.
  static String _normalizeSpecial(String scheme, String rest) {
    var i = 0;
    while (i < rest.length && _isSlash(rest.codeUnitAt(i))) {
      i++;
    }
    var tail = rest.substring(i);
    // Backslashes count as slashes outside the query and fragment.
    final queryAt = tail.indexOf(RegExp('[?#]'));
    final head = queryAt < 0 ? tail : tail.substring(0, queryAt);
    if (head.contains('\\')) {
      tail =
          head.replaceAll('\\', '/') +
          (queryAt < 0 ? '' : tail.substring(queryAt));
    }
    // Host to ASCII. The authority ends at the first `/`, `?` or `#`.
    final authorityEnd = tail.indexOf(RegExp('[/?#]'));
    final authority = authorityEnd < 0 ? tail : tail.substring(0, authorityEnd);
    final path = authorityEnd < 0 ? '' : tail.substring(authorityEnd);
    final at = authority.lastIndexOf('@');
    final userInfo = at < 0 ? '' : authority.substring(0, at + 1);
    var hostPort = authority.substring(at + 1);
    if (!_isAscii(hostPort) && !hostPort.startsWith('[')) {
      final portAt = hostPort.lastIndexOf(':');
      final host = portAt < 0 ? hostPort : hostPort.substring(0, portAt);
      final port = portAt < 0 ? '' : hostPort.substring(portAt);
      hostPort = hostToAscii(host) + port;
    }
    return '$scheme://$userInfo$hostPort$path';
  }

  static Uri? _parse(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (_specialSchemes.contains(uri.scheme) && uri.host.isEmpty) return null;
    if (uri.hasPort && uri.port > 65535) return null;
    if (uri.host.isNotEmpty) {
      // Dart percent-encodes characters a browser rejects in a host name.
      String host;
      try {
        host = Uri.decodeComponent(uri.host);
      } catch (_) {
        return null;
      }
      if (host.contains(_forbiddenHostCharacter)) return null;
    }
    return uri;
  }

  static final RegExp _forbiddenHostCharacter = RegExp(
    r'[\x00-\x20#%/:<>?@\[\\\]^|\x7f]',
  );

  /// Index of the `:` ending a valid scheme, or -1.
  static int _schemeEnd(String value) {
    if (value.isEmpty || !_isAsciiLetter(value.codeUnitAt(0))) return -1;
    for (var i = 1; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c == 0x3a) return i;
      if (!_isAsciiLetter(c) &&
          !(c >= 0x30 && c <= 0x39) &&
          c != 0x2b &&
          c != 0x2d &&
          c != 0x2e) {
        return -1;
      }
    }
    return -1;
  }

  static bool _isSlash(int c) => c == 0x2f || c == 0x5c;

  static bool _isAsciiLetter(int c) =>
      (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);

  static bool _isAscii(String s) {
    for (var i = 0; i < s.length; i++) {
      if (s.codeUnitAt(i) > 0x7f) return false;
    }
    return true;
  }

  // --- Punycode (RFC 3492) ---

  static const int _base = 36;
  static const int _tMin = 1;
  static const int _tMax = 26;
  static const int _skew = 38;
  static const int _damp = 700;

  static String _punycode(String label) {
    final input = label.runes.toList(growable: false);
    final output = StringBuffer();
    for (final c in input) {
      if (c < 0x80) output.writeCharCode(c);
    }
    final basic = output.length;
    var handled = basic;
    if (basic > 0) output.write('-');
    var n = 0x80;
    var delta = 0;
    var bias = 72;
    while (handled < input.length) {
      var next = 0x110000;
      for (final c in input) {
        if (c >= n && c < next) next = c;
      }
      delta += (next - n) * (handled + 1);
      n = next;
      for (final c in input) {
        if (c < n) delta++;
        if (c != n) continue;
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = k <= bias
              ? _tMin
              : k >= bias + _tMax
              ? _tMax
              : k - bias;
          if (q < t) break;
          output.writeCharCode(_digit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        output.writeCharCode(_digit(q));
        bias = _adapt(delta, handled + 1, handled == basic);
        delta = 0;
        handled++;
      }
      delta++;
      n++;
    }
    return output.toString();
  }

  static int _digit(int d) => d < 26 ? 0x61 + d : 0x30 + d - 26;

  static int _adapt(int delta, int points, bool first) {
    var d = first ? delta ~/ _damp : delta ~/ 2;
    d += d ~/ points;
    var k = 0;
    while (d > ((_base - _tMin) * _tMax) ~/ 2) {
      d ~/= _base - _tMin;
      k += _base;
    }
    return k + ((_base - _tMin + 1) * d) ~/ (d + _skew);
  }
}

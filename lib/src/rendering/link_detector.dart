import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';

/// What an [HtmlDetectedLink] points at.
enum HtmlDetectedLinkKind {
  /// A web address: `https://…`, `www.…` or a bare domain such as
  /// `example.com/path`.
  url,

  /// An email address, linked as `mailto:`.
  email,

  /// A phone number, linked as `tel:`.
  phone,
}

/// A link an [HtmlLinkDetector] found in plain text.
@immutable
class HtmlDetectedLink {
  /// Creates a detected link covering `text.substring(start, end)`.
  const HtmlDetectedLink({
    required this.start,
    required this.end,
    required this.url,
    this.kind = HtmlDetectedLinkKind.url,
  }) : assert(start >= 0 && end > start);

  /// UTF-16 offset of the first character of the link text (inclusive).
  final int start;

  /// UTF-16 offset just past the last character of the link text.
  final int end;

  /// The link target, for example `https://example.com/a`,
  /// `mailto:name@example.com` or `tel:+15550100`. The renderer normalizes it
  /// with `HtmlNormalizedUrl` before it reaches the host.
  final String url;

  /// What kind of address the text is.
  final HtmlDetectedLinkKind kind;

  @override
  bool operator ==(Object other) =>
      other is HtmlDetectedLink &&
      other.start == start &&
      other.end == end &&
      other.url == url &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(start, end, url, kind);

  @override
  String toString() => 'HtmlDetectedLink($start, $end, $url, ${kind.name})';
}

/// Finds links (web addresses, emails, phone numbers) in the plain text of an
/// email so the renderer can make them tappable, the way mail clients do.
///
/// Set one through `HtmlRenderConfig.linkDetector`. The renderer calls
/// [detect] once per run of text that is not already inside an `<a>`
/// (adjacent text separated only by `<wbr>` is one run).
///
/// Implementations must be fast on untrusted input (an email can contain
/// megabytes of text without spaces) and should return links in ascending,
/// non-overlapping order with offsets inside the text. The renderer ignores
/// links that overlap an earlier one or fall outside the text.
///
/// The renderer keeps a detected link only when its target has a scheme the
/// sanitizer allows on links (`HtmlSanitizer.allowsLinkUrl`). There is no
/// built-in date, address or tracking-number detection: such detectors
/// depend heavily on the locale and give many false positives. A host adds
/// its own and combines it with the default one ([combine]):
///
/// ```dart
/// class OrderNumberDetector extends HtmlLinkDetector {
///   const OrderNumberDetector();
///
///   static final _order = RegExp(r'\bORDER-\d+\b');
///
///   @override
///   Iterable<HtmlDetectedLink> detect(String text, {Locale? locale}) => [
///     for (final match in _order.allMatches(text))
///       HtmlDetectedLink(
///         start: match.start,
///         end: match.end,
///         url: 'https://shop.example/track/${match[0]}',
///       ),
///   ];
/// }
///
/// HtmlRenderConfig(
///   linkDetector: HtmlLinkDetector.combine(const [
///     DefaultHtmlLinkDetector(phones: true),
///     OrderNumberDetector(),
///   ]),
/// )
/// ```
abstract class HtmlLinkDetector {
  /// Allows subclasses to have const constructors.
  const HtmlLinkDetector();

  /// A detector that runs every one of [detectors] and merges their links
  /// (see [HtmlCompositeLinkDetector]).
  static HtmlCompositeLinkDetector combine(
    Iterable<HtmlLinkDetector> detectors,
  ) => HtmlCompositeLinkDetector(List.unmodifiable(detectors));

  /// Returns the links in [text]. [locale] is the app's locale when known
  /// (useful, for example, for national phone number formats).
  Iterable<HtmlDetectedLink> detect(String text, {Locale? locale});
}

/// Runs several [HtmlLinkDetector]s over the same text and merges their
/// links, sorted by start. Create one with [HtmlLinkDetector.combine] or
/// the const constructor.
///
/// Where links overlap, the one that starts earlier wins, then the longer
/// one, then the one of the earlier detector in [detectors]. Links outside
/// the text are dropped. The renderer's rule against bare domains inside
/// `<code>`, `<pre>`, `<kbd>` and `<samp>` also applies to the
/// [DefaultHtmlLinkDetector]s in [detectors].
class HtmlCompositeLinkDetector extends HtmlLinkDetector {
  /// Combines [detectors], in priority order for equal links.
  const HtmlCompositeLinkDetector(this.detectors);

  /// The combined detectors.
  final List<HtmlLinkDetector> detectors;

  @override
  List<HtmlDetectedLink> detect(String text, {Locale? locale}) {
    final found = <(HtmlDetectedLink, int)>[];
    for (var i = 0; i < detectors.length; i++) {
      for (final link in detectors[i].detect(text, locale: locale)) {
        if (link.start < 0 || link.end > text.length) continue;
        found.add((link, i));
      }
    }
    found.sort((a, b) {
      final byStart = a.$1.start.compareTo(b.$1.start);
      if (byStart != 0) return byStart;
      final byLength = b.$1.end.compareTo(a.$1.end);
      if (byLength != 0) return byLength;
      return a.$2.compareTo(b.$2);
    });
    final links = <HtmlDetectedLink>[];
    var last = 0;
    for (final (link, _) in found) {
      if (link.start < last) continue;
      links.add(link);
      last = link.end;
    }
    return links;
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlCompositeLinkDetector &&
      listEquals(other.detectors, detectors);

  @override
  int get hashCode => Object.hashAll(detectors);
}

/// The built-in [HtmlLinkDetector]: a linear-time scanner for web addresses,
/// email addresses and (optionally) phone numbers.
///
/// The text is split on whitespace and CJK characters first. Tokens longer
/// than [maxTokenLength] or without `.`, `@` or `:` are skipped; the rest are
/// checked with anchored, single-pass scans, so the cost is proportional to
/// the text length whatever its content.
///
/// Detection rules:
///
/// * `http://` and `https://` URLs. A URL stops at whitespace, CJK text and
///   punctuation that cannot be part of a URL (quotes, guillemets, `<`, `>`).
///   Trailing sentence punctuation is left out, and a closing `)` or `]` only
///   when it has no opening partner inside the URL, so
///   `https://en.wikipedia.org/wiki/Mercury_(planet)` keeps its `)`.
///   `<wbr>` break opportunities (U+200B) and soft hyphens inside an address
///   are kept in the text but left out of the target.
/// * `www.` addresses and, when [bareDomains] is true, bare domains with a
///   known top-level domain (`example.com`, `example.co.uk/path`). Two-letter
///   suffixes must be real country codes, and suffixes that are also common
///   file extensions (`.md`, `.py`, `.rs`, `.sh`, `.so`, …) need a path or a
///   subdomain, so `README.md` and `main.py` stay plain text.
/// * Email addresses when [emails] is true (any letters-only top-level
///   domain except file extensions, so `icon@2x.png` stays text). A `@` in
///   a URL path (`example.com/@name`) never turns a web link into a
///   `mailto:` link.
/// * Phone numbers when [phones] is true: 7 to 15 digits that start with `+`
///   or use separators, excluding dates and IP addresses.
///
/// Internationalized host names (`bücher.de`, `пример.рф`) are linked whole
/// when [idn] is true. When it is false, an address next to or containing
/// non-ASCII letters is not linked at all. An address is never cut down to a
/// different, shorter domain.
class DefaultHtmlLinkDetector extends HtmlLinkDetector {
  /// Creates the default detector.
  const DefaultHtmlLinkDetector({
    this.bareDomains = true,
    this.emails = true,
    this.phones = false,
    this.idn = true,
    this.maxTokenLength = 2048,
  }) : assert(maxTokenLength > 0);

  /// Whether domains without a scheme or `www.` (`example.com`) are linked.
  ///
  /// The renderer never links bare domains inside `<code>`, `<pre>`, `<kbd>`
  /// and `<samp>` when it uses this detector.
  final bool bareDomains;

  /// Whether email addresses are linked as `mailto:`.
  final bool emails;

  /// Whether phone numbers are linked as `tel:`.
  final bool phones;

  /// Whether host names may contain non-ASCII letters.
  final bool idn;

  /// Whitespace-separated tokens longer than this many UTF-16 code units are
  /// never linked (base64 blobs, hashes, minified data).
  final int maxTokenLength;

  @override
  List<HtmlDetectedLink> detect(String text, {Locale? locale}) =>
      _LinkScanner(this, text).run();

  @override
  bool operator ==(Object other) =>
      other is DefaultHtmlLinkDetector &&
      other.bareDomains == bareDomains &&
      other.emails == emails &&
      other.phones == phones &&
      other.idn == idn &&
      other.maxTokenLength == maxTokenLength;

  @override
  int get hashCode =>
      Object.hash(bareDomains, emails, phones, idn, maxTokenLength);
}

/// The single address [text] consists of, if any: the text may surround it
/// with punctuation, but contains no other letters or digits. Used to decide
/// whether a link's visible text "looks like" a URL, a domain or an email
/// address.
HtmlDetectedLink? detectSoleAddress(String text) {
  if (text.length > 2048) return null;
  final links = _LinkScanner(const DefaultHtmlLinkDetector(), text).run();
  if (links.length != 1) return null;
  final link = links.single;
  for (var i = 0; i < text.length; i++) {
    if (i == link.start) {
      i = link.end - 1;
      continue;
    }
    if (_isWordChar(text.codeUnitAt(i))) return null;
  }
  return link;
}

/// Removes U+200B (zero width space, emitted for `<wbr>`), U+2060 (word
/// joiner) and U+00AD (soft hyphen) from [text].
String stripInvisibleBreaks(String text) {
  for (var i = 0; i < text.length; i++) {
    if (_isTransparent(text.codeUnitAt(i))) {
      return text.replaceAll(_transparentPattern, '');
    }
  }
  return text;
}

final RegExp _transparentPattern = RegExp('[​⁠­]');

class _LinkScanner {
  _LinkScanner(this.options, this.text);

  final DefaultHtmlLinkDetector options;
  final String text;
  final List<HtmlDetectedLink> links = [];

  List<HtmlDetectedLink> run() {
    final length = text.length;
    var i = 0;
    while (i < length) {
      while (i < length && _isSeparator(text.codeUnitAt(i))) {
        i++;
      }
      final start = i;
      var interesting = false;
      while (i < length) {
        final c = text.codeUnitAt(i);
        if (_isSeparator(c)) break;
        if (c == 0x2e || c == 0x40 || c == 0x3a) interesting = true;
        i++;
      }
      if (interesting && i - start <= options.maxTokenLength) {
        _scanToken(start, i);
      }
    }
    if (options.phones) _scanPhones();
    return links;
  }

  // --- Tokens ---

  void _scanToken(int start, int end) {
    var consumed = start;
    var j = start;
    while (j + 2 < end) {
      if (text.codeUnitAt(j) == 0x3a &&
          text.codeUnitAt(j + 1) == 0x2f &&
          text.codeUnitAt(j + 2) == 0x2f) {
        final schemeStart = _schemeStartBefore(j, consumed);
        if (schemeStart >= 0) {
          final urlEnd = _schemeUrlEnd(schemeStart, j + 3, end);
          if (urlEnd > 0) {
            _scanGap(consumed, schemeStart);
            _add(schemeStart, urlEnd, HtmlDetectedLinkKind.url);
            consumed = urlEnd;
            j = urlEnd;
            continue;
          }
        }
        j += 3;
        continue;
      }
      j++;
    }
    _scanGap(consumed, end);
  }

  /// Start of an `http`/`https` scheme ending right before [colon], or -1.
  int _schemeStartBefore(int colon, int lower) {
    int start;
    if (colon - 5 >= lower && _matchesLower(colon - 5, 'https')) {
      start = colon - 5;
    } else if (colon - 4 >= lower && _matchesLower(colon - 4, 'http')) {
      start = colon - 4;
    } else {
      return -1;
    }
    if (start > 0) {
      final before = text.codeUnitAt(start - 1);
      if (_isAsciiAlnum(before) ||
          before == 0x2b ||
          before == 0x2d ||
          before == 0x2e) {
        return -1;
      }
    }
    return start;
  }

  /// End of a URL whose authority starts at [hostStart], or -1.
  int _schemeUrlEnd(int start, int hostStart, int limit) {
    if (hostStart >= limit) return -1;
    final first = text.codeUnitAt(hostStart);
    if (!_isAsciiAlnum(first) && !(first >= 0x80 && _isWordChar(first))) {
      return -1;
    }
    if (!options.idn) {
      // Only the host is checked, so a rejected URL costs its host length.
      for (var i = hostStart; i < limit; i++) {
        final c = text.codeUnitAt(i);
        if (c == 0x2f || c == 0x3f || c == 0x23 || c <= 0x20) break;
        if (c < 0x80) {
          if (_urlStop.contains(c)) break;
        } else if (!_isTransparent(c)) {
          if (_isWordChar(c)) return -1;
          break;
        }
      }
    }
    return _trimUrlEnd(start, hostStart + 1, _scanUrlChars(hostStart, limit));
  }

  /// Finds `www.` addresses, bare domains and emails between URLs.
  void _scanGap(int start, int end) {
    var i = start;
    while (i < end) {
      if (!_isRunChar(text.codeUnitAt(i))) {
        i++;
        continue;
      }
      final runStart = i;
      var atCount = 0;
      var atIndex = -1;
      while (i < end) {
        final c = text.codeUnitAt(i);
        if (!_isRunChar(c)) break;
        if (c == 0x40) {
          atCount++;
          atIndex = i;
        }
        i++;
      }
      final linkEnd = _runLink(runStart, i, end, atCount, atIndex);
      if (linkEnd > i) i = linkEnd;
    }
  }

  /// Links the run of host/email characters [start]..[end] when it is an
  /// address. Returns the end of the link (which may extend past the run into
  /// a port and path), or -1.
  ///
  /// Every check before the path scan is bounded by the run length, and the
  /// path is only scanned for an address that is otherwise valid, so the
  /// whole token is scanned a constant number of times.
  int _runLink(int start, int end, int limit, int atCount, int atIndex) {
    if (start > 0 && !_isLeftBoundary(text.codeUnitAt(start - 1))) return -1;
    var s = start;
    var e = end;
    while (s < e && _isEdgeTrim(text.codeUnitAt(s))) {
      s++;
    }
    while (e > s && _isEdgeTrim(text.codeUnitAt(e - 1))) {
      e--;
    }
    if (s >= e) return -1;
    // `日本語.example.com`: a leading dot glued to a word means the run is the
    // tail of a longer host name. Linking the tail would point elsewhere.
    if (s > start && start > 0 && _isWordChar(text.codeUnitAt(start - 1))) {
      return -1;
    }
    final first = text.codeUnitAt(s);
    if (first == 0x40 || first == 0x2b || first == 0x25) return -1;
    final next = end < text.length ? text.codeUnitAt(end) : -1;
    // Letters of another script continue the host (only reachable when
    // [DefaultHtmlLinkDetector.idn] is false). CJK text simply follows it.
    if (next >= 0x80 && _isWordChar(next) && !_isCjk(next)) return -1;
    if (atCount > 1) return -1;
    if (atCount == 1) {
      if (!options.emails || atIndex < s || atIndex >= e) return -1;
      // `user@host/path` or `user@host:port` is not an email address.
      if (e == end && (next == 0x2f || next == 0x3a)) return -1;
      return _email(s, atIndex, e)
          ? _add(s, e, HtmlDetectedLinkKind.email)
          : -1;
    }

    final host = _host(s, e);
    if (host == null) return -1;
    final (labels, tldStart) = host;
    var needsPath = false;
    final www = e - s > 4 && _matchesLower(s, 'www.');
    if (www) {
      if (labels < 3) return -1;
    } else {
      if (!options.bareDomains) return -1;
      final tld = stripInvisibleBreaks(text.substring(tldStart, e));
      if (!_isKnownTld(tld)) return -1;
      final lower = tld.toLowerCase();
      // `end.It was` is a missing space, not an Italian domain.
      if (tld.length == 2 && tld != lower && tld != tld.toUpperCase()) {
        return -1;
      }
      needsPath = _ambiguousSuffixes.contains(lower) && labels < 3;
    }

    var linkEnd = e;
    if (e == end && next == 0x3a) {
      // A port: 1-5 digits.
      var j = e + 1;
      while (j < limit && j - e <= 6 && _isDigit(text.codeUnitAt(j))) {
        j++;
      }
      final after = j < limit ? text.codeUnitAt(j) : -1;
      if (j > e + 1 &&
          j - e <= 6 &&
          (after == -1 ||
              after == 0x2f ||
              after == 0x3f ||
              after == 0x23 ||
              !_isRunChar(after))) {
        linkEnd = j;
      }
    }
    var hasPath = false;
    if (linkEnd == end || linkEnd > e) {
      final c = linkEnd < limit ? text.codeUnitAt(linkEnd) : -1;
      if (c == 0x2f || c == 0x3f || c == 0x23) {
        final tail = _trimUrlEnd(s, linkEnd, _scanUrlChars(linkEnd, limit));
        hasPath = tail > linkEnd + 1;
        if (tail > linkEnd) linkEnd = tail;
      }
    }
    if (needsPath && !hasPath) return -1;
    return _add(s, linkEnd, HtmlDetectedLinkKind.url);
  }

  bool _email(int start, int at, int end) {
    if (at == start || at + 1 >= end) return false;
    for (var i = start; i < at; i++) {
      final c = text.codeUnitAt(i);
      if (!_isAsciiAlnum(c) &&
          !_isTransparent(c) &&
          c != 0x2e &&
          c != 0x5f &&
          c != 0x25 &&
          c != 0x2b &&
          c != 0x2d) {
        return false;
      }
    }
    if (text.codeUnitAt(start) == 0x2e || text.codeUnitAt(at - 1) == 0x2e) {
      return false;
    }
    // The `@` is evidence enough: any letters-only top-level domain counts
    // (`name@example.test`), unlike for bare domains, except file extensions
    // (`icon@2x.png` is an image name).
    final host = _host(at + 1, end);
    if (host == null) return false;
    final tld = stripInvisibleBreaks(text.substring(host.$2, end));
    return _isKnownTld(tld) || !_fileExtensions.contains(tld.toLowerCase());
  }

  /// Validates a host name. Returns (label count, start of the last label).
  (int, int)? _host(int start, int end) {
    var labels = 0;
    var labelStart = start;
    var labelLength = 0;
    for (var i = start; i <= end; i++) {
      final c = i < end ? text.codeUnitAt(i) : 0x2e;
      if (c == 0x2e) {
        if (labelLength == 0 || labelLength > 63) return null;
        if (text.codeUnitAt(labelStart) == 0x2d ||
            text.codeUnitAt(i - 1) == 0x2d) {
          return null;
        }
        labels++;
        labelLength = 0;
        if (i < end) labelStart = i + 1;
        continue;
      }
      if (_isTransparent(c)) continue;
      if (_isAsciiAlnum(c) || c == 0x2d) {
        labelLength++;
        continue;
      }
      if (c >= 0x80 && options.idn && _isWordChar(c)) {
        labelLength++;
        continue;
      }
      return null;
    }
    if (labels < 2) return null;
    // The top-level domain is letters only.
    var tldLength = 0;
    for (var i = labelStart; i < end; i++) {
      final c = text.codeUnitAt(i);
      if (_isTransparent(c)) continue;
      if (_isDigit(c) || c == 0x2d) return null;
      tldLength++;
    }
    if (tldLength < 2) return null;
    return (labels, labelStart);
  }

  // --- URL characters ---

  int _scanUrlChars(int from, int limit) {
    var i = from;
    while (i < limit) {
      final c = text.codeUnitAt(i);
      if (c < 0x80) {
        if (c <= 0x20 || c == 0x7f || _urlStop.contains(c)) break;
      } else if (!_isTransparent(c) && !_isWordChar(c)) {
        break;
      }
      i++;
    }
    return i;
  }

  /// Drops trailing punctuation, invisible breaks and unbalanced closers.
  int _trimUrlEnd(int start, int minEnd, int end) {
    var parens = 0;
    var brackets = 0;
    for (var i = start; i < end; i++) {
      switch (text.codeUnitAt(i)) {
        case 0x28:
          parens++;
        case 0x29:
          parens--;
        case 0x5b:
          brackets++;
        case 0x5d:
          brackets--;
      }
    }
    var e = end;
    while (e > minEnd) {
      final c = text.codeUnitAt(e - 1);
      if (_isTransparent(c) || _trailingPunctuation.contains(c)) {
        e--;
      } else if (c == 0x29 && parens < 0) {
        parens++;
        e--;
      } else if (c == 0x5d && brackets < 0) {
        brackets++;
        e--;
      } else {
        break;
      }
    }
    return e;
  }

  int _add(int start, int end, HtmlDetectedLinkKind kind) {
    final visible = stripInvisibleBreaks(text.substring(start, end));
    final target = switch (kind) {
      HtmlDetectedLinkKind.email => 'mailto:$visible',
      HtmlDetectedLinkKind.url =>
        visible.contains('://') ? visible : 'https://$visible',
      HtmlDetectedLinkKind.phone => 'tel:$visible',
    };
    links.add(
      HtmlDetectedLink(start: start, end: end, url: target, kind: kind),
    );
    return end;
  }

  bool _matchesLower(int at, String lower) {
    if (at + lower.length > text.length) return false;
    for (var i = 0; i < lower.length; i++) {
      var c = text.codeUnitAt(at + i);
      if (c >= 0x41 && c <= 0x5a) c += 0x20;
      if (c != lower.codeUnitAt(i)) return false;
    }
    return true;
  }

  bool _isRunChar(int c) {
    if (_isAsciiAlnum(c)) return true;
    switch (c) {
      case 0x2e: // .
      case 0x2d: // -
      case 0x5f: // _
      case 0x2b: // +
      case 0x25: // %
      case 0x40: // @
      case 0x200b: // <wbr>
      case 0x2060:
      case 0x00ad:
        return true;
    }
    return c >= 0x80 && options.idn && _isWordChar(c);
  }

  // --- Phone numbers ---

  void _scanPhones() {
    final phones = <HtmlDetectedLink>[];
    var next = 0;
    var i = 0;
    while (i < text.length) {
      while (next < links.length && links[next].end <= i) {
        next++;
      }
      final limit = next < links.length ? links[next].start : text.length;
      if (i >= limit) {
        i = links[next].end;
        continue;
      }
      final c = text.codeUnitAt(i);
      if (!(c == 0x2b || c == 0x28 || _isDigit(c)) ||
          (i > 0 && !_isPhoneBoundary(text.codeUnitAt(i - 1)))) {
        i++;
        continue;
      }
      final (end, scanned) = _phone(i, limit);
      if (end > 0) {
        final digits = StringBuffer(c == 0x2b ? '+' : '');
        for (var j = i; j < end; j++) {
          final d = text.codeUnitAt(j);
          if (_isDigit(d)) digits.writeCharCode(d);
        }
        phones.add(
          HtmlDetectedLink(
            start: i,
            end: end,
            url: 'tel:$digits',
            kind: HtmlDetectedLinkKind.phone,
          ),
        );
        i = end;
      } else {
        i = scanned > i ? scanned : i + 1;
      }
    }
    if (phones.isEmpty) return;
    final merged = [...links, ...phones]
      ..sort((a, b) => a.start.compareTo(b.start));
    links
      ..clear()
      ..addAll(merged);
  }

  /// Returns (end of the phone number or -1, end of the scanned run).
  (int, int) _phone(int start, int limit) {
    var i = start;
    final plus = text.codeUnitAt(i) == 0x2b;
    if (plus) i++;
    var digits = 0;
    var separators = 0;
    var open = 0;
    var close = 0;
    var space = false;
    while (i < limit) {
      final c = text.codeUnitAt(i);
      if (_isDigit(c)) {
        digits++;
        space = false;
        if (digits > 15) return (-1, i);
      } else if (c == 0x20 || c == 0xa0) {
        if (space || digits == 0 && open == 0) break;
        space = true;
        separators++;
      } else if (c == 0x2d || c == 0x2e || c == 0x28 || c == 0x29) {
        if (c == 0x28) open++;
        if (c == 0x29) close++;
        space = false;
        separators++;
        if (separators > 32) return (-1, i);
      } else {
        break;
      }
      i++;
    }
    final scanned = i;
    var end = i;
    while (end > start && !_isDigit(text.codeUnitAt(end - 1))) {
      if (text.codeUnitAt(end - 1) == 0x29 && open > close - 1) break;
      end--;
    }
    if (end < text.length && end == scanned) {
      final after = text.codeUnitAt(end);
      if (_isWordChar(after) || after == 0x40 || after == 0x5f) {
        return (-1, scanned);
      }
    }
    if (digits < 7 || (!plus && separators == 0)) return (-1, scanned);
    final candidate = text.substring(start, end);
    var o = 0;
    var cl = 0;
    for (var j = 0; j < candidate.length; j++) {
      final c = candidate.codeUnitAt(j);
      if (c == 0x28) o++;
      if (c == 0x29) cl++;
    }
    if (o != cl) return (-1, scanned);
    if (!plus &&
        (_datePattern.hasMatch(candidate) ||
            _ipv4Pattern.hasMatch(candidate))) {
      return (-1, scanned);
    }
    return (end, scanned);
  }
}

// --- Character classes ---

final RegExp _datePattern = RegExp(r'^\d{1,4}([./-])\d{1,2}\1\d{1,4}$');
final RegExp _ipv4Pattern = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

final RegExp _wordPattern = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);
final Map<int, bool> _wordCache = {};

/// Letters, marks and digits in any script (surrogate halves excluded).
bool _isWordChar(int c) {
  if (c < 0x80) return _isAsciiAlnum(c);
  if (c >= 0xd800 && c <= 0xdfff) return false;
  return _wordCache[c] ??= _wordPattern.hasMatch(String.fromCharCode(c));
}

bool _isAsciiAlnum(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5a) ||
    (c >= 0x61 && c <= 0x7a);

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _isTransparent(int c) => c == 0x200b || c == 0x2060 || c == 0x00ad;

bool _isSpace(int c) =>
    c <= 0x20 ||
    c == 0x85 ||
    c == 0xa0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200a) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202f ||
    c == 0x205f ||
    c == 0x3000 ||
    c == 0xfeff;

/// CJK ideographs, kana, hangul and CJK/full-width punctuation. Text in these
/// scripts is written without spaces, so an address ends where they begin.
bool _isCjk(int c) =>
    (c >= 0x1100 && c <= 0x11ff) ||
    (c >= 0x2e80 && c <= 0x2fdf) ||
    (c >= 0x3000 && c <= 0x4dbf) ||
    (c >= 0x4e00 && c <= 0x9fff) ||
    (c >= 0xa000 && c <= 0xa4cf) ||
    (c >= 0xac00 && c <= 0xd7af) ||
    (c >= 0xf900 && c <= 0xfaff) ||
    (c >= 0xfe30 && c <= 0xfe4f) ||
    (c >= 0xff00 && c <= 0xffef);

bool _isSeparator(int c) => _isSpace(c) || _isCjk(c);

bool _isEdgeTrim(int c) =>
    c == 0x2e || c == 0x2d || c == 0x5f || _isTransparent(c);

/// Whether an address may start right after [c]. A path, query or word
/// character in front means the run is part of something else.
bool _isLeftBoundary(int c) {
  if (_isSeparator(c)) return true;
  if (c < 0x80) return !_leftStop.contains(c) && !_isAsciiAlnum(c);
  return !_isWordChar(c);
}

bool _isPhoneBoundary(int c) {
  if (_isSeparator(c)) return true;
  if (_isWordChar(c)) return false;
  return !const {
    0x2b, 0x2d, 0x2e, 0x5f, 0x40, 0x2f, 0x23, 0x3d, 0x26, 0x3a, //
  }.contains(c);
}

const Set<int> _leftStop = {
  0x2f, 0x5c, 0x23, 0x3f, 0x3d, 0x26, 0x7e, 0x24, 0x5e, 0x60, 0x7c, //
};

/// ASCII characters that never belong to a URL in running text.
const Set<int> _urlStop = {
  0x3c, 0x3e, 0x22, 0x60, 0x7b, 0x7d, 0x7c, 0x5c, 0x5e, //
};

/// Sentence punctuation left out at the end of a URL.
const Set<int> _trailingPunctuation = {
  0x2e, 0x2c, 0x3b, 0x3a, 0x21, 0x3f, 0x27, 0x2a, //
};

bool _isKnownTld(String tld) {
  final lower = tld.toLowerCase();
  return _genericTlds.contains(lower) ||
      _countryTlds.contains(lower) ||
      _idnTlds.contains(lower);
}

/// Country codes that are also common file extensions. A bare `name.md`
/// needs a path or subdomain before it is treated as a domain.
const Set<String> _ambiguousSuffixes = {
  'am', 'cc', 'md', 'mk', 'ml', 'pm', 'ps', 'py', 'rs', 'sh', 'so', //
};

/// File extensions that are not top-level domains; `name@2x.png` is a file.
const Set<String> _fileExtensions = {
  'png', 'jpg', 'jpeg', 'gif', 'svg', 'webp', 'bmp', 'ico', 'tif', 'tiff', //
  'heic', 'pdf', 'txt', 'csv', 'log', 'json', 'xml', 'yml', 'yaml', 'html', //
  'htm', 'css', 'js', 'ts', 'mp3', 'mp4', 'mov', 'wav', 'doc', 'docx', //
  'xls', 'xlsx', 'ppt', 'pptx', 'gz', 'tgz', 'rar', 'tar', 'dart', 'java', //
};

const Set<String> _genericTlds = {
  'com', 'org', 'net', 'edu', 'gov', 'mil', 'int', 'info', 'biz', 'name', //
  'pro', 'mobi', 'asia', 'xyz', 'top', 'site', 'online', 'store', 'tech', //
  'blog', 'shop', 'app', 'dev', 'cloud', 'space', 'world', 'agency', //
  'aero', 'coop', 'museum', 'jobs', 'travel', 'email', 'news', 'link', //
  'live', 'life', 'media', 'design', 'digital', 'network', 'services', //
  'solutions', 'studio', 'social', 'club', 'fun', 'icu', 'vip', 'one', //
  'page', 'art', 'bank', 'inc', 'ltd', 'llc', 'company', 'center', //
  'support', 'academy', 'education', 'events', 'finance', 'health', //
  'money', 'team', 'today', 'tools', 'video', 'website', 'work', 'zone', //
  'guru', 'expert', 'chat', 'community', 'systems', 'group', 'global', //
  'host', 'press', 'software', 'games', 'photo', 'photos', 'run', 'how', //
  'new', 'google', 'microsoft', 'apple', 'amazon', 'youtube', 'gmbh', //
};

/// ISO 3166 country-code top-level domains delegated in the root zone.
const Set<String> _countryTlds = {
  'ac', 'ad', 'ae', 'af', 'ag', 'ai', 'al', 'am', 'ao', 'aq', 'ar', 'as', //
  'at', 'au', 'aw', 'ax', 'az', 'ba', 'bb', 'bd', 'be', 'bf', 'bg', 'bh', //
  'bi', 'bj', 'bm', 'bn', 'bo', 'br', 'bs', 'bt', 'bw', 'by', 'bz', 'ca', //
  'cc', 'cd', 'cf', 'cg', 'ch', 'ci', 'ck', 'cl', 'cm', 'cn', 'co', 'cr', //
  'cu', 'cv', 'cw', 'cx', 'cy', 'cz', 'de', 'dj', 'dk', 'dm', 'do', 'dz', //
  'ec', 'ee', 'eg', 'er', 'es', 'et', 'eu', 'fi', 'fj', 'fk', 'fm', 'fo', //
  'fr', 'ga', 'gb', 'gd', 'ge', 'gf', 'gg', 'gh', 'gi', 'gl', 'gm', 'gn', //
  'gp', 'gq', 'gr', 'gs', 'gt', 'gu', 'gw', 'gy', 'hk', 'hm', 'hn', 'hr', //
  'ht', 'hu', 'id', 'ie', 'il', 'im', 'in', 'io', 'iq', 'ir', 'is', 'it', //
  'je', 'jm', 'jo', 'jp', 'ke', 'kg', 'kh', 'ki', 'km', 'kn', 'kp', 'kr', //
  'kw', 'ky', 'kz', 'la', 'lb', 'lc', 'li', 'lk', 'lr', 'ls', 'lt', 'lu', //
  'lv', 'ly', 'ma', 'mc', 'md', 'me', 'mg', 'mh', 'mk', 'ml', 'mm', 'mn', //
  'mo', 'mp', 'mq', 'mr', 'ms', 'mt', 'mu', 'mv', 'mw', 'mx', 'my', 'mz', //
  'na', 'nc', 'ne', 'nf', 'ng', 'ni', 'nl', 'no', 'np', 'nr', 'nu', 'nz', //
  'om', 'pa', 'pe', 'pf', 'pg', 'ph', 'pk', 'pl', 'pm', 'pn', 'pr', 'ps', //
  'pt', 'pw', 'py', 'qa', 're', 'ro', 'rs', 'ru', 'rw', 'sa', 'sb', 'sc', //
  'sd', 'se', 'sg', 'sh', 'si', 'sj', 'sk', 'sl', 'sm', 'sn', 'so', 'sr', //
  'ss', 'st', 'su', 'sv', 'sx', 'sy', 'sz', 'tc', 'td', 'tf', 'tg', 'th', //
  'tj', 'tk', 'tl', 'tm', 'tn', 'to', 'tr', 'tt', 'tv', 'tw', 'tz', 'ua', //
  'ug', 'uk', 'us', 'uy', 'uz', 'va', 'vc', 've', 'vg', 'vi', 'vn', 'vu', //
  'wf', 'ws', 'ye', 'yt', 'za', 'zm', 'zw', //
};

/// Internationalized top-level domains outside CJK scripts.
const Set<String> _idnTlds = {
  'рф', 'рус', 'укр', 'бел', 'срб', 'мкд', 'қаз', 'мон', 'бг', 'ελ', 'ею', //
  'онлайн', 'сайт', 'орг', 'ком', 'москва', 'дети', 'испытание', //
};

/// [detector] without bare-domain detection: its [DefaultHtmlLinkDetector]s
/// (also inside an [HtmlCompositeLinkDetector]) skip bare domains. The
/// renderer and the message analysis use it inside `<code>`, `<pre>`,
/// `<kbd>` and `<samp>`, where `config.py` and `example.com` are names.
/// Internal to the package.
@internal
HtmlLinkDetector htmlLinkDetectorWithoutBareDomains(HtmlLinkDetector detector) {
  if (detector is DefaultHtmlLinkDetector) {
    if (!detector.bareDomains) return detector;
    return DefaultHtmlLinkDetector(
      bareDomains: false,
      emails: detector.emails,
      phones: detector.phones,
      idn: detector.idn,
      maxTokenLength: detector.maxTokenLength,
    );
  }
  if (detector is HtmlCompositeLinkDetector) {
    return HtmlCompositeLinkDetector([
      for (final inner in detector.detectors)
        htmlLinkDetectorWithoutBareDomains(inner),
    ]);
  }
  return detector;
}

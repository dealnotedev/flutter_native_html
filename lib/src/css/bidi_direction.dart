/// Direction and language of HTML elements: the `dir` attribute, including
/// `dir=auto` (HTML "the directionality"), and the `lang` attribute.
/// Internal to the package.
library;

import 'dart:ui';

import 'package:html/dom.dart' as dom;

/// Resolves the `dir` and `lang` attributes.
abstract final class BidiDirection {
  /// The direction of [element]'s `dir` attribute: `ltr` and `rtl` as
  /// written, `auto` (and a `<bdi>` without a valid `dir`) from the first
  /// strong character of its text ([autoDirection]). Null when the element
  /// has no valid `dir` attribute and is not a `<bdi>`, so its direction is
  /// inherited.
  static TextDirection? of(dom.Element element, String tag) {
    final dir = _keyword(element.attributes['dir']);
    return switch (dir) {
      'ltr' => TextDirection.ltr,
      'rtl' => TextDirection.rtl,
      'auto' => autoDirection(element),
      _ when tag == 'bdi' => autoDirection(element),
      _ => null,
    };
  }

  /// Whether [element]'s direction depends on its text (`dir=auto`, or a
  /// `<bdi>` without a valid `dir`).
  static bool dependsOnContent(dom.Element element, String tag) {
    final dir = _keyword(element.attributes['dir']);
    return dir == 'auto' || (tag == 'bdi' && dir != 'ltr' && dir != 'rtl');
  }

  /// The "auto directionality" of [element]: the direction of the first
  /// character of bidi class L, R or AL in its descendant text, in tree
  /// order, skipping `<bdi>`, `<script>`, `<style>` and `<textarea>`
  /// elements, elements with a valid `dir` attribute, and the characters
  /// between an isolate initiator and its matching PDI (UAX #9 rules P2 and
  /// P3). Left-to-right when the text has no strong character.
  static TextDirection autoDirection(dom.Element element) {
    // An explicit stack instead of recursion: the DOM may be deep.
    final pending = <dom.Node>[...element.nodes.reversed];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is dom.Text) {
        final strong = firstStrongDirection(node.data);
        if (strong != null) return strong;
      } else if (node is dom.Element) {
        final tag = (node.localName ?? '').toLowerCase();
        if (_skipped.contains(tag)) continue;
        final dir = _keyword(node.attributes['dir']);
        if (dir == 'ltr' || dir == 'rtl' || dir == 'auto') continue;
        for (var i = node.nodes.length - 1; i >= 0; i--) {
          pending.add(node.nodes[i]);
        }
      }
    }
    return TextDirection.ltr;
  }

  /// The direction of the first strong character of [text] (UAX #9 P2),
  /// or null when it has none. Characters inside isolates (LRI, RLI, FSI
  /// … PDI) are skipped.
  static TextDirection? firstStrongDirection(String text) {
    var isolates = 0;
    // Matches are found lazily: the scan stops at the first strong one.
    for (final match in _candidate.allMatches(text)) {
      final rune = match[0]!.runes.first;
      if (rune >= 0x2066 && rune <= 0x2068) {
        isolates++;
        continue;
      }
      if (rune == 0x2069) {
        if (isolates > 0) isolates--;
        continue;
      }
      if (isolates > 0) continue;
      if (rune == 0x200e) return TextDirection.ltr;
      if (rune == 0x200f || rune == 0x061c) return TextDirection.rtl;
      return _isRtlLetter(rune) ? TextDirection.rtl : TextDirection.ltr;
    }
    return null;
  }

  /// The [Locale] of a `lang` attribute value (a BCP 47 language tag such
  /// as `ja`, `zh-Hant-TW` or `en_US`), or null when it is empty (unknown
  /// language) or malformed.
  static Locale? localeOf(String raw) {
    final parts = raw.trim().split(RegExp('[-_]'));
    if (parts.isEmpty || !_language.hasMatch(parts.first)) return null;
    final language = parts.first.toLowerCase();
    String? script;
    String? country;
    for (final part in parts.skip(1)) {
      if (script == null && country == null && _script.hasMatch(part)) {
        script = '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}';
      } else if (country == null && _region.hasMatch(part)) {
        country = part.toUpperCase();
      } else {
        break;
      }
    }
    return Locale.fromSubtags(
      languageCode: language,
      scriptCode: script,
      countryCode: country,
    );
  }

  /// The `lang` of [element] itself: `lang`, else `xml:lang`. Null when the
  /// element has neither (its language is inherited); the empty string
  /// when the language is declared unknown (`lang=""`).
  static String? langAttribute(dom.Element element) =>
      element.attributes['lang'] ?? element.attributes['xml:lang'];

  static String? _keyword(String? value) => value?.trim().toLowerCase();

  /// Letters of the right-to-left scripts (bidi classes R and AL).
  static bool _isRtlLetter(int c) =>
      (c >= 0x0590 && c <= 0x08ff) ||
      (c >= 0xfb1d && c <= 0xfdff) ||
      (c >= 0xfe70 && c <= 0xfefe) ||
      (c >= 0x10800 && c <= 0x10fff) ||
      (c >= 0x1e800 && c <= 0x1efff);

  /// Letters and spacing marks (strong L, R or AL by script), the implicit
  /// directional marks and the isolate controls.
  static final RegExp _candidate = RegExp(
    '[\\p{L}\\p{Mc}\\u200E\\u200F\\u061C\\u2066-\\u2069]',
    unicode: true,
  );

  static const _skipped = {'bdi', 'script', 'style', 'textarea'};

  static final RegExp _language = RegExp(r'^[A-Za-z]{2,8}$');
  static final RegExp _script = RegExp(r'^[A-Za-z]{4}$');
  static final RegExp _region = RegExp(r'^(?:[A-Za-z]{2}|\d{3})$');
}

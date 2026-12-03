import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextDirection;
import 'package:html/dom.dart' as dom;

import 'url_normalizer.dart';

/// What kind of authored feature the renderer ignores (see
/// [HtmlUnsupportedFeature]).
enum HtmlUnsupportedFeatureKind {
  /// A CSS property the renderer does not know, such as `transition` or
  /// `clip-path`. The name is lower case.
  cssProperty,

  /// A value of a supported CSS property that the renderer rejected, so an
  /// earlier valid declaration (or the default) applies instead. The name
  /// is the property's.
  cssValue,

  /// An at-rule that has no effect: `@import` (never fetched),
  /// `@keyframes`, `@page`, `@container`, `@namespace`, `@font-face`
  /// (collected, never loaded) and unknown at-rules. The name is the rule's
  /// name without the `@`.
  atRule,

  /// An element the sanitizer removed, such as `script`, `iframe` or a form
  /// control. The name is the tag.
  element,
}

/// One authored feature the renderer ignores, with how often the message
/// uses it.
///
/// Vendor-prefixed (`-webkit-`, `-moz-`, `-ms-`, `-o-`) and `mso-` names,
/// and custom properties (`--name`), are never reported: mail is full of
/// them and they are expected to be ignored.
@immutable
class HtmlUnsupportedFeature {
  /// Creates an entry for [name] of [kind], used [count] times.
  const HtmlUnsupportedFeature(this.kind, this.name, this.count);

  /// What kind of feature [name] is.
  final HtmlUnsupportedFeatureKind kind;

  /// The property, at-rule (without `@`) or tag name, lower case.
  final String name;

  /// How many times the message uses it.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is HtmlUnsupportedFeature &&
      other.kind == kind &&
      other.name == name &&
      other.count == count;

  @override
  int get hashCode => Object.hash(kind, name, count);

  @override
  String toString() => 'HtmlUnsupportedFeature(${kind.name}: $name × $count)';

  /// The most entries a list of unsupported features holds.
  static const int maxEntries = 200;

  /// The entries of [counts] (keyed by kind and name) sorted by kind, then
  /// by count descending, then by name, at most [maxEntries] of them, as an
  /// unmodifiable list.
  @internal
  static List<HtmlUnsupportedFeature> listOf(
    Map<(HtmlUnsupportedFeatureKind, String), int> counts,
  ) {
    if (counts.isEmpty) return const [];
    final entries = [
      for (final MapEntry(key: (kind, name), value: count) in counts.entries)
        if (count > 0) HtmlUnsupportedFeature(kind, name, count),
    ];
    entries.sort((a, b) {
      final byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return a.name.compareTo(b.name);
    });
    return List.unmodifiable(
      entries.length > maxEntries ? entries.sublist(0, maxEntries) : entries,
    );
  }

  /// Whether [name] (lower case) is vendor-prefixed, `mso-` or custom, and
  /// therefore never reported.
  @internal
  static bool isExempt(String name) =>
      name.startsWith('--') ||
      name.startsWith('-webkit-') ||
      name.startsWith('-moz-') ||
      name.startsWith('-ms-') ||
      name.startsWith('-o-') ||
      name.startsWith('mso-');
}

/// Facts about a message that the parser collects before sanitization
/// removes the head, `<title>`, `<base>`, `<meta>`, `<link>` and `<style>`:
/// the title, language, direction and declared charset, Outlook and Word
/// markers, the node count, what the sanitizer removed and the CSS features
/// the renderer ignores.
///
/// Read it from `ParsedEmail.facts`. Every field is informational: none of
/// them changes how the message renders, and nothing here is ever fetched.
@immutable
class HtmlDocumentFacts {
  /// Creates a set of facts; every field defaults to "nothing known".
  const HtmlDocumentFacts({
    this.title,
    this.baseHref,
    this.baseUri,
    this.language,
    this.direction,
    this.declaredCharset,
    this.hasMsoConditionalComments = false,
    this.hasVml = false,
    this.isWordHtml = false,
    this.nodeCount = 0,
    this.removedElements = const {},
    this.removedEventHandlers = 0,
    this.removedUrls = 0,
    this.remoteStylesheetLinks = 0,
    this.unsupportedFeatures = const [],
  });

  /// No facts: what a `ParsedEmail` built by a host without them reports.
  static const HtmlDocumentFacts none = HtmlDocumentFacts();

  /// The most characters [title] keeps.
  static const int maxTitleLength = 1000;

  /// The text of the first `<title>`, whitespace collapsed and trimmed, at
  /// most [maxTitleLength] characters. Null without a title. The message's
  /// Subject header stays authoritative; this is informational.
  final String? title;

  /// The `href` of the first `<base href>` anywhere in the document, as
  /// authored. The sanitizer removes `<base>` from the rendered tree; the
  /// view reads this instead and resolves it against
  /// `HtmlRenderConfig.baseUri` into the one document base its links and
  /// images use. See [baseUri].
  final String? baseHref;

  /// [baseHref] normalized with [HtmlNormalizedUrl], kept only when it is an
  /// absolute `http:` or `https:` URL. `javascript:`, `data:`, relative and
  /// malformed values give null. A host may resolve relative links against
  /// it; nothing in this package fetches it.
  final Uri? baseUri;

  /// The document language: `lang` (or `xml:lang`) of `<html>`, else of
  /// `<body>`, else the `Content-Language` meta.
  final String? language;

  /// The base direction declared by `dir` on `<html>` or `<body>`; null when
  /// absent or `auto`.
  final TextDirection? direction;

  /// The charset a `<meta charset>` or an `http-equiv="Content-Type"` meta
  /// declares, lower case. Informational only: the message is a decoded
  /// string and is never re-decoded. A mismatch with the MIME charset the
  /// host decoded with explains mojibake.
  final String? declaredCharset;

  /// Whether the message uses Outlook conditional comments
  /// (`<!--[if mso]>…<![endif]-->` or the downlevel-revealed
  /// `<!--[if !mso]><!-->…<!--<![endif]-->`). The renderer, like a browser,
  /// treats their hidden branch as a comment.
  final bool hasMsoConditionalComments;

  /// Whether the message contains VML or Office markup: an element named
  /// `v:*` or `o:*`, an `xmlns:v` attribute, or `<v:`/`<o:` inside a
  /// conditional comment.
  final bool hasVml;

  /// Whether the message was written by Microsoft Word (Outlook desktop): a
  /// Word generator meta, the Word Office namespace, or `Mso*` classes such
  /// as `MsoNormal`.
  final bool isWordHtml;

  /// The nodes of the parsed document, as the `maxDomNodes` limit counts
  /// them.
  final int nodeCount;

  /// The tags the sanitizer removed, with how many of each (excluding the
  /// structural `head`, `meta`, `title`, `style` and `base`). Unmodifiable.
  final Map<String, int> removedElements;

  /// How many `on*` event-handler attributes the sanitizer removed.
  final int removedEventHandlers;

  /// How many URL attributes (`href`, `src`, `background`, …) the sanitizer
  /// removed because their scheme is dangerous or not allowed.
  final int removedUrls;

  /// How many `<link rel="stylesheet">` elements the message has. The
  /// renderer never fetches them (nor `@import`, see
  /// [unsupportedFeatures]).
  final int remoteStylesheetLinks;

  /// What the renderer ignores at the stylesheet level: unknown CSS
  /// properties, rejected values and at-rules of the `<style>` blocks, and
  /// the elements the sanitizer removed. Sorted by kind, then by count
  /// descending, then by name; at most [HtmlUnsupportedFeature.maxEntries].
  final List<HtmlUnsupportedFeature> unsupportedFeatures;

  @override
  bool operator ==(Object other) =>
      other is HtmlDocumentFacts &&
      other.title == title &&
      other.baseHref == baseHref &&
      other.baseUri == baseUri &&
      other.language == language &&
      other.direction == direction &&
      other.declaredCharset == declaredCharset &&
      other.hasMsoConditionalComments == hasMsoConditionalComments &&
      other.hasVml == hasVml &&
      other.isWordHtml == isWordHtml &&
      other.nodeCount == nodeCount &&
      mapEquals(other.removedElements, removedElements) &&
      other.removedEventHandlers == removedEventHandlers &&
      other.removedUrls == removedUrls &&
      other.remoteStylesheetLinks == remoteStylesheetLinks &&
      listEquals(other.unsupportedFeatures, unsupportedFeatures);

  @override
  int get hashCode => Object.hash(
    title,
    baseHref,
    baseUri,
    language,
    direction,
    declaredCharset,
    hasMsoConditionalComments,
    hasVml,
    isWordHtml,
    nodeCount,
    Object.hashAllUnordered(
      removedElements.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    removedEventHandlers,
    removedUrls,
    remoteStylesheetLinks,
    Object.hashAll(unsupportedFeatures),
  );

  @override
  String toString() =>
      'HtmlDocumentFacts('
      '${title == null ? '' : 'title: "$title", '}'
      '${baseUri == null ? '' : 'base: $baseUri, '}'
      '${language == null ? '' : 'lang: $language, '}'
      '${direction == null ? '' : 'dir: ${direction!.name}, '}'
      '${declaredCharset == null ? '' : 'charset: $declaredCharset, '}'
      '${hasMsoConditionalComments ? 'mso, ' : ''}'
      '${hasVml ? 'vml, ' : ''}'
      '${isWordHtml ? 'word, ' : ''}'
      'nodes: $nodeCount, removed: $removedElements, '
      'handlers: $removedEventHandlers, urls: $removedUrls, '
      '${remoteStylesheetLinks == 0 ? '' : 'stylesheet links: $remoteStylesheetLinks, '}'
      'unsupported: ${unsupportedFeatures.length})';
}

/// Collects [HtmlDocumentFacts] while the parser walks the document once.
/// Internal to the package.
@internal
class HtmlDocumentFactsCollector {
  String? _title;
  String? _baseHref;
  String? _charset;
  String? _contentLanguage;
  bool _mso = false;
  bool _vml = false;
  bool _word = false;

  /// `<link rel=stylesheet>` elements seen (before sanitization).
  int remoteStylesheets = 0;

  /// Visits one node of the document, in document order.
  void visit(dom.Node node) {
    if (node is dom.Comment) {
      _comment(node.data ?? '');
      return;
    }
    if (node is! dom.Element) return;
    final tag = (node.localName ?? '').toLowerCase();
    final attributes = node.attributes;
    switch (tag) {
      case 'title' when _title == null && _isHtml(node):
        _title = _collapse(node.text, HtmlDocumentFacts.maxTitleLength);
      case 'base' when _baseHref == null:
        _baseHref = attributes['href'];
      case 'meta':
        _meta(attributes);
      case 'link':
        final rel = attributes['rel']?.toLowerCase() ?? '';
        if (rel.split(_space).contains('stylesheet')) remoteStylesheets++;
    }
    if (!_vml && (tag.startsWith('v:') || tag.startsWith('o:'))) _vml = true;
    if (attributes.isEmpty) return;
    attributes.forEach((key, value) {
      final name = key.toString().toLowerCase();
      if (name.startsWith('xmlns')) {
        if (name == 'xmlns:v') _vml = true;
        if (value.toLowerCase().contains(
          'urn:schemas-microsoft-com:office:word',
        )) {
          _word = true;
        }
      } else if (name == 'class' && !_word) {
        for (final token in value.split(_space)) {
          if (token.length > 3 &&
              token.startsWith('Mso') &&
              _isUpper(token.codeUnitAt(3))) {
            _word = true;
            break;
          }
        }
      }
    });
  }

  static bool _isHtml(dom.Element element) {
    final namespace = element.namespaceUri;
    return namespace == null || namespace == 'http://www.w3.org/1999/xhtml';
  }

  static bool _isUpper(int c) => c >= 0x41 && c <= 0x5a;

  void _comment(String data) {
    final trimmed = data.trim();
    final lower = trimmed.toLowerCase();
    final conditional = lower.startsWith('[if');
    if (conditional) {
      final head = lower.length > 64 ? lower.substring(0, 64) : lower;
      final end = head.indexOf(']');
      final condition = end < 0 ? head : head.substring(0, end);
      if (condition.contains('mso') ||
          condition.split(_nonWord).contains('ie')) {
        _mso = true;
      }
      if (!_vml && (lower.contains('<v:') || lower.contains('<o:'))) {
        _vml = true;
      }
    } else if (lower.startsWith('<![endif]')) {
      _mso = true;
    }
  }

  void _meta(Map<Object, String> attributes) {
    String? attribute(String name) {
      for (final MapEntry(:key, :value) in attributes.entries) {
        if (key.toString().toLowerCase() == name) return value;
      }
      return null;
    }

    final charset = attribute('charset');
    if (charset != null && _charset == null) {
      final value = charset.trim().toLowerCase();
      if (value.isNotEmpty) _charset = value;
    }
    final equiv = attribute('http-equiv')?.trim().toLowerCase();
    final content = attribute('content') ?? '';
    if (equiv == 'content-type' && _charset == null) {
      final at = content.toLowerCase().indexOf('charset=');
      if (at >= 0) {
        var value = content.substring(at + 'charset='.length).trim();
        final end = value.indexOf(RegExp(r'[;\s]'));
        if (end >= 0) value = value.substring(0, end);
        value = value.replaceAll('"', '').replaceAll("'", '').toLowerCase();
        if (value.isNotEmpty) _charset = value;
      }
    } else if (equiv == 'content-language' && _contentLanguage == null) {
      final value = content.split(',').first.trim();
      if (value.isNotEmpty) _contentLanguage = value;
    }
    final name = attribute('name')?.trim().toLowerCase();
    if ((name == 'generator' && content.contains(_wordGenerator)) ||
        (name == 'progid' && content.toLowerCase().startsWith('word.'))) {
      _word = true;
    }
  }

  static final RegExp _wordGenerator = RegExp(
    'microsoft word',
    caseSensitive: false,
  );
  static final RegExp _space = RegExp(r'\s+');
  static final RegExp _nonWord = RegExp(r'[^a-z0-9]+');

  /// [text] with whitespace collapsed and trimmed, cut to [max] characters;
  /// null when empty.
  static String? _collapse(String text, int max) {
    final buffer = StringBuffer();
    var space = false;
    for (final rune in text.runes) {
      if (buffer.length >= max) break;
      final white =
          rune == 0x20 ||
          rune == 0x09 ||
          rune == 0x0a ||
          rune == 0x0c ||
          rune == 0x0d;
      if (white) {
        space = buffer.isNotEmpty;
        continue;
      }
      if (space) {
        buffer.write(' ');
        space = false;
      }
      buffer.writeCharCode(rune);
    }
    var result = buffer.toString();
    if (result.length > max) result = result.substring(0, max);
    return result.isEmpty ? null : result;
  }

  /// The facts of [document], with the counts the parser and sanitizer
  /// gathered.
  HtmlDocumentFacts build(
    dom.Document document, {
    required int nodeCount,
    required Map<String, int> removedElements,
    required int removedEventHandlers,
    required int removedUrls,
    required Map<(HtmlUnsupportedFeatureKind, String), int> features,
  }) {
    final html = document.documentElement;
    final body = document.body;
    String? lang(dom.Element? element) {
      if (element == null) return null;
      final value =
          element.attributes['lang'] ?? element.attributes['xml:lang'];
      final trimmed = value?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    }

    TextDirection? dir(dom.Element? element) =>
        switch (element?.attributes['dir']?.trim().toLowerCase()) {
          'ltr' => TextDirection.ltr,
          'rtl' => TextDirection.rtl,
          _ => null,
        };

    Uri? baseUri;
    final href = _baseHref;
    if (href != null) {
      final normalized = HtmlNormalizedUrl.parse(href);
      final uri = normalized.uri;
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty) {
        baseUri = uri;
      }
    }
    final removed = <String, int>{};
    for (final MapEntry(:key, :value) in removedElements.entries) {
      if (_structural.contains(key)) continue;
      removed[key] = value;
      features[(HtmlUnsupportedFeatureKind.element, key)] = value;
    }
    return HtmlDocumentFacts(
      title: _title,
      baseHref: href,
      baseUri: baseUri,
      language: lang(html) ?? lang(body) ?? _contentLanguage,
      direction: dir(html) ?? dir(body),
      declaredCharset: _charset,
      hasMsoConditionalComments: _mso,
      hasVml: _vml,
      isWordHtml: _word,
      nodeCount: nodeCount,
      removedElements: Map.unmodifiable(removed),
      removedEventHandlers: removedEventHandlers,
      removedUrls: removedUrls,
      remoteStylesheetLinks: remoteStylesheets,
      unsupportedFeatures: HtmlUnsupportedFeature.listOf(features),
    );
  }

  static const _structural = {'head', 'meta', 'title', 'style', 'base'};
}

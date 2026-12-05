import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../css/css_parser.dart';
import '../css/css_stylesheet.dart';
import '../css/css_tokenizer.dart';
import '../css/css_values.dart';
import '../parsing/html_email_parser.dart';

/// Eligible font declarations and the text they can cover.
class HtmlFontFaces {
  HtmlFontFaces._(this._faces, this._families, this._codePoints);

  final List<HtmlFontFace> _faces;
  final Set<String> _families;
  final List<int> _codePoints;

  static final _parsed = Expando<HtmlFontFaces>('email font definitions');

  static HtmlFontFaces of(ParsedEmail document) =>
      _parsed[document] ??= _read(document);

  Iterable<HtmlFontFace> matching(
    CssStylesheet? userSheet,
    CssMediaEnvironment media,
  ) sync* {
    final families = _families.toSet();
    if (userSheet != null) _collectStyles(families, userSheet);
    final userFaces = _readFaces(userSheet?.fontFaces ?? const []);
    for (final face in [..._faces, ...userFaces]) {
      if (!families.contains(face.family.toLowerCase()) ||
          face.media?.matches(media) == false ||
          !_matchesText(face.unicodeRange)) {
        continue;
      }
      yield face;
    }
  }

  bool _matchesText(String? unicodeRange) {
    if (unicodeRange == null) return true;
    for (final entry in unicodeRange.split(',')) {
      final match = _unicodeRange.firstMatch(entry.trim());
      if (match == null) continue;
      final start = match[1]!;
      final end = match[2];
      if (start.length > 6 || (end != null && start.contains('?'))) continue;
      final low = int.parse(start.replaceAll('?', '0'), radix: 16);
      final high = int.parse(end ?? start.replaceAll('?', 'f'), radix: 16);
      var left = 0;
      var right = _codePoints.length;
      while (left < right) {
        final middle = (left + right) ~/ 2;
        if (_codePoints[middle] < low) {
          left = middle + 1;
        } else {
          right = middle;
        }
      }
      if (left < _codePoints.length && _codePoints[left] <= high) return true;
    }
    return false;
  }

  static final _unicodeRange = RegExp(
    r'^u\+([\da-f]*\?{1,6}|[\da-f]{1,6})(?:-([\da-f]{1,6}))?$',
    caseSensitive: false,
  );

  static HtmlFontFaces _read(ParsedEmail document) {
    final families = <String>{};
    _collectStyles(families, document.stylesheet);
    final codePoints = <int>{};
    final pending = <dom.Node>[document.root];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      switch (node) {
        case dom.Text():
          codePoints.addAll(node.data.runes);
        case dom.Element():
          if (node.attributes['style'] case final css?) {
            _collectFamily(
              families,
              CssParser.parseInlineDeclarations(css).values['font-family'],
            );
          }
          if (node.localName == 'font') {
            _collectFamily(families, node.attributes['face']);
          }
          pending.addAll(node.nodes);
      }
    }
    return HtmlFontFaces._(
      _readFaces(document.stylesheet.fontFaces).toList(),
      families,
      codePoints.toList()..sort(),
    );
  }

  static void _collectStyles(Set<String> families, CssStylesheet stylesheet) {
    for (final rule in stylesheet.rules) {
      _collectFamily(families, rule.declarations.values['font-family']);
    }
  }

  static void _collectFamily(Set<String> families, String? css) {
    if (css == null) return;
    for (final name in CssValues.fontFamilies(css) ?? const <String>[]) {
      families.add(name.toLowerCase());
    }
  }

  static Iterable<HtmlFontFace> _readFaces(List<CssFontFaceRule> rules) sync* {
    for (final rule in rules) {
      final family = rule.family;
      final source = rule.source;
      if (family == null || source == null) continue;
      final name = CssValues.familyName(CssValues.words(family));
      if (name == null) continue;
      final sources = _sources(source).toList();
      if (sources.isEmpty) continue;
      yield HtmlFontFace(
        family: name,
        sources: sources,
        weight: rule.descriptors['font-weight'],
        style: rule.descriptors['font-style'],
        unicodeRange: rule.descriptors['unicode-range'],
        media: rule.media,
      );
    }
  }

  static Iterable<HtmlFontFaceSource> _sources(String value) sync* {
    for (final group in CssValues.commaGroups(value)) {
      if (group.isEmpty) continue;
      final url = _url(group.first);
      if (url == null || url.isEmpty) continue;
      String? format;
      if (group.length > 1) {
        final hint = group[1];
        if (hint is! CssFunction || hint.name.toLowerCase() != 'format') {
          continue;
        }
        format = _argument(hint)?.toLowerCase();
        if (format == null) continue;
      }
      yield (source: url, format: format);
    }
  }

  static String? _url(CssComponentValue item) => switch (item) {
    CssUrlToken(:final value) => value,
    CssFunction(:final name) when name.toLowerCase() == 'url' => _argument(
      item,
    ),
    _ => null,
  };

  static String? _argument(CssFunction function) {
    final values = function.arguments.where(
      (item) => !CssValues.isWhitespace(item),
    );
    if (values.length != 1) return null;
    return switch (values.single) {
      CssStringToken(:final value) => value,
      CssIdentToken(:final value) => value,
      _ => null,
    };
  }
}

typedef HtmlFontFaceSource = ({String source, String? format});

/// A CSS face and its ordered source candidates.
@immutable
class HtmlFontFace {
  const HtmlFontFace({
    required this.family,
    required this.sources,
    this.weight,
    this.style,
    this.unicodeRange,
    this.media,
  });

  final String family;
  final List<HtmlFontFaceSource> sources;
  final String? weight;
  final String? style;
  final String? unicodeRange;
  final CssMediaQuery? media;
}

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import 'css_selector.dart';

/// A CSS selector list (`div.gmail_quote, blockquote[type=cite]`) matched
/// against elements of the message, with the renderer's own selector
/// engine: type, class, id and attribute selectors, `:not()`, `:is()`,
/// `:where()`, structural pseudo-classes and every combinator.
///
/// Use it in `HtmlElementHandler.matches` to pick the elements a handler
/// renders:
///
/// ```dart
/// static final _quote = HtmlSelector('div.gmail_quote, blockquote[type=cite]');
///
/// @override
/// bool matches(dom.Element element) => _quote.matches(element);
/// ```
///
/// Dynamic pseudo-classes (`:hover`, `:focus`, `:visited`…) never match.
/// Matching one element is bounded ([maxVisits]); a match that would need
/// more work returns false. Create selectors once (a `static final`), not
/// per element.
@immutable
class HtmlSelector {
  /// Parses [selectors], a comma-separated selector list. Throws a
  /// [FormatException] when it is empty or invalid.
  HtmlSelector(String selectors)
    : source = selectors,
      _selectors = _parse(selectors);

  const HtmlSelector._(this.source, this._selectors);

  /// [selectors] parsed, or null when it is empty or invalid.
  static HtmlSelector? tryParse(String selectors) {
    final parsed = _tryParse(selectors);
    return parsed == null ? null : HtmlSelector._(selectors, parsed);
  }

  /// The most selector-matching steps one [matches] call may take.
  static const int maxVisits = 20000;

  /// The selector list as given.
  final String source;

  final List<CssSelector> _selectors;

  static List<CssSelector> _parse(String selectors) {
    final parsed = _tryParse(selectors);
    if (parsed == null) {
      throw FormatException('Invalid CSS selector list', selectors);
    }
    return parsed;
  }

  static List<CssSelector>? _tryParse(String selectors) {
    if (selectors.trim().isEmpty) return null;
    final parsed = CssSelector.tryParseList(selectors);
    if (parsed == null || parsed.isEmpty) return null;
    return List.unmodifiable(parsed);
  }

  /// Whether [element] matches any selector of the list. False when the
  /// match would take more than [maxVisits] steps.
  bool matches(dom.Element element) {
    final context = CssMatchContext(maxVisits: maxVisits);
    try {
      for (final selector in _selectors) {
        if (selector.matches(element, context)) return true;
      }
    } on CssMatchLimitException {
      return false;
    }
    return false;
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlSelector && other.source == source;

  @override
  int get hashCode => source.hashCode;

  @override
  String toString() => 'HtmlSelector($source)';
}

import 'package:html/dom.dart' as dom;

import 'element_handler.dart';
import 'handlers/anchor_handler.dart';
import 'handlers/break_handler.dart';
import 'handlers/details_handler.dart';
import 'handlers/image_handler.dart';
import 'handlers/list_handler.dart';
import 'handlers/rule_handler.dart';
import 'handlers/sub_sup_handler.dart';
import 'handlers/table_handler.dart';

/// Chooses the [HtmlElementHandler] responsible for an element.
///
/// Custom handlers (from config) are tried first, in their list order: a
/// handler whose [HtmlElementHandler.tags] contain the element's tag (or
/// `'*'`) and whose [HtmlElementHandler.matches] accepts the element wins.
/// Then the built-in handler of the tag, if any. Elements with no handler
/// fall back to the builder's generic display-based rendering (which already
/// covers `div`, `p`, `span`, headings, `b/i/u`, `blockquote`, `pre`, …).
class ElementRegistry {
  /// A registry of the [custom] handlers (in priority order) and the
  /// built-ins. Prefer [forHandlers], which shares one per handlers list.
  ElementRegistry({List<HtmlElementHandler> custom = const []})
    : _customHandlers = List.unmodifiable(custom) {
    for (final handler in _customHandlers) {
      for (final tag in handler.tags) {
        _customTags.add(tag.toLowerCase());
      }
    }
    _hasWildcard = _customTags.contains('*');
  }

  /// The registry of [handlers], shared by every build and analysis that
  /// uses the same list.
  static ElementRegistry forHandlers(List<HtmlElementHandler> handlers) =>
      handlers.isEmpty
      ? _empty
      : _cache[handlers] ??= ElementRegistry(custom: handlers);

  static final ElementRegistry _empty = ElementRegistry();
  static final Expando<ElementRegistry> _cache = Expando();

  final List<HtmlElementHandler> _customHandlers;
  final Set<String> _customTags = {};
  late final bool _hasWildcard;

  /// Custom handlers that may render each tag, in config order.
  final Map<String, List<HtmlElementHandler>> _candidates = {};

  static final Map<String, HtmlElementHandler> _builtInByTag = {
    for (final handler in _builtIns)
      for (final tag in handler.tags) tag: handler,
  };

  static final List<HtmlElementHandler> _builtIns = [
    const AnchorHandler(),
    const ImageHandler(),
    const BreakHandler(),
    const ListHandler(),
    const TableHandler(),
    const RuleHandler(),
    const SubSupHandler(),
    const DetailsHandler(),
  ];

  /// Whether any custom handler is registered.
  bool get hasCustomHandlers => _customHandlers.isNotEmpty;

  /// Whether a custom handler lists [tag] (or `'*'`); it may still decline
  /// elements through [HtmlElementHandler.matches].
  bool hasCustomHandlerForTag(String tag) =>
      _customHandlers.isNotEmpty &&
      (_hasWildcard || _customTags.contains(tag.toLowerCase()));

  List<HtmlElementHandler> _candidatesFor(String tag) => _candidates[tag] ??= [
    for (final handler in _customHandlers)
      if (handler.tags.any((t) {
        final lower = t.toLowerCase();
        return lower == tag || lower == '*';
      }))
        handler,
  ];

  /// The custom handler that renders [element]: the first one, in config
  /// order, that lists its tag (or `'*'`) and whose
  /// [HtmlElementHandler.matches] accepts it. With [after], the search
  /// starts after that handler (the next one in line). Null when none does.
  ///
  /// An exception thrown by [HtmlElementHandler.matches] propagates like one
  /// from [HtmlElementHandler.build].
  HtmlElementHandler? customHandlerFor(
    dom.Element element, {
    HtmlElementHandler? after,
  }) {
    if (_customHandlers.isEmpty) return null;
    final tag = (element.localName ?? '').toLowerCase();
    if (!_hasWildcard && !_customTags.contains(tag)) return null;
    final candidates = _candidatesFor(tag);
    var start = 0;
    if (after != null) {
      final index = candidates.indexOf(after);
      if (index < 0) return null;
      start = index + 1;
    }
    for (var i = start; i < candidates.length; i++) {
      final handler = candidates[i];
      if (handler.matches(element)) return handler;
    }
    return null;
  }

  /// [customHandlerFor] for the analyses (dark mode, insets, page
  /// layout), which must not fail: an exception from
  /// [HtmlElementHandler.matches] is left to the build, which reports it,
  /// and counts as no handler here.
  HtmlElementHandler? tryCustomHandlerFor(dom.Element element) {
    try {
      return customHandlerFor(element);
    } catch (_) {
      return null;
    }
  }

  /// Whether a custom handler renders [element], for the analyses: an
  /// exception from [HtmlElementHandler.matches] counts as handled (content
  /// the analysis cannot know).
  bool handlesForAnalysis(dom.Element element) {
    if (!hasCustomHandlers) return false;
    try {
      return customHandlerFor(element) != null;
    } catch (_) {
      return true;
    }
  }

  /// The built-in handler of [tag], if any.
  HtmlElementHandler? builtInFor(String tag) =>
      _builtInByTag[tag.toLowerCase()];

  /// The handler that renders [element]: its custom handler
  /// ([customHandlerFor]), else the built-in handler of its tag.
  HtmlElementHandler? handlerFor(dom.Element element) =>
      customHandlerFor(element) ?? builtInFor(element.localName ?? '');
}

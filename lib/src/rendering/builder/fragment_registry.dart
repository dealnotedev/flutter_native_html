import 'dart:collection';

import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../html_build_result.dart';

/// The elements of a message a fragment can name: every element with an
/// `id` and every `<a name>`, by name in document order. Cached per DOM
/// root (the DOM is immutable once parsed).
class HtmlFragmentElements {
  HtmlFragmentElements._(this.ids, this.names, this.all);

  /// The fragment elements under [root].
  static HtmlFragmentElements of(dom.Element root) =>
      _cache[root] ??= _scan(root);

  static final Expando<HtmlFragmentElements> _cache = Expando();

  static HtmlFragmentElements _scan(dom.Element root) {
    final ids = <String, List<dom.Element>>{};
    final names = <String, List<dom.Element>>{};
    final all = HashSet<dom.Element>.identity();
    final pending = <dom.Element>[root];
    while (pending.isNotEmpty) {
      final element = pending.removeLast();
      final id = element.attributes['id'];
      if (id != null && id.isNotEmpty) {
        (ids[id] ??= []).add(element);
        all.add(element);
      }
      if (element.localName == 'a') {
        final name = element.attributes['name'];
        if (name != null && name.isNotEmpty) {
          (names[name] ??= []).add(element);
          all.add(element);
        }
      }
      final children = element.children;
      for (var i = children.length - 1; i >= 0; i--) {
        pending.add(children[i]);
      }
    }
    return HtmlFragmentElements._(ids, names, all);
  }

  /// The elements with each `id`, in document order.
  final Map<String, List<dom.Element>> ids;

  /// The `<a>` elements with each `name`, in document order.
  final Map<String, List<dom.Element>> names;

  /// Every element with an `id` or an `<a name>`.
  final Set<dom.Element> all;

  /// Whether the message has no fragment elements.
  bool get isEmpty => all.isEmpty;
}

/// Records, during one build, the widget each fragment element of the
/// message was rendered as, so the view can scroll to it.
///
/// It adds no widget and no render object: it notes the identity of
/// widgets the build makes anyway (a block's border box, a paragraph), and
/// the view finds them in the element tree when it navigates. A target
/// that renders no box of its own (an empty `<a name>`, a table row or
/// cell a handler lays out, a `display: contents` element) takes the first
/// content built after it starts; an inline target takes its paragraph.
/// Elements not built (`display: none`, a closed `<details>`, a collapsed
/// quote) are never recorded. Registration is amortized O(1) per built
/// node, and the registry holds no builder state.
class HtmlFragmentRegistry {
  /// A registry for a build of the message under [root]; null when the
  /// message names no fragment element (nothing to record).
  static HtmlFragmentRegistry? forRoot(dom.Element root) {
    final elements = HtmlFragmentElements.of(root);
    return elements.isEmpty ? null : HtmlFragmentRegistry._(elements);
  }

  HtmlFragmentRegistry._(this.elements);

  /// The message's fragment elements.
  final HtmlFragmentElements elements;

  /// The widget each rendered fragment element was recorded as.
  final _widgets = HashMap<dom.Element, Widget>.identity();

  /// Elements already seen by [enter] (their targets are pending or done).
  final _visited = HashSet<dom.Element>.identity();

  /// Targets waiting for the next content built.
  final _pending = <dom.Element>[];

  /// Inline content that claimed targets and waits for its paragraph (or
  /// enclosing block), oldest first.
  final _awaiting = <_Awaiting>[];
  final _awaitingByResult = HashMap<InlineResult, _Awaiting>.identity();

  /// The length of [_awaiting] when each element being built started.
  final _marks = <int>[];

  /// The widget [element] was recorded as; null when it was not rendered
  /// or is placed at the bottom of the message ([isAtBottom]).
  Widget? widgetOf(dom.Element element) => _widgets[element];

  /// Targets rendered without content after them: they stand for the
  /// bottom of the message.
  final _bottom = HashSet<dom.Element>.identity();

  /// Whether [element] was rendered with nothing after it.
  bool isAtBottom(dom.Element element) => _bottom.contains(element);

  /// Whether [element] was rendered (recorded as a widget or the bottom).
  bool isRendered(dom.Element element) =>
      _widgets.containsKey(element) || _bottom.contains(element);

  /// [node] is about to be built: it and the ancestors not seen yet are
  /// rendered, and the fragment elements among them wait for content.
  void enter(dom.Node node) {
    dom.Element? element = node is dom.Element ? node : node.parent;
    final pendingFrom = _pending.length;
    for (; element != null && _visited.add(element); element = element.parent) {
      if (elements.all.contains(element)) _pending.add(element);
    }
    if (_pending.length - pendingFrom > 1) {
      // Ancestors were added after their descendants: keep document order.
      final added = _pending.sublist(pendingFrom).reversed.toList();
      _pending.replaceRange(pendingFrom, _pending.length, added);
    }
    if (node is dom.Element) _marks.add(_awaiting.length);
  }

  /// [node] was built to [results].
  void built(dom.Node node, List<HtmlBuildResult> results) {
    if (node is dom.Element && _marks.isNotEmpty) {
      final mark = _marks.removeLast();
      _settle(mark, results);
      // A block target is its border box.
      if (results.isNotEmpty && elements.all.contains(node)) {
        final own = _boxOf(results.first);
        if (own != null) _widgets[node] = own;
      }
    }
    if (_pending.isEmpty) return;
    for (final result in results) {
      if (!_isContent(result)) continue;
      final box = _boxOf(result);
      if (box != null) {
        for (final target in _pending) {
          _widgets.putIfAbsent(target, () => box);
        }
      } else if (result is InlineResult) {
        _await(result, List.of(_pending));
      }
      _pending.clear();
      return;
    }
  }

  /// The paragraph [widget] lays out the inline [buffer]: inline targets
  /// in it are recorded as the paragraph.
  void paragraphBuilt(List<InlineResult> buffer, Widget? widget) {
    if (_awaitingByResult.isEmpty || widget == null) return;
    for (final result in buffer) {
      final awaiting = _awaitingByResult.remove(result);
      if (awaiting == null) continue;
      awaiting.resolved = true;
      for (final target in awaiting.targets) {
        _widgets.putIfAbsent(target, () => widget);
      }
    }
  }

  /// The build of the root finished as [root]: inline content that never
  /// reached a paragraph is recorded as the message, and targets with
  /// nothing after them as its bottom.
  void finish(Widget root) {
    _settle(0, [BlockResult(root)]);
    for (final target in _pending) {
      if (!_widgets.containsKey(target)) _bottom.add(target);
    }
    _pending.clear();
    _visited.clear();
    _marks.clear();
  }

  /// An element built to [results] encloses the inline content that
  /// waits since [mark]: inside its inline result it waits on, inside its
  /// block it is recorded as that block.
  void _settle(int mark, List<HtmlBuildResult> results) {
    if (_awaiting.length <= mark || results.isEmpty) return;
    final targets = <dom.Element>[];
    for (var i = mark; i < _awaiting.length; i++) {
      final awaiting = _awaiting[i];
      if (awaiting.resolved) continue;
      _awaitingByResult.remove(awaiting.result);
      targets.addAll(awaiting.targets);
    }
    _awaiting.removeRange(mark, _awaiting.length);
    if (targets.isEmpty) return;
    final first = results.first;
    final box = _boxOf(first);
    if (box != null) {
      for (final target in targets) {
        _widgets.putIfAbsent(target, () => box);
      }
    } else if (first is InlineResult) {
      _await(first, targets);
    }
  }

  void _await(InlineResult result, List<dom.Element> targets) {
    final existing = _awaitingByResult[result];
    if (existing != null) {
      existing.targets.addAll(targets);
      return;
    }
    final awaiting = _Awaiting(result, targets);
    _awaiting.add(awaiting);
    _awaitingByResult[result] = awaiting;
  }

  static Widget? _boxOf(HtmlBuildResult result) => switch (result) {
    BlockResult(:final box) => box,
    FloatResult(:final widget) => widget,
    ColumnResult(:final widget) => widget,
    InlineResult(:final span) => span is WidgetSpan ? span.child : null,
  };

  static bool _isContent(HtmlBuildResult result) => switch (result) {
    InlineResult(:final span) =>
      span is WidgetSpan || span.toPlainText().trim().isNotEmpty,
    _ => true,
  };
}

class _Awaiting {
  _Awaiting(this.result, this.targets);

  final InlineResult result;
  final List<dom.Element> targets;
  bool resolved = false;
}

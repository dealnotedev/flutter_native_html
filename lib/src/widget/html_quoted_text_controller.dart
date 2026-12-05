import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../analysis/html_message_sections.dart';

/// Which folded sections of a message are shown (see
/// `HtmlRenderConfig.quotedText`), and the sections that have a toggle.
///
/// [HtmlEmailView] keeps its own controller and clears it for a new
/// message (new html or text, or another document). A controller passed
/// to `HtmlEmailView.quotedTextController` is the host's: it keeps its
/// state across views showing the same document (the same `ParsedEmail`),
/// and state for a document that is no longer shown is dropped. A new
/// controller instance takes effect without rebuilding the message.
///
/// Expansion is keyed by the identity of a section's first DOM node, so it
/// survives every rebuild of the same document: a changed configuration, a
/// new width or `@media` interval, a brightness, text scale or locale
/// change, an image that loaded.
///
/// ```dart
/// final quotes = HtmlQuotedTextController();
/// HtmlEmailView(
///   html: body,
///   config: const HtmlRenderConfig(quotedText: HtmlQuotedTextConfig()),
///   quotedTextController: quotes,
/// );
/// // Later, from a "Show trimmed content" button:
/// quotes.expandAll();
/// ```
class HtmlQuotedTextController extends ChangeNotifier {
  /// A controller with every section folded.
  HtmlQuotedTextController();

  List<HtmlMessageSection> _sections = const [];
  List<dom.Node> _keys = const [];
  dom.Node? _root;
  final Set<dom.Node> _expanded = HashSet.identity();
  bool _disposed = false;

  /// The sections that have a toggle in the message shown now, in document
  /// order: [HtmlQuotedSection]s (quoted history, forwarded messages) and
  /// [HtmlSignatureSection]s. Unmodifiable.
  ///
  /// Published after the frame that built the message, and empty before it
  /// and while `HtmlRenderConfig.quotedText` is null. Listeners are
  /// notified when it changes.
  List<HtmlMessageSection> get sections {
    _onNeedSections?.call();
    return _sections;
  }

  Object? _sectionsOwner;
  VoidCallback? _onNeedSections;

  /// Installs the request used to plan an unreached lazy message.
  @internal
  void attachSectionReader(Object owner, VoidCallback onNeedSections) {
    _sectionsOwner = owner;
    _onNeedSections = onNeedSections;
  }

  /// Removes the request after its lazy message has detached.
  @internal
  void detachSectionReader(Object owner) {
    if (!identical(_sectionsOwner, owner)) return;
    _sectionsOwner = null;
    _onNeedSections = null;
  }

  /// Whether [section] (one of [sections]) is shown. False for a section
  /// of no message shown now.
  bool isExpanded(HtmlMessageSection section) {
    final key = _keyOf(section);
    return key != null && _expanded.contains(key);
  }

  /// Whether one of [sections] is folded.
  bool get hasCollapsedSections {
    for (final key in _keys) {
      if (!_expanded.contains(key)) return true;
    }
    return false;
  }

  /// Shows [section]. The first expansion of a section builds the message
  /// once more (its content was never built); later ones only show it.
  void expand(HtmlMessageSection section) {
    final key = _keyOf(section);
    if (key != null) setExpanded(key, true);
  }

  /// Folds [section].
  void collapse(HtmlMessageSection section) {
    final key = _keyOf(section);
    if (key != null) setExpanded(key, false);
  }

  /// Shows [section] when it is folded, folds it otherwise.
  void toggle(HtmlMessageSection section) {
    final key = _keyOf(section);
    if (key != null) setExpanded(key, !_expanded.contains(key));
  }

  /// Shows every one of [sections].
  void expandAll() {
    var changed = false;
    for (final key in _keys) {
      changed = _expanded.add(key) || changed;
    }
    if (changed) notifyListeners();
  }

  /// Folds every section.
  void collapseAll() {
    if (_expanded.isEmpty) return;
    _expanded.clear();
    notifyListeners();
  }

  dom.Node? _keyOf(HtmlMessageSection section) {
    for (var i = 0; i < _sections.length; i++) {
      if (_sections[i] == section) return _keys[i];
    }
    return null;
  }

  /// Whether the section whose first node is [key] is shown. Internal to
  /// the package.
  @internal
  bool isExpandedKey(dom.Node key) => _expanded.contains(key);

  /// Shows or folds the section whose first node is [key]; notifies
  /// listeners when that changes. Internal to the package.
  @internal
  void setExpanded(dom.Node key, bool expanded) {
    final changed = expanded ? _expanded.add(key) : _expanded.remove(key);
    if (changed) notifyListeners();
  }

  /// Publishes the folded [sections] of the message below [root], keyed by
  /// their first nodes ([keys]). Expansion state of another document is
  /// dropped. Notifies listeners when [sections] changes. Internal to the
  /// package.
  @internal
  void publish(
    dom.Node? root,
    List<HtmlMessageSection> sections,
    List<dom.Node> keys,
  ) {
    if (_disposed) return;
    assert(sections.length == keys.length);
    if (!identical(root, _root)) {
      _root = root;
      _expanded.removeWhere((key) => root == null || !_isBelow(key, root));
    }
    final changed = !listEquals(sections, _sections) || !_sameKeys(keys, _keys);
    if (!changed) return;
    _sections = List.unmodifiable(sections);
    _keys = List.unmodifiable(keys);
    notifyListeners();
  }

  /// Forgets every expanded section and the published sections, for a new
  /// message shown by the view that owns this controller. Internal to the
  /// package.
  @internal
  void reset() {
    if (_disposed) return;
    final changed = _sections.isNotEmpty || _expanded.isNotEmpty;
    _expanded.clear();
    _sections = const [];
    _keys = const [];
    _root = null;
    if (changed) notifyListeners();
  }

  static bool _sameKeys(List<dom.Node> a, List<dom.Node> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  static bool _isBelow(dom.Node node, dom.Node root) {
    dom.Node? current = node;
    while (current != null) {
      if (identical(current, root)) return true;
      current = current.parentNode;
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

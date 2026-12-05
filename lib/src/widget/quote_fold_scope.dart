/// The view's side of quote folding: the fold host that outlives each
/// message build, and the inherited scope the folds read the controller
/// and the toggle builder from. Internal to the package.
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../analysis/html_message_sections.dart';
import '../config/html_quoted_text_config.dart';
import '../parsing/html_email_parser.dart';
import 'html_quoted_text_controller.dart';

/// What a view keeps for the folds of its message across builds: the
/// detected sections (once per document and set of detectors), the
/// sections whose content is built, and the folds of the last build, which
/// it publishes to the view's [HtmlQuotedTextController] after the frame.
@internal
class QuoteFoldHost {
  /// A host that asks for a message build through [onNeedsBuild], reaches
  /// the view's current controller through [controller] and reports errors
  /// through [report].
  QuoteFoldHost({
    required this.onNeedsBuild,
    required this.controller,
    required this.report,
    this.onFoldChanged,
    this.onNeedsBuildForKey,
    this.onFoldChangedAt,
  });

  /// A fold of the message was expanded or collapsed (its content was
  /// added to or removed from the tree without a message build): what
  /// indexes the built text (the controller's find) must look again.
  final VoidCallback? onFoldChanged;
  final ValueChanged<dom.Node>? onNeedsBuildForKey;
  final ValueChanged<dom.Node>? onFoldChangedAt;

  /// Builds the message again (the view schedules it safely).
  final VoidCallback onNeedsBuild;

  /// The view's current controller.
  final HtmlQuotedTextController Function() controller;

  /// Reports an error (a throwing toggle builder or detector) like the
  /// view's other errors.
  final void Function(Object error, StackTrace stack) report;

  ParsedEmail? _document;
  bool _disposed = false;

  /// The document of the build in progress (see [bind]).
  ParsedEmail? get document => _document;

  /// Starts a build of [document]: the folds of the previous build are
  /// forgotten, and everything kept for another document is dropped.
  /// Returns this host, for `HtmlTreeBuilder(quoteFolds:)`.
  QuoteFoldHost bind(ParsedEmail document) {
    if (!identical(_document?.root, document.root)) {
      _built.clear();
      _cacheKey = null;
      _cache = null;
    }
    _document = document;
    _buildRequested = false;
    _folds.clear();
    _keys.clear();
    _memberKeys.clear();
    _indexes.clear();
    if (_published.isNotEmpty) _schedulePublish();
    return this;
  }

  // --- Cache of the document's sections ---

  Object? _cacheKey;
  Object? _cache;

  /// The value [compute] gives for [key], kept while [key] (compared with
  /// `==`) and the document stay the same.
  T cached<T extends Object>(Object key, T Function() compute) {
    final known = _cache;
    if (known is T && _cacheKey == key) return known;
    final value = compute();
    _cacheKey = key;
    _cache = value;
    return value;
  }

  // --- Built sections ---

  final Set<dom.Node> _built = HashSet.identity();

  /// Whether the content of the section starting at [key] is built in every
  /// build (it was expanded once).
  bool isBuilt(dom.Node key) => _built.contains(key);

  /// Builds the content of the section starting at [key] from now on.
  void markBuilt(dom.Node key) => _built.add(key);

  bool _buildRequested = false;

  /// Builds the content of the section starting at [key] from the next
  /// message build on, and starts that build (once per frame).
  void requestContent(dom.Node key) {
    if (_disposed) return;
    _built.add(key);
    if (onNeedsBuildForKey case final build?) {
      build(key);
      return;
    }
    if (_buildRequested) return;
    _buildRequested = true;
    onNeedsBuild();
  }

  // --- Folds of the last build ---

  final List<HtmlMessageSection> _folds = [];
  final List<dom.Node> _keys = [];
  final Map<dom.Node, int> _indexes = HashMap.identity();

  Iterable<dom.Node> get keys => _keys;
  List<HtmlMessageSection> _published = const [];
  bool _publishScheduled = false;

  /// The fold key of each top-level node of the folds of the last build.
  final Map<dom.Node, dom.Node> _memberKeys = HashMap.identity();

  /// The key of the fold of the last build whose content holds [node] (the
  /// innermost one drawn), or null.
  dom.Node? foldContaining(dom.Node node) {
    for (
      dom.Node? current = node;
      current != null;
      current = current.parentNode
    ) {
      final key = _memberKeys[current];
      if (key != null) return key;
    }
    return null;
  }

  /// Finds the outermost closed fold that must open to show [node].
  dom.Node? closedFoldContaining(dom.Node node) {
    final currentController = controller();
    dom.Node? closed;
    for (
      dom.Node? current = node;
      current != null;
      current = current.parentNode
    ) {
      final key = _memberKeys[current];
      if (key != null && !currentController.isExpandedKey(key)) closed = key;
    }
    return closed;
  }

  /// Notes that this build drew a toggle for [section], whose first node is
  /// [key] and whose top-level nodes are [members].
  void noteFold(
    HtmlMessageSection section,
    dom.Node key, {
    Iterable<dom.Node> members = const [],
  }) {
    for (final member in members) {
      _memberKeys[member] = key;
    }
    if (_indexes[key] case final index?) {
      _folds[index] = section;
      return;
    }
    _indexes[key] = _keys.length;
    _folds.add(section);
    _keys.add(key);
    _schedulePublish();
  }

  /// Publishes the folds of the last build again (to a new controller).
  void republish() {
    if (_published.isNotEmpty || _folds.isNotEmpty) _schedulePublish();
  }

  void _schedulePublish() {
    if (_publishScheduled || _disposed) return;
    _publishScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _publishScheduled = false;
      if (_disposed) return;
      _published = List.of(_folds);
      controller().publish(_document?.root, _published, List.of(_keys));
    });
  }

  /// Forgets the message: a new one is shown. The controller learns its
  /// sections after the next frame (none when it does not render).
  void reset() {
    _document = null;
    _built.clear();
    _cacheKey = null;
    _cache = null;
    _folds.clear();
    _keys.clear();
    _memberKeys.clear();
    _indexes.clear();
    if (_published.isNotEmpty) _schedulePublish();
  }

  /// Stops publishing and building: the view is disposed.
  void dispose() => _disposed = true;
}

/// Gives the folds of a message the view's [HtmlQuotedTextController] and
/// the host's toggle builder, so a new controller or builder closure
/// reaches the folds without rebuilding the message.
@internal
class QuoteFoldScope extends InheritedWidget {
  /// The scope of [host]'s folds.
  const QuoteFoldScope({
    super.key,
    required this.host,
    required this.controller,
    required this.toggleBuilder,
    required super.child,
  });

  /// The view's fold host.
  final QuoteFoldHost host;

  /// The view's controller.
  final HtmlQuotedTextController controller;

  /// The host's current toggle builder.
  final HtmlQuoteToggleBuilder? toggleBuilder;

  /// The nearest scope, registering [context] as depending on it.
  static QuoteFoldScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QuoteFoldScope>();

  @override
  bool updateShouldNotify(QuoteFoldScope oldWidget) =>
      !identical(oldWidget.controller, controller) ||
      oldWidget.toggleBuilder != toggleBuilder;
}

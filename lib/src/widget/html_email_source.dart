import 'package:flutter/foundation.dart';

import '../config/html_render_config.dart';
import '../parsing/html_email_parser.dart';
import '../preparation/prepare_html_email.dart';

/// Where a message comes from, when it is not parsed in the frame that
/// shows it: a [PreparedHtmlEmail], a future of one (`HtmlEmailView
/// .future`), or a background preparation of the view's own HTML
/// (`HtmlRenderConfig.preparation`). Shared by `HtmlEmailView` and
/// `SliverHtmlEmail`. Internal to the package.
///
/// It behaves like a `FutureBuilder`: futures are compared by identity, a
/// `SynchronousFuture` is ready at once, a new source shows the
/// placeholder again (never the previous message), and results of
/// superseded sources, or arriving after [dispose], are ignored.
@internal
class HtmlEmailSourceLoader {
  /// A loader that calls [onChanged] when an asynchronous source completes
  /// (the owner then rebuilds).
  HtmlEmailSourceLoader({required this.onChanged});

  /// Called when a pending source completes (never synchronously from the
  /// `use…` methods).
  final VoidCallback onChanged;

  Object? _key;
  int _generation = 0;
  bool _disposed = false;
  HtmlPreparationCancelToken? _token;

  PreparedHtmlEmail? _prepared;
  Object? _error;
  StackTrace? _stack;
  bool _pending = false;
  bool _errorReported = true;

  /// The message, once ready.
  PreparedHtmlEmail? get prepared => _prepared;

  /// The parsed message, once ready.
  ParsedEmail? get email => _prepared?.email;

  /// Whether the source has not completed yet, or was cancelled (a
  /// cancelled source keeps the placeholder and reports nothing).
  bool get isPending => _pending || _error is HtmlPreparationCancelledException;

  /// The error the source failed with (null while pending or ready, and
  /// for a cancellation).
  Object? get error =>
      _error is HtmlPreparationCancelledException ? null : _error;

  /// [error]'s stack trace.
  StackTrace? get stackTrace => _stack;

  /// Whether a source is in use.
  bool get isActive => _key != null;

  /// Whether the source with [key] (see [prepareInBackground]) is in use
  /// and its message is ready: the owner keeps showing it when it would
  /// otherwise parse the same message itself (preparation turned off), as
  /// the message and its parse settings are the same.
  bool holdsReady(Object key) => _key == key && _prepared != null;

  /// The error to report, once per failure.
  (Object, StackTrace)? takeErrorToReport() {
    final error = this.error;
    if (_errorReported || error == null) return null;
    _errorReported = true;
    return (error, _stack ?? StackTrace.empty);
  }

  /// Shows [prepared], ready at once. Returns whether it is a new source.
  bool usePrepared(PreparedHtmlEmail prepared) {
    if (identical(_key, prepared)) return false;
    _reset();
    _key = prepared;
    _ready(prepared);
    return true;
  }

  /// Shows the message [future] completes with. Returns whether it is a
  /// new source (another future than the last, by identity).
  bool useFuture(Future<PreparedHtmlEmail> future) {
    if (identical(_key, future)) return false;
    _reset();
    _key = future;
    _listen(future);
    return true;
  }

  /// Prepares [html] in the background with [config] and [hints], unless
  /// the source with [key] (the message and the parse settings, compared
  /// by value) is already in use. Returns whether a job started.
  bool prepareInBackground(
    Object key,
    String html, {
    required HtmlRenderConfig config,
    required HtmlPreparationHints hints,
    required Duration? timeout,
  }) {
    if (_key == key) return false;
    _reset();
    _key = key;
    final token = _token = HtmlPreparationCancelToken();
    _listen(
      prepareHtmlEmail(
        html,
        config: config,
        hints: hints,
        timeout: timeout,
        cancelToken: token,
      ),
    );
    return true;
  }

  /// Stops using any source (the owner parses synchronously again).
  void clear() {
    if (_key == null) return;
    _reset();
    _key = null;
  }

  /// Cancels the running job and ignores every later result.
  void dispose() {
    _disposed = true;
    _reset();
  }

  void _ready(PreparedHtmlEmail prepared) {
    _pending = false;
    _prepared = prepared;
    prepared.adoptCascade();
  }

  void _listen(Future<PreparedHtmlEmail> future) {
    final generation = _generation;
    _pending = true;
    var synchronous = true;
    bool current() => !_disposed && generation == _generation;
    future.then(
      (prepared) {
        if (!current()) return;
        _ready(prepared);
        if (!synchronous) onChanged();
      },
      onError: (Object error, StackTrace stack) {
        if (!current()) return;
        _pending = false;
        _error = error;
        _stack = stack;
        _errorReported = false;
        if (!synchronous) onChanged();
      },
    );
    synchronous = false;
  }

  void _reset() {
    _generation++;
    _token?.cancel();
    _token = null;
    _prepared = null;
    _error = null;
    _stack = null;
    _pending = false;
    _errorReported = true;
  }
}

/// The settings a background preparation of [html] depends on: a new
/// value cancels the job and starts another.
@internal
Object backgroundPreparationKey(String html, HtmlRenderConfig config) => (
  html,
  config.sanitizer,
  config.maxHtmlCharacters,
  config.maxDataUriCharacters,
  config.maxDomNodes,
  config.maxDomDepth,
  config.maxCssCharacters,
  config.maxCssRules,
);

/// Whether a message of [html] is prepared in the background under
/// [config] (`HtmlRenderConfig.preparation`): long enough, and within the
/// length limit (over it the view rejects it at once, as without
/// preparation).
@internal
bool preparesInBackground(String html, HtmlRenderConfig config) {
  final preparation = config.preparation;
  if (preparation == null) return false;
  final length = html.length;
  return length >= preparation.minCharacters &&
      length <= config.maxHtmlCharacters + config.maxDataUriCharacters;
}

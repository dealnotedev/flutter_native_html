import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'controller/capture.dart';
import 'controller/find_document.dart';
import 'controller/find_highlight.dart';
import 'controller/find_text.dart';
import 'controller/reveal.dart';
import 'html_email_zoom.dart';
import 'html_quoted_text_controller.dart';

/// The outcome of a find in a message (see [HtmlEmailController.find]).
@immutable
class HtmlFindResult {
  /// Creates a result.
  const HtmlFindResult({
    required this.query,
    this.caseSensitive = false,
    this.wholeWord = false,
    this.matchCount = 0,
    this.currentIndex = -1,
    this.isTruncated = false,
  });

  /// No find: an empty query and no matches.
  static const none = HtmlFindResult(query: '');

  /// The text searched for.
  final String query;

  /// Whether case and accents had to match exactly.
  final bool caseSensitive;

  /// Whether a match had to be a whole word.
  final bool wholeWord;

  /// How many matches the message has (at most 10,000, see [isTruncated]).
  final int matchCount;

  /// The zero-based index of the current match (the one painted in the
  /// current-match colour and scrolled into view), or -1 when there is
  /// none.
  final int currentIndex;

  /// Whether the message has more than the 10,000 matches kept.
  final bool isTruncated;

  /// Whether anything matched.
  bool get hasMatches => matchCount > 0;

  @override
  bool operator ==(Object other) =>
      other is HtmlFindResult &&
      other.query == query &&
      other.caseSensitive == caseSensitive &&
      other.wholeWord == wholeWord &&
      other.matchCount == matchCount &&
      other.currentIndex == currentIndex &&
      other.isTruncated == isTruncated;

  @override
  int get hashCode => Object.hash(
    query,
    caseSensitive,
    wholeWord,
    matchCount,
    currentIndex,
    isTruncated,
  );

  @override
  String toString() =>
      'HtmlFindResult("$query"'
      '${caseSensitive ? ', case-sensitive' : ''}'
      '${wholeWord ? ', whole word' : ''}'
      ', ${currentIndex + 1}/$matchCount'
      '${isTruncated ? '+' : ''})';
}

/// The colours of find matches (see [HtmlEmailController.highlightStyle]).
@immutable
class HtmlFindHighlightStyle {
  /// Creates a style. The defaults are Chrome's: yellow for every match
  /// and orange for the current one.
  const HtmlFindHighlightStyle({
    this.matchColor = const Color(0xFFFFFF00),
    this.currentMatchColor = const Color(0xFFFF9632),
  });

  /// The colour behind every match but the current one.
  final Color matchColor;

  /// The colour behind the current match.
  final Color currentMatchColor;

  @override
  bool operator ==(Object other) =>
      other is HtmlFindHighlightStyle &&
      other.matchColor == matchColor &&
      other.currentMatchColor == currentMatchColor;

  @override
  int get hashCode => Object.hash(matchColor, currentMatchColor);

  @override
  String toString() =>
      'HtmlFindHighlightStyle(match: $matchColor, current: '
      '$currentMatchColor)';
}

/// What an [HtmlEmailController] needs from the view it drives. Internal:
/// implemented by the state of `HtmlEmailView` (a sliver view can implement
/// it too).
@internal
abstract interface class HtmlEmailControllerClient {
  /// The render object the message is laid out in, in whose coordinates
  /// find highlights are painted; null while nothing is laid out.
  RenderBox? get findRoot;

  /// Searchable parts of the current message, in document order.
  List<HtmlFindSegment> get findSegments;

  /// Reveals a segment then returns its laid-out box, if available.
  Future<RenderBox?> layOutSegment(
    int index, {
    required double alignment,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  });

  /// Changes whenever the message is built again (a new widget tree for
  /// the same or another message).
  int get messageEpoch;

  /// Whether the current build of the message has been laid out and
  /// nothing in it waits for the next frame to become scrollable.
  bool get isMessageLaidOut;

  /// Whether an initial find may move the viewport to this message.
  bool get revealInitialFind;

  /// Calls [callback] after the frame in which the current build of the
  /// message is laid out (after this frame when it already is).
  void whenMessageLaidOut(VoidCallback callback);

  /// The zoom controller in effect.
  HtmlZoomController get zoomController;

  /// Reveals [rect] (in [target]'s coordinates) as [mode] says.
  Future<void> reveal(
    RenderObject target,
    Rect rect, {
    required HtmlRevealMode mode,
    Duration duration,
    Curve curve,
  });

  /// The top edge of the vertical scrollable around the view, in
  /// [findRoot]'s coordinates; null without one.
  double? visibleTopInFindRoot();

  /// See [HtmlEmailController.scrollToFragment].
  Future<bool> scrollToFragment(
    String fragment, {
    Duration duration,
    Curve curve,
  });

  /// See [HtmlEmailController.scrollToTop].
  Future<void> scrollToTop({Duration duration, Curve curve});

  /// See [HtmlEmailController.selectAll].
  bool selectAll();

  /// See [HtmlEmailController.clearSelection].
  void clearSelection();

  /// See [HtmlEmailController.selectedText].
  String? get selectedText;

  /// See [HtmlEmailController.plainText].
  String get plainText;

  /// See [HtmlEmailController.loadRemoteImages].
  bool loadRemoteImages({required bool includeTrackers});

  /// See [HtmlEmailController.remoteImagesLoaded].
  bool get remoteImagesLoaded;

  /// See [HtmlEmailController.retryFailedImages].
  int retryFailedImages();

  /// See [HtmlEmailController.captureImageTiles].
  Future<bool> captureImageTiles(
    HtmlCaptureSession capture, {
    required bool reportErrors,
  });
}

/// Drives `HtmlEmailView`, `SliverHtmlEmail` or `HtmlEmailScrollView` from outside: find in the message with
/// highlights, navigation to fragments, select all and copy, the content
/// size, showing the message's remote images without rebuilding it,
/// retrying failed images and capturing the message as images.
///
/// Pass it to the message widget's `controller` parameter. One controller drives
/// one mounted message at a time; attaching it to a second while the first
/// is mounted is a programming error (a `FlutterError` reported in debug
/// builds); the controller then moves to the newest view. Disposing the
/// view detaches it. While detached, every call does nothing and returns a
/// documented value ([HtmlFindResult.none], `false`, `0`, null, `''` or an
/// empty list).
///
/// The state that belongs to a message (the active find, the consent to
/// load remote images, the fragment targets) is reset when the view shows
/// another message; a rebuild of the same message (another configuration,
/// theme, width or `@media` result) keeps it and runs an active find
/// again. Listeners are notified after the frame in which something
/// changed, never during build, layout or paint, so they may call
/// `setState`. Attaching a controller never rebuilds the message.
///
/// A find bar:
///
/// ```dart
/// final controller = HtmlEmailController();
///
/// TextField(
///   onChanged: (text) => controller.find(text),
/// );
/// ListenableBuilder(
///   listenable: controller,
///   builder: (context, _) {
///     final result = controller.findResult;
///     return Row(children: [
///       Text(result.hasMatches
///           ? '${result.currentIndex + 1} of ${result.matchCount}'
///           : 'No matches'),
///       IconButton(
///         icon: const Icon(Icons.keyboard_arrow_up),
///         onPressed: () => controller.findPrevious(
///           duration: const Duration(milliseconds: 200),
///         ),
///       ),
///       IconButton(
///         icon: const Icon(Icons.keyboard_arrow_down),
///         onPressed: () => controller.findNext(
///           duration: const Duration(milliseconds: 200),
///         ),
///       ),
///       IconButton(
///         icon: const Icon(Icons.close),
///         onPressed: controller.clearFind,
///       ),
///     ]);
///   },
/// );
/// ```
///
/// A "Show images" banner, built from the view's image report:
///
/// ```dart
/// HtmlRenderConfig(
///   onImageReport: (report) => setState(() => _report = report),
/// );
///
/// if (_report?.hasBlockedRemoteContent == true &&
///     !controller.remoteImagesLoaded)
///   MaterialBanner(
///     content: const Text('Remote images are hidden.'),
///     actions: [
///       TextButton(
///         onPressed: () => setState(controller.loadRemoteImages),
///         child: const Text('Show images'),
///       ),
///     ],
///   );
/// ```
class HtmlEmailController extends ChangeNotifier {
  /// Creates a controller. Without [zoom] or [quotedText], the controller
  /// creates (and disposes) one of its own; one passed in is the host's to
  /// dispose.
  HtmlEmailController({
    HtmlZoomController? zoom,
    HtmlQuotedTextController? quotedText,
    HtmlFindHighlightStyle highlightStyle = const HtmlFindHighlightStyle(),
  }) : _zoom = zoom ?? HtmlZoomController(),
       _ownsZoom = zoom == null,
       _quotedText = quotedText ?? HtmlQuotedTextController(),
       _ownsQuotedText = quotedText == null,
       _highlights = HtmlFindHighlights(highlightStyle);

  final HtmlZoomController _zoom;
  final bool _ownsZoom;
  final HtmlQuotedTextController _quotedText;
  final bool _ownsQuotedText;
  final HtmlFindHighlights _highlights;
  HtmlEmailControllerClient? _client;

  /// The view taken out of the tree that last held this controller, until
  /// it comes back, another view attaches or it is disposed.
  HtmlEmailControllerClient? _suspended;
  bool _disposed = false;

  /// Whether a mounted message widget is driven by this controller.
  bool get isAttached => _client != null;

  /// Whether the attached message is ready for layout-dependent operations
  /// such as find and fragment navigation. A sliver may still have unbuilt
  /// offscreen chunks.
  bool get isLaidOut => _client?.isMessageLaidOut ?? false;

  Completer<bool>? _layoutWaiter;

  /// Waits for the current message or its fallback to lay out. Completes
  /// with false when detached, disposed, or the message changes while waiting.
  Future<bool> waitForLayout() {
    final client = _client;
    if (client == null || _disposed) return Future.value(false);
    if (_canRunNow(client)) return Future.value(true);
    if (_layoutWaiter case final pending?) return pending.future;
    final waiter = _layoutWaiter = Completer<bool>();
    client.whenMessageLaidOut(() {
      if (identical(_layoutWaiter, waiter)) _completeLayoutWait(true);
    });
    return waiter.future;
  }

  void _completeLayoutWait(bool value) {
    final waiter = _layoutWaiter;
    _layoutWaiter = null;
    waiter?.complete(value);
  }

  /// The pinch-zoom state of the view, when its configuration enables
  /// zoom (`HtmlRenderConfig.zoom`). An `HtmlEmailView.zoomController`
  /// takes precedence. Like a host zoom controller, it is not reset for a
  /// new message.
  HtmlZoomController get zoom => _zoom;

  /// Which folded sections (quoted history, forwarded messages,
  /// signatures) of the view are shown, when its configuration folds them
  /// (`HtmlRenderConfig.quotedText`). An
  /// `HtmlEmailView.quotedTextController` takes precedence. Like a host
  /// quoted-text controller, it keeps its state for the document shown and
  /// drops it for another one.
  ///
  /// [find] sees only the sections shown: to reach text in a folded one,
  /// [HtmlQuotedTextController.expand] it and wait for the next frame (the
  /// first expansion builds the message again). [scrollToFragment] expands
  /// the quote that holds its target by itself.
  HtmlQuotedTextController get quotedText => _quotedText;

  // --- Find ---

  /// The colours of find matches. Changing them only repaints the
  /// highlights.
  HtmlFindHighlightStyle get highlightStyle => _highlights.style;
  set highlightStyle(HtmlFindHighlightStyle value) {
    if (value == _highlights.style) return;
    _highlights.style = value;
  }

  HtmlFindResult _findResult = HtmlFindResult.none;

  /// The current find; [HtmlFindResult.none] while there is none.
  HtmlFindResult get findResult => _findResult;

  final _findDocument = HtmlFindDocumentIndex();
  int? _indexEpoch;
  int _findRevision = 0;
  List<FindMatch> _matches = const [];

  /// The pending find request and the callers waiting for it.
  ({String query, bool caseSensitive, bool wholeWord})? _pending;
  Completer<HtmlFindResult>? _pendingCompleter;
  bool _rerunScheduled = false;

  /// Finds [query] in the message, as a browser's find in page does, and
  /// highlights the matches.
  ///
  /// The text searched is what the message shows and what a select-all
  /// copy gives: list markers, hidden text (`display: none`,
  /// `visibility: hidden`, zero opacity, a hidden preheader), content not
  /// built (a closed `<details>`, a collapsed quote) and the alt text of
  /// blocked images are not. A match never crosses a block, a table cell or
  /// an inline box such as an image or an inline-block (whose own text is
  /// searched on its own, in its place), but does cross inline elements
  /// (`wo<b>rd</b>` matches `word`). A run of white space in [query]
  /// matches any run of white space in the text (line breaks and no-break
  /// spaces included); soft hyphens, zero-width spaces and joiners are
  /// ignored on both sides. Without [caseSensitive] (the default), case and
  /// the diacritics of Latin letters are ignored, character for character
  /// (`é` matches `e`, `ё` matches `е`, `ß` does not match `ss`). With
  /// [wholeWord], the characters around a match must not be letters,
  /// digits, combining marks or `_`.
  ///
  /// Matches are in document order and do not overlap; at most 10,000 are
  /// kept ([HtmlFindResult.isTruncated]). The current match is, when a find
  /// was active, the first one at or after the previous current match (so
  /// typing more letters keeps the place), otherwise the first one at or
  /// below the top of the visible part of the view; it is scrolled into
  /// view (see [findNext]). An empty [query] clears the find.
  ///
  /// Before the message is laid out (its first frame, a rebuild in
  /// progress) the future completes after the next layout; a newer call
  /// supersedes an older one, whose future completes with the newest
  /// result. A rebuild of the message runs the find again after its frame,
  /// keeping the current index when it is still valid.
  ///
  /// Detached, it returns [HtmlFindResult.none].
  Future<HtmlFindResult> find(
    String query, {
    bool caseSensitive = false,
    bool wholeWord = false,
  }) {
    final client = _client;
    if (client == null || _disposed) return Future.value(HtmlFindResult.none);
    if (query.isEmpty) {
      clearFind();
      return Future.value(HtmlFindResult.none);
    }
    _findRevision++;
    _pending = (
      query: query,
      caseSensitive: caseSensitive,
      wholeWord: wholeWord,
    );
    if (_canRunNow(client)) {
      final result = _runPending();
      return Future.value(result);
    }
    final completer = _pendingCompleter ??= Completer<HtmlFindResult>();
    client.whenMessageLaidOut(() {
      if (_pending != null) _runPending();
    });
    return completer.future;
  }

  bool _canRunNow(HtmlEmailControllerClient client) {
    final phase = SchedulerBinding.instance.schedulerPhase;
    return client.isMessageLaidOut &&
        (phase == SchedulerPhase.idle ||
            phase == SchedulerPhase.postFrameCallbacks);
  }

  HtmlFindResult _runPending() {
    final request = _pending!;
    _pending = null;
    final result = _runFind(
      request.query,
      caseSensitive: request.caseSensitive,
      wholeWord: request.wholeWord,
      reveal: true,
    );
    final completer = _pendingCompleter;
    _pendingCompleter = null;
    completer?.complete(result);
    return result;
  }

  void _setIndexEpoch(int? epoch) {
    if (epoch == _indexEpoch) return;
    _indexEpoch = epoch;
    _findDocument.clear();
  }

  HtmlFindResult _runFind(
    String query, {
    required bool caseSensitive,
    required bool wholeWord,
    required bool reveal,
    int? keepIndex,
  }) {
    final client = _client;
    _setIndexEpoch(client?.messageEpoch);
    final segments = client?.findSegments ?? const <HtmlFindSegment>[];
    final search = _findDocument.search(
      segments,
      query,
      caseSensitive: caseSensitive,
      wholeWord: wholeWord,
    );
    final matches = search.matches;
    final previous = _highlights.currentMatch;
    var current = -1;
    if (matches.isNotEmpty) {
      if (keepIndex != null) {
        current = keepIndex < 0
            ? 0
            : keepIndex < matches.length
            ? keepIndex
            : matches.length - 1;
      } else if (previous != null && _findResult.query.isNotEmpty) {
        current = matches.indexWhere((match) => match.isAtOrAfter(previous));
        if (current < 0) current = 0;
      } else {
        current = _firstVisible(matches, segments);
      }
    }
    _matches = matches;
    _highlights.update(matches, current);
    final result = HtmlFindResult(
      query: query,
      caseSensitive: caseSensitive,
      wholeWord: wholeWord,
      matchCount: matches.length,
      currentIndex: current,
      isTruncated: search.truncated,
    );
    if (result != _findResult) {
      _findResult = result;
      _notify();
    }
    if (reveal && current >= 0 && client?.revealInitialFind == true) {
      _revealCurrent(Duration.zero, Curves.linear);
    }
    return result;
  }

  /// The first match whose top is at or below the top of the visible part
  /// of the view (the first match without a scrollable).
  int _firstVisible(List<FindMatch> matches, List<HtmlFindSegment> segments) {
    final top = _client?.visibleTopInFindRoot();
    if (top == null) return 0;
    final byIndex = {for (final segment in segments) segment.index: segment};
    RenderParagraph? paragraph;
    Matrix4? transform;
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final segment = byIndex[match.segment];
      final offset = segment?.estimatedTop ?? 0;
      final root = segment?.root;
      if (match.parts.isEmpty || root == null) {
        if (offset >= top - 0.5) return i;
        continue;
      }
      if (!identical(match.paragraph, paragraph)) {
        paragraph = match.paragraph;
        transform = paragraph.attached ? paragraph.getTransformTo(root) : null;
        if (transform != null) {
          final bounds = MatrixUtils.transformRect(
            transform,
            Offset.zero & paragraph.size,
          );
          if (bounds.bottom + offset < top) {
            // Skip the paragraph's matches at once.
            while (i + 1 < matches.length &&
                matches[i + 1].parts.isNotEmpty &&
                identical(matches[i + 1].paragraph, paragraph)) {
              i++;
            }
            continue;
          }
        }
      }
      if (transform == null) continue;
      final rect = _matchRect(match);
      if (rect == null) continue;
      if (MatrixUtils.transformRect(transform, rect).top + offset >=
          top - 0.5) {
        return i;
      }
    }
    return 0;
  }

  /// The bounds of [match] in the coordinates of its first paragraph.
  static Rect? _matchRect(FindMatch match) {
    final paragraph = match.paragraph;
    if (!paragraph.attached || !paragraph.hasSize) return null;
    Rect? rect;
    for (final part in match.parts) {
      final inner = part.paragraph;
      if (!inner.attached || !inner.hasSize) continue;
      final transform = identical(inner, paragraph)
          ? null
          : inner.getTransformTo(paragraph);
      for (final box in inner.getBoxesForSelection(
        TextSelection(baseOffset: part.start, extentOffset: part.end),
      )) {
        var r = box.toRect();
        if (transform != null) r = MatrixUtils.transformRect(transform, r);
        rect = rect?.expandToInclude(r) ?? r;
      }
    }
    return rect;
  }

  Future<void> _revealCurrent(Duration duration, Curve curve) async {
    final client = _client;
    var match = _highlights.currentMatch;
    if (client == null || match == null) return;
    if (match.parts.isEmpty) {
      final find = _findResult;
      final revision = _findRevision;
      final box = await client.layOutSegment(
        match.segment,
        alignment: 0.5,
        duration: duration,
        curve: curve,
      );
      if (box == null ||
          _disposed ||
          !identical(_client, client) ||
          revision != _findRevision) {
        return;
      }
      _runFind(
        find.query,
        caseSensitive: find.caseSensitive,
        wholeWord: find.wholeWord,
        reveal: false,
      );
      match = _highlights.currentMatch;
      if (match == null || match.parts.isEmpty) return;
      duration = Duration.zero;
    }
    final paragraph = match.paragraph;
    final boxes = paragraph.attached && paragraph.hasSize
        ? paragraph.getBoxesForSelection(
            TextSelection(baseOffset: match.start, extentOffset: match.end),
          )
        : const <TextBox>[];
    if (boxes.isEmpty) return;
    // The first line fragment of the match: a match that wraps is
    // revealed at its start, as Chrome does.
    return client.reveal(
      paragraph,
      boxes.first.toRect(),
      mode: HtmlRevealMode.centerIfNeeded,
      duration: duration,
      curve: curve,
    );
  }

  /// Makes the next match current (after the last, the first), scrolls it
  /// into view and notifies listeners.
  ///
  /// The match is revealed like Chrome's find: nothing moves when it is
  /// fully visible; otherwise each enclosing scrollable that does not show
  /// it whole scrolls it to its centre, clamped to its extent, over
  /// [duration] with [curve] ([Duration.zero] jumps). This covers the
  /// host's vertical scroll views (nested ones too), the scroller of
  /// `HtmlOverflowStrategy.horizontalScroll`, the block scrollers of
  /// `HtmlOverflowStrategy.scrollableBlocks` and the pinch-zoom pan
  /// ([zoom]'s `offsetX` follows). A host's horizontal scrollable around
  /// the view (a `PageView` of messages) never moves; under
  /// `HtmlOverflowStrategy.clip` and `fitToWidth`, content the view clips
  /// sideways is revealed only vertically.
  ///
  /// Without matches it returns [findResult] unchanged.
  Future<HtmlFindResult> findNext({
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) => _step(1, duration, curve);

  /// Makes the previous match current (before the first, the last), like
  /// [findNext].
  Future<HtmlFindResult> findPrevious({
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) => _step(-1, duration, curve);

  Future<HtmlFindResult> _step(int delta, Duration duration, Curve curve) {
    if (_client == null || _disposed) return Future.value(HtmlFindResult.none);
    final result = _findResult;
    if (!result.hasMatches || _matches.isEmpty) return Future.value(result);
    _findRevision++;
    final count = _matches.length;
    final current =
        ((result.currentIndex < 0 ? 0 : result.currentIndex) + delta + count) %
        count;
    _highlights.update(_matches, current);
    _findResult = HtmlFindResult(
      query: result.query,
      caseSensitive: result.caseSensitive,
      wholeWord: result.wholeWord,
      matchCount: result.matchCount,
      currentIndex: current,
      isTruncated: result.isTruncated,
    );
    _notify();
    final updated = _findResult;
    return _revealCurrent(duration, curve).then((_) => updated);
  }

  /// Removes the find and its highlights; notifies listeners when a find
  /// was active.
  void clearFind() {
    _findRevision++;
    _pending = null;
    final completer = _pendingCompleter;
    _pendingCompleter = null;
    completer?.complete(HtmlFindResult.none);
    _matches = const [];
    _highlights.update(const [], -1);
    if (_findResult == HtmlFindResult.none) return;
    _findResult = HtmlFindResult.none;
    _notify();
  }

  /// The global rects of the find highlights, every match's and the
  /// current match's (a match that wraps has one rect per line fragment).
  @visibleForTesting
  ({List<Rect> matches, List<Rect> current}) get debugHighlightRects =>
      _highlights.debugGlobalRects();

  // --- Fragments ---

  /// Scrolls the message to [fragment], as following a link to
  /// `#fragment` does; completes with whether the message has such a
  /// target.
  ///
  /// A leading `#` is dropped. An empty fragment is the top of the
  /// message. Otherwise the target is the first element the message
  /// renders (not `display: none`, not inside a closed `<details>`;
  /// `visibility: hidden` counts) whose `id` equals the
  /// fragment (case-sensitively), else the first rendered `<a name>` equal
  /// to it; then the same with the fragment percent-decoded (UTF-8); then
  /// `top` in any ASCII case is the top of the message (HTML's "indicated
  /// part of the document").
  ///
  /// The target's top goes to the top of the vertical scroll view around
  /// the view (clamped to its extent), as Chrome scrolls to a fragment,
  /// and its start edge is revealed in the view's own horizontal scrollers
  /// and the zoom pan (never in a host's horizontal scrollable). A block
  /// target uses its border box's top; an inline target the top of its
  /// paragraph (not its line); a target without a box of its own (an empty
  /// `<a name>`, a table row or cell, a `display: contents` element) the
  /// first content built after it starts. A target inside a collapsed
  /// quote (`HtmlRenderConfig.quotedText`) expands that quote (and the
  /// quotes around it) first and is revealed once it is laid out, a frame
  /// or two later. Before the first layout the future completes after the
  /// frame. Navigation only scrolls (and expands quotes): it never calls
  /// the host or opens a URL. Detached, it returns false.
  Future<bool> scrollToFragment(
    String fragment, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final client = _client;
    if (client == null || _disposed) return Future.value(false);
    return client.scrollToFragment(fragment, duration: duration, curve: curve);
  }

  /// Scrolls to the top of the message: the view's top at the top of the
  /// vertical scroll view around it, the zoom pan and the view's own
  /// horizontal scroller at their start.
  Future<void> scrollToTop({
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final client = _client;
    if (client == null || _disposed) return Future.value();
    return client.scrollToTop(duration: duration, curve: curve);
  }

  // --- Selection ---

  /// Selects all the message's text, without a toolbar or handles. Returns
  /// false when text selection is disabled, the view has no `Overlay`
  /// above it or the controller is detached. A bare `SliverHtmlEmail`
  /// relies on the surrounding selection area. `HtmlEmailScrollView`
  /// selects its header, built chunks and footer.
  bool selectAll() => _client?.selectAll() ?? false;

  /// Clears the selection.
  void clearSelection() => _client?.clearSelection();

  /// The selected text, structured like a copy (a blank line between
  /// paragraphs, a tab between table cells, hidden text left out); null
  /// when nothing is selected (or detached). A sliver returns the
  /// selected portion of its message's built chunks.
  String? get selectedText => _client?.selectedText;

  /// Copies [selectedText] to the clipboard as plain text and keeps the
  /// selection, as Ctrl+C does. Completes with false when nothing is
  /// selected.
  Future<bool> copySelection() async {
    final text = selectedText;
    if (text == null) return false;
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }

  /// The message's plain text (`extractHtmlPlainText` of the message
  /// shown, the same as `HtmlEmailAnalysis.plainText`), also with
  /// selection disabled; computed once per message. A plain-text view
  /// (`HtmlEmailView.plainText`) gives its text as passed. A message that could
  /// not be rendered gives the plain text its fallback shows. Detached, it
  /// is `''`.
  String get plainText => _client?.plainText ?? '';

  /// Copies the full message as [plainText], including any parts of a sliver
  /// that are outside the viewport. Completes with false when detached or
  /// when the message has no text. Keeps the scroll position and selection.
  Future<bool> copyDocumentText() async {
    final text = plainText;
    if (text.isEmpty) return false;
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }

  // --- Content size ---

  final _contentSize = ValueNotifier<Size>(Size.zero);

  /// The size the view lays the message out at (see
  /// `HtmlRenderConfig.onContentSizeChanged`): [Size.zero] until the first
  /// layout, then updated after every frame in which it changed. Pinch
  /// zoom does not change it. Lazy slivers hold the last exact size while
  /// a new plan still has unmeasured chunks.
  ValueListenable<Size> get contentSize => _contentSize;

  // --- Images ---

  /// Shows the message's remote images without rebuilding it: the view's
  /// resolver becomes the one `HtmlImageResolver.allowingRemoteImages`
  /// returns, for this message only (never persisted).
  ///
  /// Every blocked remote `<img>` is replaced in place by the image a new
  /// build with that resolver would show (its placeholder, compact or
  /// declared box, or the host's `blockedImageInfoBuilder` output goes),
  /// and blocked CSS backgrounds and list-marker images are painted in
  /// place; zoom, scroll offsets, the selection and an active find are
  /// kept. A message whose colours the view adapted to a dark theme is
  /// rebuilt once instead (its surface colours depend on which backgrounds
  /// paint), and so is one shown with
  /// `HtmlBlockedImagePlaceholder.hidden`, whose blocked images have no
  /// box to replace; the rebuild keeps zoom, scroll and the find but
  /// clears the selection. Gmail emoji images keep showing as emoji text
  /// until the message is next rebuilt.
  ///
  /// Tracking pixels and spacers stay blocked unless [includeTrackers], also
  /// through later rebuilds of this message; with it they are fetched but
  /// never displayed. The consent covers every rebuild of the message (a
  /// theme or width change keeps the images) and is withdrawn when the
  /// view shows another message.
  ///
  /// Returns false and changes nothing when detached, when already loaded
  /// or when the resolver has no consenting variant; otherwise it returns
  /// true, notifies listeners and takes effect in the next frame.
  bool loadRemoteImages({bool includeTrackers = false}) =>
      _client?.loadRemoteImages(includeTrackers: includeTrackers) ?? false;

  /// Whether [loadRemoteImages] took effect for the message shown (hide a
  /// "Show images" banner with it: the image report's counts describe the
  /// message as built).
  bool get remoteImagesLoaded => _client?.remoteImagesLoaded ?? false;

  /// Requests every image of the message whose last load failed again, at
  /// once (an `<img>` showing its alt text or `imageErrorBuilder` output,
  /// a failed CSS background image), without rebuilding the message.
  /// Images that are loading or loaded are not touched. Returns how many
  /// images were retried (0 when detached). A second failure shows the
  /// error again and is reported through `HtmlRenderConfig.onImageError`.
  int retryFailedImages() => _client?.retryFailedImages() ?? 0;

  /// Captures the message as images: its painting at zoom scale 1, without
  /// the find highlights, in tiles from top to bottom, each at most
  /// [maxTileHeight] physical pixels tall (keep it under the GPU's
  /// texture limit) at [pixelRatio] physical pixels per logical pixel.
  ///
  /// Waits for the frame when the message has not been painted yet.
  /// Returns an empty list when detached or when nothing is laid out. The
  /// caller disposes the images. Slivers capture offscreen, building each
  /// chunk that paints in the capture. This can request image providers
  /// from custom resolvers as those chunks are built. For a PDF or printing,
  /// use [captureImageTiles] to process and release each image in turn.
  Future<List<ui.Image>> captureImages({
    double pixelRatio = 2,
    double maxTileHeight = 4096,
  }) async {
    if (!_validCaptureSize(pixelRatio, maxTileHeight)) return const [];
    final images = <ui.Image>[];
    var completed = false;
    try {
      completed = await _captureTiles(
        HtmlCaptureSession(
          pixelRatio: pixelRatio,
          maxTileHeight: maxTileHeight,
          onTile: (image) => images.add(image.clone()),
        ),
        reportErrors: true,
      );
      return completed ? images : const [];
    } finally {
      if (!completed) {
        for (final image in images) {
          image.dispose();
        }
      }
    }
  }

  /// Captures the message at zoom scale 1 and delivers tiles top to bottom.
  /// The exported image omits find highlights.
  ///
  /// The controller awaits [onTile] before capturing the next image and
  /// disposes the tile when the callback finishes. Call `image.clone()` to
  /// retain an image beyond the callback, then dispose that clone yourself.
  ///
  /// The sum of the tiles' physical pixel areas can reach [maxPixels]. The
  /// next tile that would exceed it throws [HtmlCapturePixelLimitException]
  /// before it is allocated. Callback errors propagate to the caller.
  ///
  /// Returns true when every tile was delivered. Returns false if no message
  /// could be captured, [cancellationToken] was cancelled, or the controller
  /// detached or changed messages. A false result can follow earlier tiles.
  ///
  /// Set [maxTileHeight] in physical pixels and [pixelRatio] in physical
  /// pixels per logical pixel. Both must be finite and positive, and
  /// [maxTileHeight] must accommodate one logical pixel at [pixelRatio].
  Future<bool> captureImageTiles(
    FutureOr<void> Function(ui.Image image) onTile, {
    double pixelRatio = 2,
    double maxTileHeight = 4096,
    int maxPixels = 32 * 1024 * 1024,
    HtmlCaptureCancellationToken? cancellationToken,
  }) async {
    if (!pixelRatio.isFinite || pixelRatio <= 0) {
      throw ArgumentError.value(
        pixelRatio,
        'pixelRatio',
        'must be finite and positive',
      );
    }
    if (!_validCaptureSize(pixelRatio, maxTileHeight) ||
        maxTileHeight.floorToDouble() < pixelRatio) {
      throw ArgumentError.value(
        maxTileHeight,
        'maxTileHeight',
        'must be finite and accommodate at least one logical pixel',
      );
    }
    if (maxPixels <= 0) {
      throw ArgumentError.value(maxPixels, 'maxPixels', 'must be positive');
    }
    return _captureTiles(
      HtmlCaptureSession(
        pixelRatio: pixelRatio,
        maxTileHeight: maxTileHeight.floorToDouble(),
        onTile: onTile,
        maxPixels: maxPixels,
        cancellationToken: cancellationToken,
      ),
    );
  }

  static bool _validCaptureSize(double pixelRatio, double maxTileHeight) =>
      pixelRatio.isFinite &&
      pixelRatio > 0 &&
      maxTileHeight.isFinite &&
      maxTileHeight > 0 &&
      (maxTileHeight / pixelRatio).isFinite;

  final _captures = <HtmlCaptureSession>{};

  Future<bool> _captureTiles(
    HtmlCaptureSession capture, {
    bool reportErrors = false,
  }) async {
    final client = _client;
    try {
      if (client == null || _disposed || !capture.isActive) return false;
      _captures.add(capture);
      final completed = await client.captureImageTiles(
        capture,
        reportErrors: reportErrors,
      );
      return completed && capture.isActive;
    } finally {
      _captures.remove(capture);
      capture.close();
    }
  }

  void _cancelCaptures() {
    for (final capture in _captures) {
      capture.cancel();
    }
  }

  // --- Attachment (internal) ---

  /// The highlights the view paints for this controller. Internal.
  @internal
  HtmlFindHighlights get highlights => _highlights;

  /// Starts driving the view [client]. Internal.
  @internal
  void attach(HtmlEmailControllerClient client) {
    if (identical(_client, client)) return;
    assert(() {
      if (_client != null) {
        // Reported rather than thrown, so the views stay intact; the
        // controller then moves to the newest view, as in release builds.
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: FlutterError.fromParts([
              ErrorSummary(
                'An HtmlEmailController was attached to two HtmlEmailViews, SliverHtmlEmails or HtmlEmailScrollViews.',
              ),
              ErrorDescription(
                'A controller drives one mounted view at a time. Give each '
                'view its own HtmlEmailController, or dispose the first '
                'view before passing the controller to another one.',
              ),
            ]),
            library: 'flutter_native_html',
          ),
        );
      }
      return true;
    }());
    final resumed = _client == null && identical(_suspended, client);
    if (_client != null) {
      _resetMessageState(notify: false);
    } else if (_suspended != null && !resumed) {
      // Another view takes the controller from a view taken out of the
      // tree: the find belonged to the other view's message.
      _resetMessageState(notify: true);
    }
    _suspended = null;
    _client = client;
    _findDocument.clear();
    // The same view, moved (a GlobalKey): its message is unchanged, so an
    // active find runs again on the moved text after the frame.
    if (resumed) handleRebuilt();
  }

  /// The view [client] was taken out of the tree (deactivated). The
  /// controller lets it go at once, so another view can take it in the
  /// same frame, but keeps the find: when the same view comes back
  /// ([attach] after a move with a GlobalKey), it shows the same message.
  /// Internal.
  @internal
  void suspend(HtmlEmailControllerClient client) {
    if (!identical(_client, client)) return;
    _completeLayoutWait(false);
    _cancelCaptures();
    _client = null;
    _suspended = client;
    _findDocument.clear();
  }

  /// The view [client] no longer uses this controller. Internal.
  @internal
  void detach(HtmlEmailControllerClient client) {
    if (identical(_suspended, client)) {
      _suspended = null;
      _resetMessageState(notify: true);
      return;
    }
    if (!identical(_client, client)) return;
    _client = null;
    _resetMessageState(notify: true);
  }

  /// The view shows another message: the find is cleared, and listeners
  /// are told once after the frame (the consent to load remote images and
  /// the fragment targets belong to the message too). Internal.
  @internal
  void handleNewMessage() {
    _resetMessageState(notify: false);
    _notifyAfterFrame();
  }

  void _resetMessageState({required bool notify}) {
    _completeLayoutWait(false);
    _cancelCaptures();
    _findDocument.clear();
    _indexEpoch = null;
    _findRevision++;
    _pending = null;
    final completer = _pendingCompleter;
    _pendingCompleter = null;
    completer?.complete(HtmlFindResult.none);
    _matches = const [];
    _highlights.update(const [], -1);
    final changed = _findResult != HtmlFindResult.none;
    _findResult = HtmlFindResult.none;
    if (notify && changed) _notifyAfterFrame();
  }

  /// The view built the message again (during layout): an active find
  /// runs again after the frame. Internal.
  @internal
  void handleRebuilt() {
    _findDocument.clear();
    _scheduleFindRerun(keepIndex: true);
  }

  /// A subset of the message's parts changed, for example after an
  /// estimated chunk was laid out or a fold changed.
  @internal
  void handleSegmentsChanged(Iterable<int> indexes) {
    _findDocument.invalidate(indexes);
    _scheduleFindRerun(keepIndex: false);
  }

  bool _keepIndexOnRerun = false;

  void _scheduleFindRerun({required bool keepIndex}) {
    if (_findResult == HtmlFindResult.none) return;
    _keepIndexOnRerun |= keepIndex;
    if (_rerunScheduled) return;
    _rerunScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _rerunScheduled = false;
      final keepIndex = _keepIndexOnRerun;
      _keepIndexOnRerun = false;
      final result = _findResult;
      if (_disposed || _client == null || result.query.isEmpty) return;
      _runFind(
        result.query,
        caseSensitive: result.caseSensitive,
        wholeWord: result.wholeWord,
        reveal: false,
        keepIndex: keepIndex ? result.currentIndex : null,
      );
    });
  }

  /// The view laid the message out at [size] (reported after the frame).
  /// Internal.
  @internal
  void handleContentSize(Size size) {
    if (_disposed) return;
    _contentSize.value = size;
  }

  /// The view's consent state changed. Internal.
  @internal
  void handleImagesChanged() => _notify();

  bool _notifyScheduled = false;

  /// Notifies now when that is safe, otherwise after the frame (at most
  /// once per frame).
  void _notify() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      if (!_disposed) notifyListeners();
      return;
    }
    _notifyAfterFrame();
  }

  void _notifyAfterFrame() {
    if (_notifyScheduled || _disposed) return;
    _notifyScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (!_disposed) notifyListeners();
      })
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _disposed = true;
    _completeLayoutWait(false);
    _cancelCaptures();
    _client = null;
    _suspended = null;
    final completer = _pendingCompleter;
    _pendingCompleter = null;
    completer?.complete(HtmlFindResult.none);
    _highlights.dispose();
    _contentSize.dispose();
    if (_ownsZoom) _zoom.dispose();
    if (_ownsQuotedText) _quotedText.dispose();
    super.dispose();
  }
}

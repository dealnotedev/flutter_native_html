import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoAdaptiveTextSelectionToolbar,
        CupertinoLocalizations,
        cupertinoTextSelectionHandleControls;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart'
    show
        AdaptiveTextSelectionToolbar,
        MaterialLocalizations,
        SelectionArea,
        SelectionAreaState;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../accessibility/link_focus.dart';
import '../accessibility/tap_target_bands.dart';
import '../analysis/html_document_insets.dart';
import '../analysis/html_render_report.dart';
import '../analysis/html_plain_text.dart' show extractHtmlPlainText;
import '../analysis/media_breakpoints.dart';
import '../config/html_email_localizations.dart';
import '../config/html_image_info.dart' show HtmlBlockedImagePlaceholder;
import '../config/html_image_resolver.dart';
import '../config/html_image_loading.dart';
import '../config/html_memory_budget.dart';
import '../config/html_remote_image_policy.dart';
import '../config/html_render_config.dart';
import '../css/email_color_transform.dart';
import '../css/html_style.dart' show CssDisplay;
import '../css/style_resolver.dart';
import '../images/image_visibility.dart';
import '../parsing/html_email_parser.dart';
import '../plain_text/html_plain_text.dart';
import '../preparation/prepare_html_email.dart';
import '../preparation/prewarmed_cascade.dart';
import '../rendering/builder/fragment_registry.dart';
import '../rendering/builder/root_chunks.dart';
import '../rendering/builder/render_diagnostics.dart';
import '../rendering/layout/layout_nesting.dart' show layoutNestingExceeded;
import '../rendering/fragment_targets.dart';
import '../rendering/link_detector.dart' show DefaultHtmlLinkDetector;
import '../rendering/layout/chunk_fill.dart';
import '../rendering/layout/inline_selection.dart';
import '../rendering/text_wrapping.dart' show withoutSelectionFillers;
import 'controller/capture.dart';
import 'controller/find_document.dart';
import 'controller/find_highlight.dart';
import 'controller/fragment_navigation.dart';
import 'controller/image_consent.dart';
import 'controller/reveal.dart';
import 'controller/sliver_find_model.dart';
import 'desktop/keyboard_scrolling.dart';
import 'desktop/text_cursor_region.dart';
import 'fallback_horizontal_padding.dart';
import 'html_document_engine.dart';
import 'html_email_controller.dart';
import 'html_email_zoom.dart';
import 'html_quoted_text_controller.dart';
import 'quote_fold_scope.dart';
import 'sliver/sliver_capture.dart';
import 'sliver/sliver_zoom.dart';
import 'html_email_source.dart';
import 'html_ink_overflow.dart';

typedef _SliverPlainText = ({
  String text,
  HtmlPlainTextFormat format,
  bool delSp,
  HtmlPlainTextStyle style,
});

/// Which chunks of a [SliverHtmlEmail] stay alive when they leave the
/// scroll view's cache extent.
enum HtmlSliverKeepAlive {
  /// Chunks that leave the cache extent are disposed, and inflated again
  /// from the remembered chunk widgets when they come back.
  none,

  /// Chunks that were shown stay alive (laid out), up to
  /// `HtmlMemoryBudget.maxAliveChunks`; the ones farthest from the
  /// viewport are released first.
  visited,
}

/// An HTML email body as a sliver, for long messages and threads in a
/// [CustomScrollView] (or the body of a [NestedScrollView]), scrolling
/// down.
///
/// The message is split into chunks (runs of the body's blocks, inside the
/// boxes around them) that are built as they come near the viewport, so a
/// very long message opens as fast as its first screen. Every line, image
/// and box sits where `HtmlEmailView` would put it, at any width, and the
/// total extent is the same. Messages that cannot be split (floats or
/// positioned boxes, an `overflow` other than clip, negative margins, a
/// selector budget that ran out, fallback gutters that need the laid-out
/// text to decide) are one chunk built exactly like `HtmlEmailView`.
/// Fallback gutters the stylesheet decides alone are sliver padding around
/// the chunks, painted in the canvas colour.
///
/// A message that lies beyond the cache region neither parses nor plans:
/// it reports [estimatedExtent] (or an estimate from the text length and
/// the width, at least one line), starts preparing once it is within one
/// viewport of the cache region, and builds once it enters it. When its
/// real extent replaces the estimate while it starts above the viewport,
/// the scroll offset is corrected so the visible content does not move.
/// Unreached messages load nothing, so they make no remote requests: a
/// sender cannot tell whether the reader scrolled to their message.
///
/// Remote images: with remote images allowed, a planned message requests
/// every remote image the whole message would request, at once, through
/// the package's image pipeline, so the moment of a request never depends
/// on scrolling inside the message. Images of a custom resolver's
/// providers are requested as their chunks are built.
///
/// Images decode as [HtmlRenderConfig.imageLoading] says, measured against
/// the scroll view's viewport as in an `HtmlEmailView` inside a scroll
/// view: a built chunk's images decode within `decodeDistance` and give
/// their bitmaps back beyond `releaseDistance`, and memory pressure
/// releases those off screen. Chunks that are not built hold no images.
/// The images of chunks kept alive off screen
/// ([HtmlSliverKeepAlive.visited]) count as far away: with deferred
/// decoding they give their bitmaps back, and decode again when their
/// chunk is shown.
///
/// Text selection: the sliver creates no selection area. Wrap the scroll
/// view in a [SelectionArea] (or a [SelectableRegion]); the message's
/// copied text is then structured as `HtmlEmailView`'s. With selection
/// disabled ([HtmlRenderConfig.selection]) the message is not selectable.
/// A chunk that holds part of the selection, or the focus, stays alive.
/// Only built chunks can be selected: select-all covers the chunks built
/// at that moment. For one message on its own, [HtmlEmailScrollView] is
/// this sliver in a scroll view and a selection area.
///
/// ```dart
/// SelectionArea(
///   child: CustomScrollView(
///     slivers: [
///       for (final message in thread) ...[
///         SliverToBoxAdapter(child: MessageHeader(message)),
///         SliverHtmlEmail.prepared(
///           prepared: message.prepared,
///           config: config,
///         ),
///       ],
///     ],
///   ),
/// )
/// ```
///
/// Links into the message (`<a href="#id">`) scroll the enclosing view
/// to the target, if [HtmlRenderConfig.followFragmentLinks] is enabled.
///
/// [controller] searches across the message, including chunks outside the
/// viewport. The default [HtmlRenderConfig.memoryBudget] is
/// `HtmlMemoryBudget()`. The canvas colour is painted once behind the
/// whole sliver. Use [SliverHtmlEmail.plainText] for a text/plain body.
class SliverHtmlEmail extends StatefulWidget {
  /// Renders the raw HTML email body [html].
  const SliverHtmlEmail({
    super.key,
    required String this.html,
    this.config = const HtmlRenderConfig(),
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.estimatedExtent,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : prepared = null,
       future = null,
       placeholderBuilder = null,
       _plain = null;

  /// Renders a message prepared ahead ([prepareHtmlEmail]); see
  /// `HtmlEmailView.prepared`.
  const SliverHtmlEmail.prepared({
    super.key,
    required PreparedHtmlEmail this.prepared,
    this.config = const HtmlRenderConfig(),
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.estimatedExtent,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : html = null,
       future = null,
       placeholderBuilder = null,
       _plain = null;

  /// Renders the message [future] completes with, showing
  /// [placeholderBuilder] meanwhile; see `HtmlEmailView.future`.
  const SliverHtmlEmail.future({
    super.key,
    required Future<PreparedHtmlEmail> this.future,
    this.placeholderBuilder,
    this.config = const HtmlRenderConfig(),
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.estimatedExtent,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : html = null,
       prepared = null,
       _plain = null;

  /// Renders a plain-text message without asynchronous HTML preparation.
  const SliverHtmlEmail.plainText(
    String text, {
    super.key,
    HtmlPlainTextFormat format = HtmlPlainTextFormat.fixed,
    bool delSp = false,
    HtmlPlainTextStyle style = const HtmlPlainTextStyle(),
    this.config = const HtmlRenderConfig(),
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.estimatedExtent,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : html = null,
       prepared = null,
       future = null,
       placeholderBuilder = null,
       _plain = (text: text, format: format, delSp: delSp, style: style);

  /// The controller for find, fragments and other message actions.
  final HtmlEmailController? controller;

  /// Controls unfolding of quoted sections. Defaults to [controller]'s.
  final HtmlQuotedTextController? quotedTextController;

  /// Controls message zoom. Defaults to [controller]'s.
  final HtmlZoomController? zoomController;

  final _SliverPlainText? _plain;

  /// The raw HTML of [SliverHtmlEmail.new].
  final String? html;

  /// The message of [SliverHtmlEmail.prepared].
  final PreparedHtmlEmail? prepared;

  /// The message of [SliverHtmlEmail.future].
  final Future<PreparedHtmlEmail>? future;

  /// What [SliverHtmlEmail.future] shows while pending (nothing by
  /// default).
  final WidgetBuilder? placeholderBuilder;

  /// The rendering configuration. [HtmlRenderConfig.zoom] is ignored.
  final HtmlRenderConfig config;

  /// Which chunks stay alive off screen.
  final HtmlSliverKeepAlive keepAlive;

  /// The extent the message reports before it is built (null: an estimate
  /// from its text length and the width).
  final double? estimatedExtent;

  /// The number of message plans made by all slivers.
  @visibleForTesting
  static int get debugPlanCount => _planCount;
  static int _planCount = 0;

  /// The number of chunks built by all slivers (counting rebuilds).
  @visibleForTesting
  static int get debugChunkBuildCount => _chunkBuildCount;
  static int _chunkBuildCount = 0;

  /// The peak number of chunks inflated by an offscreen capture.
  @visibleForTesting
  static int get debugMaxCaptureChunks => _maxCaptureChunks;
  static int _maxCaptureChunks = 0;

  /// The count of lazy find models that differed from their rendered text.
  @visibleForTesting
  static int debugFindModelMismatches = 0;

  /// The number of chunks of the last plan made by any sliver (1 for a
  /// message built as one chunk).
  @visibleForTesting
  static int get debugLastPlanChunks => _lastPlanChunks;
  static int _lastPlanChunks = 0;

  /// The counters of the style resolver of the last plan made by any
  /// sliver: `selectorMatches` is 0 when the plan and the chunks built so
  /// far used a prepared cascade.
  @visibleForTesting
  static StyleResolverStats? get debugLastResolverStats =>
      _debugLastResolverStats;
  static StyleResolverStats? _debugLastResolverStats;

  /// The cascades completed by matching selectors while planning (a plan
  /// that adopts a prepared cascade completes none), by all slivers.
  @visibleForTesting
  static int get debugCascadePassCount => _cascadePassCount;
  static int _cascadePassCount = 0;

  /// The link recognizers [state] holds (for built chunks and its plan).
  @visibleForTesting
  static int debugRecognizerCount(State<SliverHtmlEmail> state) =>
      (state as _SliverHtmlEmailState)._debugRecognizerCount;

  /// The memory usage of [state] now.
  @visibleForTesting
  static HtmlMemoryUsage debugUsageOf(State<SliverHtmlEmail> state) =>
      (state as _SliverHtmlEmailState).debugUsage;

  @override
  State<SliverHtmlEmail> createState() => _SliverHtmlEmailState();
}

/// A self-scrolling HTML email body, the drop-in replacement for a
/// WebView showing one message: a [SliverHtmlEmail] in a
/// [CustomScrollView], inside a selection area built as `HtmlEmailView`
/// builds its own (a Material `SelectionArea`, or a [SelectableRegion]
/// with a Cupertino or no toolbar), following [HtmlRenderConfig.selection].
///
/// The message is built in chunks as the reader scrolls, so a very long
/// message opens as fast as its first screen. [header] and [footer] scroll
/// with it (for example the sender block and the attachments) and are
/// selectable with it.
///
/// It is the same as writing:
///
/// ```dart
/// SelectionArea(
///   child: CustomScrollView(
///     controller: scrollController,
///     slivers: [
///       SliverToBoxAdapter(child: header),
///       SliverHtmlEmail(html: html, config: config),
///       SliverToBoxAdapter(child: footer),
///     ],
///   ),
/// )
/// ```
///
/// Use that form for a thread (one [SliverHtmlEmail] per message, see
/// there) or for other slivers around the message. [HtmlRenderConfig.zoom]
/// scales the message body while the header and footer keep their size.
class HtmlEmailScrollView extends StatefulWidget {
  /// Renders the raw HTML email body [html].
  const HtmlEmailScrollView({
    super.key,
    required String this.html,
    this.config = const HtmlRenderConfig(),
    this.scrollController,
    this.physics,
    this.primary,
    this.keyboardScrolling = true,
    this.header,
    this.footer,
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : prepared = null,
       future = null,
       placeholderBuilder = null,
       _plain = null;

  /// Renders a message prepared ahead ([prepareHtmlEmail]).
  const HtmlEmailScrollView.prepared({
    super.key,
    required PreparedHtmlEmail this.prepared,
    this.config = const HtmlRenderConfig(),
    this.scrollController,
    this.physics,
    this.primary,
    this.keyboardScrolling = true,
    this.header,
    this.footer,
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : html = null,
       future = null,
       placeholderBuilder = null,
       _plain = null;

  /// Renders the message [future] completes with, showing
  /// [placeholderBuilder] meanwhile (see [SliverHtmlEmail.future]). Create
  /// the future outside `build`.
  const HtmlEmailScrollView.future({
    super.key,
    required Future<PreparedHtmlEmail> this.future,
    this.placeholderBuilder,
    this.config = const HtmlRenderConfig(),
    this.scrollController,
    this.physics,
    this.primary,
    this.keyboardScrolling = true,
    this.header,
    this.footer,
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : html = null,
       prepared = null,
       _plain = null;

  /// Renders a plain-text message without asynchronous HTML preparation.
  const HtmlEmailScrollView.plainText(
    String text, {
    super.key,
    HtmlPlainTextFormat format = HtmlPlainTextFormat.fixed,
    bool delSp = false,
    HtmlPlainTextStyle style = const HtmlPlainTextStyle(),
    this.config = const HtmlRenderConfig(),
    this.keepAlive = HtmlSliverKeepAlive.none,
    this.scrollController,
    this.physics,
    this.primary,
    this.keyboardScrolling = true,
    this.header,
    this.footer,
    this.controller,
    this.quotedTextController,
    this.zoomController,
  }) : html = null,
       prepared = null,
       future = null,
       placeholderBuilder = null,
       _plain = (text: text, format: format, delSp: delSp, style: style);

  /// The controller for find, fragments and other message actions.
  final HtmlEmailController? controller;

  /// Controls unfolding of quoted sections. Defaults to [controller]'s.
  final HtmlQuotedTextController? quotedTextController;

  /// Controls message zoom. Defaults to [controller]'s.
  final HtmlZoomController? zoomController;

  final _SliverPlainText? _plain;

  /// The raw HTML of [HtmlEmailScrollView.new].
  final String? html;

  /// The message of [HtmlEmailScrollView.prepared].
  final PreparedHtmlEmail? prepared;

  /// The message of [HtmlEmailScrollView.future].
  final Future<PreparedHtmlEmail>? future;

  /// What [HtmlEmailScrollView.future] shows while pending.
  final WidgetBuilder? placeholderBuilder;

  /// The rendering configuration ([HtmlRenderConfig.zoom] is ignored).
  final HtmlRenderConfig config;

  /// Controls the scroll position (see [ScrollView.controller]).
  final ScrollController? scrollController;

  /// How the scroll view responds to input (see [ScrollView.physics]).
  final ScrollPhysics? physics;

  /// Whether this is the primary scroll view (see [ScrollView.primary]).
  final bool? primary;

  /// Enables browser-style keyboard scrolling when the message has focus.
  /// A primary mouse click focuses the viewport without adding a Tab stop.
  /// The ambient [ScrollBehavior] still controls physics and scrollbars.
  final bool keyboardScrolling;

  /// A widget above the message, scrolling with it.
  final Widget? header;

  /// A widget below the message, scrolling with it.
  final Widget? footer;

  /// Which chunks of the message stay alive off screen.
  final HtmlSliverKeepAlive keepAlive;

  @override
  State<HtmlEmailScrollView> createState() => _HtmlEmailScrollViewState();

  Widget _build(BuildContext context, _HtmlEmailScrollViewState state) {
    final Widget message;
    if (_plain case final source?) {
      message = SliverHtmlEmail.plainText(
        source.text,
        format: source.format,
        delSp: source.delSp,
        style: source.style,
        config: config,
        keepAlive: keepAlive,
        controller: controller,
        quotedTextController: quotedTextController,
        zoomController: zoomController,
      );
    } else if (prepared case final prepared?) {
      message = SliverHtmlEmail.prepared(
        prepared: prepared,
        config: config,
        keepAlive: keepAlive,
        controller: controller,
        quotedTextController: quotedTextController,
        zoomController: zoomController,
      );
    } else if (future case final future?) {
      message = SliverHtmlEmail.future(
        future: future,
        placeholderBuilder: placeholderBuilder,
        config: config,
        keepAlive: keepAlive,
        controller: controller,
        quotedTextController: quotedTextController,
        zoomController: zoomController,
      );
    } else {
      message = SliverHtmlEmail(
        html: html!,
        config: config,
        keepAlive: keepAlive,
        controller: controller,
        quotedTextController: quotedTextController,
        zoomController: zoomController,
      );
    }
    final scroll = CustomScrollView(
      controller: scrollController,
      physics: physics,
      primary: primary,
      slivers: [
        if (header case final header?) SliverToBoxAdapter(child: header),
        message,
        if (footer case final footer?) SliverToBoxAdapter(child: footer),
      ],
    );
    final selection = _selectionArea(
      context,
      config.effectiveSelection,
      _SliverSelectionScope(state: state, child: scroll),
      state,
    );
    return keyboardScrolling
        ? HtmlKeyboardScrolling(child: selection)
        : selection;
  }

  /// [child] in the selection area `HtmlEmailView` builds for [selection].
  static Widget _selectionArea(
    BuildContext context,
    HtmlSelectionConfig selection,
    Widget child,
    _HtmlEmailScrollViewState state,
  ) {
    // Handles and toolbars live in an overlay: without one (a bare
    // `WidgetsApp.builder`) the message is not selectable.
    if (!selection.enabled || Overlay.maybeOf(context) == null) return child;
    child = HtmlTextCursorRegion(child: child);
    final customMenu = selection.contextMenuBuilder;
    final onChanged = selection.onSelectionChanged;
    Widget result;
    if (Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) !=
        null) {
      result = SelectionArea(
        key: state._area,
        focusNode: state.selectionFocusNode,
        contextMenuBuilder: customMenu ?? _materialContextMenu,
        onSelectionChanged: onChanged,
        child: child,
      );
    } else {
      final cupertino =
          Localizations.of<CupertinoLocalizations>(
            context,
            CupertinoLocalizations,
          ) !=
          null;
      result = SelectableRegion(
        key: state._region,
        focusNode: state.selectionFocusNode,
        selectionControls: cupertino
            ? cupertinoTextSelectionHandleControls
            : emptyTextSelectionControls,
        contextMenuBuilder:
            customMenu ?? (cupertino ? _cupertinoContextMenu : null),
        onSelectionChanged: onChanged,
        child: child,
      );
    }
    final color = selection.selectionColor;
    if (color != null) {
      result = DefaultSelectionStyle.merge(
        selectionColor: color,
        child: result,
      );
    }
    return result;
  }

  static Widget _materialContextMenu(
    BuildContext context,
    SelectableRegionState state,
  ) => AdaptiveTextSelectionToolbar.selectableRegion(
    selectableRegionState: state,
  );

  static Widget _cupertinoContextMenu(
    BuildContext context,
    SelectableRegionState state,
  ) => CupertinoAdaptiveTextSelectionToolbar.buttonItems(
    anchors: state.contextMenuAnchors,
    buttonItems: state.contextMenuButtonItems,
  );
}

class _HtmlEmailScrollViewState extends State<HtmlEmailScrollView> {
  final _area = GlobalKey<SelectionAreaState>();
  final _region = GlobalKey<SelectableRegionState>();
  final selectionFocusNode = FocusNode(debugLabel: 'HTML message selection');

  @override
  void dispose() {
    selectionFocusNode.dispose();
    super.dispose();
  }

  SelectableRegionState? get selection =>
      _area.currentState?.selectableRegion ?? _region.currentState;

  @override
  Widget build(BuildContext context) => widget._build(context, this);
}

class _CaptureMessage extends InheritedWidget {
  const _CaptureMessage({required this.onReady, required super.child});

  final ValueChanged<_SliverHtmlEmailState> onReady;

  @override
  bool updateShouldNotify(_CaptureMessage oldWidget) => false;
}

class _SliverSelectionScope extends InheritedWidget {
  const _SliverSelectionScope({required this.state, required super.child});

  final _HtmlEmailScrollViewState state;

  @override
  bool updateShouldNotify(_SliverSelectionScope oldWidget) =>
      oldWidget.state != state;
}

/// What a controller reaches through the state of a [SliverHtmlEmail]
/// (`GlobalKey<State<SliverHtmlEmail>>.currentState`): the message and its
/// chunks, for find, fragment navigation and the content size. Internal.
///
/// Find searches [document] (built or not); a match or a fragment target
/// is shown with [revealNode], which builds the chunk that holds it (and
/// the chunks its leading gap needs) and scrolls it into view.
@internal
abstract interface class HtmlSliverChunkAccess {
  /// The message, once it is parsed or prepared (an unreached message has
  /// none).
  ParsedEmail? get document;

  /// The chunks the message is built in now: 0 before it is shown, 1 for a
  /// message built as one piece.
  int get chunkCount;

  /// The chunk that builds [node] of [document]; 0 for a message built as
  /// one piece or not planned yet, null for a node that is not rendered.
  int? chunkIndexOf(dom.Node node);

  /// Lays chunk [index] out and scrolls the enclosing scroll view to show
  /// it, aligned as [Scrollable.ensureVisible] aligns (0: its top at the
  /// top of the viewport, 0.5: centred, 1: its bottom at the bottom), as
  /// far as the scroll extent allows. Chunks before it whose extents were
  /// estimated are laid out on the way, so the scroll offset is exact when
  /// the future completes. Completes once the frames it needed were laid
  /// out (in a test, pump until it completes).
  Future<void> revealChunk(
    int index, {
    double alignment = 0,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  });

  /// Reveals the chunk of [node] ([chunkIndexOf]), planning the message
  /// first when it was not. Completes with whether [node] is rendered.
  Future<bool> revealNode(dom.Node node, {double alignment = 0});

  /// The render box of chunk [index] while it is laid out (on screen, in
  /// the cache extent or kept alive), else null.
  RenderBox? chunkBox(int index);

  /// The sliver's scroll extent: the message's height once it is laid out,
  /// an estimate before (null before the first layout).
  double? get scrollExtent;

  /// Builds the message's chunks again (for example after the find
  /// highlights changed): the message is planned again, reusing its
  /// cascade.
  void rebuildChunks();
}

typedef _Reach = ({double width, bool prepare, bool reached});

/// One plan of the message: its build session, its chunks and the chunk
/// widgets remembered.
class _Plan {
  _Plan({
    required this.generation,
    required this.width,
    required this.media,
    required this.session,
    required this.plan,
    required this.builder,
    this.gutters = EdgeInsets.zero,
  });

  final int generation;
  double width;

  /// The fallback gutters around the chunks (see
  /// [HtmlRenderConfig.fallbackHorizontalPadding]); [width] is the width
  /// inside them.
  final EdgeInsets gutters;
  final HtmlMediaSignature media;
  final HtmlDocumentSession? session;
  final HtmlRootChunkPlan plan;
  final HtmlRootChunkBuilder? builder;
  late Widget content;

  /// Built chunks, least recently used first: their widgets, or null for
  /// a leaf built only for the gap of the chunk after it.
  final cache = <int, Widget?>{};
  final findModels = <int, List<String>>{};
  final modelMismatches = <int>{};
  List<int>? focusCandidates;
  bool prefetched = false;

  /// Chunks inflated now.
  final mounted = <int>{};

  /// The first and last chunk the list laid out last (kept-alive chunks
  /// aside).
  int? firstLaidOut;

  /// See [firstLaidOut].
  int? lastLaidOut;

  /// Called after the list laid the chunks out.
  VoidCallback? onLaidOut;

  /// Called when the list laid out chunks at other offsets within the
  /// message (its first chunk changed or moved).
  VoidCallback? onMoved;

  /// The first chunk laid out and its offset, at the last layout.
  (int, double)? lastFirst;

  /// Laid-out extents of the chunks, for estimates. Set through
  /// [setExtent], which keeps their sums.
  final extents = <int, double>{};
  final _measuredAtWidth = <int>{};

  double? get exactExtent => _measuredAtWidth.length == plan.length
      ? _knownExtent + gutters.vertical
      : null;

  void setWidth(double width) {
    if (this.width == width) return;
    this.width = width;
    // Old values still guide lazy scroll seeks. Only fresh measurements
    // can contribute to a reported exact size.
    _measuredAtWidth.clear();
  }

  /// The sum of [extents] and of the weights of their chunks (each plus
  /// one), kept as they are set: estimates read them for every chunk not
  /// laid out, at every layout.
  double _knownExtent = 0;
  int _knownWeight = 0;

  /// Records the laid-out [extent] of chunk [index].
  void setExtent(int index, double extent) {
    _measuredAtWidth.add(index);
    final previous = extents[index];
    if (previous == extent) return;
    if (previous == null) {
      _knownWeight += plan.leaves[index].weight + 1;
    } else {
      _knownExtent -= previous;
    }
    extents[index] = extent;
    _knownExtent += extent;
  }

  bool get widthDependent => session?.widthDependent ?? true;

  /// The estimated extent of chunk [index]: its laid-out extent, or its
  /// content's share of the laid-out chunks' extent.
  double estimateOf(int index) {
    final known = extents[index];
    if (known != null) return known;
    return (plan.leaves[index].weight + 1) * _perWeight;
  }

  double get _perWeight =>
      _knownWeight == 0 ? 1 : math.max(0.0, _knownExtent) / _knownWeight;

  /// The estimated start of chunk [index] within the message.
  double startOf(int index) {
    final per = _perWeight;
    final end = math.min(index, plan.leaves.length);
    var start = 0.0;
    for (var i = 0; i < end; i++) {
      start += extents[i] ?? (plan.leaves[i].weight + 1) * per;
    }
    return start;
  }

  /// The chunk estimated at [offset] and its estimated start.
  (int, double) chunkAt(double offset) {
    final per = _perWeight;
    var start = 0.0;
    final count = plan.leaves.length;
    for (var i = 0; i < count; i++) {
      final extent = extents[i] ?? (plan.leaves[i].weight + 1) * per;
      if (start + extent > offset || i == count - 1) return (i, start);
      start += extent;
    }
    return (0, 0);
  }
}

class _SliverHtmlEmailState extends State<SliverHtmlEmail>
    with WidgetsBindingObserver
    implements HtmlSliverChunkAccess, HtmlEmailControllerClient {
  late final _engine = HtmlDocumentEngine(
    config: () => _effectiveConfig,
    mounted: () => mounted,
    onFontsChanged: _sourceChanged,
  );
  HtmlEmailSourceLoader? _source;
  _Plan? _plan;
  int _epoch = 0;

  /// The single-chunk build, cached as the view caches it.
  ({
    Widget widget,
    int generation,
    double width,
    HtmlMediaSignature media,
    bool widthDependent,
    HtmlSingleChunkReason reason,
  })?
  _whole;

  HtmlMemoryBudget get _budget =>
      widget.config.memoryBudget ?? const HtmlMemoryBudget();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Links into the message scroll to their targets.
    _engine.fragmentNavigator = _SliverFragmentNavigator(this);
    _engine.quoteFoldHost = _quotes;
    _engine.imageResolverOverride = () => _consent.resolver;
    _listenToQuotes();
    widget.controller?.attach(this);
  }

  bool _capturing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final capture = context
        .dependOnInheritedWidgetOfExactType<_CaptureMessage>();
    _capturing = capture != null;
    capture?.onReady(this);
  }

  @override
  void didUpdateWidget(covariant SliverHtmlEmail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?.detach(this);
      widget.controller?.attach(this);
    }
    if (!identical(_hostQuotes(oldWidget), _hostQuotes(widget))) {
      _listenToQuotes();
      _quotes.republish();
      _quoteModelsChanged();
    }
    final config = widget.config;
    final oldConfig = oldWidget.config;
    if (oldConfig.sanitizer != config.sanitizer ||
        oldConfig.maxHtmlCharacters != config.maxHtmlCharacters ||
        oldConfig.maxDomNodes != config.maxDomNodes ||
        oldConfig.maxCssCharacters != config.maxCssCharacters ||
        oldConfig.maxCssRules != config.maxCssRules ||
        oldConfig.maxDomDepth != config.maxDomDepth ||
        oldConfig.maxDataUriCharacters != config.maxDataUriCharacters) {
      _engine.forgetParse();
    }
    if (oldWidget.html != widget.html ||
        oldWidget._plain != widget._plain ||
        !identical(oldWidget.prepared, widget.prepared) ||
        !identical(oldWidget.future, widget.future)) {
      widget.controller?.handleNewMessage();
      _consent.withdraw();
      _consentReplan = false;
      _quotes.reset();
      _ownQuotes?.reset();
      _ownZoom?.reset();
      _cancelLayoutRequests();
      _lastDocument = null;
      _plainCache = null;
      _laidOutForController = false;
      _reportedSize = null;
      _diagnostics = null;
      _lastRenderReport = null;
      _parseTime = Duration.zero;
      _engine.newMessage();
      _completedCascades.clear();
      _epoch++;
    }
  }

  @override
  void deactivate() {
    _listenedQuotes?.detachSectionReader(this);
    widget.controller?.suspend(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _listenedQuotes?.attachSectionReader(this, _requestQuotePlan);
    widget.controller?.attach(this);
  }

  @override
  void dispose() {
    widget.controller?.detach(this);
    _cancelLayoutRequests();
    _consent.dispose();
    _leadingEntry?.dispose();
    _trailingEntry?.dispose();
    _listenedQuotes
      ?..removeListener(_syncQuoteModels)
      ..detachSectionReader(this);
    _quotes.dispose();
    _ownQuotes?.dispose();
    _ownZoom?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _source?.dispose();
    _dropPlan();
    _engine.dispose();
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    _engine.images.didHaveMemoryPressure();
    if (!_budget.releaseOnMemoryPressure) return;
    final plan = _plan;
    if (plan == null) return;
    for (final index in List.of(plan.cache.keys)) {
      if (!plan.mounted.contains(index)) _evict(plan, index);
    }
    final builder = plan.builder;
    if (builder != null) {
      for (var i = 0; i < plan.plan.length; i++) {
        if (!plan.mounted.contains(i) && builder.isBuilt(i)) {
          _disposeAll(builder.release(i));
        }
      }
      // The build session's style caches go with the plan: the message is
      // planned again from its cascade (cheap), unless that would lose the
      // reader's selection.
      final selecting = _selections.values.any(
        (delegate) => delegate.value.hasSelection,
      );
      if (!selecting) {
        _engine.invalidate();
        setState(() => _epoch++);
      }
    }
    _scheduleUsage();
  }

  // Controller client.

  final _layoutRequests = <VoidCallback>[];

  void _cancelLayoutRequests() {
    final requests = List<VoidCallback>.of(_layoutRequests);
    _layoutRequests.clear();
    for (final request in requests) {
      request();
    }
  }

  final _revealScrollables = HtmlRevealScrollables();
  final _findLayer = GlobalKey();
  final _singleSelection = GlobalKey();
  final _consent = HtmlImageConsent();
  bool _consentReplan = false;
  HtmlZoomController? _ownZoom;
  HtmlQuotedTextController? _ownQuotes;
  HtmlQuotedTextController? _listenedQuotes;
  final _expandedQuoteKeys = <dom.Node>{};
  late final _quotes = QuoteFoldHost(
    onNeedsBuild: rebuildChunks,
    onNeedsBuildForKey: _requestFoldChunk,
    onFoldChangedAt: _foldChanged,
    controller: () => _quotedTextController,
    report: (error, stack) => _engine.report_(error, stack),
  );

  HtmlQuotedTextController? _hostQuotes(SliverHtmlEmail source) =>
      source.quotedTextController ?? source.controller?.quotedText;

  HtmlQuotedTextController get _quotedTextController =>
      _hostQuotes(widget) ?? (_ownQuotes ??= HtmlQuotedTextController());

  void _listenToQuotes() {
    _listenedQuotes
      ?..removeListener(_syncQuoteModels)
      ..detachSectionReader(this);
    _listenedQuotes = _quotedTextController
      ..addListener(_syncQuoteModels)
      ..attachSectionReader(this, _requestQuotePlan);
  }

  bool _quotePlanRequested = false;

  void _requestQuotePlan() {
    if (_quotePlanRequested ||
        isMessageLaidOut ||
        widget.config.quotedText == null) {
      return;
    }
    _quotePlanRequested = true;
    whenMessageLaidOut(() => _quotePlanRequested = false);
  }

  void _syncQuoteModels() {
    final expanded = _quotes.keys
        .where(_quotedTextController.isExpandedKey)
        .toSet();
    _quoteModelsChanged([
      ..._expandedQuoteKeys.difference(expanded),
      ...expanded.difference(_expandedQuoteKeys),
    ]);
    _expandedQuoteKeys
      ..clear()
      ..addAll(expanded);
  }

  void _quoteModelsChanged([Iterable<dom.Node>? keys]) {
    final plan = _plan;
    if (plan == null) return;
    final indexes = keys == null
        ? plan.findModels.keys.toSet()
        : keys.map(plan.plan.chunkIndexOf).nonNulls.toSet();
    for (final index in indexes) {
      plan.findModels.remove(index);
    }
    widget.controller?.handleSegmentsChanged(indexes);
  }

  void _foldChanged(dom.Node key) {
    _quoteModelsChanged([key]);
    _deliverLayout();
  }

  void _requestFoldChunk(dom.Node key) {
    final current = _plan;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || !identical(current, _plan)) return;
        if (current == null || current.builder == null) {
          rebuildChunks();
          return;
        }
        final index = current.plan.chunkIndexOf(key);
        if (index == null) return;
        _evict(current, index);
        _views[index]?.refresh();
        // The following chunk's leading gap depends on the fold's margins.
        current.cache.remove(index + 1);
        _views[index + 1]?.refresh();
        _foldChanged(key);
      })
      ..ensureVisualUpdate();
  }

  (_SliverPlainText, int, int)? _plainKey;
  ParsedEmail? _decodedPlain;
  HtmlDocumentFailure? _plainFailure;
  (ParsedEmail, String)? _plainCache;
  var _findEpoch = 0;
  bool _laidOutForController = false;
  bool _layoutRequestScheduled = false;
  bool _deliveryScheduled = false;
  Size? _reportedSize;
  RenderDiagnostics? _diagnostics;
  HtmlRenderReport? _lastRenderReport;
  Duration _parseTime = Duration.zero;
  Duration _layoutTime = Duration.zero;

  bool get _tracksSize =>
      widget.controller != null ||
      widget.config.onContentSizeChanged != null ||
      widget.config.onRenderReport != null;

  void _recordBuild(
    HtmlDocumentSession? session,
    Stopwatch? watch, {
    required int chunkCount,
    HtmlSingleChunkReason? singleChunkReason,
  }) {
    if (watch == null) return;
    final diagnostics = _diagnostics = RenderDiagnostics(parse: _parseTime)
      ..build = watch.elapsed
      ..chunkCount = chunkCount
      ..singleChunkReason = singleChunkReason;
    if (session == null) {
      diagnostics
        ..outcome = HtmlRenderOutcome.failed
        ..error = _engine.lastBuildError;
      return;
    }
    final parsed = session.parsed;
    final tree = session.tree;
    final limit = session.resolver.matchLimitReached;
    diagnostics
      ..nodeCount = parsed.facts.nodeCount
      ..unsupportedFeatures = parsed.facts.unsupportedFeatures
      ..colorDecision = _engine.colorDecision
      ..limitException = limit
      ..limits.addAll([
        ...parsed.limits.applied,
        if (session.withoutAuthorCss || limit != null)
          HtmlContentLimit.selectorBudget,
        if (tree.session.boxNestingExceeded) HtmlContentLimit.boxNesting,
        if (layoutNestingExceeded(tree)) HtmlContentLimit.layoutNesting,
      ]);
  }

  void _recordFailure(HtmlDocumentFailure failure) {
    if (widget.config.onRenderReport == null) return;
    final diagnostics = _diagnostics = RenderDiagnostics(parse: _parseTime);
    switch (failure) {
      case HtmlDocumentLimitFailure(:final exception):
        diagnostics
          ..outcome = HtmlRenderOutcome.rejected
          ..limitException = exception;
      case HtmlDocumentErrorFailure(:final error):
        diagnostics
          ..outcome = HtmlRenderOutcome.failed
          ..error = error;
    }
  }

  void _reportRender(double width, Size? size) {
    final callback = widget.config.onRenderReport;
    final diagnostics = _diagnostics;
    if (callback == null || diagnostics == null) return;
    diagnostics.layout ??= _layoutTime;
    final report = diagnostics.report(
      contentSize: size,
      layoutWidth: width,
      images: _engine.images.recorder.report,
    );
    if (report == _lastRenderReport) return;
    _lastRenderReport = report;
    try {
      callback(report);
    } catch (error, stack) {
      _engine.report_(error, stack);
    }
  }

  @override
  HtmlZoomController get zoomController =>
      widget.zoomController ??
      widget.controller?.zoom ??
      (_ownZoom ??= HtmlZoomController());

  @override
  int get messageEpoch => _findEpoch;

  @override
  bool get isMessageLaidOut => _laidOutForController;

  @override
  bool get revealInitialFind => _sliver?._reached ?? false;

  @override
  RenderBox? get findRoot => chunkBox(0);

  @override
  List<HtmlFindSegment> get findSegments {
    final plan = _plan;
    if (plan == null) {
      final box = chunkBox(0);
      return box == null ? const [] : [HtmlFindSegment(index: 0, root: box)];
    }
    final session = plan.session;
    final segments = <HtmlFindSegment>[];
    final perWeight = plan._perWeight;
    var top = 0.0;
    for (var index = 0; index < plan.plan.length; index++) {
      segments.add(
        HtmlFindSegment(
          index: index,
          root: chunkBox(index),
          estimatedTop: top,
          cachedModel: plan.findModels[index],
          onModelMismatch: () {
            if (plan.modelMismatches.add(index)) {
              SliverHtmlEmail.debugFindModelMismatches++;
            }
          },
          readModel: session == null
              ? null
              : () => plan.findModels.putIfAbsent(index, () {
                  final model = HtmlSliverFindModel(session.tree.session);
                  return plan.builder == null
                      ? model.body(session.parsed.root)
                      : model.leaf(plan.plan.leaves[index]);
                }),
        ),
      );
      if (plan.builder != null) {
        top +=
            plan.extents[index] ??
            (plan.plan.leaves[index].weight + 1) * perWeight;
      }
    }
    return segments;
  }

  @override
  double? visibleTopInFindRoot() => _sliver?.constraints.scrollOffset;

  @override
  Future<RenderBox?> layOutSegment(
    int index, {
    required double alignment,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) async {
    final root = chunkBox(index);
    if (root != null) return root;
    await revealChunk(
      index,
      alignment: alignment,
      duration: duration,
      curve: curve,
    );
    return mounted ? chunkBox(index) : null;
  }

  @override
  void whenMessageLaidOut(VoidCallback callback) {
    _layoutRequests.add(callback);
    if (_laidOutForController) {
      _deliverLayout();
      return;
    }
    if (_layoutRequestScheduled) return;
    _layoutRequestScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _layoutRequestScheduled = false;
        if (mounted && _layoutRequests.isNotEmpty && !_laidOutForController) {
          setState(() => _epoch++);
        }
      })
      ..ensureVisualUpdate();
  }

  void _deliverLayout() {
    if (_deliveryScheduled) return;
    _deliveryScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _deliveryScheduled = false;
        if (!mounted || !_laidOutForController) return;
        final callbacks = List<VoidCallback>.of(_layoutRequests);
        _layoutRequests.clear();
        for (final callback in callbacks) {
          callback();
        }
        final sliver = _sliver;
        final extent = sliver?.geometry?.scrollExtent;
        if (sliver == null || !sliver._reached || extent == null) return;
        final width = sliver.constraints.crossAxisExtent;
        final plan = _plan;
        final exact = plan?.builder == null ? extent : plan!.exactExtent;
        final size = exact == null ? null : Size(width, exact);
        _reportRender(width, size);
        if (size == null || _reportedSize == size) return;
        _reportedSize = size;
        widget.controller?.handleContentSize(size);
        try {
          widget.config.onContentSizeChanged?.call(size);
        } catch (error, stack) {
          _engine.report_(error, stack);
        }
      })
      ..ensureVisualUpdate();
  }

  void _didPlan() {
    _findEpoch++;
    widget.controller?.handleRebuilt();
  }

  @override
  Future<void> reveal(
    RenderObject target,
    Rect rect, {
    required HtmlRevealMode mode,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) => revealRect(
    target: target,
    rect: rect,
    viewRoot: _messageRenderObject ?? target,
    scrollables: _revealScrollables.byRenderObject(context),
    mode: mode,
    duration: duration,
    curve: curve,
  );

  @override
  Future<void> scrollToTop({
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) async {
    final sliver = _messageRenderObject;
    if (sliver == null || !sliver.attached) return;
    final scrollable = Scrollable.maybeOf(context);
    final viewport = RenderAbstractViewport.maybeOf(sliver);
    if (scrollable == null || viewport == null) return;
    final position = scrollable.position;
    final target =
        (_selectionState == null
                ? viewport.getOffsetToReveal(sliver, 0).offset
                : position.minScrollExtent)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    if (duration == Duration.zero) {
      position.jumpTo(target);
    } else {
      await position.animateTo(target, duration: duration, curve: curve);
    }
  }

  @override
  Future<bool> scrollToFragment(
    String fragment, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) async {
    if (!isMessageLaidOut) {
      final source = (
        widget.html,
        widget._plain,
        widget.prepared,
        widget.future,
      );
      final ready = Completer<void>();
      whenMessageLaidOut(ready.complete);
      await ready.future;
      if (!mounted ||
          source !=
              (widget.html, widget._plain, widget.prepared, widget.future)) {
        return false;
      }
    }
    return _SliverFragmentNavigator(
      this,
    ).navigate(fragment, duration: duration, curve: curve);
  }

  _HtmlEmailScrollViewState? get _selectionState =>
      context.getInheritedWidgetOfExactType<_SliverSelectionScope>()?.state;

  SelectableRegionState? get _selectionRegion => _selectionState?.selection;

  int _selectionRequest = 0;

  @override
  bool selectAll() {
    final selection = _selectionRegion;
    if (selection == null || !widget.config.effectiveSelection.enabled) {
      return false;
    }
    final ticket = ++_selectionRequest;
    final epoch = _findEpoch;
    selection.selectAll();
    if (selectedText == null) {
      // The viewport registers newly built selectables after layout.
      SchedulerBinding.instance
        ..addPostFrameCallback((_) {
          if (!mounted ||
              ticket != _selectionRequest ||
              epoch != _findEpoch ||
              !identical(selection, _selectionRegion) ||
              selectedText != null) {
            return;
          }
          selection.selectAll();
        })
        ..ensureVisualUpdate();
    }
    return true;
  }

  @override
  void clearSelection() {
    _selectionRequest++;
    _selectionRegion?.clearSelection();
  }

  @override
  String? get selectedText {
    final whole = HtmlSelectionStructure.selectedTextOf(_singleSelection);
    if (whole != null) return whole;
    final indexes = _selections.keys.toList()..sort();
    final chunks = [
      for (final index in indexes)
        ?_selections[index]?.getSelectedContent()?.plainText,
    ];
    return chunks.isEmpty ? null : chunks.join();
  }

  @override
  String get plainText {
    final source = widget._plain;
    if (source != null) {
      _parsePlainText(source);
      return _plainFailureText ?? source.text;
    }
    final parsed =
        document ?? (widget.html == null ? null : _engine.parse(widget.html!));
    final failure = _failure();
    if (failure is HtmlDocumentLimitFailure) return failure.plainText;
    if (failure is HtmlDocumentErrorFailure) return failure.plainText;
    if (parsed == null) return '';
    final cached = _plainCache;
    if (cached != null && identical(cached.$1, parsed)) return cached.$2;
    final text = extractHtmlPlainText(parsed, config: widget.config);
    _plainCache = (parsed, text);
    return text;
  }

  String? get _plainFailureText => switch (_plainFailure) {
    HtmlDocumentLimitFailure(:final plainText) => plainText,
    HtmlDocumentErrorFailure(:final plainText) => plainText,
    null => null,
  };

  ParsedEmail? _parsePlainText(_SliverPlainText source) {
    final config = widget.config;
    final key = (source, config.maxHtmlCharacters, config.maxDomNodes);
    if (_plainKey == key) return _decodedPlain;
    _plainKey = key;
    _decodedPlain = null;
    _plainFailure = null;
    try {
      return _decodedPlain = parsePlainTextEmail(
        source.text,
        format: source.format,
        delSp: source.delSp,
        style: source.style,
        maxCharacters: key.$2,
        maxDomNodes: key.$3,
      );
    } on HtmlContentLimitException catch (error, stack) {
      _plainFailure = HtmlDocumentLimitFailure.plainText(
        error,
        source.text,
        key.$2,
      );
      _engine.report_(error, stack, flutterError: false);
    } catch (error, stack) {
      _plainFailure = HtmlDocumentErrorFailure(error, source.text);
      _engine.report_(error, stack);
    }
    return null;
  }

  @override
  bool get remoteImagesLoaded => _consent.granted;

  @override
  bool loadRemoteImages({required bool includeTrackers}) {
    if (!mounted || _consent.granted) return false;
    final config = widget.config;
    final resolver = config.imageResolver.allowingRemoteImages();
    if (resolver == null) return false;
    final ready = _sliver?._reached == true;
    final plan = _plan;
    final changedDarkBackground =
        ready &&
        _consent.adapted &&
        (_consent.deferredBackgrounds > 0 ||
            _hasConsentingBackground(plan, resolver));
    final rebuild =
        ready &&
        (_consent.needsRebuild ||
            changedDarkBackground ||
            (config.blockedImagePlaceholder ==
                    HtmlBlockedImagePlaceholder.hidden &&
                document != null &&
                _mayPrefetchImages(
                  document!,
                  config.copyWith(imageResolver: resolver),
                )));
    _consent.grant(resolver, includeTrackers: includeTrackers);
    plan?.session?.tree.session.imageResolverOverride = resolver.forDocument();
    if (rebuild) {
      _consentReplan = true;
      rebuildChunks();
    } else if (ready) {
      for (final provider in _consent.deferred) {
        _engine.images.prefetch(provider);
      }
      if (plan != null && resolver is DefaultHtmlImageResolver) {
        plan.prefetched = false;
        _prefetchPlan(plan);
      }
    }
    widget.controller?.handleImagesChanged();
    return true;
  }

  bool _hasConsentingBackground(_Plan? plan, HtmlImageResolver resolver) {
    final builder = plan?.builder;
    final root = plan?.session?.parsed.root;
    if (builder == null ||
        root == null ||
        resolver is! DefaultHtmlImageResolver) {
      return false;
    }
    try {
      return builder.hasConsentingBackground(root, resolver);
    } catch (error, stack) {
      _engine.report_(error, stack);
      return false;
    }
  }

  HtmlRenderConfig get _effectiveConfig {
    final config = widget.config;
    final resolver = _consent.resolver;
    return resolver != null && _consentReplan
        ? config.copyWith(imageResolver: resolver)
        : config;
  }

  @override
  int retryFailedImages() => _engine.images.retryFailedImages();

  @override
  Future<bool> captureImageTiles(
    HtmlCaptureSession capture, {
    required bool reportErrors,
  }) async {
    if (!mounted || _pending || _capturing) return false;
    final source = (widget.html, widget._plain, widget.prepared, widget.future);
    final config = widget.config;
    final consentResolver = _consent.resolver;
    bool stillCurrent() =>
        mounted &&
        capture.isActive &&
        config == widget.config &&
        identical(consentResolver, _consent.resolver) &&
        source == (widget.html, widget._plain, widget.prepared, widget.future);
    if (!isMessageLaidOut) {
      // Futures without a completed message return immediately.
      if (widget.future != null && document == null) return false;
      final ready = Completer<void>();
      final complete = ready.complete;
      whenMessageLaidOut(complete);
      try {
        await capture.waitFor(ready.future);
      } finally {
        _layoutRequests.remove(complete);
      }
    }
    if (!mounted || !stillCurrent()) return false;
    final parsed = document;
    final width = _plan?.builder != null
        ? _plan?.width
        : _whole?.width ?? _plan?.width;
    if (parsed == null || width == null || _failure() != null) return false;
    final quoted = HtmlQuotedTextController();
    for (final key in _quotes.keys) {
      if (_quotedTextController.isExpandedKey(key)) {
        quoted.setExpanded(key, true);
      }
    }
    _SliverHtmlEmailState? offscreen;
    final captureConfig = config.copyWith(
      imageResolver: consentResolver,
      imageLoading: HtmlImageLoading.eager,
      fallbackHorizontalPadding: 0,
      selection: const HtmlSelectionConfig(enabled: false),
      clearZoom: true,
      clearOnContentSizeChanged: true,
      clearOnImageReport: true,
      clearOnRenderReport: true,
      clearOnColorDecision: true,
      memoryBudget: const HtmlMemoryBudget(
        maxCachedChunks: 2,
        maxAliveChunks: 0,
      ),
    );
    SliverHtmlEmail._maxCaptureChunks = 0;
    try {
      return await captureHtmlSliver(
        context: context,
        width: width,
        capture: capture,
        stillCurrent: stillCurrent,
        messageExtent: () => offscreen?.scrollExtent,
        hasPendingImages: () =>
            (offscreen?._engine.images.recorder.report.pendingImages ?? 0) > 0,
        build: (scroll) => _CaptureMessage(
          onReady: (state) => offscreen = state,
          child: CustomScrollView(
            controller: scroll,
            primary: false,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            slivers: [
              SliverHtmlEmail.prepared(
                prepared: PreparedHtmlEmail.fromParsed(parsed),
                config: captureConfig,
                quotedTextController: quoted,
              ),
            ],
          ),
        ),
      );
    } catch (error, stack) {
      if (!reportErrors) rethrow;
      if (stillCurrent()) _engine.report_(error, stack, flutterError: false);
      return false;
    } finally {
      quoted.dispose();
    }
  }

  // --- Source ---

  void _sourceChanged() {
    if (!mounted) return;
    setState(() => _epoch++);
  }

  /// The message, once available; starts its preparation.
  ParsedEmail? _document(BuildContext context, double width) {
    final config = widget.config;
    if (widget._plain case final source?) {
      _source?.clear();
      return _parsePlainText(source);
    }
    if (widget.prepared != null || widget.future != null) {
      final source = _source ??= HtmlEmailSourceLoader(
        onChanged: _sourceChanged,
      );
      if (widget.prepared case final prepared?) {
        source.usePrepared(prepared);
      } else {
        source.useFuture(widget.future!);
      }
      return source.email;
    }
    final html = widget.html!;
    final key = backgroundPreparationKey(html, config);
    // Turning the preparation on or off for the message shown (or a
    // threshold change that moves it across) parses nothing again: the
    // message already parsed, or prepared, stays.
    if (_source?.holdsReady(key) ?? false) return _source!.email;
    if (preparesInBackground(html, config) && !_engine.hasParsed(html)) {
      final source = _source ??= HtmlEmailSourceLoader(
        onChanged: _sourceChanged,
      );
      source.prepareInBackground(
        key,
        html,
        config: config,
        hints: HtmlPreparationHints.snapshotOf(
          context,
          config: config,
          width: width,
        ),
        timeout: config.preparation!.timeout,
      );
      return source.email;
    }
    _source?.clear();
    return _engine.parse(html);
  }

  HtmlDocumentFailure? _failure() {
    if (widget._plain != null) return _plainFailure;
    final source = _source;
    if (source != null && source.isActive) {
      final error = source.error;
      if (error == null) return null;
      return switch (error) {
        HtmlContentLimitException() => HtmlDocumentLimitFailure(
          error,
          widget.html ?? '',
          widget.config.maxHtmlCharacters,
        ),
        HtmlPreparationException(:final error, :final plainText) =>
          HtmlDocumentErrorFailure(error, plainText),
        _ => HtmlDocumentErrorFailure(error, ''),
      };
    }
    return _engine.parseFailure;
  }

  bool get _pending => _source?.isActive == true && _source!.isPending;

  // --- Estimates ---

  /// The extent reported before the message is built: [SliverHtmlEmail
  /// .estimatedExtent], or its text set in lines of `baseFontSize` at half
  /// an em per character across [width], plus a line for each block break
  /// (paragraph, line break, division, list item, table row), at least one
  /// line. The text and breaks are counted in the parsed message when there
  /// is one, else in the HTML (outside its tags). Cached per message.
  double _estimate(double width) {
    final declared = widget.estimatedExtent;
    if (declared != null) return declared;
    final config = widget.config;
    final line = config.baseFontSize * (config.defaultLineHeight ?? 1.4);
    final email = _source?.email ?? widget.prepared?.email;
    final (characters, breaks) = _textMeasure(email);
    final perLine = math.max(1.0, width / (config.baseFontSize * 0.5));
    return math.max(line, ((characters / perLine).ceil() + breaks) * line);
  }

  (Object?, (int, int))? _measured;

  (int, int) _textMeasure(ParsedEmail? email) {
    final Object? key = email ?? widget._plain ?? widget.html;
    final known = _measured;
    if (known != null && identical(known.$1, key)) return known.$2;
    final measure = email != null
        ? _measureDom(email.root)
        : widget._plain != null
        ? (
            widget._plain!.text.trim().length,
            '\n'.allMatches(widget._plain!.text).length,
          )
        : _measureSource(widget.html ?? '');
    _measured = (key, measure);
    return measure;
  }

  static const _breakTags = {'p', 'br', 'div', 'li', 'tr', 'h1', 'h2', 'h3'};

  static (int, int) _measureDom(dom.Element root) {
    var characters = 0;
    var breaks = 0;
    final pending = <dom.Node>[root];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is dom.Text) {
        characters += node.data.trim().length;
      } else if (node is dom.Element) {
        if (_breakTags.contains(node.localName)) breaks++;
        pending.addAll(node.nodes);
      }
    }
    return (characters, breaks);
  }

  /// Counts characters outside tags and the block breaks of [html] in one
  /// pass, without parsing it.
  static (int, int) _measureSource(String html) {
    var characters = 0;
    var breaks = 0;
    var inTag = false;
    for (var i = 0; i < html.length; i++) {
      final unit = html.codeUnitAt(i);
      if (inTag) {
        if (unit == 0x3E) inTag = false;
        continue;
      }
      if (unit == 0x3C) {
        inTag = true;
        // `</p`, `<br`, `</div`, `</li`, `</tr`.
        final rest = html.length - i;
        bool at(String tag) =>
            rest > tag.length &&
            html.startsWith(tag, i) &&
            !_isNameUnit(html.codeUnitAt(i + tag.length));
        if (at('</p') || at('<br') || at('</div') || at('</li') || at('</tr')) {
          breaks++;
        }
        continue;
      }
      if (unit > 0x20) characters++;
    }
    return (characters, breaks);
  }

  static bool _isNameUnit(int unit) =>
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x30 && unit <= 0x39);

  // --- Build ---

  @override
  Widget build(BuildContext context) => HtmlEmailLocalizationsScope(
    strings: widget.config.localizations,
    child: HtmlLinkFocusScope(
      enabled: widget.config.accessibility.keyboardNavigation,
      selectionFocusNode: _selectionState?.selectionFocusNode,
      onEdge: _focusAtEdge,
      child: _withFocusEntries(
        _SliverFindScope(
          controller: widget.controller,
          child: HtmlImageConsentScope(
            consent: _consent,
            child: QuoteFoldScope(
              host: _quotes,
              controller: _quotedTextController,
              toggleBuilder: widget.config.quotedText?.toggleBuilder,
              child: _buildMessage(),
            ),
          ),
        ),
      ),
    ),
  );

  HtmlDocumentBoundaryFocusNode? _leadingEntry;
  HtmlDocumentBoundaryFocusNode? _trailingEntry;
  bool _messageHasFocus = false;
  bool _focusEntriesScheduled = false;

  Widget _withFocusEntries(Widget child) {
    if (!widget.config.accessibility.keyboardNavigation || _capturing) {
      return child;
    }
    final leading = _leadingEntry ??= HtmlDocumentBoundaryFocusNode(
      leading: true,
    );
    final trailing = _trailingEntry ??= HtmlDocumentBoundaryFocusNode(
      leading: false,
    );
    return Focus(
      includeSemantics: false,
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        _messageHasFocus = focused;
        scheduleMicrotask(() {
          if (mounted) _updateFocusEntries();
        });
      },
      child: Focus.withExternalFocusNode(
        focusNode: leading,
        includeSemantics: false,
        onFocusChange: (focused) => _onEntryFocus(leading, focused),
        child: Focus.withExternalFocusNode(
          focusNode: trailing,
          includeSemantics: false,
          onFocusChange: (focused) => _onEntryFocus(trailing, focused),
          child: child,
        ),
      ),
    );
  }

  void _onEntryFocus(HtmlDocumentBoundaryFocusNode entry, bool focused) {
    if (!focused || !entry.hasPrimaryFocus) return;
    // Traversal updates may change the focus manager's pending nodes.
    scheduleMicrotask(() {
      if (mounted && entry.hasPrimaryFocus) unawaited(_enterMessage(entry));
    });
  }

  void _updateFocusEntries() {
    final leading = _leadingEntry;
    final trailing = _trailingEntry;
    if (leading == null || trailing == null) return;
    final plan = _plan;
    final candidates =
        plan != null &&
            !_messageHasFocus &&
            widget.config.accessibility.keyboardNavigation
        ? _focusCandidates(plan)
        : const <int>[];
    leading.skipTraversal =
        candidates.isEmpty || plan!.mounted.contains(candidates.first);
    trailing.skipTraversal =
        candidates.isEmpty || plan!.mounted.contains(candidates.last);
  }

  List<int> _focusCandidates(_Plan plan) => plan.focusCandidates ??= [
    for (var index = 0; index < plan.plan.leaves.length; index++)
      if (_mayContainFocus(plan.plan.leaves[index])) index,
  ];

  Future<void> _enterMessage(HtmlDocumentBoundaryFocusNode entry) async {
    final plan = _plan;
    if (plan != null) {
      final candidates = _focusCandidates(plan);
      for (final index in entry.leading ? candidates : candidates.reversed) {
        if (await _focusCandidate(plan, index, entry, forward: entry.leading)) {
          return;
        }
        if (!mounted || !entry.hasPrimaryFocus || !identical(plan, _plan)) {
          return;
        }
      }
    }
    if (!mounted || !entry.hasPrimaryFocus) return;
    if (entry.leading) {
      entry.nextFocus();
    } else {
      entry.previousFocus();
    }
  }

  Widget _buildMessage() {
    final message = _DeferredMessage(
      estimate: _estimate,
      epoch: () => _epoch,
      inputs: _widgetInputs,
      builder: _layout,
      onLayout: _tracksSize ? _messageLayout : null,
      measureLayout: widget.config.onRenderReport != null,
    );
    final zoom = widget.config.zoom;
    return zoom == null
        ? message
        : HtmlSliverZoom(
            config: zoom,
            controller: zoomController,
            direction: widget.config.effectiveDocumentDirection,
            child: message,
          );
  }

  /// What the layout callback reads from the widget: a different value
  /// runs it again.
  Object get _widgetInputs => (
    widget.config,
    widget.html,
    widget._plain,
    widget.prepared,
    widget.future,
    widget.keepAlive,
    widget.estimatedExtent,
    _epoch,
  );

  /// The widget inputs and reach of the last layout callback.
  (Object, _Reach)? _lastCallback;

  Widget _layout(BuildContext context, _Reach reach) {
    // The same inputs and reach again: something the message read through
    // the layout context (a handler's inherited lookup) changed.
    final callback = (_widgetInputs, reach);
    if (callback == _lastCallback) _engine.invalidate();
    _lastCallback = callback;
    _shown = null;
    final requested = _layoutRequests.isNotEmpty;
    if (!reach.prepare && !requested) return const _Nothing();
    final parse = widget.config.onRenderReport != null && _lastDocument == null
        ? (Stopwatch()..start())
        : null;
    final document = _lastDocument = _document(context, reach.width);
    if (parse != null && !_pending) _parseTime = parse.elapsed;
    if (!reach.reached && (!requested || _pending)) return const _Nothing();
    if (_pending) {
      final builder =
          widget.placeholderBuilder ??
          widget.config.preparation?.placeholderBuilder;
      _dropPlan();
      return SliverToBoxAdapter(
        child: builder == null ? const SizedBox.shrink() : builder(context),
      );
    }
    if (_source?.takeErrorToReport() case (final error, final stack)) {
      _engine.report_(error, stack, flutterError: false);
    }
    final failure = _failure();
    if (document == null || failure != null) {
      _dropPlan();
      _engine.images.beginBuild();
      _laidOutForController = true;
      if (requested || _tracksSize) _deliverLayout();
      if (!reach.reached) return const _Nothing();
      _recordFailure(
        failure ?? const HtmlDocumentErrorFailure('No message to render', ''),
      );
      return SliverToBoxAdapter(
        child: _engine.failureWidget(
          context,
          failure ?? const HtmlDocumentErrorFailure('No message to render', ''),
          withSelection: (child) => _selectable(context, child),
        ),
      );
    }
    _shown = document;
    final previous = _plan;
    _engine.update(
      context,
      document,
      builtWidth: previous?.width ?? _whole?.width,
      builtMedia: previous?.media ?? _whole?.media,
    );
    final config = widget.config;
    // Fallback gutters the stylesheet decides alone are sliver padding
    // around the chunks; gutters that need the laid-out text (a side the
    // estimate leaves open) need the whole message, as the view lays it
    // out.
    final gutters = config.overflow != HtmlOverflowStrategy.clip
        ? null
        : config.fallbackHorizontalPadding > 0
        ? _gutters(document, reach.width)
        : EdgeInsets.zero;
    if (!reach.reached) {
      _chunked(
        context,
        reach.width,
        gutters ?? EdgeInsets.zero,
        prefetch: false,
      );
      _laidOutForController = true;
      _deliverLayout();
      return const _Nothing();
    }
    Widget content;
    if (gutters == null) {
      _dropPlan();
      content = _singleChunk(
        context,
        config.overflow == HtmlOverflowStrategy.clip
            ? HtmlSingleChunkReason.fallbackPadding
            : HtmlSingleChunkReason.overflow,
      );
    } else {
      content = _chunked(context, reach.width, gutters);
    }
    _laidOutForController = true;
    if (_tracksSize || requested) {
      _deliverLayout();
    }
    content = HtmlDocumentHostBuilders(config: config, child: content);
    return Directionality(
      textDirection: config.effectiveDocumentDirection,
      child: config.zoom != null
          ? content
          : SliverSemantics(
              container: true,
              explicitChildNodes: true,
              textDirection: config.effectiveDocumentDirection,
              sliver: content,
            ),
    );
  }

  // --- One chunk, built like the view ---

  Widget _singleChunk(BuildContext context, HtmlSingleChunkReason reason) {
    final config = widget.config;
    final inputs = _engine.inputs!;
    Widget body = HtmlImageRoot(
      scope: _engine.images,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _wholeAt(context, constraints.maxWidth, reason),
      ),
    );
    if (config.fallbackHorizontalPadding > 0) {
      final estimator = _estimatorFor(inputs.document);
      body = HtmlFallbackHorizontalPadding(
        padding: config.fallbackHorizontalPadding,
        estimateInsets: estimator.gutterEstimate,
        decisionKey: estimator,
        canvasColor: _engine.canvasColor,
        child: body,
      );
    }
    body = _selectable(context, body, key: _singleSelection);
    body = _SliverFindLayer(
      key: _findLayer,
      segment: 0,
      canvasColor: _engine.canvasColor,
      onScrollNotification: _revealScrollables.note,
      child: body,
    );
    if (config.overflow != HtmlOverflowStrategy.horizontalScroll) {
      body = HtmlInkOverflowScope(child: body);
    }
    return SliverToBoxAdapter(child: HtmlTapTargetBands(child: body));
  }

  Widget _wholeAt(
    BuildContext context,
    double width,
    HtmlSingleChunkReason reason,
  ) {
    final generation = _engine.generation;
    final media = _engine.signatureAt(width);
    final cached = _whole;
    if (cached != null &&
        cached.generation == generation &&
        cached.reason == reason) {
      if (cached.width == width ||
          (!cached.widthDependent &&
              width.isFinite &&
              cached.width.isFinite &&
              media == cached.media)) {
        return cached.widget;
      }
    }
    if (!_capturing) {
      SliverHtmlEmail._planCount++;
      SliverHtmlEmail._lastPlanChunks = 1;
    }
    final watch = widget.config.onRenderReport == null
        ? null
        : (Stopwatch()..start());
    _engine.onFitLayout = watch == null
        ? null
        : (scale, natural) {
            _diagnostics?.fit(scale, natural);
          };
    final built = _engine.buildWhole(context, width);
    _recordBuild(
      built.session,
      watch,
      chunkCount: 1,
      singleChunkReason: reason,
    );
    if (!_capturing) {
      SliverHtmlEmail._debugLastResolverStats = built.session?.resolver.stats;
    } else {
      SliverHtmlEmail._maxCaptureChunks = math.max(
        1,
        SliverHtmlEmail._maxCaptureChunks,
      );
    }
    _didPlan();
    _whole = (
      widget: built.widget,
      generation: generation,
      width: width,
      media: media,
      widthDependent: built.session?.widthDependent ?? true,
      reason: reason,
    );
    return built.widget;
  }

  /// [child] made selectable as the view's text (structured copy), or not
  /// selectable when selection is disabled.
  Widget _selectable(BuildContext context, Widget child, {Key? key}) {
    if (!widget.config.effectiveSelection.enabled) {
      return SelectionContainer.disabled(child: child);
    }
    return HtmlSelectionStructure(key: key, child: child);
  }

  // --- Chunks ---

  void _dropPlan() {
    final plan = _plan;
    if (plan == null) return;
    _plan = null;
    _scheduleFocusEntries();
    for (final index in List.of(plan.cache.keys)) {
      _evict(plan, index);
    }
    final builder = plan.builder;
    if (builder != null) {
      for (var i = 0; i < plan.plan.length; i++) {
        _disposeAll(builder.release(i));
      }
    }
    _engine.disposeRecognizers(plan);
  }

  void _disposeAll(List<GestureRecognizer> recognizers) {
    for (final recognizer in recognizers) {
      recognizer.dispose();
    }
  }

  Widget _chunked(
    BuildContext context,
    double outer,
    EdgeInsets gutters, {
    bool prefetch = true,
  }) {
    final width = math.max(0.0, outer - gutters.horizontal);
    final generation = _engine.generation;
    final media = _engine.signatureAt(width);
    final cached = _plan;
    if (cached != null &&
        cached.generation == generation &&
        cached.gutters == gutters) {
      if (cached.width == width ||
          (!cached.widthDependent && media == cached.media)) {
        cached.setWidth(width);
        if (prefetch) _prefetchPlan(cached);
        return cached.content;
      }
    }
    _dropPlan();
    final task = developer.TimelineTask()..start('HtmlEmail plan');
    try {
      return _newPlan(
        context,
        width,
        generation,
        media,
        gutters,
        prefetch: prefetch,
      ).content;
    } finally {
      task.finish();
    }
  }

  _Plan _newPlan(
    BuildContext context,
    double width,
    int generation,
    HtmlMediaSignature media,
    EdgeInsets gutters, {
    required bool prefetch,
  }) {
    _didPlan();
    if (!_capturing) SliverHtmlEmail._planCount++;
    final watch = widget.config.onRenderReport == null
        ? null
        : (Stopwatch()..start());
    final session = _engine.openSession(context, width);
    if (!_capturing) {
      SliverHtmlEmail._debugLastResolverStats = session.resolver.stats;
    }
    final exhausted = !_completeCascade(session);
    HtmlRootChunkPlan chunks;
    try {
      chunks = session.tree.buildRootChunks(
        session.parsed.root,
        budgetExhausted: exhausted,
      );
    } catch (error, stack) {
      _engine.report_(error, stack);
      chunks = HtmlRootChunkPlan.single(HtmlSingleChunkReason.notAFrame);
    }
    _engine.finishSession(session);
    _recordBuild(
      session,
      watch,
      chunkCount: chunks.length,
      singleChunkReason: chunks.reason,
    );
    final builder = chunks.chunked
        ? (HtmlRootChunkBuilder(chunks, session.tree.session)
            ..onLeafBuilt = _leafBuilt)
        : null;
    if (!_capturing) SliverHtmlEmail._lastPlanChunks = chunks.length;
    late final _Plan plan;
    plan = _plan = _Plan(
      generation: generation,
      width: width,
      media: media,
      session: session,
      plan: chunks,
      builder: builder,
      gutters: gutters,
    )..onLaidOut = () => _laidOut(plan);
    if (builder == null) {
      // One chunk: the whole message, exactly as the view builds it.
      plan.content = _singleChunk(context, chunks.reason!);
      _scheduleUsage();
      return plan;
    }
    if (prefetch) _prefetchPlan(plan);
    plan.onMoved = _engine.images.visibility.markLayout;
    plan.content = DecoratedSliver(
      decoration: BoxDecoration(color: session.canvas),
      // The canvas is painted once, behind the gutters too.
      sliver: _padded(
        gutters,
        SliverMainAxisGroup(
          slivers: [
            // The frame of the image offsets (HtmlImageLoading's decode and
            // release distances): an empty box at the top of the message,
            // moving with it.
            SliverToBoxAdapter(
              child: HtmlImageRoot(
                scope: _engine.images,
                child: const SizedBox.shrink(),
              ),
            ),
            _ChunkList(
              delegate: _ChunkDelegate(this, plan),
              plan: plan,
              state: this,
            ),
          ],
        ),
      ),
    );
    _scheduleUsage();
    return plan;
  }

  void _prefetchPlan(_Plan plan) {
    if (plan.prefetched || _capturing) return;
    plan.prefetched = true;
    final builder = plan.builder;
    final document = plan.session?.parsed;
    final resolver = _consent.resolver ?? widget.config.imageResolver;
    if (builder == null ||
        document == null ||
        (_consent.granted && resolver is! DefaultHtmlImageResolver) ||
        !_mayPrefetchImages(
          document,
          widget.config.copyWith(imageResolver: resolver),
        )) {
      return;
    }
    try {
      _engine.keepRecognizers(plan, builder.prefetchImages(document.root));
    } catch (error, stack) {
      _engine.report_(error, stack);
    }
  }

  static Widget _padded(EdgeInsets gutters, Widget sliver) =>
      gutters == EdgeInsets.zero
      ? sliver
      : SliverPadding(padding: gutters, sliver: sliver);

  /// The estimator of the fallback gutters and what it was made for.
  (Object, HtmlInsetsEstimator)? _estimator;

  /// The estimator of the fallback gutters of [document] under the current
  /// config and inputs; another message, config, appearance or media
  /// environment makes a new one.
  HtmlInsetsEstimator _estimatorFor(ParsedEmail document) {
    final config = widget.config;
    final inputs = _engine.inputs!;
    final key = (document, config, inputs.brightness, _engine.media);
    final known = _estimator;
    if (known != null && known.$1 == key) return known.$2;
    final estimator = HtmlInsetsEstimator(
      document,
      config: config,
      textDirection: config.effectiveDocumentDirection,
      brightness: inputs.brightness ?? Brightness.light,
      media: _engine.media,
    );
    _estimator = (key, estimator);
    return estimator;
  }

  /// The fallback gutters of [document] in a sliver [width] px wide, as
  /// `HtmlEmailView` decides them, when the stylesheet decides them alone
  /// (both sides of the content are known at the widths tried); null when
  /// a side needs the laid-out text.
  EdgeInsets? _gutters(ParsedEmail document, double width) {
    final config = widget.config;
    final gutter = config.fallbackHorizontalPadding;
    if (!width.isFinite || width <= 2 * gutter) return EdgeInsets.zero;
    final estimator = _estimatorFor(document);
    EdgeInsets? missing(double width) {
      final insets = estimator.gutterEstimate(width);
      if (!insets.hasContent) return EdgeInsets.zero;
      final left = insets.left;
      final right = insets.right;
      if (left == null || right == null) return null;
      return EdgeInsets.only(
        left: left <= 0.5 ? gutter : 0,
        right: right <= 0.5 ? gutter : 0,
      );
    }

    final first = missing(width);
    if (first == null || first == EdgeInsets.zero) return first;
    final still = missing(width - first.horizontal);
    if (still == null) return null;
    // Narrowing the viewport can activate responsive author spacing: the
    // message then keeps its width (see HtmlFallbackHorizontalPadding).
    if (first.left > 0 && still.left == 0 ||
        first.right > 0 && still.right == 0) {
      return EdgeInsets.zero;
    }
    return first;
  }

  /// Completes the cascade of [session] in document order into a private
  /// snapshot, adopted when complete (a prepared one is used when its key
  /// matches). Returns false when the selector budget ran out.
  bool _completeCascade(HtmlDocumentSession session) {
    final stylesheet = session.parsed.stylesheet;
    if (stylesheet.isEmpty) return true;
    final resolver = session.resolver;
    final emulated = session.colors.adapt;
    final environment = resolver.mediaEnvironment;
    final signature = HtmlMediaBreakpoints.of(
      stylesheet,
    ).signature(environment);
    for (final cascade
        in widget.prepared?.cascades ??
            _source?.prepared?.cascades ??
            const <CascadeSnapshotData>[]) {
      if (cascade.signature == signature &&
          cascade.brightness == resolver.brightness &&
          cascade.emulated == emulated) {
        return true;
      }
    }
    final config = widget.config;
    final key = (
      stylesheet,
      signature,
      resolver.brightness,
      emulated,
      config.maxCssMatchVisits,
      config.userStyleSheet,
    );
    // Completed before within the budget (planning again after a theme
    // change back, memory pressure or new highlights): the resolvers share
    // its declarations, so the budget holds.
    if (_completedCascades.contains(key)) return true;
    if (!_capturing) SliverHtmlEmail._cascadePassCount++;
    final pass = CascadeSnapshotPass(
      stylesheet: stylesheet,
      media: environment,
      brightness: resolver.brightness,
      emulated: emulated,
      maxVisits: widget.config.maxCssMatchVisits,
      userStyles: session.userStyles,
      documentColorScheme: session.parsed.colorScheme,
      emulatedAttributes: EmailColorTransform.clientDarkMarkers,
    );
    for (final element in cascadeElementsOf(session.parsed)) {
      if (!pass.add(element)) return false;
    }
    pass.finish()?.adoptInto(stylesheet);
    if (_completedCascades.length >= 8) _completedCascades.clear();
    _completedCascades.add(key);
    return true;
  }

  /// The cascades completed within the selector budget by this sliver.
  final _completedCascades = <Object>{};

  void _leafBuilt(int index) {
    if (!_capturing) SliverHtmlEmail._chunkBuildCount++;
    final plan = _plan;
    // Remembered (and released) like the chunks shown.
    if (plan != null && !plan.cache.containsKey(index)) {
      plan.cache[index] = null;
    }
  }

  void _evict(_Plan plan, int index) {
    plan.cache.remove(index);
    final builder = plan.builder;
    if (builder != null) _disposeAll(builder.release(index));
  }

  /// The widget of chunk [index] of [plan], remembered (LRU).
  Widget _chunkWidget(_Plan plan, int index) {
    final known = plan.cache.remove(index);
    if (known != null) {
      plan.cache[index] = known;
      return known;
    }
    final task = developer.TimelineTask()
      ..start('HtmlEmail chunk', arguments: {'index': index});
    Widget built;
    try {
      built = plan.builder!.buildChunk(index);
    } catch (error, stack) {
      _engine.report_(error, stack);
      built = const SizedBox.shrink();
    } finally {
      task.finish();
    }
    plan.cache.remove(index);
    plan.cache[index] = built;
    _trim(plan, keep: index);
    _scheduleUsage();
    return built;
  }

  /// Over the budget, the least recently used chunks that are not shown
  /// (other than [keep]) go, their link recognizers with them.
  void _trim(_Plan plan, {int? keep}) {
    final limit = _budget.maxCachedChunks;
    if (plan.cache.length <= limit) return;
    for (final old in List.of(plan.cache.keys)) {
      if (plan.cache.length <= limit) break;
      if (old == keep || plan.mounted.contains(old)) continue;
      _evict(plan, old);
    }
  }

  // --- Keep-alive ---

  final _visited = <_ChunkViewState>{};
  final _selections = <int, _ChunkSelectionDelegate>{};

  /// A shown chunk stays alive with [HtmlSliverKeepAlive.visited]; the
  /// budget is applied after the frame ([_limitAlive]).
  bool _admitVisited(_ChunkViewState state) {
    if (widget.keepAlive != HtmlSliverKeepAlive.visited) return false;
    _visited.add(state);
    return true;
  }

  bool _limitScheduled = false;

  /// The list laid out [plan]'s chunks: after the frame, the visited chunks
  /// kept alive outside the laid-out range beyond
  /// `HtmlMemoryBudget.maxAliveChunks` are released, farthest first.
  void _messageLayout(Duration elapsed) {
    _layoutTime = elapsed;
    _deliverLayout();
  }

  void _scheduleFocusEntries() {
    if (_leadingEntry == null || _focusEntriesScheduled) return;
    _focusEntriesScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _focusEntriesScheduled = false;
      if (mounted) _updateFocusEntries();
    });
  }

  void _laidOut(_Plan plan) {
    _scheduleFocusEntries();
    if (_limitScheduled || _visited.isEmpty) return;
    _limitScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _limitScheduled = false;
      if (!mounted || !identical(plan, _plan)) return;
      _limitAlive(plan);
    });
  }

  void _limitAlive(_Plan plan) {
    final first = plan.firstLaidOut;
    final last = plan.lastLaidOut;
    if (first == null || last == null) return;
    int distance(_ChunkViewState state) => state.index < first
        ? first - state.index
        : state.index > last
        ? state.index - last
        : 0;
    final offscreen = [
      for (final state in _visited)
        if (distance(state) > 0) state,
    ]..sort((a, b) => distance(b).compareTo(distance(a)));
    var extra = offscreen.length - _budget.maxAliveChunks;
    for (final state in offscreen) {
      if (extra <= 0) break;
      _visited.remove(state);
      // After the frame: the keep-alive may change now.
      state.releaseVisitedNow();
      extra--;
    }
  }

  void _mountedChunk(_Plan plan, int index, bool mounted) {
    if (mounted) {
      plan.mounted.add(index);
      if (_capturing) {
        SliverHtmlEmail._maxCaptureChunks = math.max(
          SliverHtmlEmail._maxCaptureChunks,
          plan.mounted.length,
        );
      }
    } else {
      plan.mounted.remove(index);
      if (identical(plan, _plan)) _trim(plan);
    }
    if (identical(plan, _plan)) {
      widget.controller?.handleSegmentsChanged([index]);
    }
    _scheduleUsage();
  }

  // --- Chunk access (controller) ---

  /// The message last read by the layout callback.
  ParsedEmail? _lastDocument;

  /// The message built by the last layout callback (null while it shows
  /// nothing, a placeholder or a failure).
  ParsedEmail? _shown;

  /// The chunk views inflated now, by index.
  final _views = <int, _ChunkViewState>{};

  RenderObject? get _messageRenderObject =>
      mounted ? context.findRenderObject() : null;

  _RenderDeferredMessage? get _sliver => switch (_messageRenderObject) {
    final _RenderDeferredMessage message => message,
    RenderHtmlSliverZoom(renderedChild: final _RenderDeferredMessage message) =>
      message,
    _ => null,
  };

  double get _visualScale => switch (_messageRenderObject) {
    RenderHtmlSliverZoom(:final revealScale) => revealScale,
    _ => 1,
  };

  @override
  ParsedEmail? get document =>
      _lastDocument ?? _source?.email ?? widget.prepared?.email;

  @override
  int get chunkCount {
    if (_shown == null) return 0;
    return _plan?.plan.length ?? 1;
  }

  @override
  int? chunkIndexOf(dom.Node node) {
    final root = document?.root;
    if (root == null) return null;
    if (!identical(_topOf(node), _topOf(root))) return null;
    final plan = _plan;
    if (plan == null) return 0;
    return plan.plan.chunkIndexOf(node);
  }

  static dom.Node _topOf(dom.Node node) {
    var top = node;
    for (var parent = top.parent; parent != null; parent = parent.parent) {
      top = parent;
    }
    return top;
  }

  @override
  RenderBox? chunkBox(int index) {
    final plan = _plan;
    if (plan == null || plan.builder == null) {
      if (index != 0 || _shown == null) return null;
      final box = _findLayer.currentContext?.findRenderObject();
      return box is RenderBox && box.attached && box.hasSize ? box : null;
    }
    final view = _views[index];
    if (view == null || !view.mounted) return null;
    final box = view.context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  @override
  double? get scrollExtent => _sliver?.geometry?.scrollExtent;

  @override
  void rebuildChunks() {
    if (!mounted) return;
    _engine.invalidate();
    setState(() => _epoch++);
  }

  @override
  Future<void> revealChunk(
    int index, {
    double alignment = 0,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) async {
    // Each round lays out the frame the scroll offset moved to; estimates
    // before the chunk are replaced (and the offset corrected) on the way.
    for (var round = 0; round < 8; round++) {
      final sliver = _sliver;
      if (!mounted || sliver == null || !sliver.attached) return;
      final position = Scrollable.maybeOf(context)?.position;
      final viewport = RenderAbstractViewport.maybeOf(sliver);
      if (position == null || viewport == null) return;
      final box = chunkBox(index);
      final double target;
      if (box != null && _visualScale != 1) {
        final bounds = MatrixUtils.transformRect(
          box.getTransformTo(viewport),
          Offset.zero & box.size,
        );
        target =
            position.pixels +
            bounds.top +
            alignment * (bounds.height - position.viewportDimension);
      } else if (box != null) {
        target = viewport.getOffsetToReveal(box, alignment).offset;
      } else {
        final start = viewport
            .getOffsetToReveal(_messageRenderObject ?? sliver, 0)
            .offset;
        final plan = _plan;
        final within = plan == null || plan.builder == null
            ? 0.0
            : plan.startOf(index);
        // Align only once the target is laid out. Seeking to its leading
        // edge first keeps it inside the viewport if its estimate is short.
        target = start + within * _visualScale;
      }
      final clamped = target
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if (box != null && (clamped - position.pixels).abs() < 0.5) return;
      if (round == 0 && duration != Duration.zero) {
        await position.animateTo(clamped, duration: duration, curve: curve);
      } else {
        position.jumpTo(clamped);
      }
      await SchedulerBinding.instance.endOfFrame;
    }
  }

  @override
  Future<bool> revealNode(dom.Node node, {double alignment = 0}) async {
    for (var round = 0; round < 3; round++) {
      final index = chunkIndexOf(node);
      if (index == null) return false;
      final planned = _plan;
      await revealChunk(index, alignment: alignment);
      if (!mounted) return false;
      // Revealing an unplanned message planned it: find the chunk again.
      if (identical(_plan, planned) && chunkBox(index) != null) return true;
    }
    return chunkIndexOf(node) != null;
  }

  HtmlFragmentRegistry? _fragmentsOf(int index) {
    final builder = _plan?.builder;
    return builder == null
        ? _engine.fragmentTargets
        : builder.fragmentsOf(index);
  }

  bool _fragmentRendered(dom.Element element) {
    final index = chunkIndexOf(element);
    if (index == null) return false;
    final registry = _fragmentsOf(index);
    if (registry?.isRendered(element) == true) return true;
    final session = _plan?.session;
    if (session == null) return _quotes.foldContaining(element) != null;
    final ancestors = <dom.Element>[element];
    final root = session.parsed.root;
    while (!identical(ancestors.last, root)) {
      final parent = ancestors.last.parent;
      if (parent == null) return false;
      if (parent.localName == 'details' &&
          !parent.attributes.containsKey('open') &&
          ancestors.last.localName != 'summary') {
        return false;
      }
      ancestors.add(parent);
    }
    final resolver = session.resolver;
    var inherited = resolver.documentParentStyle(root).inheritedOnly();
    for (final ancestor in ancestors.reversed) {
      final computed = resolver.resolve(ancestor, inherited);
      if (computed.display == CssDisplay.none) return false;
      inherited = computed.inheritedOnly();
    }
    return registry == null ||
        _quotes.foldContaining(element) != null ||
        identical(element, root);
  }

  Future<bool> _revealFragment(
    dom.Element element, {
    required Duration duration,
    required Curve curve,
  }) async {
    final initialIndex = chunkIndexOf(element);
    if (initialIndex == null) return false;
    if (chunkBox(initialIndex) == null && !await revealNode(element)) {
      return false;
    }
    if (!mounted) return false;
    for (var round = 0; round < 9; round++) {
      final index = chunkIndexOf(element);
      if (index == null) return false;
      final key = _quotes.closedFoldContaining(element);
      if (key != null) {
        _quotedTextController.setExpanded(key, true);
        for (var frame = 0; frame < 2; frame++) {
          await SchedulerBinding.instance.endOfFrame;
          if (!mounted) return false;
        }
        continue;
      }
      final registry = _fragmentsOf(index);
      final targetWidget = registry?.widgetOf(element);
      final chunkContext = _views[index]?.context ?? _findLayer.currentContext;
      final target = targetWidget != null && chunkContext?.mounted == true
          ? renderBoxOfWidget(chunkContext!, targetWidget)
          : null;
      if (target != null) {
        await reveal(
          target,
          Offset.zero & target.size,
          mode: HtmlRevealMode.top,
          duration: duration,
          curve: curve,
        );
        return true;
      }
      if (registry?.isAtBottom(element) == true) {
        if (index + 1 < chunkCount) {
          await revealChunk(index + 1, duration: duration, curve: curve);
        } else if (chunkBox(index) case final box?) {
          await reveal(
            box,
            Rect.fromLTWH(0, box.size.height, 0, 0),
            mode: HtmlRevealMode.top,
            duration: duration,
            curve: curve,
          );
        }
        return true;
      }
      return identical(element, document?.root);
    }
    return false;
  }

  Future<bool> _focusAtEdge(TraversalDirection direction) async {
    final focused = FocusManager.instance.primaryFocus;
    final current = focused?.context
        ?.findAncestorStateOfType<_ChunkViewState>();
    final plan = _plan;
    if (current == null || plan == null || plan.builder == null) return false;
    final forward = direction == TraversalDirection.right;
    final indexes = _focusCandidates(plan);
    for (final index in forward ? indexes : indexes.reversed) {
      if ((forward ? index <= current.index : index >= current.index) ||
          chunkBox(index) != null) {
        continue;
      }
      if (await _focusCandidate(plan, index, focused!, forward: forward)) {
        return true;
      }
      if (!mounted || !focused.hasFocus || !identical(plan, _plan)) {
        return false;
      }
    }
    return false;
  }

  Future<bool> _focusCandidate(
    _Plan plan,
    int index,
    FocusNode source, {
    required bool forward,
  }) async {
    if (chunkBox(index) == null) {
      await revealChunk(index, alignment: forward ? 1 : 0);
    }
    if (!mounted || !source.hasFocus || !identical(plan, _plan)) return false;
    final candidates = _views[index]?._focusNode.traversalDescendants;
    if (candidates == null || candidates.isEmpty) return false;
    final order = HtmlDocumentTraversalPolicy().sortDescendants(
      candidates,
      source,
    );
    (forward ? order.first : order.last).requestFocus();
    return true;
  }

  bool _mayContainFocus(HtmlChunkLeaf leaf) {
    final config = widget.config;
    final links = config.links;
    final opensLinks =
        links?.onTap != null ||
        links?.onActivate != null ||
        links?.onSecondaryTap != null ||
        // ignore: deprecated_member_use_from_same_package
        config.onLinkTap != null;
    final autoLinks = opensLinks && config.autoLinkify;
    final pending = leaf.nodes.toList();
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (_quotes.foldContaining(node) != null) return true;
      if (node is dom.Text && autoLinks) {
        if (config.linkDetector != null ||
            const DefaultHtmlLinkDetector().detect(node.data).isNotEmpty) {
          return true;
        }
      } else if (node is dom.Element) {
        final href = node.attributes['href'];
        if ((node.localName == 'a' || node.localName == 'area') &&
            href != null &&
            (opensLinks || config.followFragmentLinks && href.contains('#'))) {
          return true;
        }
        pending.addAll(node.nodes);
      }
    }
    return false;
  }

  // --- Usage ---

  HtmlMemoryUsage? _usage;
  bool _usageScheduled = false;

  int get _debugRecognizerCount =>
      (_plan?.builder?.recognizers.length ?? 0) + _engine.debugRecognizerCount;

  HtmlMemoryUsage get debugUsage {
    final plan = _plan;
    return HtmlMemoryUsage(
      chunks: plan?.plan.length ?? 1,
      builtChunks: plan?.builder?.leafBuilds ?? (plan == null ? 0 : 1),
      cachedChunks: plan?.cache.length ?? 0,
      aliveChunks: plan?.mounted.length ?? 0,
    );
  }

  void _scheduleUsage() {
    if (_usageScheduled || widget.config.memoryBudget?.onUsage == null) {
      return;
    }
    _usageScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _usageScheduled = false;
        if (!mounted) return;
        final usage = debugUsage;
        if (usage == _usage) return;
        _usage = usage;
        try {
          widget.config.memoryBudget?.onUsage?.call(usage);
        } catch (error, stack) {
          _engine.report_(error, stack);
        }
      })
      ..ensureVisualUpdate();
  }
}

/// A sliver that takes no space.
class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) =>
      const SliverToBoxAdapter(child: SizedBox.shrink());
}

// --- Chunk list ---

class _ChunkDelegate extends SliverChildBuilderDelegate {
  _ChunkDelegate(this.state, this.plan)
    : super(
        (context, index) => _ChunkView(
          key: ValueKey(index),
          state: state,
          plan: plan,
          index: index,
        ),
        childCount: plan.plan.length,
        // Chunk widgets are keyed by their index.
        findChildIndexCallback: (key) =>
            key is ValueKey<int> ? key.value : null,
        addRepaintBoundaries: true,
        addAutomaticKeepAlives: true,
        addSemanticIndexes: false,
      );

  final _SliverHtmlEmailState state;
  final _Plan plan;

  @override
  bool shouldRebuild(covariant _ChunkDelegate oldDelegate) =>
      !identical(oldDelegate.plan, plan);

  @override
  double? estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) {
    final leaves = plan.plan.leaves;
    if (leaves.isEmpty) return null;
    // The laid-out chunks, and the others in proportion to their content.
    var total = trailingScrollOffset;
    for (var i = lastIndex + 1; i < leaves.length; i++) {
      total += plan.estimateOf(i);
    }
    return total;
  }
}

/// A [SliverList] that remembers the extents of its laid-out chunks and
/// jumps: a scroll offset far from the chunks laid out starts at the chunk
/// estimated there instead of building every chunk in between.
class _ChunkList extends SliverList {
  const _ChunkList({
    required super.delegate,
    required this.plan,
    required this.state,
  });

  final _Plan plan;
  final _SliverHtmlEmailState state;

  @override
  RenderSliverList createRenderObject(BuildContext context) {
    final element = context as SliverMultiBoxAdaptorElement;
    return _RenderChunkList(childManager: element, plan: plan, state: state);
  }

  @override
  void updateRenderObject(BuildContext context, _RenderChunkList renderObject) {
    renderObject
      ..plan = plan
      ..state = state;
  }
}

typedef _FramePaint = ({
  int depth,
  Object frame,
  Rect rect,
  Color? color,
  Border? border,
});

class _RenderChunkList extends RenderSliverList implements HtmlChunkFillHost {
  _RenderChunkList({
    required super.childManager,
    required this.plan,
    required this.state,
  });

  _Plan plan;
  _SliverHtmlEmailState state;

  /// The frame backgrounds of the chunks ([HtmlChunkFill]), painted before
  /// any chunk, so that no chunk's background covers ink of the chunk
  /// before it.
  final _fills = <RenderHtmlChunkFill>{};

  @override
  void addFill(RenderHtmlChunkFill fill) {
    if (_fills.add(fill)) markNeedsPaint();
  }

  @override
  void removeFill(RenderHtmlChunkFill fill) {
    if (_fills.remove(fill)) markNeedsPaint();
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    bool normalHit(SliverHitTestResult hits) => super.hitTestChildren(
      hits,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
    );
    if (constraints.axis != Axis.vertical) return normalHit(result);
    final down =
        applyGrowthDirectionToAxisDirection(
          constraints.axisDirection,
          constraints.growthDirection,
        ) ==
        AxisDirection.down;
    final position = Offset(
      crossAxisPosition,
      down ? mainAxisPosition : geometry!.paintExtent - mainAxisPosition,
    );
    final candidates = <(RenderHtmlInkOverflowScope, Matrix4, Offset)>[];
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final scope = state._views[indexOf(child)]?.inkScope;
      if (scope == null || !scope.attached || !scope.hasSize) continue;
      final bounds = scope.inkBoundsIn(scope);
      if (bounds == null) continue;
      final transform = scope.getTransformTo(this);
      final inverse = Matrix4.tryInvert(transform);
      if (inverse == null) continue;
      final local = MatrixUtils.transformPoint(inverse, position);
      if (!scope.size.contains(local) && bounds.contains(local)) {
        candidates.add((scope, transform, local));
      }
    }
    if (candidates.isEmpty) return normalHit(result);
    final original = SliverHitTestResult();
    normalHit(original);
    if (HtmlTapTargetBands.hasTapAction(original.path)) {
      return normalHit(result);
    }
    final boxes = BoxHitTestResult.wrap(result);
    for (final (scope, transform, local) in candidates) {
      if (boxes.addWithOutOfBandPosition(
        paintTransform: transform,
        hitTest: (hits) => scope.hitTestOverflow(hits, local),
      )) {
        return true;
      }
    }
    return normalHit(result);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_fills.isNotEmpty && firstChild != null) _paintFills(context, offset);
    super.paint(context, offset);
  }

  void _paintFills(PaintingContext context, Offset offset) {
    // The chunks painted now, and where.
    final painted = <RenderBox, Offset>{};
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final main = childMainAxisPosition(child);
      final extent = paintExtentOf(child);
      if (main < constraints.remainingPaintExtent && main + extent > 0) {
        painted[child] = offset + Offset(childCrossAxisPosition(child), main);
      }
    }
    final fills = <_FramePaint>[];
    for (final fill in _fills) {
      if (!fill.attached || !fill.hasSize) continue;
      RenderObject node = fill;
      while (node.parent != null && !identical(node.parent, this)) {
        node = node.parent!;
      }
      final at = painted[node];
      if (at == null || node is! RenderBox) continue;
      final rect = MatrixUtils.transformRect(
        fill.getTransformTo(node),
        fill.fillRect,
      );
      fills.add((
        depth: fill.frameDepth,
        frame: fill.frame,
        rect: rect.shift(at),
        color: fill.color,
        border: fill.border,
      ));
    }
    if (fills.isEmpty) return;
    fills.sort((a, b) {
      final depth = a.depth.compareTo(b.depth);
      return depth != 0 ? depth : a.rect.top.compareTo(b.rect.top);
    });
    // The parts of one frame in consecutive chunks are one rectangle, as
    // the view paints it: two edges meeting between pixels would each be
    // anti-aliased and leave a lighter row.
    final merged = <_FramePaint>[];
    for (final fill in fills) {
      if (merged.isNotEmpty) {
        final previous = merged.last;
        final rect = previous.rect;
        if (identical(previous.frame, fill.frame) &&
            previous.color == fill.color &&
            (rect.left - fill.rect.left).abs() < 0.01 &&
            (rect.right - fill.rect.right).abs() < 0.01 &&
            (rect.bottom - fill.rect.top).abs() < 0.01) {
          final border = previous.border ?? fill.border;
          merged.last = (
            depth: previous.depth,
            frame: previous.frame,
            rect: rect.expandToInclude(fill.rect),
            color: previous.color,
            border: border == null
                ? null
                : Border(
                    left: border.left,
                    right: border.right,
                    top: previous.border?.top ?? BorderSide.none,
                    bottom: fill.border?.bottom ?? BorderSide.none,
                  ),
          );
          continue;
        }
      }
      merged.add(fill);
    }
    final canvas = context.canvas;
    final paint = Paint();
    for (final frame in merged) {
      if (frame.color case final color?) {
        canvas.drawRect(frame.rect, paint..color = color);
      }
      frame.border?.paint(canvas, frame.rect);
    }
  }

  @override
  void performLayout() {
    _jumpIfFar();
    // The first chunk laid out before this layout, and where.
    final anchor = firstChild;
    final anchorOffset = anchor == null ? null : childScrollOffset(anchor);
    super.performLayout();
    if (_keepAnchorInPlace(anchor, anchorOffset)) return;
    if (_keepContentAtFirstChunk()) return;
    var child = firstChild;
    while (child != null) {
      if (child.hasSize) plan.setExtent(indexOf(child), paintExtentOf(child));
      child = childAfter(child);
    }
    final first = firstChild;
    final firstAt = first == null
        ? null
        : (indexOf(first), childScrollOffset(first) ?? 0.0);
    if (firstAt != plan.lastFirst) {
      plan.lastFirst = firstAt;
      plan.onMoved?.call();
    }
    plan
      ..firstLaidOut = firstChild == null ? null : indexOf(firstChild!)
      ..lastLaidOut = lastChild == null ? null : indexOf(lastChild!)
      ..onLaidOut?.call();
  }

  /// Scrolling up to the first chunk, [RenderSliverList] may find that the
  /// chunks it inserted before [anchor] (the first chunk laid out before,
  /// at [anchorOffset], a place the estimates gave) leave room at the start
  /// of the message. It then puts the first chunk at the start and the
  /// chunks after it right after it, without correcting the scroll offset,
  /// so the content on screen moved by the error of the estimates. This
  /// corrects the scroll offset by the distance [anchor] moved, so the
  /// content on screen stays where it is. Returns whether it did.
  bool _keepAnchorInPlace(RenderBox? anchor, double? anchorOffset) {
    if (anchor == null ||
        anchorOffset == null ||
        geometry?.scrollOffsetCorrection != null ||
        !identical(anchor.parent, this)) {
      return false;
    }
    final data = anchor.parentData! as SliverMultiBoxAdaptorParentData;
    final offset = data.layoutOffset;
    if (data.keptAlive || offset == null) return false;
    final moved = offset - anchorOffset;
    if (moved.abs() <= precisionErrorTolerance) return false;
    geometry = SliverGeometry(scrollOffsetCorrection: moved);
    return true;
  }

  /// After scrolling up to the first chunk, whose place came from the
  /// estimates of the chunks above the ones laid out (a jump), the first
  /// chunk is not at the start of the message. [RenderSliverList] moves it
  /// there and corrects the scroll offset by the scroll offset, or not at
  /// all, so the content on screen moved by the error of the estimates.
  /// This moves the chunks laid out with it and corrects the scroll offset
  /// by the same distance, so the content on screen stays where it is.
  /// Returns whether it did.
  bool _keepContentAtFirstChunk() {
    final first = firstChild;
    if (first == null || indexOf(first) != 0 || !first.hasSize) return false;
    final correction = geometry?.scrollOffsetCorrection;
    // The offset the list lays its children out from (the cache region's
    // start).
    final scrollOffset = constraints.scrollOffset + constraints.cacheOrigin;
    if (correction != null &&
        (correction + scrollOffset).abs() > precisionErrorTolerance) {
      return false;
    }
    // Where the first chunk is, or was before the list put it at the
    // start: the chunks after it are where the estimates put them.
    var was = childScrollOffset(first) ?? 0;
    final next = childAfter(first);
    if (was.abs() <= precisionErrorTolerance && next != null) {
      final nextOffset = childScrollOffset(next);
      if (nextOffset != null) was = nextOffset - paintExtentOf(first);
    }
    if (was.abs() <= precisionErrorTolerance) return false;
    for (RenderBox? child = first; child != null; child = childAfter(child)) {
      final data = child.parentData! as SliverMultiBoxAdaptorParentData;
      data.layoutOffset = identical(child, first)
          ? 0.0
          : data.layoutOffset! - was;
    }
    geometry = SliverGeometry(scrollOffsetCorrection: -was);
    return true;
  }

  /// Starts at the chunk estimated at the scroll offset when it is more
  /// than a viewport away from the chunks laid out.
  void _jumpIfFar() {
    final c = constraints;
    final count = plan.plan.length;
    if (count < 2) return;
    final target = math.max(0.0, c.scrollOffset + c.cacheOrigin);
    final far = c.viewportMainAxisExtent + c.remainingCacheExtent;
    var children = 0;
    final first = firstChild;
    if (first != null) {
      final last = lastChild!;
      final start = childScrollOffset(first);
      final end = childScrollOffset(last);
      if (start == null || end == null || !last.hasSize) return;
      if (target <= end + paintExtentOf(last) + far && target + far >= start) {
        return;
      }
      for (var child = first; ; child = childAfter(child)!) {
        children++;
        if (identical(child, last)) break;
      }
    } else if (target <= far) {
      return;
    }
    final (index, offset) = plan.chunkAt(target);
    if (children > 0) collectGarbage(children, 0);
    addInitialChild(index: index, layoutOffset: offset);
  }
}

// --- One chunk ---

class _ChunkView extends StatefulWidget {
  const _ChunkView({
    super.key,
    required this.state,
    required this.plan,
    required this.index,
  });

  final _SliverHtmlEmailState state;
  final _Plan plan;
  final int index;

  @override
  State<_ChunkView> createState() => _ChunkViewState();
}

class _ChunkViewState extends State<_ChunkView>
    with AutomaticKeepAliveClientMixin {
  int get index => widget.index;
  bool _visited = false;
  bool _selected = false;
  bool _focused = false;
  final _focusNode = FocusNode(debugLabel: 'HTML message chunk');

  final _inkKey = GlobalKey();

  RenderHtmlInkOverflowScope? get inkScope =>
      _inkKey.currentContext?.findRenderObject() as RenderHtmlInkOverflowScope?;
  @override
  bool get wantKeepAlive => _visited || _selected || _focused;

  @override
  void initState() {
    super.initState();
    widget.state._mountedChunk(widget.plan, index, true);
    widget.state._views[index] = this;
    _visited = widget.state._admitVisited(this);
  }

  @override
  void didUpdateWidget(covariant _ChunkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new plan (or a moved index) keeps this element: it is mounted in
    // the new plan now.
    if (!identical(oldWidget.plan, widget.plan) ||
        oldWidget.index != widget.index) {
      final state = widget.state;
      if (identical(state._views[oldWidget.index], this)) {
        state._views.remove(oldWidget.index);
      }
      state._mountedChunk(oldWidget.plan, oldWidget.index, false);
      state._mountedChunk(widget.plan, index, true);
      state._views[index] = this;
    }
  }

  @override
  void dispose() {
    if (identical(widget.state._views[index], this)) {
      widget.state._views.remove(index);
    }
    widget.state._visited.remove(this);
    widget.state._mountedChunk(widget.plan, index, false);
    _focusNode.dispose();
    super.dispose();
  }

  /// Stops keeping this chunk alive for having been shown. Called after
  /// the frame: chunks are admitted while the list lays its children out,
  /// and a keep-alive must not flip back within that frame.
  void releaseVisitedNow() {
    if (!_visited) return;
    _visited = false;
    if (mounted) updateKeepAlive();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  void _selectionChanged(bool selected) {
    if (selected == _selected) return;
    _selected = selected;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = widget.state;
    Widget chunk = ClipRect(
      clipper: const _HorizontalClip(),
      child: HtmlInkOverflowScope(
        key: _inkKey,
        child: HtmlTapTargetBands(
          child: state._chunkWidget(widget.plan, index),
        ),
      ),
    );
    if (!state.widget.config.effectiveSelection.enabled) {
      chunk = SelectionContainer.disabled(child: chunk);
    } else {
      chunk = _ChunkSelection(
        state: state,
        index: index,
        onSelected: _selectionChanged,
        child: chunk,
      );
    }
    return Focus(
      focusNode: _focusNode,
      includeSemantics: false,
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused == _focused) return;
        _focused = focused;
        updateKeepAlive();
      },
      child: _SliverFindLayer(
        segment: index,
        canvasColor: state._engine.canvasColor,
        onScrollNotification: state._revealScrollables.note,
        child: chunk,
      ),
    );
  }
}

class _SliverFindScope extends InheritedWidget {
  const _SliverFindScope({required this.controller, required super.child});
  final HtmlEmailController? controller;

  @override
  bool updateShouldNotify(_SliverFindScope oldWidget) =>
      oldWidget.controller != controller;
}

class _SliverFindLayer extends StatelessWidget {
  const _SliverFindLayer({
    super.key,
    required this.segment,
    required this.canvasColor,
    required this.onScrollNotification,
    required this.child,
  });
  final int segment;
  final ValueListenable<Color?> canvasColor;
  final void Function(Notification) onScrollNotification;
  final Widget child;

  @override
  Widget build(BuildContext context) => HtmlFindHighlightLayer(
    highlights: context
        .dependOnInheritedWidgetOfExactType<_SliverFindScope>()
        ?.controller
        ?.highlights,
    canvasColor: canvasColor,
    segment: segment,
    onScrollNotification: onScrollNotification,
    child: child,
  );
}

/// Clips horizontally only: a chunk's content may paint above and below
/// it (into its neighbours, as in the whole message).
class _HorizontalClip extends CustomClipper<Rect> {
  const _HorizontalClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -size.height - 1e5, size.width, 2 * size.height + 1e5);

  @override
  bool shouldReclip(covariant _HorizontalClip oldClipper) => false;
}

// --- Selection across chunks ---

class _ChunkSelection extends StatefulWidget {
  const _ChunkSelection({
    required this.state,
    required this.index,
    required this.onSelected,
    required this.child,
  });

  final _SliverHtmlEmailState state;
  final int index;
  final ValueChanged<bool> onSelected;
  final Widget child;

  @override
  State<_ChunkSelection> createState() => _ChunkSelectionState();
}

class _ChunkSelectionState extends State<_ChunkSelection> {
  late final _delegate = _ChunkSelectionDelegate(widget.state, widget.index)
    ..addListener(_changed);

  void _changed() => widget.onSelected(_delegate.value.hasSelection);

  @override
  void initState() {
    super.initState();
    widget.state._selections[widget.index] = _delegate;
  }

  @override
  void dispose() {
    if (identical(widget.state._selections[widget.index], _delegate)) {
      widget.state._selections.remove(widget.index);
    }
    _delegate
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (SelectionContainer.maybeOf(context) == null) return widget.child;
    return SelectionContainer(delegate: _delegate, child: widget.child);
  }
}

/// [HtmlSelectionDelegate] for one chunk: its copied text starts with the
/// separator the whole message would put between the text of the chunk
/// before and its own.
class _ChunkSelectionDelegate extends HtmlSelectionDelegate {
  _ChunkSelectionDelegate(this.state, this.index);

  final _SliverHtmlEmailState state;
  final int index;

  /// The first or last selectable with selected text, and that text.
  (Selectable, String)? _edge({required bool first}) {
    final list = first ? selectables : selectables.reversed;
    for (final selectable in list) {
      final content = selectable.getSelectedContent();
      if (content == null) continue;
      final text = withoutSelectionFillers(content.plainText);
      if (text.isNotEmpty) return (selectable, text);
    }
    return null;
  }

  String? _ownText() => super.getSelectedContent()?.plainText;

  @override
  SelectedContent? getSelectedContent() {
    final own = super.getSelectedContent();
    if (own == null || own.plainText.isEmpty) return own;
    final adjoining = <Object>[];
    for (var i = index - 1; i >= 0; i--) {
      final previous = state._selections[i];
      if (previous == null) break;
      adjoining.add(previous);
      final previousText = previous._ownText();
      if (previousText == null || previousText.isEmpty) continue;
      final before = previous._edge(first: false);
      final after = _edge(first: true);
      if (before == null || after == null) break;
      var separator = HtmlSelectionDelegate.separatorBetween(
        before.$1,
        after.$1,
        scope: this,
        adjoiningScopes: adjoining,
      );
      if (separator == '\t' &&
          (before.$2.contains('\n') || after.$2.contains('\n'))) {
        separator = before.$2.contains('\n\n') || after.$2.contains('\n\n')
            ? '\n\n'
            : '\n';
      }
      if (separator.startsWith('\n') && previousText.endsWith('\n')) {
        separator = separator.substring(1);
      }
      return SelectedContent(plainText: '$separator${own.plainText}');
    }
    return own;
  }
}

// --- Message-level deferral ---

class _DeferredMessage extends AbstractLayoutBuilder<_Reach> {
  const _DeferredMessage({
    required this.estimate,
    required this.epoch,
    required this.inputs,
    required this.builder,
    this.onLayout,
    this.measureLayout = false,
  });

  final double Function(double width) estimate;
  final void Function(Duration elapsed)? onLayout;
  final bool measureLayout;
  final int Function() epoch;

  /// The widget's inputs: the callback runs again only when they change
  /// (or the reach, or a dependency of the layout context).
  final Object inputs;

  @override
  bool updateShouldRebuild(_DeferredMessage oldWidget) =>
      oldWidget.inputs != inputs;

  @override
  final Widget Function(BuildContext context, _Reach reach) builder;

  @override
  _RenderDeferredMessage createRenderObject(BuildContext context) =>
      _RenderDeferredMessage(estimate, epoch, onLayout, measureLayout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDeferredMessage renderObject,
  ) {
    renderObject
      ..estimate = estimate
      ..epoch = epoch
      ..onLayout = onLayout
      ..measureLayout = measureLayout;
  }
}

class _RenderDeferredMessage extends RenderSliver
    with
        RenderObjectWithChildMixin<RenderSliver>,
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<_Reach, RenderSliver> {
  _RenderDeferredMessage(
    this.estimate,
    this.epoch,
    this.onLayout,
    this.measureLayout,
  );

  double Function(double width) estimate;
  int Function() epoch;
  void Function(Duration elapsed)? onLayout;
  bool measureLayout;

  bool _reached = false;
  bool _prepare = false;
  double? _lastExtent;
  int? _epochSeen;

  /// Whether the last layout found the viewport past the message's end.
  bool _wasAbove = false;

  @override
  _Reach get layoutInfo => (
    width: constraints.crossAxisExtent,
    prepare: _prepare,
    reached: _reached,
  );

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! SliverPhysicalParentData) {
      child.parentData = SliverPhysicalParentData();
    }
  }

  /// Whether the sliver lies within one viewport of the cache region.
  bool _near(SliverConstraints c, double extent) {
    if (c.remainingCacheExtent > 0) {
      return c.scrollOffset + c.cacheOrigin - c.viewportMainAxisExtent < extent;
    }
    // After the cache region: how far after the viewport the message
    // starts, against the default cache extent plus one viewport.
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport is! RenderViewportBase) return false;
    final pixels = viewport.offset.hasPixels ? viewport.offset.pixels : 0.0;
    final start = c.precedingScrollExtent;
    return start - (pixels + c.viewportMainAxisExtent) <=
        RenderAbstractViewport.defaultCacheExtent + c.viewportMainAxisExtent;
  }

  @override
  void performLayout() {
    final c = constraints;
    assert(_checkDirection(c));
    final estimate = _lastExtent ?? this.estimate(c.crossAxisExtent);
    if (!_reached &&
        c.remainingCacheExtent > 0 &&
        c.scrollOffset + c.cacheOrigin < estimate) {
      _reached = true;
    }
    if (!_prepare) _prepare = _reached || _near(c, estimate);
    runLayoutCallback();
    final child = this.child;
    if (!_reached || child == null) {
      geometry = _estimated(c, estimate);
      _wasAbove =
          c.scrollOffset > 0 &&
          c.scrollOffset >= estimate - precisionErrorTolerance;
      return;
    }
    final watch = measureLayout ? (Stopwatch()..start()) : null;
    child.layout(c, parentUsesSize: true);
    final g = child.geometry!;
    if (g.scrollOffsetCorrection != null) {
      geometry = g;
      return;
    }
    final epoch = this.epoch();
    final changed = epoch != _epochSeen;
    _epochSeen = epoch;
    final previous = _lastExtent ?? estimate;
    _lastExtent = g.scrollExtent;
    // A message that was wholly above the viewport changes extent when
    // its estimates are replaced or refined (its chunk list starting at
    // another chunk, the known extents of its chunks growing): nothing of
    // it is visible, so the content after it must not move. (A jump past
    // the estimated end of a message lands inside it: no correction.)
    final pastPrevious =
        c.scrollOffset > 0 &&
        c.scrollOffset >= previous - precisionErrorTolerance;
    final above = _wasAbove && pastPrevious;
    // Corrected, the message stays above the viewport.
    _wasAbove =
        pastPrevious ||
        (c.scrollOffset > 0 &&
            c.scrollOffset >= g.scrollExtent - precisionErrorTolerance);
    if ((changed && c.scrollOffset > 0 || above) &&
        (g.scrollExtent - previous).abs() > precisionErrorTolerance) {
      // The real extent replaces the estimate above the viewport: keep the
      // content after the message where it is.
      geometry = SliverGeometry(
        scrollOffsetCorrection: g.scrollExtent - previous,
      );
      return;
    }
    geometry = g;
    onLayout?.call(watch?.elapsed ?? Duration.zero);
  }

  bool _directionReported = false;

  /// Reports (once, in debug builds) a scroll view that does not scroll
  /// down; the message is laid out anyway.
  bool _checkDirection(SliverConstraints c) {
    final direction = applyGrowthDirectionToAxisDirection(
      c.axisDirection,
      c.growthDirection,
    );
    if (direction != AxisDirection.down && !_directionReported) {
      _directionReported = true;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: FlutterError(
            'SliverHtmlEmail only supports scroll views that scroll down '
            '(AxisDirection.down, growing forward); this one lays it out '
            '$direction.',
          ),
          library: 'flutter_native_html',
        ),
      );
    }
    return true;
  }

  SliverGeometry _estimated(SliverConstraints c, double extent) {
    final paintExtent = calculatePaintOffset(c, from: 0, to: extent);
    final cacheExtent = calculateCacheOffset(c, from: 0, to: extent);
    return SliverGeometry(
      scrollExtent: extent,
      paintExtent: paintExtent,
      cacheExtent: cacheExtent,
      maxPaintExtent: extent,
      hasVisualOverflow: false,
    );
  }

  bool get _childLaidOut => _reached && child?.geometry != null;

  @override
  double childMainAxisPosition(RenderObject child) => 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {}

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_childLaidOut && child!.geometry!.visible) {
      context.paintChild(child!, offset);
    }
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) =>
      _childLaidOut &&
      child!.geometry!.hitTestExtent > 0 &&
      child!.hitTest(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );
}

/// Scrolls the sliver to destinations within the message.
class _SliverFragmentNavigator implements HtmlFragmentNavigator {
  _SliverFragmentNavigator(this.state);

  final _SliverHtmlEmailState state;

  HtmlFragmentTarget? _target(String fragment) {
    if (!state.mounted) return null;
    final root = state.document?.root;
    if (root == null) return null;
    return resolveHtmlFragmentIn(
      fragment,
      HtmlFragmentIndex.of(root).elements,
      isRendered: state._fragmentRendered,
    );
  }

  @override
  bool canNavigateTo(String fragment) =>
      state.widget.config.followFragmentLinks && _target(fragment) != null;

  @override
  Future<bool> navigateTo(String fragment) => navigate(fragment);

  Future<bool> navigate(
    String fragment, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) async {
    switch (_target(fragment)) {
      case null:
        return false;
      case HtmlFragmentTop():
        await state.scrollToTop(duration: duration, curve: curve);
        return true;
      case HtmlFragmentElement(:final element):
        return state._revealFragment(element, duration: duration, curve: curve);
    }
  }
}

/// Whether planning [email] under [config] should walk the message for
/// the images to fetch ahead ([HtmlRootChunkBuilder.prefetchImages]): it
/// resolves every element's style, the larger part of a plan. Not when
/// the message references no image at all (no `<img>`, no `background`
/// attribute, no `url()` or `image-set()` in its CSS, the user style sheet
/// or a style hook), nor when the package's resolver blocks every remote
/// image: inline and attached images then load as their chunks build.
bool _mayPrefetchImages(ParsedEmail email, HtmlRenderConfig config) {
  final resolver = config.imageResolver;
  if (resolver is DefaultHtmlImageResolver &&
      resolver.effectiveRemoteImages.mode == HtmlRemoteImageMode.block) {
    return false;
  }
  if (config.customStylesBuilder != null) return true;
  // A superset: escapes (`u\rl(`) and image functions count too.
  bool images(String css) {
    final lower = css.toLowerCase();
    return lower.contains('url') ||
        lower.contains('image') ||
        lower.contains(r'\');
  }

  if (config.userStyleSheet case final css? when images(css)) return true;
  for (final rule in email.stylesheet.rules) {
    for (final value in rule.declarations.values.values) {
      if (images(value)) return true;
    }
  }
  final pending = <dom.Element>[email.root];
  while (pending.isNotEmpty) {
    final element = pending.removeLast();
    if ((element.localName ?? '').toLowerCase() == 'img') return true;
    final attributes = element.attributes;
    if (attributes.containsKey('background')) return true;
    if (attributes['style'] case final style? when images(style)) return true;
    pending.addAll(element.children);
  }
  return false;
}

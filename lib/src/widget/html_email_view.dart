import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoAdaptiveTextSelectionToolbar,
        CupertinoLocalizations,
        cupertinoTextSelectionHandleControls;
import 'package:flutter/foundation.dart' show internal;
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

import '../accessibility/document_accessibility.dart';
import '../analysis/html_document_insets.dart';
import '../analysis/html_plain_text.dart' show extractHtmlPlainText;
import '../analysis/html_render_report.dart';
import '../analysis/media_breakpoints.dart';
import '../config/html_image_report.dart';
import '../config/html_render_config.dart';
import '../css/style_resolver.dart';
import '../images/image_view_scope.dart';
import '../images/image_visibility.dart';
import '../parsing/html_email_parser.dart';
import '../plain_text/html_plain_text.dart';
import '../preparation/prepare_html_email.dart';
import '../rendering/builder/fragment_registry.dart';
import '../rendering/builder/render_diagnostics.dart';
import '../rendering/fragment_targets.dart';
import '../rendering/layout/block_overflow_scroll.dart'
    show htmlBlockScrollersUpgrading;
import '../rendering/layout/inline_selection.dart';
import '../rendering/layout/layout_nesting.dart';
import 'controller/capture.dart';
import 'controller/find_document.dart';
import 'controller/content_size.dart';
import 'controller/find_highlight.dart';
import 'controller/fragment_navigation.dart';
import 'controller/image_consent.dart';
import 'controller/reveal.dart';
import 'desktop/selection_autoscroll.dart';
import 'desktop/text_cursor_region.dart';
import 'fallback_horizontal_padding.dart';
import 'html_document_engine.dart';
import 'html_email_controller.dart';
import 'html_email_source.dart';
import 'html_email_zoom.dart';
import 'html_ink_overflow.dart';
import 'html_quoted_text_controller.dart';
import 'quote_fold_scope.dart';

/// A native (no-WebView) widget that renders an HTML email body.
///
/// Pipeline: parse + sanitize → resolve CSS (inline + `<style>`) → build a
/// Flutter widget tree of paragraphs, lists, tables and inline images. Remote
/// images are blocked by default; links are surfaced through
/// [HtmlRenderConfig.links] rather than opened automatically (links into
/// the message scroll there, see [HtmlRenderConfig.followFragmentLinks]).
///
/// Place it inside a width-bounded parent (e.g. a `ListView`, `Padding`, or
/// `SizedBox`); it sizes its height to content. Under an unbounded width
/// (a `Row` or horizontal list) it lays the message out at the screen width,
/// at most 600 logical px. It answers intrinsic size queries (`AlertDialog`,
/// `IntrinsicHeight`) from its last layout.
///
/// The built message is cached: a parent rebuild with an equal
/// [HtmlRenderConfig] (see its `==`) reuses it, and so does a width change that
/// crosses no `@media` breakpoint when nothing else depends on the width.
/// The message's `@media` queries also see the host's [MediaQuery] (height,
/// pixel ratio, reduced motion, high contrast) and the platform's pointer,
/// overridable through [HtmlRenderConfig.mediaFeatures]; a change to one of
/// those rebuilds the message only when a query result changes.
/// Exceptions thrown while rendering are reported through
/// [FlutterError.reportError] and [HtmlRenderConfig.onError], and the view
/// shows [HtmlRenderConfig.errorBuilder] or the message's plain text instead.
/// A message rejected by a parse limit is passed to
/// [HtmlRenderConfig.onError] as its [HtmlContentLimitException], and the
/// view shows [HtmlRenderConfig.contentLimitBuilder], or
/// [HtmlRenderConfig.contentLimitMessage] followed by the message's plain
/// text. [HtmlRenderConfig.onRenderReport] receives what happened.
///
/// ## Controller
///
/// An [HtmlEmailController] passed as [controller] drives the view from
/// outside: find in the message with highlights
/// ([HtmlEmailController.find]), scrolling to a fragment or the top,
/// select all and copy, the content size, showing the message's remote
/// images without rebuilding it, retrying failed images and capturing the
/// message as images. A controller drives one view at a time; attaching
/// one never rebuilds the message.
class HtmlEmailView extends StatefulWidget {
  /// Renders the raw HTML email body [html].
  const HtmlEmailView({
    super.key,
    required this.html,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
    this.controller,
    this.quotedTextController,
  }) : document = null,
       prepared = null,
       future = null,
       placeholderBuilder = null,
       plainText = null,
       plainTextFormat = HtmlPlainTextFormat.fixed,
       plainTextDelSp = false,
       plainTextStyle = const HtmlPlainTextStyle();

  /// Renders an already parsed/sanitized document. Useful when the host caches
  /// preparation outside frequent widget rebuilds.
  ///
  /// Parsing limits and sanitization are applied by [HtmlEmailParser], not
  /// repeated from [config]. Treat the document DOM as immutable after parsing;
  /// prepare a new document when changing content or its sanitization policy.
  /// [HtmlEmailView.prepared] also takes a message whose CSS cascade was
  /// computed ahead (on a background isolate, [prepareHtmlEmail]).
  const HtmlEmailView.document({
    super.key,
    required this.document,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
    this.controller,
    this.quotedTextController,
  }) : html = '',
       prepared = null,
       future = null,
       placeholderBuilder = null,
       plainText = null,
       plainTextFormat = HtmlPlainTextFormat.fixed,
       plainTextDelSp = false,
       plainTextStyle = const HtmlPlainTextStyle();

  /// Renders the `text/plain` body [text] (see [parsePlainTextEmail]).
  ///
  /// [text] is decoded Unicode: parsing the MIME message, and decoding its
  /// charset and transfer encoding, is the host's job. Take [format] and
  /// [delSp] from the body part's `Content-Type` with
  /// [HtmlPlainTextFormat.fromContentType]. Lines are kept as sent
  /// (`format=fixed`) or reflowed per RFC 3676 (`format=flowed`), `>`
  /// quote levels are drawn with Thunderbird-style coloured bars, the
  /// signature is dimmed ([style]), and URLs, e-mail addresses and bare
  /// domains are linked through [HtmlRenderConfig.autoLinkify] and
  /// [HtmlRenderConfig.linkDetector], reported through
  /// [HtmlRenderConfig.links] with `isAutoDetected` set. The text never
  /// becomes markup: `<b>` shows as typed.
  ///
  /// The message renders like an HTML one: font size, line height and
  /// text colour come from [config], and selection, zoom, the overflow
  /// strategies, [HtmlRenderConfig.fallbackHorizontalPadding], text
  /// scaling, dark mode (the document declares `color-scheme: light dark`,
  /// so dark hosts get the dark bar palette on
  /// [HtmlRenderConfig.darkBackgroundColor]) and [HtmlRenderConfig.quotedText]
  /// (folding the exact quote, forward and signature sections) work as
  /// for HTML. Custom handlers for `div` and `blockquote` apply to its text
  /// blocks and quote levels.
  ///
  /// The text is converted once per text, [format], [delSp], [style] and
  /// parse limits; a text over [HtmlRenderConfig.maxHtmlCharacters] or
  /// [HtmlRenderConfig.maxDomNodes] reaches
  /// [HtmlRenderConfig.contentLimitBuilder], and
  /// [HtmlRenderConfig.errorBuilder] receives the original text.
  const HtmlEmailView.plainText(
    String text, {
    super.key,
    HtmlPlainTextFormat format = HtmlPlainTextFormat.fixed,
    bool delSp = false,
    HtmlPlainTextStyle style = const HtmlPlainTextStyle(),
    this.config = const HtmlRenderConfig(),
    this.zoomController,
    this.controller,
    this.quotedTextController,
  }) : html = '',
       document = null,
       prepared = null,
       future = null,
       placeholderBuilder = null,
       plainText = text,
       plainTextFormat = format,
       plainTextDelSp = delSp,
       plainTextStyle = style;

  /// Renders a message prepared ahead of the build ([prepareHtmlEmail],
  /// [prepareHtmlEmailSync] or [PreparedHtmlEmail.fromParsed]).
  ///
  /// Like [HtmlEmailView.document], it compares [prepared] by identity and
  /// does not apply [config]'s sanitizer or parse limits again (the
  /// preparation did). A cascade computed with matching
  /// [HtmlPreparationHints] is adopted, so the first build matches no
  /// selector; otherwise the build matches them as usual. The output is the
  /// same as [HtmlEmailView] given the message's HTML and [config].
  const HtmlEmailView.prepared({
    super.key,
    required PreparedHtmlEmail this.prepared,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
    this.controller,
    this.quotedTextController,
  }) : html = '',
       document = null,
       future = null,
       placeholderBuilder = null,
       plainText = null,
       plainTextFormat = HtmlPlainTextFormat.fixed,
       plainTextDelSp = false,
       plainTextStyle = const HtmlPlainTextStyle();

  /// Renders the message [future] completes with, like a `FutureBuilder`.
  ///
  /// Create the future outside `build` (for example in `initState`, a
  /// controller or a provider): a new future (compared by identity) is a
  /// new message, so a future created in `build` would start the work and
  /// show the placeholder in every frame.
  ///
  /// While it is pending the view shows [placeholderBuilder] (nothing by
  /// default), without the zoom, selection or padding wrappers. A
  /// `SynchronousFuture` renders in the first frame. A new future shows the
  /// placeholder again, never the previous message, and results of
  /// superseded futures (or arriving after the view is disposed) are
  /// ignored.
  ///
  /// Errors: an [HtmlContentLimitException] shows
  /// [HtmlRenderConfig.contentLimitBuilder] or
  /// [HtmlRenderConfig.contentLimitMessage]; an [HtmlPreparationException]
  /// goes to [HtmlRenderConfig.onError] and shows
  /// [HtmlRenderConfig.errorBuilder] with its error and plain text (or the
  /// plain text); an [HtmlPreparationCancelledException] keeps the
  /// placeholder and reports nothing; any other error goes to
  /// [HtmlRenderConfig.onError] and shows the error builder with no text.
  const HtmlEmailView.future({
    super.key,
    required Future<PreparedHtmlEmail> this.future,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
    this.controller,
    this.quotedTextController,
    this.placeholderBuilder,
  }) : html = '',
       document = null,
       prepared = null,
       plainText = null,
       plainTextFormat = HtmlPlainTextFormat.fixed,
       plainTextDelSp = false,
       plainTextStyle = const HtmlPlainTextStyle();

  /// The raw HTML email body.
  final String html;

  /// The prepared document rendered by [HtmlEmailView.document].
  final ParsedEmail? document;

  /// The prepared message rendered by [HtmlEmailView.prepared].
  final PreparedHtmlEmail? prepared;

  /// The future message rendered by [HtmlEmailView.future].
  final Future<PreparedHtmlEmail>? future;

  /// What [HtmlEmailView.future] shows while its future is pending. Null
  /// shows nothing.
  final WidgetBuilder? placeholderBuilder;

  /// Rendering configuration (image policy, link handling, styling, custom
  /// handlers). Defaults to the privacy-first configuration.
  final HtmlRenderConfig config;

  /// Reads or resets the pinch zoom when [HtmlRenderConfig.zoom] is set.
  /// Without one, the view uses [controller]'s `zoom`, else keeps its own
  /// and resets it for a new message.
  final HtmlZoomController? zoomController;

  /// Drives the view from outside (find, fragments, selection, content
  /// size, remote images, retries, capture); see [HtmlEmailController].
  /// A controller drives one mounted view at a time.
  final HtmlEmailController? controller;

  /// Reads and changes which folded sections are shown when
  /// [HtmlRenderConfig.quotedText] is set. Without one, the view uses
  /// [controller]'s `quotedText`, else keeps its own and clears it for a
  /// new message; a host controller keeps its state (see
  /// [HtmlQuotedTextController]). A new controller instance takes effect
  /// without rebuilding the message.
  final HtmlQuotedTextController? quotedTextController;

  /// The `text/plain` body rendered by [HtmlEmailView.plainText]; null for
  /// an HTML view.
  final String? plainText;

  /// The `format` of [plainText] ([HtmlPlainTextFormat.fixed] for an HTML
  /// view).
  final HtmlPlainTextFormat plainTextFormat;

  /// Whether [plainText] is `format=flowed; delsp=yes`.
  final bool plainTextDelSp;

  /// How [plainText] is presented.
  final HtmlPlainTextStyle plainTextStyle;

  /// The number of message builds (style cascade plus widget tree) performed
  /// by all views since the program started. A diagnostic for tests and
  /// performance work; it never resets.
  @visibleForTesting
  static int get debugDocumentBuildCount => _documentBuildCount;
  static int _documentBuildCount = 0;

  /// The counters of the style resolver of the last message build by any
  /// view: `selectorMatches` is 0 when the build adopted a prepared
  /// cascade. A diagnostic for tests.
  @visibleForTesting
  static StyleResolverStats? get debugLastResolverStats =>
      _debugLastResolverStats;
  static StyleResolverStats? _debugLastResolverStats;

  @override
  State<HtmlEmailView> createState() => _HtmlEmailViewState();
}

/// A built message and what it was built for.
class _BuiltDocument {
  _BuiltDocument({
    required this.widget,
    required this.generation,
    required this.width,
    required this.element,
    required this.media,
    required this.widthDependent,
  });

  final Widget widget;
  final int generation;
  double width;
  BuildContext element;

  /// The `@media` results the build was made with.
  final HtmlMediaSignature media;

  /// Whether the build read the exact width (beyond `@media` rules).
  final bool widthDependent;
}

class _HtmlEmailViewState extends State<HtmlEmailView>
    with WidgetsBindingObserver
    implements HtmlEmailControllerClient {
  ParsedEmail? _parsedPlainText;
  HtmlDocumentFailure? _parseFailure;

  late final _engine = HtmlDocumentEngine(
    config: () => widget.config,
    mounted: () => mounted,
    onFontsChanged: () => setState(() => _estimator = null),
  );

  HtmlDocumentInputs? get _inputs => _engine.inputs;
  int get _generation => _engine.generation;
  ValueNotifier<Color?> get _canvasColor => _engine.canvasColor;
  _BuiltDocument? _document;

  HtmlInsetsEstimator? _estimator;

  /// Render report bookkeeping; null while no `onRenderReport` is set.
  RenderReportRecorder? _reports;

  void _deliverReport(HtmlRenderReport report) {
    if (!mounted) return;
    final callback = widget.config.onRenderReport;
    if (callback == null) return;
    try {
      callback(report);
    } catch (error, stack) {
      _report(error, stack);
    }
  }

  void _laidOut(Size size, double width, Duration elapsed) {
    _reports?.laidOut(size, width, elapsed);
    _messageLaidOut(size);
  }

  // --- Images ---

  HtmlImageViewScope get _images => _engine.images;

  /// The view's current image report (also delivered through
  /// `HtmlRenderConfig.onImageReport`).
  @internal
  HtmlImageReport get imageReport => _images.recorder.report;

  /// Requests every failed image of the message again, at once, without
  /// building the message again. Returns how many images were retried.
  @internal
  @override
  int retryFailedImages() => _images.retryFailedImages();

  HtmlZoomController? _ownZoom;

  HtmlZoomController get _zoomController =>
      widget.zoomController ??
      widget.controller?.zoom ??
      (_ownZoom ??= HtmlZoomController());

  // --- Quoted text ---

  HtmlQuotedTextController? _ownQuotes;

  /// The host's quoted-text controller: [HtmlEmailView.quotedTextController],
  /// else the one of [HtmlEmailView.controller].
  static HtmlQuotedTextController? _hostQuotes(HtmlEmailView widget) =>
      widget.quotedTextController ?? widget.controller?.quotedText;

  HtmlQuotedTextController get _quotedTextController =>
      _hostQuotes(widget) ?? (_ownQuotes ??= HtmlQuotedTextController());

  /// The folds of the message across builds.
  late final _quotes = QuoteFoldHost(
    onNeedsBuild: _rebuildForQuotes,
    controller: () => _quotedTextController,
    report: _report,
    // The controller's find indexes the shown text: an expanded or
    // collapsed fold changes it without a message build.
    onFoldChanged: () {
      if (mounted) widget.controller?.handleRebuilt();
    },
  );

  /// Builds the message again for a section expanded for the first time.
  void _rebuildForQuotes() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_invalidate);
      });
      return;
    }
    setState(_invalidate);
  }

  /// The plain-text conversion [_parsedPlainText] was made with.
  ({
    String text,
    HtmlPlainTextFormat format,
    bool delSp,
    HtmlPlainTextStyle style,
    int maxCharacters,
    int maxDomNodes,
  })?
  _plainTextKey;

  /// Converts [HtmlEmailView.plainText] once per text, format, style and
  /// limits.
  ParsedEmail? _ensurePlainText(String text) {
    final config = widget.config;
    final key = (
      text: text,
      format: widget.plainTextFormat,
      delSp: widget.plainTextDelSp,
      style: widget.plainTextStyle,
      maxCharacters: config.maxHtmlCharacters,
      maxDomNodes: config.maxDomNodes,
    );
    if ((_parsedPlainText != null || _parseFailure != null) &&
        _plainTextKey == key) {
      return _parsedPlainText;
    }
    _plainTextKey = key;
    _parsedPlainText = null;
    _parseFailure = null;
    final watch = _reports == null ? null : (Stopwatch()..start());
    try {
      _parsedPlainText = parsePlainTextEmail(
        text,
        format: key.format,
        delSp: key.delSp,
        style: key.style,
        maxCharacters: key.maxCharacters,
        maxDomNodes: key.maxDomNodes,
      );
    } on HtmlContentLimitException catch (exception, stack) {
      _parseFailure = HtmlDocumentLimitFailure.plainText(
        exception,
        text,
        config.maxHtmlCharacters,
      );
      _report(exception, stack, flutterError: false);
    } catch (error, stack) {
      _report(error, stack);
      _parseFailure = HtmlDocumentErrorFailure(error, text);
    }
    if (watch != null) _reports?.parseTime = watch.elapsed;
    return _parsedPlainText;
  }

  /// Whether [oldWidget] showed another plain-text message.
  bool _plainTextChanged(HtmlEmailView oldWidget) =>
      oldWidget.plainText != widget.plainText ||
      oldWidget.plainTextFormat != widget.plainTextFormat ||
      oldWidget.plainTextDelSp != widget.plainTextDelSp ||
      oldWidget.plainTextStyle != widget.plainTextStyle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _engine.fragmentNavigator = _ViewFragmentNavigator(this);
    _engine.quoteFoldHost = _quotes;
    _attachController(widget.controller);
  }

  @override
  void didHaveMemoryPressure() => _images.didHaveMemoryPressure();

  /// Whether the widget shows another message than [oldWidget] did: new
  /// HTML, a new `text/plain` body (text, format, delSp or style), or
  /// another document, prepared message or future (compared by identity).
  bool _isNewMessage(HtmlEmailView oldWidget) =>
      oldWidget.html != widget.html ||
      !identical(oldWidget.document, widget.document) ||
      !identical(oldWidget.prepared, widget.prepared) ||
      !identical(oldWidget.future, widget.future) ||
      _plainTextChanged(oldWidget);

  @override
  void didUpdateWidget(covariant HtmlEmailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.zoomController, widget.zoomController)) {
      oldWidget.zoomController?.removeListener(_images.visibility.schedule);
      _zoomListened = false;
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      // The zoom in effect may come from the controller.
      if (oldWidget.zoomController == null && widget.zoomController == null) {
        (oldWidget.controller?.zoom ?? _ownZoom)?.removeListener(
          _images.visibility.schedule,
        );
        _zoomListened = false;
      }
      oldWidget.controller?.detach(this);
      _attachController(widget.controller);
    }
    final newMessage = _isNewMessage(oldWidget);
    if (newMessage) {
      _engine.newMessage();
      _parseFailure = null;
      // Per-message controller state: the find, the consent, the targets.
      widget.controller?.handleNewMessage();
      _newMessageForController();
    }
    if (oldWidget.html != widget.html ||
        !identical(oldWidget.document, widget.document) ||
        oldWidget.config.sanitizer != widget.config.sanitizer ||
        oldWidget.config.maxHtmlCharacters != widget.config.maxHtmlCharacters ||
        oldWidget.config.maxDomNodes != widget.config.maxDomNodes ||
        oldWidget.config.maxCssCharacters != widget.config.maxCssCharacters ||
        oldWidget.config.maxCssRules != widget.config.maxCssRules ||
        oldWidget.config.maxDomDepth != widget.config.maxDomDepth ||
        oldWidget.config.maxDataUriCharacters !=
            widget.config.maxDataUriCharacters) {
      _engine.forgetParse();
      _parseFailure = null;
    }
    // A plain-text message is parsed again.
    if (_plainTextChanged(oldWidget)) {
      _parsedPlainText = null;
      _parseFailure = null;
      _plainTextKey = null;
    }
    if (newMessage) {
      // A new message starts unzoomed (a host controller is the host's call).
      _ownZoom?.reset();
      (widget.zoomController ?? widget.controller?.zoom)
          ?.interruptViewportAnimation();
      _reports?.newMessage();
      // It starts with its sections folded (a host controller is the
      // host's call).
      _ownQuotes?.reset();
      _quotes.reset();
    }
    // A new quoted-text controller receives the current sections.
    if (!identical(_hostQuotes(oldWidget), _hostQuotes(widget))) {
      _quotes.republish();
    }
  }

  /// Whether the zoom controller re-evaluates the images' visibility.
  bool _zoomListened = false;

  // A view taken out of the tree (a host switching screens) lets its
  // controller go at once, so the next view can take it in the same frame.
  @override
  void deactivate() {
    widget.controller?.suspend(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _attachController(widget.controller);
  }

  @override
  void dispose() {
    widget.controller?.detach(this);
    _consent.dispose();
    _source?.dispose();
    _reports?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (_zoomListened) {
      _zoomController.removeListener(_images.visibility.schedule);
    }
    _engine.dispose();
    _ownZoom?.dispose();
    _quotes.dispose();
    _ownQuotes?.dispose();
    _selectionFocusNode.dispose();
    super.dispose();
  }

  void _report(Object error, StackTrace stack, {bool flutterError = true}) =>
      _engine.report_(error, stack, flutterError: flutterError);

  ParsedEmail? _ensureParsed() {
    if (_sourceActive) return _sourceDocument();
    final plainText = widget.plainText;
    if (plainText != null) return _ensurePlainText(plainText);
    if (widget.document case final document?) {
      _parseFailure = null;
      return document;
    }
    final watch = _reports != null && !_engine.hasParsed(widget.html)
        ? (Stopwatch()..start())
        : null;
    final parsed = _engine.parse(widget.html);
    _parseFailure = _engine.parseFailure;
    if (watch != null) _reports?.parseTime = watch.elapsed;
    return parsed;
  }

  // --- Prepared, future and background sources ---

  /// The prepared, future or background source of the message; null while
  /// the view parses its HTML itself.
  HtmlEmailSourceLoader? _source;

  /// Whether this build shows [_source]'s message.
  bool _sourceActive = false;

  /// The failure of [_source]'s message, made once per error.
  (Object, HtmlDocumentFailure)? _sourceFailure;

  void _sourceChanged() {
    if (mounted) setState(() {});
  }

  /// Updates [_source] from the widget and returns the placeholder while
  /// its message is pending (null when the view builds a message).
  Widget? _buildSource(BuildContext context) {
    final config = widget.config;
    final ownHtml =
        widget.document == null &&
        widget.prepared == null &&
        widget.future == null &&
        widget.plainText == null;
    // Turning the preparation on or off for the message shown (or a
    // threshold change that moves it across) parses nothing again: the
    // message already parsed, or prepared, stays.
    if (ownHtml &&
        (_source?.holdsReady(backgroundPreparationKey(widget.html, config)) ??
            false)) {
      _sourceActive = true;
      return null;
    }
    final background =
        ownHtml &&
        preparesInBackground(widget.html, config) &&
        !_engine.hasParsed(widget.html);
    if (widget.prepared == null && widget.future == null && !background) {
      _source?.clear();
      _sourceActive = false;
      return null;
    }
    final source = _source ??= HtmlEmailSourceLoader(onChanged: _sourceChanged);
    WidgetBuilder? placeholder = widget.placeholderBuilder;
    if (widget.prepared case final prepared?) {
      source.usePrepared(prepared);
    } else if (widget.future case final future?) {
      source.useFuture(future);
    } else {
      final built = _document?.width;
      source.prepareInBackground(
        backgroundPreparationKey(widget.html, config),
        widget.html,
        config: config,
        hints: HtmlPreparationHints.snapshotOf(
          context,
          config: config,
          width: built != null && built.isFinite && built > 0 ? built : null,
        ),
        timeout: config.preparation!.timeout,
      );
      placeholder = config.preparation!.placeholderBuilder;
    }
    _sourceActive = true;
    if (source.isPending) {
      // The message shown next is a new build.
      _invalidate();
      return placeholder == null
          ? const SizedBox.shrink()
          : placeholder(context);
    }
    if (source.takeErrorToReport() case (final error, final stack)) {
      // Rejections and preparation failures are expected input: onError.
      _report(error, stack, flutterError: false);
    }
    return null;
  }

  /// The message of [_source], with its failure in [_parseFailure].
  ParsedEmail? _sourceDocument() {
    final source = _source!;
    final error = source.error;
    if (error == null) {
      _parseFailure = null;
      _sourceFailure = null;
      return source.email;
    }
    final known = _sourceFailure;
    if (known != null && identical(known.$1, error)) {
      _parseFailure = known.$2;
      return null;
    }
    final config = widget.config;
    final failure = switch (error) {
      HtmlContentLimitException() => HtmlDocumentLimitFailure(
        error,
        widget.prepared == null && widget.future == null ? widget.html : '',
        config.maxHtmlCharacters,
      ),
      HtmlPreparationException(:final error, :final plainText) =>
        HtmlDocumentErrorFailure(error, plainText),
      _ => HtmlDocumentErrorFailure(error, ''),
    };
    _sourceFailure = (error, failure);
    _parseFailure = failure;
    return null;
  }

  // --- Build ---

  @override
  Widget build(BuildContext context) {
    final placeholder = _buildSource(context);
    if (placeholder != null) return placeholder;
    if (widget.config.onRenderReport != null) {
      _reports ??= RenderReportRecorder(
        _deliverReport,
        images: () => _images.recorder.report,
      );
    } else if (_reports != null) {
      _reports!.dispose();
      _reports = null;
    }
    final document = _ensureParsed();
    final failure = _parseFailure;
    if (document == null || failure != null) {
      _invalidate();
      // A message that cannot render reports no images.
      _images.beginBuild();
      final reports = _reports;
      if (reports != null) {
        final diagnostics = reports.startBuild();
        switch (failure!) {
          case HtmlDocumentLimitFailure(:final exception):
            diagnostics
              ..outcome = HtmlRenderOutcome.rejected
              ..limitException = exception;
          case HtmlDocumentErrorFailure(:final error):
            diagnostics
              ..outcome = HtmlRenderOutcome.failed
              ..error = error;
        }
        reports.failed(diagnostics);
      }
      // The fallback reports its own size (the content size).
      return HtmlContentSizeReporter(
        onLayout: _messageLaidOut,
        child: Directionality(
          textDirection: widget.config.effectiveDocumentDirection,
          child: HtmlDocumentAccessibility(
            config: widget.config,
            child: _engine.failureWidget(
              context,
              failure!,
              withSelection: (child) => _withSelection(
                context,
                widget.config.effectiveSelection,
                child,
              ),
            ),
          ),
        ),
      );
    }
    final previousMedia = _engine.media;
    final previousGeneration = _generation;
    final cached = _document;
    final inputs = _engine.update(
      context,
      document,
      builtWidth: cached?.width,
      builtMedia: cached?.media,
    );
    final media = _engine.media!;
    if (previousGeneration != _generation || media != previousMedia) {
      _estimator = null;
    }
    final config = inputs.config;
    Widget body = HtmlDocumentHostBuilders(
      config: config,
      child: HtmlImageRoot(
        scope: _images,
        // The consent to the message's remote images, which its blocked
        // images switch on in place.
        child: HtmlImageConsentScope(
          consent: _consent,
          // Find highlights, painted in the message's coordinates outside
          // its repaint boundary (always present, so attaching a controller
          // never rebuilds the message).
          child: HtmlFindHighlightLayer(
            key: _findLayerKey,
            highlights: widget.controller?.highlights,
            canvasColor: _canvasColor,
            onScrollNotification: _revealScrollables.note,
            // The folds read the controller and the toggle builder here, so
            // new ones reach them without a message build.
            child: QuoteFoldScope(
              host: _quotes,
              controller: _quotedTextController,
              toggleBuilder: config.quotedText?.toggleBuilder,
              child: _DocumentLayout(
                generation: _generation,
                view: View.maybeOf(context),
                builder: _layoutDocument,
                onLayout: _laidOut,
              ),
            ),
          ),
        ),
      ),
    );
    // Gutters are withheld only when a visible element is rendered by a
    // handler that opts out (the estimator walks the message for it).
    if (config.fallbackHorizontalPadding > 0) {
      final estimator = _estimator ??= HtmlInsetsEstimator(
        document,
        config: config,
        textDirection: config.effectiveDocumentDirection,
        brightness: inputs.brightness ?? Brightness.light,
        media: media,
      );
      body = HtmlFallbackHorizontalPadding(
        padding: config.fallbackHorizontalPadding,
        estimateInsets: estimator.gutterEstimate,
        decisionKey: estimator,
        canvasColor: _canvasColor,
        child: body,
      );
    }
    body = _withSelection(context, config.effectiveSelection, body);
    final zoom = config.zoom;
    if (zoom != null && !_zoomListened) {
      // Zooming moves the images relative to the viewport.
      _zoomListened = true;
      _zoomController.addListener(_images.visibility.schedule);
    }
    // Like a browser, the message's base direction is its own (LTR unless
    // configured), not the host app's.
    body = Directionality(
      textDirection: config.effectiveDocumentDirection,
      child: HtmlDocumentAccessibility(
        config: config,
        document: document,
        selectionFocusNode: _selectionFocusNode,
        viewportBuilder: zoom == null
            ? null
            : (document) => HtmlEmailZoom(
                config: zoom,
                controller: _zoomController,
                child: document,
              ),
        child: body,
      ),
    );
    // The padding and background of inline boxes (a padded link on the
    // first or last line) are drawn past the view's top and bottom edges,
    // and tappable there where the host offers the space.
    if (zoom == null &&
        config.overflow != HtmlOverflowStrategy.horizontalScroll) {
      body = HtmlInkOverflowScope(child: body);
    }
    return body;
  }

  void _invalidate() {
    _engine.invalidate();
    _estimator = null;
  }

  Widget _withSelection(
    BuildContext context,
    HtmlSelectionConfig selection,
    Widget child,
  ) {
    // Selection handles and toolbars live in an overlay; a host without one
    // (a bare `WidgetsApp.builder`) gets a non-selectable message.
    if (!selection.enabled || Overlay.maybeOf(context) == null) return child;
    // Copied text keeps the message's paragraphs, rows and cells apart.
    child = HtmlSelectionStructure(
      key: _selectionStructureKey,
      trimsFinalLineBreak: true,
      child: HtmlTextCursorRegion(child: child),
    );
    child = HtmlSelectionAutoScroll(child: child);
    final onChanged = selection.onSelectionChanged == null
        ? null
        : _selectionChanged;
    final customMenu = selection.contextMenuBuilder == null
        ? null
        : _contextMenu;
    Widget result;
    if (Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) !=
        null) {
      result = SelectionArea(
        key: _selectionAreaKey,
        focusNode: _selectionFocusNode,
        contextMenuBuilder: customMenu ?? _materialContextMenu,
        onSelectionChanged: onChanged,
        child: child,
      );
    } else {
      // No Material localizations (CupertinoApp, WidgetsApp): a selection
      // region with Cupertino controls when those localizations exist,
      // otherwise keyboard/mouse selection without a toolbar.
      final cupertino =
          Localizations.of<CupertinoLocalizations>(
            context,
            CupertinoLocalizations,
          ) !=
          null;
      result = SelectableRegion(
        key: _selectableRegionKey,
        focusNode: _selectionFocusNode,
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

  void _selectionChanged(SelectedContent? content) =>
      widget.config.effectiveSelection.onSelectionChanged?.call(content);

  Widget _contextMenu(BuildContext context, SelectableRegionState state) {
    final builder = widget.config.effectiveSelection.contextMenuBuilder;
    return builder == null ? const SizedBox.shrink() : builder(context, state);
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

  Widget _layoutDocument(BuildContext layoutContext, double width) {
    final inputs = _inputs!;
    final media = _engine.signatureAt(width);
    final cached = _document;
    if (cached != null && cached.generation == _generation) {
      if (cached.width == width) {
        // The same element asked again at the same width: something the
        // build depends on through [layoutContext] (a custom handler's
        // inherited lookup) changed. A new element can adopt the build.
        if (!identical(cached.element, layoutContext)) {
          cached.element = layoutContext;
          return cached.widget;
        }
      } else if (!cached.widthDependent &&
          width.isFinite &&
          cached.width.isFinite &&
          media == cached.media) {
        // Same `@media` interval and no width-dependent decision: the built
        // tree lays itself out at the new width.
        cached
          ..width = width
          ..element = layoutContext;
        return cached.widget;
      }
    }

    _document = null;
    // A new widget tree: the find index and the scrollers are rebuilt.
    _messageEpoch++;
    widget.controller?.handleRebuilt();
    final diagnostics = _reports?.startBuild();
    final watch = diagnostics == null ? null : (Stopwatch()..start());
    _engine.onFitLayout = diagnostics?.fit;
    final (widget: built, :session) = _engine.buildWhole(
      layoutContext,
      width,
      imageResolver: _consent.resolver,
      failureText: widget.plainText,
      onBuildAttempt: () => HtmlEmailView._documentBuildCount++,
    );
    if (session != null) {
      HtmlEmailView._debugLastResolverStats = session.resolver.stats;
    }
    if (diagnostics != null) {
      final facts = inputs.document.facts;
      diagnostics
        ..build = watch!.elapsed
        ..nodeCount = facts.nodeCount
        ..unsupportedFeatures = facts.unsupportedFeatures
        ..limitException =
            _engine.lastWholeSelectorLimit ??
            session?.resolver.matchLimitReached;
      if (session == null) {
        diagnostics
          ..outcome = HtmlRenderOutcome.failed
          ..error = _engine.lastBuildError;
      } else {
        final tree = session.tree;
        diagnostics
          ..colorDecision = _engine.colorDecision
          ..limits.addAll([
            ...session.parsed.limits.applied,
            if (diagnostics.limitException != null)
              HtmlContentLimit.selectorBudget,
            if (tree.session.boxNestingExceeded) HtmlContentLimit.boxNesting,
            if (layoutNestingExceeded(tree)) HtmlContentLimit.layoutNesting,
          ]);
      }
      _reports!.finishBuild(diagnostics);
    }
    _document = _BuiltDocument(
      widget: built,
      generation: _generation,
      width: width,
      element: layoutContext,
      media: media,
      widthDependent: session?.widthDependent ?? true,
    );
    return built;
  }

  // --- Controller ---

  /// Changes with every build of the message (a new widget tree).
  int _messageEpoch = 0;

  /// The [_messageEpoch] last laid out.
  int _laidOutEpoch = -1;

  /// Callers waiting for the message's layout (see [whenMessageLaidOut]).
  final _layoutWaiters = <VoidCallback>[];
  bool _layoutWaitersScheduled = false;

  /// The scrollers inside the message, for reveals.
  final _revealScrollables = HtmlRevealScrollables();

  /// Finds the find highlight layer, whose render object is [findRoot].
  final _findLayerKey = GlobalKey(debugLabel: 'HtmlEmailView find layer');

  /// The fragment targets of the current build (null without any).
  HtmlFragmentRegistry? get _fragments => _engine.fragmentTargets;

  final _selectionFocusNode = FocusNode(debugLabel: 'HTML email selection');
  final _selectionAreaKey = GlobalKey<SelectionAreaState>();
  final _selectableRegionKey = GlobalKey<SelectableRegionState>();
  final _selectionStructureKey = GlobalKey();

  void _attachController(HtmlEmailController? controller) {
    if (controller == null) return;
    controller.attach(this);
    // The content size known so far reaches the new controller after the
    // frame (listeners may call setState).
    final size = _reportedContentSize;
    if (size != null) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(widget.controller, controller)) {
          controller.handleContentSize(size);
        }
      });
    }
  }

  /// The view shows another message.
  void _newMessageForController() {
    _plainText = null;
    _plainTextSource = null;
    // Consent is per message.
    _consent.withdraw();
  }

  /// The reader's consent to this message's remote images.
  final _consent = HtmlImageConsent();

  @override
  RenderBox? get findRoot {
    final box = _findLayerKey.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  @override
  List<HtmlFindSegment> get findSegments => [
    HtmlFindSegment(index: 0, root: findRoot),
  ];

  @override
  Future<RenderBox?> layOutSegment(
    int index, {
    required double alignment,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) => Future.value(index == 0 ? findRoot : null);

  @override
  bool get revealInitialFind => true;

  @override
  int get messageEpoch => _messageEpoch;

  /// Whether the current build of the message has been laid out.
  bool get _buildLaidOut {
    if (_parseFailure != null) return true;
    final document = _document;
    return document != null &&
        document.generation == _generation &&
        _laidOutEpoch == _messageEpoch;
  }

  // Laid out and settled: block scrollers that found their content
  // overflowing get their scrollables in the next frame.
  @override
  bool get isMessageLaidOut => _buildLaidOut && !htmlBlockScrollersUpgrading;

  @override
  void whenMessageLaidOut(VoidCallback callback) {
    _layoutWaiters.add(callback);
    if (_buildLaidOut) _scheduleLayoutWaiters();
  }

  void _scheduleLayoutWaiters() {
    if (_layoutWaitersScheduled || _layoutWaiters.isEmpty) return;
    _layoutWaitersScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _layoutWaitersScheduled = false;
        if (!mounted) {
          _layoutWaiters.clear();
          return;
        }
        if (!_buildLaidOut) return;
        if (htmlBlockScrollersUpgrading) {
          // Block scrollers get their scrollables in the next frame: a
          // find or a fragment waiting for the layout reveals in them.
          _scheduleLayoutWaiters();
          return;
        }
        final waiters = List.of(_layoutWaiters);
        _layoutWaiters.clear();
        for (final waiter in waiters) {
          waiter();
        }
      })
      ..ensureVisualUpdate();
  }

  /// The message was laid out at [size] (during layout).
  void _messageLaidOut(Size size) {
    _laidOutEpoch = _messageEpoch;
    _noteContentSize(size);
    _scheduleLayoutWaiters();
  }

  // Content size.

  Size? _reportedContentSize;
  Size? _laidOutContentSize;
  bool _contentSizeScheduled = false;

  /// The content (or a fallback) was laid out at [size]: reported after the
  /// frame when it changed.
  void _noteContentSize(Size size) {
    _laidOutContentSize = size;
    if (_contentSizeScheduled || size == _reportedContentSize) return;
    _contentSizeScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _contentSizeScheduled = false;
      final size = _laidOutContentSize;
      if (!mounted || size == null || size == _reportedContentSize) return;
      _reportedContentSize = size;
      widget.controller?.handleContentSize(size);
      final callback = widget.config.onContentSizeChanged;
      if (callback == null) return;
      try {
        callback(size);
      } catch (error, stack) {
        _report(error, stack);
      }
    });
  }

  // Reveals.

  @override
  HtmlZoomController get zoomController => _zoomController;

  @override
  Future<void> reveal(
    RenderObject target,
    Rect rect, {
    required HtmlRevealMode mode,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final viewRoot = context.findRenderObject();
    if (!mounted || viewRoot == null) return Future.value();
    return revealRect(
      target: target,
      rect: rect,
      viewRoot: viewRoot,
      scrollables: _revealScrollables.byRenderObject(context),
      mode: mode,
      duration: duration,
      curve: curve,
    );
  }

  @override
  double? visibleTopInFindRoot() {
    final root = findRoot;
    if (root == null) return null;
    var scrollable = context.findAncestorStateOfType<ScrollableState>();
    while (scrollable != null &&
        axisDirectionToAxis(scrollable.axisDirection) != Axis.vertical) {
      scrollable = scrollable.context
          .findAncestorStateOfType<ScrollableState>();
    }
    final box = scrollable?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final top = scrollable!.axisDirection == AxisDirection.up
        ? box.localToGlobal(Offset(0, box.size.height))
        : box.localToGlobal(Offset.zero);
    return root.globalToLocal(top).dy;
  }

  // Fragments.

  /// Whether a tap on a link into the message scrolls the view now.
  bool _canNavigateTo(String fragment) =>
      widget.config.followFragmentLinks &&
      (resolveHtmlFragment(fragment, _fragments) != null ||
          _foldOfFragment(fragment) != null);

  /// The key of the fold of the last build whose content holds the target
  /// of [fragment], or null: navigating there expands it first.
  dom.Node? _foldOfFragment(String fragment) {
    if (widget.config.quotedText == null) return null;
    final root = _quotes.document?.root;
    if (root == null) return null;
    final element = HtmlFragmentIndex.of(root).targetFor(fragment);
    return element == null ? null : _quotes.foldContaining(element);
  }

  @override
  Future<bool> scrollToFragment(
    String fragment, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    if (!mounted) return Future.value(false);
    if (!isMessageLaidOut) {
      final completer = Completer<bool>();
      whenMessageLaidOut(() {
        _scrollToFragmentNow(
          fragment,
          duration,
          curve,
        ).then(completer.complete, onError: completer.completeError);
      });
      return completer.future;
    }
    return _scrollToFragmentNow(fragment, duration, curve);
  }

  Future<bool> _scrollToFragmentNow(
    String fragment,
    Duration duration,
    Curve curve, {
    int expansions = 0,
  }) async {
    if (!mounted) return false;
    // A target inside a collapsed quote: the quote is expanded (its
    // content may need one more message build) and the target is
    // revealed after the frames that lay it out. Nested quotes expand
    // one level per round.
    Future<bool> expandFold() async {
      final key = _foldOfFragment(fragment);
      if (key == null || expansions >= 8) return false;
      final quotes = _quotedTextController;
      if (!quotes.isExpandedKey(key)) quotes.setExpanded(key, true);
      for (var frame = 0; frame < 3 && mounted; frame++) {
        await SchedulerBinding.instance.endOfFrame;
        if (resolveHtmlFragment(fragment, _fragments) != null &&
            _fragmentBox(fragment) != null) {
          break;
        }
      }
      return _scrollToFragmentNow(
        fragment,
        duration,
        curve,
        expansions: expansions + 1,
      );
    }

    final target = resolveHtmlFragment(fragment, _fragments);
    switch (target) {
      case null:
        return expandFold();
      case HtmlFragmentTop():
        await scrollToTop(duration: duration, curve: curve);
        return true;
      case HtmlFragmentElement(:final atBottom):
        final root = findRoot;
        if (root == null) return false;
        if (atBottom) {
          await reveal(
            root,
            Rect.fromLTWH(0, root.size.height, 0, 0),
            mode: HtmlRevealMode.top,
            duration: duration,
            curve: curve,
          );
          return true;
        }
        final box = _fragmentBox(fragment);
        if (box == null) return expandFold();
        await reveal(
          box,
          Offset.zero & box.size,
          mode: HtmlRevealMode.top,
          duration: duration,
          curve: curve,
        );
        return true;
    }
  }

  /// The laid-out box of the element [fragment] targets, or null.
  RenderBox? _fragmentBox(String fragment) {
    final target = resolveHtmlFragment(fragment, _fragments);
    if (target is! HtmlFragmentElement) return null;
    final widget = _fragments?.widgetOf(target.element);
    final layout = _document?.element;
    if (widget == null || layout == null || !layout.mounted) return null;
    final box = renderBoxOfWidget(layout, widget);
    return box != null && box.attached && box.hasSize ? box : null;
  }

  @override
  Future<void> scrollToTop({
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final root = findRoot;
    if (!mounted || root == null) return Future.value();
    final moves = <Future<void>>[];
    // The view's own horizontal scrollers go back to their start.
    for (final MapEntry(key: box, value: state)
        in _revealScrollables.byRenderObject(context).entries) {
      if (axisDirectionToAxis(state.axisDirection) != Axis.horizontal) {
        continue;
      }
      var inside = false;
      for (RenderObject? node = box; node != null; node = node.parent) {
        if (identical(node, root)) {
          inside = true;
          break;
        }
      }
      final position = state.position;
      if (!inside || !position.hasPixels) continue;
      final start = position.minScrollExtent;
      if (position.pixels == start) continue;
      if (duration == Duration.zero) {
        position.jumpTo(start);
      } else {
        moves.add(position.animateTo(start, duration: duration, curve: curve));
      }
    }
    moves.add(
      reveal(
        root,
        Rect.zero,
        mode: HtmlRevealMode.top,
        duration: duration,
        curve: curve,
      ),
    );
    return Future.wait(moves).then((_) {});
  }

  // Selection.

  SelectableRegionState? get _selectableRegion {
    final area = _selectionAreaKey.currentState;
    if (area != null && area.mounted) {
      try {
        return area.selectableRegion;
      } catch (_) {
        return null;
      }
    }
    final region = _selectableRegionKey.currentState;
    return region != null && region.mounted ? region : null;
  }

  @override
  bool selectAll() {
    final region = _selectableRegion;
    if (region == null) return false;
    region.selectAll();
    return true;
  }

  @override
  void clearSelection() => _selectableRegion?.clearSelection();

  @override
  String? get selectedText =>
      HtmlSelectionStructure.selectedTextOf(_selectionStructureKey);

  // Plain text.

  String? _plainText;
  Object? _plainTextSource;

  @override
  String get plainText {
    switch (_parseFailure) {
      case HtmlDocumentLimitFailure(:final plainText):
        return plainText;
      case HtmlDocumentErrorFailure(:final plainText):
        return plainText;
      case null:
        break;
    }
    // A plain-text message is its own plain text.
    final source = widget.plainText;
    if (source != null) return source;
    final document = widget.document ?? _inputs?.document ?? _parsedPlainText;
    if (document == null) return '';
    if (identical(_plainTextSource, document) && _plainText != null) {
      return _plainText!;
    }
    String text;
    try {
      text = extractHtmlPlainText(document, config: widget.config);
    } catch (error, stack) {
      _report(error, stack);
      text = '';
    }
    _plainTextSource = document;
    return _plainText = text;
  }

  // Images.

  @override
  bool loadRemoteImages({required bool includeTrackers}) {
    if (!mounted || _consent.granted) return false;
    final resolver = widget.config.imageResolver.allowingRemoteImages();
    if (resolver == null) return false;
    // A message whose surfaces were adapted to a dark theme depends on
    // which backgrounds paint, and a hidden placeholder has no box to
    // switch: those are built once more, with the consenting resolver.
    final rebuild =
        _consent.needsRebuild ||
        (_consent.adapted && _consent.deferredBackgrounds > 0);
    _consent.grant(resolver, includeTrackers: includeTrackers);
    final fontAliasesChanged = _engine.refreshFontPolicy(
      widget.config.copyWith(imageResolver: resolver),
    );
    // Every image the reader allowed starts loading now, wherever it is.
    for (final provider in _consent.deferred) {
      _images.prefetch(provider);
    }
    if (rebuild || fontAliasesChanged) setState(_invalidate);
    widget.controller?.handleImagesChanged();
    return true;
  }

  @override
  bool get remoteImagesLoaded => _consent.granted;

  // Capture.

  @override
  Future<bool> captureImageTiles(
    HtmlCaptureSession capture, {
    required bool reportErrors,
  }) async {
    RenderRepaintBoundary? boundary() {
      // The message root's repaint boundary, below the find highlights
      // (excluded) and the zoom (applied above it).
      final layer = findRoot;
      RenderRepaintBoundary? found;
      void visit(RenderObject node) {
        if (found != null) return;
        if (node is RenderRepaintBoundary) {
          found = node;
          return;
        }
        node.visitChildren(visit);
      }

      layer?.visitChildren(visit);
      return found;
    }

    var target = boundary();
    if (target == null) return false;
    // ignore: invalid_use_of_protected_member
    if (SchedulerBinding.instance.hasScheduledFrame || target.layer == null) {
      await capture.waitFor(SchedulerBinding.instance.endOfFrame);
      if (!mounted || !capture.isActive) return false;
      target = boundary();
    }
    // The boundary's own layer, captured in tiles (toImage takes it whole).
    // ignore: invalid_use_of_protected_member
    final layer = target?.layer;
    if (target == null || layer is! OffsetLayer || !target.hasSize) {
      return false;
    }
    final boundaryToCapture = target;
    final size = boundaryToCapture.size;
    if (!size.isFinite || size.isEmpty) return false;
    final epoch = messageEpoch;
    final config = widget.config;
    final consentResolver = _consent.resolver;
    bool stillCurrent() =>
        mounted &&
        messageEpoch == epoch &&
        config == widget.config &&
        identical(consentResolver, _consent.resolver) &&
        boundaryToCapture.attached &&
        boundaryToCapture.size == size;
    final tileHeight = capture.tileHeightFor(size.width);
    if (tileHeight <= 0) return false;
    for (var top = 0.0; top < size.height; top += tileHeight) {
      final height = math.min(tileHeight, size.height - top);
      final delivered = await capture.deliver(
        layer,
        Rect.fromLTWH(0, top, size.width, height),
        stillCurrent: stillCurrent,
      );
      if (!delivered) return false;
    }
    return true;
  }
}

/// Scrolls a view to the targets of the links into its message.
class _ViewFragmentNavigator implements HtmlFragmentNavigator {
  _ViewFragmentNavigator(this.state);

  final _HtmlEmailViewState state;

  @override
  bool canNavigateTo(String fragment) =>
      state.mounted && state._canNavigateTo(fragment);

  @override
  Future<bool> navigateTo(String fragment) => state.scrollToFragment(fragment);
}

// --- Layout builder that answers intrinsics ---

/// Builds the message for the layout width, like a [LayoutBuilder], but
/// keyed by the width alone, with a fallback for unbounded widths, and with
/// intrinsic dimensions answered from the last built message.
class _DocumentLayout extends AbstractLayoutBuilder<double> {
  const _DocumentLayout({
    required this.generation,
    required this.view,
    required this.builder,
    this.onLayout,
  });

  /// Called after each layout (never an intrinsic or dry one) with the
  /// message's size, the layout width and the time the layout took.
  final void Function(Size size, double width, Duration elapsed)? onLayout;

  /// Changes whenever the message must be rebuilt for the same width.
  final int generation;

  /// Supplies the fallback width for unbounded constraints.
  final FlutterView? view;

  @override
  final Widget Function(BuildContext context, double width) builder;

  @override
  bool updateShouldRebuild(_DocumentLayout oldWidget) =>
      oldWidget.generation != generation;

  @override
  _RenderDocumentLayout createRenderObject(BuildContext context) =>
      _RenderDocumentLayout(view)..onLayout = onLayout;

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDocumentLayout renderObject,
  ) {
    renderObject
      ..view = view
      ..onLayout = onLayout;
  }
}

class _RenderDocumentLayout extends RenderBox
    with
        RenderObjectWithChildMixin<RenderBox>,
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<double, RenderBox> {
  _RenderDocumentLayout(this.view);

  FlutterView? view;

  /// See [_DocumentLayout.onLayout].
  void Function(Size size, double width, Duration elapsed)? onLayout;

  /// The widest layout used for an unbounded width.
  static const _maxFallbackWidth = 600.0;

  bool _relayoutScheduled = false;
  bool _answeredWithoutChild = false;

  double _widthFor(BoxConstraints constraints) {
    if (constraints.hasBoundedWidth) return constraints.maxWidth;
    var fallback = _maxFallbackWidth;
    final view = this.view;
    if (view != null && view.devicePixelRatio > 0) {
      final screen = view.physicalSize.width / view.devicePixelRatio;
      if (screen.isFinite && screen > 0) {
        fallback = math.min(fallback, screen);
      }
    }
    return math.max(constraints.minWidth, fallback);
  }

  @override
  double get layoutInfo => _widthFor(constraints);

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    final width = _widthFor(constraints);
    var result = constraints.hasBoundedWidth
        ? constraints
        : constraints.copyWith(maxWidth: width);
    if (_answeredWithoutChild) {
      // The parent sized this box from intrinsics before the message
      // existed; let the message take its own height for this frame.
      result = result.copyWith(minHeight: 0, maxHeight: double.infinity);
    }
    return result;
  }

  double _fromChild(double Function(RenderBox child) query) {
    final child = this.child;
    if (child != null) return query(child);
    // Nothing is built before the first layout. Answer zero now and ask
    // the parent to measure again once the message exists.
    _answeredWithoutChild = true;
    if (!_relayoutScheduled) {
      _relayoutScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _relayoutScheduled = false;
        _answeredWithoutChild = false;
        if (!attached) return;
        markNeedsLayout();
        // The parent cached the zero answer; make it measure again even when
        // this box is a relayout boundary.
        parent?.markNeedsLayout();
      });
    }
    return 0;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _fromChild((child) => child.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _fromChild((child) => child.getMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _fromChild((child) => child.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _fromChild((child) => child.getMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return constraints.constrain(
      child.getDryLayout(_childConstraints(constraints)),
    );
  }

  // Answered from the last built message, like the intrinsics.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final constraints = this.constraints;
    runLayoutCallback();
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final onLayout = this.onLayout;
    final watch = onLayout == null ? null : (Stopwatch()..start());
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    final childSize = child.size;
    size = constraints.constrain(childSize);
    if (onLayout != null) {
      // In debug builds RenderBox.size also holds its originating box.
      final measured = Size(childSize.width, childSize.height);
      onLayout(measured, _widthFor(constraints), watch!.elapsed);
    }
  }

  bool get _overflows =>
      child != null &&
      (child!.size.width > size.width + 0.5 ||
          child!.size.height > size.height + 0.5);

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (!_overflows) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    // Never paint outside the view, even while the parent's sizing catches
    // up with the message.
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer is ClipRectLayer ? layer as ClipRectLayer : null,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      child?.hitTest(result, position: position) ?? false;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline);
}

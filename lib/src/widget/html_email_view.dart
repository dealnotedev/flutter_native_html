import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoAdaptiveTextSelectionToolbar,
        CupertinoLocalizations,
        CupertinoTheme,
        cupertinoTextSelectionHandleControls;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart'
    show AdaptiveTextSelectionToolbar, MaterialLocalizations, SelectionArea;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../analysis/email_color_policy.dart';
import '../analysis/html_document_insets.dart';
import '../analysis/media_breakpoints.dart';
import '../config/html_color_transform.dart';
import '../config/html_image_info.dart';
import '../config/html_render_config.dart';
import '../css/css_selector.dart';
import '../css/css_stylesheet.dart';
import '../css/email_color_transform.dart';
import '../css/html_style.dart';
import '../css/css_user_styles.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';
import '../parsing/url_normalizer.dart';
import '../rendering/fragment_targets.dart';
import '../rendering/html_link_info.dart';
import '../rendering/html_tree_builder.dart';
import '../rendering/layout/inline_selection.dart';
import 'fallback_horizontal_padding.dart';
import 'fit_to_width.dart';
import 'html_email_zoom.dart';
import 'html_ink_overflow.dart';

/// A native (no-WebView) widget that renders an HTML email body.
///
/// Pipeline: parse + sanitize → resolve CSS (inline + `<style>`) → build a
/// Flutter widget tree of paragraphs, lists, tables and inline images. Remote
/// images are blocked by default; links are surfaced through
/// [HtmlRenderConfig.onLinkTap] rather than opened automatically.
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
class HtmlEmailView extends StatefulWidget {
  /// Renders the raw HTML email body [html].
  const HtmlEmailView({
    super.key,
    required this.html,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
  }) : document = null;

  /// Renders an already parsed/sanitized document. Useful when the host caches
  /// preparation outside frequent widget rebuilds.
  ///
  /// Parsing limits and sanitization are applied by [HtmlEmailParser], not
  /// repeated from [config]. Treat the document DOM as immutable after parsing;
  /// prepare a new document when changing content or its sanitization policy.
  const HtmlEmailView.document({
    super.key,
    required this.document,
    this.config = const HtmlRenderConfig(),
    this.zoomController,
  }) : html = '';

  /// The raw HTML email body.
  final String html;

  /// The prepared document rendered by [HtmlEmailView.document].
  final ParsedEmail? document;

  /// Rendering configuration (image policy, link handling, styling, custom
  /// handlers). Defaults to the privacy-first configuration.
  final HtmlRenderConfig config;

  /// Reads or resets the pinch zoom when [HtmlRenderConfig.zoom] is set.
  /// Without one, the view keeps its own and resets it for a new message.
  final HtmlZoomController? zoomController;

  /// The number of message builds (style cascade plus widget tree) performed
  /// by all views since the program started. A diagnostic for tests and
  /// performance work; it never resets.
  @visibleForTesting
  static int get debugDocumentBuildCount => _documentBuildCount;
  static int _documentBuildCount = 0;

  @override
  State<HtmlEmailView> createState() => _HtmlEmailViewState();
}

/// Everything a message build reads from the widget and its ancestors.
/// Any change starts a new build generation.
typedef _ViewInputs = ({
  ParsedEmail document,
  HtmlRenderConfig config,
  Brightness? brightness,
  String? fontFamily,
  TextScaler? textScaler,
  Locale? locale,
});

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

/// The reason a message cannot be rendered at all.
sealed class _Failure {
  const _Failure();
}

class _LimitFailure extends _Failure {
  const _LimitFailure(this.exception);
  final HtmlContentLimitException exception;
}

class _ErrorFailure extends _Failure {
  const _ErrorFailure(this.error, this.plainText);
  final Object error;
  final String plainText;
}

class _HtmlEmailViewState extends State<HtmlEmailView> {
  ParsedEmail? _parsed;
  String? _parsedSource;
  _Failure? _parseFailure;

  _ViewInputs? _inputs;
  int _generation = 0;
  _BuiltDocument? _document;

  /// The host's media features, without the layout width.
  CssMediaEnvironment? _media;

  /// The only state kept from a build: the link recognizers it created.
  List<GestureRecognizer> _recognizers = const [];

  final _canvasColor = ValueNotifier<Color?>(null);

  /// The colour decision last reported to `HtmlRenderConfig.onColorDecision`.
  HtmlEmailColorDecision? _colorDecision;

  /// Reports [decision] after the current frame (the view decides during
  /// layout) when it differs from the last one.
  void _reportColorDecision(HtmlEmailColorDecision decision) {
    if (decision == _colorDecision) return;
    _colorDecision = decision;
    if (widget.config.onColorDecision == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _colorDecision != decision) return;
      try {
        widget.config.onColorDecision?.call(decision);
      } catch (error, stack) {
        _report(error, stack);
      }
    });
  }

  HtmlInsetsEstimator? _estimator;

  HtmlZoomController? _ownZoom;

  HtmlZoomController get _zoomController =>
      widget.zoomController ?? (_ownZoom ??= HtmlZoomController());

  @override
  void didUpdateWidget(covariant HtmlEmailView oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      _parsed = null; // re-parse on next build
      _parseFailure = null;
    }
    // A new message starts unzoomed (a host controller is the host's call),
    // and its colour decision is reported even when it equals the last.
    if (oldWidget.html != widget.html ||
        !identical(oldWidget.document, widget.document)) {
      _ownZoom?.reset();
      _colorDecision = null;
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    _canvasColor.dispose();
    _ownZoom?.dispose();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers = const [];
  }

  // --- Errors ---

  void _report(Object error, StackTrace stack, {bool flutterError = true}) {
    if (flutterError) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'flutter_native_html',
          context: ErrorDescription('while rendering an HTML email'),
        ),
      );
    }
    final onError = widget.config.onError;
    if (onError == null) return;
    try {
      onError(error, stack);
    } catch (callbackError, callbackStack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: callbackError,
          stack: callbackStack,
          library: 'flutter_native_html',
          context: ErrorDescription('in HtmlRenderConfig.onError'),
        ),
      );
    }
  }

  Widget _failureWidget(BuildContext context, _Failure failure) {
    final config = widget.config;
    switch (failure) {
      case _LimitFailure(:final exception):
        final builder = config.contentLimitBuilder;
        if (builder != null) {
          try {
            return builder(context, exception);
          } catch (error, stack) {
            _report(error, stack);
          }
        }
        return Semantics(
          liveRegion: true,
          child: Text(config.contentLimitMessage),
        );
      case _ErrorFailure(:final error, :final plainText):
        final builder = config.errorBuilder;
        if (builder != null) {
          try {
            return builder(context, error, plainText);
          } catch (builderError, stack) {
            _report(builderError, stack);
          }
        }
        return Text(plainText);
    }
  }

  // --- Parsing ---

  ParsedEmail? _ensureParsed() {
    final prepared = widget.document;
    if (prepared != null) {
      _parseFailure = null;
      return prepared;
    }
    if ((_parsed != null || _parseFailure != null) &&
        _parsedSource == widget.html) {
      return _parsed;
    }
    final config = widget.config;
    _parsed = null;
    _parseFailure = null;
    _parsedSource = widget.html;
    // Inline data: images have their own allowance; the parser applies the
    // exact split once it has scanned the markup.
    final length = widget.html.length;
    if (length > config.maxHtmlCharacters + config.maxDataUriCharacters) {
      _parseFailure = _LimitFailure(
        HtmlContentLimitException(
          HtmlContentLimit.htmlCharacters,
          observed: length - config.maxDataUriCharacters,
          allowed: config.maxHtmlCharacters,
        ),
      );
      return null;
    }
    try {
      _parsed = HtmlEmailParser(
        sanitizer: config.sanitizer,
        maxHtmlCharacters: config.maxHtmlCharacters,
        maxDomNodes: config.maxDomNodes,
        maxDomDepth: config.maxDomDepth,
        maxCssCharacters: config.maxCssCharacters,
        maxCssRules: config.maxCssRules,
        maxDataUriCharacters: config.maxDataUriCharacters,
      ).parse(widget.html);
    } on HtmlContentLimitException catch (exception) {
      _parseFailure = _LimitFailure(exception);
    } catch (error, stack) {
      _report(error, stack);
      _parseFailure = _ErrorFailure(error, _plainTextOfSource(widget.html));
    }
    return _parsed;
  }

  // --- Inputs ---

  _ViewInputs _readInputs(ParsedEmail document) {
    final config = widget.config;
    // Aspect-specific lookups: only these values (not, say, the keyboard
    // inset or every frame of a theme animation) can start a new build.
    final followsHost =
        config.colorMode == HtmlEmailColorMode.auto &&
        config.brightness == null;
    return (
      document: document,
      config: config,
      brightness: followsHost
          ? CupertinoTheme.maybeBrightnessOf(context) ?? Brightness.light
          : null,
      fontFamily:
          config.defaultFontFamily ??
          DefaultTextStyle.of(context).style.fontFamily,
      textScaler: MediaQuery.maybeTextScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
  }

  /// Whether [a] and [b] build the same message. Media feature overrides
  /// are left out: they start a new build only when they change a media
  /// query result (see [build]).
  static bool _sameInputs(_ViewInputs a, _ViewInputs? b) {
    if (b == null) return false;
    if (a == b) return true;
    if (a.config.mediaFeatures == b.config.mediaFeatures) return false;
    _ViewInputs withoutOverrides(_ViewInputs inputs) => (
      document: inputs.document,
      config: inputs.config.copyWith(clearMediaFeatures: true),
      brightness: inputs.brightness,
      fontFamily: inputs.fontFamily,
      textScaler: inputs.textScaler,
      locale: inputs.locale,
    );
    return withoutOverrides(a) == withoutOverrides(b);
  }

  /// The host's media features that the message's `@media` queries read,
  /// with [HtmlRenderConfig.mediaFeatures] applied. Only those aspects of
  /// [MediaQuery] are looked up, so other changes never rebuild the view.
  CssMediaEnvironment _readMedia(_ViewInputs inputs) {
    final overrides = widget.config.mediaFeatures;
    final breakpoints = HtmlMediaBreakpoints.of(inputs.document.stylesheet);
    bool reads(int bits) => breakpoints.dependsOn(bits);
    return CssMediaEnvironment.resolve(
      width: 0,
      // The height drives height media features and the viewport-height
      // units (`vh`); it is read (and the view rebuilt when it changes) only
      // when the message uses one of them.
      height:
          overrides?.viewportHeight == null &&
              (reads(
                    CssMediaDependency.height | CssMediaDependency.deviceHeight,
                  ) ||
                  inputs.document.usesViewportHeightUnits)
          ? MediaQuery.maybeSizeOf(context)?.height
          : null,
      devicePixelRatio:
          overrides?.devicePixelRatio == null &&
              reads(CssMediaDependency.resolution)
          ? MediaQuery.maybeDevicePixelRatioOf(context)
          : null,
      disableAnimations:
          overrides?.prefersReducedMotion == null &&
              reads(CssMediaDependency.reducedMotion)
          ? MediaQuery.maybeDisableAnimationsOf(context)
          : null,
      highContrast:
          overrides?.prefersHighContrast == null &&
              reads(CssMediaDependency.contrast)
          ? MediaQuery.maybeHighContrastOf(context)
          : null,
      overrides: overrides,
    );
  }

  // --- Build ---

  @override
  Widget build(BuildContext context) {
    final document = _ensureParsed();
    final failure = _parseFailure;
    if (document == null || failure != null) {
      _invalidate();
      return _failureWidget(context, failure!);
    }
    final inputs = _readInputs(document);
    if (!_sameInputs(inputs, _inputs)) _invalidate();
    _inputs = inputs;
    final media = _readMedia(inputs);
    final previous = _media;
    if (media != previous) {
      _media = media;
      _estimator = null;
      // Rebuild only when a media query result changes at the built width,
      // or the height `vh` units resolve against does.
      final cached = _document;
      if (cached != null &&
          cached.generation == _generation &&
          (!cached.width.isFinite ||
              HtmlMediaBreakpoints.of(
                    document.stylesheet,
                  ).signature(media.copyWith(width: cached.width)) !=
                  cached.media ||
              (document.usesViewportHeightUnits &&
                  media.height != previous?.height))) {
        _invalidate();
      }
    }
    final config = inputs.config;

    Widget body = _HostBuilders(
      config: config,
      child: _DocumentLayout(
        generation: _generation,
        view: View.maybeOf(context),
        builder: _layoutDocument,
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
    if (zoom != null) {
      body = HtmlEmailZoom(
        config: zoom,
        controller: _zoomController,
        child: body,
      );
    }
    // Like a browser, the message's base direction is its own (LTR unless
    // configured), not the host app's.
    body = Directionality(
      textDirection: config.effectiveDocumentDirection,
      child: body,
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
    _generation++;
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
    child = HtmlSelectionStructure(child: child);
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

  // --- Callbacks read at event time ---

  /// The config handed to the tree builder: its callbacks forward to the
  /// current widget's, so a host closure recreated on every build takes
  /// effect without rebuilding the message.
  ///
  /// Each forwarder is installed only when the host's callback is set:
  /// whether a callback exists decides what is built (recognizers, hover
  /// regions, tap targets), and [HtmlRenderConfig] equality compares
  /// callbacks by presence, so a change in presence rebuilds the message.
  HtmlRenderConfig _builderConfig(HtmlRenderConfig config) {
    final links = config.links;
    // Every activation (tap, click, screen reader tap) goes through
    // [_activateLink], which calls the host's `onActivate`, `onTap` or
    // deprecated `onLinkTap` and runs the in-message default action.
    final activates =
        links?.onTap != null ||
        links?.onActivate != null ||
        // ignore: deprecated_member_use_from_same_package
        config.onLinkTap != null;
    return config.copyWith(
      links: links == null && !activates
          ? null
          : HtmlLinkCallbacks(
              onTap: links?.onTap == null ? null : _linkCallbackTap,
              onLongPress: links?.onLongPress == null
                  ? null
                  : _linkCallbackLongPress,
              onSecondaryTap: links?.onSecondaryTap == null
                  ? null
                  : _linkCallbackSecondaryTap,
              onHover: links?.onHover == null ? null : _linkCallbackHover,
              onActivate: activates ? _activateLink : null,
            ),
      clearLinks: links == null && !activates,
      // ignore: deprecated_member_use_from_same_package
      onLinkTap: config.onLinkTap == null ? null : _linkTap,
      onImageInfoTap: config.onImageInfoTap == null ? null : _imageInfoTap,
      // ignore: deprecated_member_use_from_same_package
      onImageTap: config.onImageTap == null ? null : _imageTap,
      blockedImageInfoBuilder: config.blockedImageInfoBuilder == null
          ? null
          : _blockedImageInfo,
      // ignore: deprecated_member_use_from_same_package
      blockedImageBuilder: config.blockedImageBuilder == null
          ? null
          : _blockedImage,
      imageErrorBuilder: config.imageErrorBuilder == null ? null : _imageError,
    );
  }

  void _linkCallbackTap(HtmlLinkInfo link) =>
      widget.config.links?.onTap?.call(link);

  void _linkCallbackLongPress(HtmlLinkInfo link) =>
      widget.config.links?.onLongPress?.call(link);

  void _linkCallbackSecondaryTap(HtmlLinkInfo link) =>
      widget.config.links?.onSecondaryTap?.call(link);

  void _linkCallbackHover(HtmlLinkInfo? link) =>
      widget.config.links?.onHover?.call(link);

  /// Scrolls the view to a fragment of the message; null while the view
  /// cannot scroll itself (the controller installs one). Links into the
  /// message use it as their default action.
  HtmlFragmentNavigator? _fragmentNavigator;

  HtmlFragmentNavigator? get _navigator =>
      _fragmentNavigator ?? HtmlFragmentNavigator.debugOverride;

  /// Whether [link] points into the message at a target the view can
  /// scroll to now.
  bool _navigatesInMessage(HtmlLinkInfo link) {
    final fragment = link.fragment;
    if (fragment == null || !link.hasFragmentTarget) return false;
    final navigator = _navigator;
    return navigator != null && navigator.canNavigateTo(fragment);
  }

  /// The single routing of link activations (taps, clicks and screen
  /// reader taps on anchors, auto-detected links, button cells and the
  /// links of custom handlers), read at event time.
  ///
  /// With the host's `onActivate`, it is called and `onTap` is not; a false
  /// result (now or later) runs the link's in-message default action. An
  /// exception or a failed future is reported and counts as handled; a
  /// result after the view is disposed does nothing. Without it, a link
  /// into the message the view can scroll to is scrolled to, and every
  /// other link goes to `onTap` or the deprecated `onLinkTap`.
  bool _activateLink(HtmlLinkInfo link) {
    final config = widget.config;
    final activate = config.links?.onActivate;
    if (activate != null) {
      FutureOr<bool> result;
      try {
        result = activate(link);
      } catch (error, stack) {
        _report(error, stack);
        return true;
      }
      if (result is Future<bool>) {
        result.then(
          (handled) {
            if (!handled && mounted) _defaultLinkAction(link);
          },
          onError: (Object error, StackTrace stack) {
            _report(error, stack);
          },
        );
      } else if (!result) {
        _defaultLinkAction(link);
      }
      return true;
    }
    if (_navigatesInMessage(link)) {
      _navigate(link.fragment!);
      return true;
    }
    final tap = config.links?.onTap;
    if (tap != null) {
      tap(link);
      return true;
    }
    // ignore: deprecated_member_use_from_same_package
    final legacy = config.onLinkTap;
    // The legacy callback receives a string hosts pass to Uri.parse.
    if (legacy != null && Uri.tryParse(link.url) != null) {
      legacy(link.url, link.attributes);
    }
    return true;
  }

  /// The in-message default action of [link]: scroll to its fragment when
  /// it points into the message. The view never opens URLs.
  void _defaultLinkAction(HtmlLinkInfo link) {
    if (_navigatesInMessage(link)) _navigate(link.fragment!);
  }

  void _navigate(String fragment) {
    final navigator = _navigator;
    if (navigator == null) return;
    navigator
        .navigateTo(fragment)
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            _report(error, stack);
          },
        );
  }

  void _linkTap(String url, Map<String, String> attributes) =>
      // ignore: deprecated_member_use_from_same_package
      widget.config.onLinkTap?.call(url, attributes);

  void _imageInfoTap(HtmlImageInfo info) =>
      widget.config.onImageInfoTap?.call(info);

  void _imageTap(String src, Map<String, String> attributes) =>
      // ignore: deprecated_member_use_from_same_package
      widget.config.onImageTap?.call(src, attributes);

  /// Invokes the host's placeholder builder inside its own [Builder], so its
  /// inherited lookups (for example `MediaQuery.of`) rebuild only the
  /// placeholder. The builder is read from [_HostBuilders], so a new closure
  /// rebuilds the placeholders (and only them) although the equal config
  /// keeps the message.
  Widget _blockedImageInfo(BuildContext _, HtmlImageInfo info) => Builder(
    builder: (context) {
      final builder = _HostBuilders.of(
        context,
        _HostBuilder.blockedImageInfo,
      )?.blockedImageInfoBuilder;
      if (builder == null) return const SizedBox.shrink();
      try {
        return builder(context, info);
      } catch (error, stack) {
        _report(error, stack);
        return const SizedBox.shrink();
      }
    },
  );

  /// Like [_blockedImageInfo], for the deprecated
  /// [HtmlRenderConfig.blockedImageBuilder].
  Widget _blockedImage(
    BuildContext _,
    String src,
    Map<String, String> attributes,
  ) => Builder(
    builder: (context) {
      // ignore: deprecated_member_use_from_same_package
      final builder = _HostBuilders.of(
        context,
        _HostBuilder.blockedImage,
      )?.blockedImageBuilder;
      if (builder == null) return const SizedBox.shrink();
      try {
        return builder(context, src, attributes);
      } catch (error, stack) {
        _report(error, stack);
        return const SizedBox.shrink();
      }
    },
  );

  /// Calls the host's current [HtmlRenderConfig.imageErrorBuilder] when an
  /// image fails, guarding the message against a throwing builder. [context]
  /// is the failed image's, which rebuilds when the host passes a new
  /// closure.
  Widget _imageError(BuildContext context, HtmlImageInfo info, Object error) {
    final builder = _HostBuilders.of(
      context,
      _HostBuilder.imageError,
    )?.imageErrorBuilder;
    if (builder == null) return const SizedBox.shrink();
    try {
      return builder(context, info, error);
    } catch (builderError, stack) {
      _report(builderError, stack);
      return const SizedBox.shrink();
    }
  }

  // --- Message build (during layout) ---

  Widget _layoutDocument(BuildContext layoutContext, double width) {
    final inputs = _inputs!;
    final breakpoints = HtmlMediaBreakpoints.of(inputs.document.stylesheet);
    final media = width.isFinite
        ? breakpoints.signature(_media!.copyWith(width: width))
        : HtmlMediaSignature.none;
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

    _disposeRecognizers();
    _document = null;
    Widget built;
    var widthDependent = true;
    try {
      final result = _buildDocument(layoutContext, inputs, width);
      built = result.widget;
      widthDependent = result.widthDependent;
    } on CssMatchLimitException catch (error, stack) {
      // A pathological stylesheet exhausted the selector budget: render the
      // message with its inline styles only instead of refusing it.
      _report(error, stack, flutterError: false);
      _disposeRecognizers();
      try {
        final result = _buildDocument(
          layoutContext,
          inputs,
          width,
          withoutAuthorCss: true,
        );
        built = result.widget;
        widthDependent = result.widthDependent;
      } catch (error, stack) {
        built = _buildFailure(layoutContext, inputs.document, error, stack);
      }
    } catch (error, stack) {
      built = _buildFailure(layoutContext, inputs.document, error, stack);
    }
    _document = _BuiltDocument(
      widget: built,
      generation: _generation,
      width: width,
      element: layoutContext,
      media: media,
      widthDependent: widthDependent,
    );
    return built;
  }

  Widget _buildFailure(
    BuildContext context,
    ParsedEmail document,
    Object error,
    StackTrace stack,
  ) {
    _disposeRecognizers();
    _report(error, stack);
    _canvasColor.value = null;
    String plainText;
    try {
      plainText = _plainTextOf(document.root);
    } catch (_) {
      plainText = '';
    }
    return _failureWidget(context, _ErrorFailure(error, plainText));
  }

  ({Widget widget, bool widthDependent}) _buildDocument(
    BuildContext layoutContext,
    _ViewInputs inputs,
    double width, {
    bool withoutAuthorCss = false,
  }) {
    HtmlEmailView._documentBuildCount++;
    final config = inputs.config;
    final media = _media!.copyWith(width: width);
    var parsed = inputs.document;
    if (withoutAuthorCss) {
      parsed = ParsedEmail(
        root: parsed.root,
        stylesheet: CssStylesheet(const []),
        colorScheme: parsed.colorScheme,
        lineHeightQuirk: parsed.lineHeightQuirk,
        allowDataUriImages: parsed.allowDataUriImages,
      );
    }
    // The colour policy has a selector budget of its own (and degrades to
    // the light presentation), so dark mode never rejects a message.
    final colors = resolveEmailColorPolicy(
      parsed,
      width: width,
      config: config,
      brightness: inputs.brightness ?? Brightness.light,
      media: media,
    );
    final rootFontFamily = inputs.fontFamily;
    final rootStyle = HtmlStyle(
      textDirection: config.effectiveDocumentDirection,
      fontSize: config.baseFontSize,
      color: config.defaultColor ?? colors.text,
      fontFamilies: rootFontFamily != null ? [rootFontFamily] : null,
      fallbackFontFamily: config.fallbackFontFamily,
      appFontFamilyFallback: config.fontFamilyFallback.isEmpty
          ? null
          : config.fontFamilyFallback,
      // CSS `normal` (font metrics) unless the host asks for another.
      lineHeight: config.defaultLineHeight,
    );
    // The host's user style sheet and custom styles, also seen by the
    // colour policy and the layout analyses.
    final userStyles = CssUserStyles.of(config);
    _reportUserSheetLimit(userStyles);
    HtmlTreeBuilder? builder;
    final resolver = StyleResolver(
      stylesheet: parsed.stylesheet,
      rootStyle: rootStyle,
      availableWidth: width,
      brightness: colors.brightness,
      matchContext: CssMatchContext(
        maxVisits: config.maxCssMatchVisits,
        // Rules written for Outlook.com's dark mode apply when adapted.
        emulatedRootAttributes: colors.adapt
            ? EmailColorTransform.clientDarkMarkers
            : const {},
      ),
      media: media,
      canvasColor: colors.canvas,
      colorTransform: colors.adapt
          ? EmailColorTransform(
              darkBackgroundColor: colors.canvas,
              strategy: config.colorTransform,
            )
          : null,
      colorStrategy: config.colorTransform,
      honorsLightOnlyElements:
          config.lightOnlyPolicy != HtmlLightOnlyPolicy.ignore,
      // The background image policy, as the box decoration applies it.
      paintsBackgroundImage: (url) {
        final session = builder?.session;
        return session == null || session.resolveCssImage(url) != null;
      },
      linkColor: config.linkColor,
      documentColorScheme: parsed.colorScheme,
      userStyles: userStyles,
    );

    final tree = builder = HtmlTreeBuilder(
      config: _builderConfig(config),
      buildContext: layoutContext,
      rootStyle: rootStyle,
      resolver: resolver,
      lineHeightQuirk: parsed.lineHeightQuirk,
      allowDataUriImages: parsed.allowDataUriImages,
      baseUri: _documentBaseUri(config, inputs.document),
      documentUri: config.baseUri,
    );
    final Widget root;
    try {
      root = tree.buildRoot(parsed.root);
    } finally {
      // Keep only the link registry; the builder and its style caches are
      // released with this frame.
      _recognizers = List.of(tree.recognizers);
    }
    // A pathological stylesheet spent the selector budget: the resolver
    // kept the rules matched so far and inline styles for the rest.
    if (resolver.matchLimitReached case final limit?) {
      _report(limit, StackTrace.current, flutterError: false);
    }
    Widget rendered = switch (config.overflow) {
      // On a narrow viewport, present an oversized (non-responsive) email
      // whole by scaling it to fit, like a mobile mail client. Responsive
      // emails resolve their widths to percentages and normally stay at
      // scale 1; genuinely oversized minimum layouts are shrunk.
      HtmlOverflowStrategy.fitToWidth => HtmlInkOverflowClip(
        child: FitToWidth(
          declaredWidthHint: tree.maxDeclaredFixedWidth,
          minScale: config.fitToWidthMinScale,
          child: root,
        ),
      ),
      HtmlOverflowStrategy.horizontalScroll => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: FitToWidth(
          declaredWidthHint: tree.maxDeclaredFixedWidth,
          scaleDown: false,
          viewportWidth: width,
          child: root,
        ),
      ),
      // Like a WebView frame, the message never paints over the host UI
      // around the view (a negative margin, a fixed 600px table).
      HtmlOverflowStrategy.clip => HtmlInkOverflowClip(child: root),
    };
    var canvas = colors.canvas;
    final html = parsed.root.parent;
    if (html != null) {
      final background = resolver
          .resolve(html, rootStyle.inheritedOnly())
          .backgroundColor;
      if (background != null) canvas = Color.alphaBlend(background, canvas);
    }
    _canvasColor.value = canvas;
    _reportColorDecision(colors.decision(canvasColor: canvas));
    rendered = RepaintBoundary(
      child: ColoredBox(color: canvas, child: rendered),
    );
    return (
      widget: rendered,
      // The breakpoints of the user style sheet are not tracked: a sheet
      // with `@media` rules rebuilds at every width.
      widthDependent:
          tree.readsAvailableWidth || userStyles.sheet.mediaQueries.isNotEmpty,
    );
  }

  /// The user style sheet text last reported as over a limit.
  String? _reportedUserSheet;

  /// Reports, once per text, a user style sheet ignored for being over the
  /// `maxCssCharacters` or `maxCssRules` limit.
  void _reportUserSheetLimit(CssUserStyles userStyles) {
    final limit = userStyles.sheetLimit;
    final text = widget.config.userStyleSheet;
    if (limit == null || text == null || identical(text, _reportedUserSheet)) {
      return;
    }
    _reportedUserSheet = text;
    _report(limit, StackTrace.current, flutterError: false);
  }
}

// --- The document base URL ---

/// The trimmed `href` of the message's first `<base>` with one, or null.
///
/// The one place the view reads the message's base: the parser removes
/// `<base>` from the rendered body, so this reads the document head.
// Integration note: point this at the parser's facts (`facts.baseHref`),
// read before sanitizing, once they exist.
String? _documentBaseHref(ParsedEmail email) {
  final html = email.root.parent;
  if (html == null) return null;
  for (final section in html.children) {
    if (section.localName != 'head') continue;
    for (final base in section.getElementsByTagName('base')) {
      final href = base.attributes['href'];
      if (href != null) return href.trim();
    }
  }
  return null;
}

/// The document's base URL: the message's `<base href>` resolved against
/// [HtmlRenderConfig.baseUri] (or alone when it is absolute), otherwise
/// that URL itself. Only absolute `http` and `https` URLs the sanitizer
/// allows on links count.
Uri? _documentBaseUri(HtmlRenderConfig config, ParsedEmail email) {
  Uri? usable(Uri? uri) {
    if (uri == null || !uri.hasScheme) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    return config.sanitizer.allowsLinkUrl(uri.toString()) ? uri : null;
  }

  final own = config.baseUri;
  final href = _documentBaseHref(email);
  if (href != null && href.isNotEmpty) {
    var url = HtmlNormalizedUrl.parse(href);
    if (url.isRelative && own != null && own.hasScheme) {
      url = url.resolveAgainst(own);
    }
    final resolved = url.isRelative ? null : usable(url.uri);
    if (resolved != null) return resolved;
  }
  return usable(own);
}

// --- Plain text extraction for the error fallback ---

const _blockTags = {
  'address',
  'article',
  'aside',
  'blockquote',
  'br',
  'dd',
  'div',
  'dl',
  'dt',
  'figcaption',
  'figure',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hr',
  'li',
  'main',
  'nav',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'tr',
  'ul',
};

final _spaces = RegExp(r'[ \t\r\f ]+');
final _blankLines = RegExp(r'\n\s*\n\s*(\n\s*)+');

String _normalizePlainText(String text) => text
    .split('\n')
    .map((line) => line.replaceAll(_spaces, ' ').trim())
    .join('\n')
    .replaceAll(_blankLines, '\n\n')
    .trim();

/// A best-effort plain text of [root]: text content with line breaks at
/// block boundaries.
String _plainTextOf(dom.Element root) {
  final buffer = StringBuffer();
  void visit(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(node.data.replaceAll('\n', ' '));
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName;
    if (tag == 'script' || tag == 'style' || tag == 'head') return;
    final block = _blockTags.contains(tag);
    if (block) buffer.write('\n');
    for (final child in node.nodes) {
      visit(child);
    }
    if (tag == 'td' || tag == 'th') buffer.write(' ');
    if (block) buffer.write('\n');
  }

  visit(root);
  return _normalizePlainText(buffer.toString());
}

final _tag = RegExp(r'<[^>]*>');
final _hidden = RegExp(
  r'<(script|style|head)\b[^>]*>.*?</\1\s*>',
  caseSensitive: false,
  dotAll: true,
);
final _breakTag = RegExp(
  r'<(br|/p|/div|/tr|/li|/h[1-6])\b[^>]*>',
  caseSensitive: false,
);

/// Plain text of raw [html] that could not be parsed.
String _plainTextOfSource(String html) {
  final text = html
      .replaceAll(_hidden, ' ')
      .replaceAll(_breakTag, '\n')
      .replaceAll(_tag, ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  return _normalizePlainText(text);
}

// --- Host builders ---

/// The host builders a widget in the message can depend on.
enum _HostBuilder { blockedImageInfo, blockedImage, imageError }

/// Gives the message's widgets the host's current builder callbacks.
///
/// [HtmlRenderConfig] compares callbacks by presence, so a config that only
/// carries a new closure keeps the built message. Event callbacks are read
/// when the event happens; a builder's output, though, is already on screen.
/// The widgets that run a host builder depend on that builder here, and are
/// built again (alone) when the host passes a different one.
class _HostBuilders extends InheritedModel<_HostBuilder> {
  const _HostBuilders({required this.config, required super.child});

  final HtmlRenderConfig config;

  Object? _builder(_HostBuilder aspect) => switch (aspect) {
    _HostBuilder.blockedImageInfo => config.blockedImageInfoBuilder,
    // ignore: deprecated_member_use_from_same_package
    _HostBuilder.blockedImage => config.blockedImageBuilder,
    _HostBuilder.imageError => config.imageErrorBuilder,
  };

  /// The current [config], registering [context] as depending on the
  /// builder named by [aspect].
  static HtmlRenderConfig? of(BuildContext context, _HostBuilder aspect) =>
      InheritedModel.inheritFrom<_HostBuilders>(
        context,
        aspect: aspect,
      )?.config;

  @override
  bool updateShouldNotify(_HostBuilders oldWidget) => _HostBuilder.values.any(
    (aspect) => _builder(aspect) != oldWidget._builder(aspect),
  );

  @override
  bool updateShouldNotifyDependent(
    _HostBuilders oldWidget,
    Set<_HostBuilder> dependencies,
  ) => dependencies.any(
    (aspect) => _builder(aspect) != oldWidget._builder(aspect),
  );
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
  });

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
      _RenderDocumentLayout(view);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderDocumentLayout renderObject,
  ) {
    renderObject.view = view;
  }
}

class _RenderDocumentLayout extends RenderBox
    with
        RenderObjectWithChildMixin<RenderBox>,
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<double, RenderBox> {
  _RenderDocumentLayout(this.view);

  FlutterView? view;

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
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = constraints.constrain(child.size);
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

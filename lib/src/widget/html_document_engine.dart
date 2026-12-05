import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoTheme;
import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../accessibility/contrast_floor.dart';
import '../accessibility/image_animation.dart';
import '../analysis/email_color_policy.dart';
import '../analysis/html_plain_text.dart' show plainTextOfHtmlSource;
import '../analysis/media_breakpoints.dart';
import '../config/html_accessibility_config.dart';
import '../config/html_color_transform.dart';
import '../config/html_email_localizations.dart';
import '../config/html_image_info.dart';
import '../config/html_image_report.dart';
import '../config/html_image_resolver.dart';
import '../config/html_render_config.dart';
import '../config/html_svg.dart';
import '../css/css_selector.dart';
import '../css/css_stylesheet.dart';
import '../css/css_user_styles.dart';
import '../css/email_color_transform.dart';
import '../css/html_style.dart';
import '../css/style_resolver.dart';
import '../fonts/html_font_session.dart';
import '../images/image_view_scope.dart';
import '../parsing/html_email_parser.dart';
import '../parsing/utf16.dart';
import '../preparation/plain_text_fallback.dart';
import '../rendering/builder/fragment_registry.dart';
import '../rendering/fragment_targets.dart';
import '../rendering/html_link_info.dart';
import '../rendering/html_tree_builder.dart';
import '../rendering/link_gestures.dart' show HtmlFragmentLinkCallbacks;
import 'controller/fragment_navigation.dart' show htmlHasInMessageLinks;
import 'controller/image_consent.dart';
import 'fit_to_width.dart';
import 'html_ink_overflow.dart';
import 'plain_text_fallback.dart';
import 'quote_fold_scope.dart';

/// Everything a message build reads from its widget and ancestors.
@internal
typedef HtmlDocumentInputs = ({
  ParsedEmail document,
  HtmlRenderConfig config,
  Brightness? brightness,
  String? fontFamily,
  TextScaler? textScaler,
  Locale? linkDetectionLocale,
  bool highContrast,
});

/// The reason a message cannot be rendered at all.
@internal
sealed class HtmlDocumentFailure {
  const HtmlDocumentFailure();
}

/// A parse limit rejected the message.
@internal
class HtmlDocumentLimitFailure extends HtmlDocumentFailure {
  /// Creates the failure; the plain text of [source] (at most
  /// [maxCharacters]) is computed when shown.
  HtmlDocumentLimitFailure(this.exception, this.source, this.maxCharacters)
    : isPlainText = false;

  HtmlDocumentLimitFailure.plainText(
    this.exception,
    this.source,
    this.maxCharacters,
  ) : isPlainText = true;

  final bool isPlainText;

  /// The limit.
  final HtmlContentLimitException exception;

  /// The rejected HTML ('' when unknown).
  final String source;

  /// The most characters the plain text is taken from.
  final int maxCharacters;

  /// The message's bounded plain text.
  late final String plainText = isPlainText
      ? htmlWellFormed(htmlSafePrefix(source, maxCharacters))
      : plainTextOfHtmlSource(source, maxCharacters: maxCharacters);
}

/// Building the message failed.
@internal
class HtmlDocumentErrorFailure extends HtmlDocumentFailure {
  /// Creates the failure.
  const HtmlDocumentErrorFailure(this.error, this.plainText);

  /// The error.
  final Object error;

  /// The message's plain text.
  final String plainText;
}

/// One build of a message at one width: the tree builder whose session
/// builds it (whole or in chunks), the colours and the canvas.
@internal
class HtmlDocumentSession {
  HtmlDocumentSession._({
    required this.tree,
    required this.resolver,
    required this.parsed,
    required this.colors,
    required this.rootStyle,
    required this.userStyles,
    required this.width,
    required this.withoutAuthorCss,
  });

  /// The tree builder of the build.
  final HtmlTreeBuilder tree;

  /// The style resolver of the build.
  final StyleResolver resolver;

  /// The message as built (without its author CSS after an exhausted
  /// selector budget).
  final ParsedEmail parsed;

  /// The colour policy.
  final EmailColorPolicy colors;

  /// The root style.
  final HtmlStyle rootStyle;

  /// The host's user styles.
  final CssUserStyles userStyles;

  /// The layout width.
  final double width;

  /// Whether the author CSS was dropped (exhausted selector budget).
  final bool withoutAuthorCss;

  /// The canvas colour (the colour policy's, under the `html` element's
  /// background), set by [HtmlDocumentEngine.finishSession].
  Color canvas = const Color(0xffffffff);

  /// Whether a decision of the build read the exact width.
  bool get widthDependent =>
      tree.readsAvailableWidth ||
      parsed.stylesheet.hasContainerQueries ||
      userStyles.sheet.hasContainerQueries;
}

/// The message pipeline shared by the box and sliver views.
///
/// It owns the inputs read from the widget and its ancestors (aspect
/// specific lookups), the media environment (only the [MediaQuery]
/// aspects the stylesheet uses), the colour policy, root style and
/// resolver construction, the builder config whose callbacks forward to
/// the current widget config, the host-builder model, failure widgets and
/// the plain-text fallback, selector-budget degradation, the canvas colour
/// and `onColorDecision` reporting, and the link recognizers.
@internal
class HtmlDocumentEngine {
  /// An engine reading the current config through [config] and whether its
  /// owner is still mounted through [mounted].
  HtmlDocumentEngine({
    required this.config,
    required this.mounted,
    this.onFontsChanged,
  });

  /// The current widget config.
  final HtmlRenderConfig Function() config;

  /// Whether the owner is mounted.
  final bool Function() mounted;

  /// Schedules a new frame when newly registered fonts change the tree.
  final VoidCallback? onFontsChanged;

  late final _fonts = HtmlFontSession(
    onChanged: () {
      if (!mounted()) return;
      invalidate();
      onFontsChanged?.call();
    },
    onError: (error, stack) => report_(error, stack, flutterError: false),
  );

  /// The number of message builds (or chunk-build sessions) of all
  /// engines.
  static int debugSessionCount = 0;

  // --- Images ---

  /// The message's images.
  late final HtmlImageViewScope images = HtmlImageViewScope(
    onReportChanged: _scheduleImageReport,
  );

  HtmlImageReport? _imageReport;
  bool _imageReportScheduled = false;

  void _scheduleImageReport() {
    if (_imageReportScheduled || config().onImageReport == null) return;
    _imageReportScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _imageReportScheduled = false;
        if (!mounted()) return;
        final report = images.recorder.report;
        if (report == _imageReport) return;
        _imageReport = report;
        try {
          config().onImageReport?.call(report);
        } catch (error, stack) {
          report_(error, stack);
        }
      })
      ..ensureVisualUpdate();
  }

  // --- Colours ---

  /// The canvas colour of the last build.
  final canvasColor = ValueNotifier<Color?>(null);

  HtmlEmailColorDecision? _colorDecision;

  HtmlEmailColorDecision? get colorDecision => _colorDecision;
  void Function(double scale, double naturalWidth)? onFitLayout;
  Object? lastBuildError;
  CssMatchLimitException? lastWholeSelectorLimit;

  /// A new message reports its colour decision even when it equals the
  /// last one, and its image report.
  void newMessage() {
    _fonts.reset();
    _colorDecision = null;
    _imageReport = null;
    _messageEpoch++;
    _inputs = null;
    _media = null;
    invalidate();
    fragmentTargets = null;
  }

  int _messageEpoch = 0;

  /// Reconsiders the registered fonts when the reader allows remote resources.
  bool refreshFontPolicy(HtmlRenderConfig config) =>
      config.fontLoader != null && _fonts.refreshPolicy(config);

  void _reportColorDecision(HtmlEmailColorDecision decision) {
    if (decision == _colorDecision) return;
    _colorDecision = decision;
    if (config().onColorDecision == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted() || _colorDecision != decision) return;
      try {
        config().onColorDecision?.call(decision);
      } catch (error, stack) {
        report_(error, stack);
      }
    });
  }

  // --- Recognizers ---

  final _recognizers = <Object, List<GestureRecognizer>>{};

  /// Keeps [recognizers] under [owner] (a build or a chunk), disposing the
  /// ones it had.
  void keepRecognizers(Object owner, List<GestureRecognizer> recognizers) {
    disposeRecognizers(owner);
    if (recognizers.isNotEmpty) _recognizers[owner] = recognizers;
  }

  /// Disposes the recognizers kept under [owner].
  void disposeRecognizers(Object owner) {
    final list = _recognizers.remove(owner);
    if (list == null) return;
    for (final recognizer in list) {
      recognizer.dispose();
    }
  }

  /// Disposes every kept recognizer.
  void disposeAllRecognizers() {
    for (final owner in List.of(_recognizers.keys)) {
      disposeRecognizers(owner);
    }
  }

  /// The number of recognizers kept, for tests.
  int get debugRecognizerCount =>
      _recognizers.values.fold(0, (sum, list) => sum + list.length);

  /// Disposes the engine.
  void dispose() {
    _fonts.reset();
    images.dispose();
    disposeAllRecognizers();
    canvasColor.dispose();
  }

  // --- Errors ---

  /// Reports [error] to [FlutterError.reportError] (when [flutterError])
  /// and `HtmlRenderConfig.onError`.
  // ignore: non_constant_identifier_names
  void report_(Object error, StackTrace stack, {bool flutterError = true}) {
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
    final onError = config().onError;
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

  /// The widget shown for [failure] (the content-limit notice and plain
  /// text, or the error builder or plain text). [withSelection] wraps the
  /// limit notice's text as the view's selection does.
  Widget failureWidget(
    BuildContext context,
    HtmlDocumentFailure failure, {
    Widget Function(Widget child)? withSelection,
  }) {
    final config = this.config();
    switch (failure) {
      case HtmlDocumentLimitFailure(:final exception):
        final builder = config.contentLimitBuilder;
        if (builder != null) {
          try {
            return builder(context, exception);
          } catch (error, stack) {
            report_(error, stack);
          }
        }
        final notice = Semantics(
          liveRegion: true,
          child: Builder(
            builder: (context) => Text(
              config.contentLimitMessage ==
                      HtmlRenderConfig.defaultContentLimitMessage
                  ? HtmlEmailLocalizations.of(context).contentTooLarge
                  : config.contentLimitMessage,
            ),
          ),
        );
        final plainText = failure.plainText;
        if (plainText.isEmpty) return notice;
        final column = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            notice,
            const SizedBox(height: 12),
            HtmlPlainTextFallback(plainText),
          ],
        );
        return withSelection == null ? column : withSelection(column);
      case HtmlDocumentErrorFailure(:final error, plainText: final rawText):
        final plainText = htmlWellFormed(rawText);
        final builder = config.errorBuilder;
        if (builder != null) {
          try {
            return builder(context, error, plainText);
          } catch (builderError, stack) {
            report_(builderError, stack);
          }
        }
        return HtmlPlainTextFallback(plainText);
    }
  }

  // --- Parsing ---

  String? _parsedSource;
  ParsedEmail? _parsed;
  HtmlDocumentFailure? _parseFailure;

  /// The failure of the last [parse], if any.
  HtmlDocumentFailure? get parseFailure => _parseFailure;

  /// Whether [html] was parsed (or rejected) under the current parse
  /// settings: a preparation turned on for it then has nothing to do.
  bool hasParsed(String html) =>
      (_parsed != null || _parseFailure != null) && _parsedSource == html;

  /// Forgets the parsed message (a parse setting changed).
  void forgetParse() {
    _parsed = null;
    _parseFailure = null;
    _parsedSource = null;
  }

  /// Parses [html] as the view does (the length check, then
  /// `HtmlEmailParser.fromConfig`), once per source.
  ParsedEmail? parse(String html) {
    if (hasParsed(html)) return _parsed;
    final config = this.config();
    _parsed = null;
    _parseFailure = null;
    _parsedSource = html;
    final length = html.length;
    if (length > config.maxHtmlCharacters + config.maxDataUriCharacters) {
      final exception = HtmlContentLimitException(
        HtmlContentLimit.htmlCharacters,
        observed: length - config.maxDataUriCharacters,
        allowed: config.maxHtmlCharacters,
      );
      _parseFailure = HtmlDocumentLimitFailure(
        exception,
        html,
        config.maxHtmlCharacters,
      );
      report_(exception, StackTrace.current, flutterError: false);
      return null;
    }
    try {
      _parsed = HtmlEmailParser.fromConfig(config).parse(html);
    } on HtmlContentLimitException catch (exception, stack) {
      _parseFailure = HtmlDocumentLimitFailure(
        exception,
        html,
        config.maxHtmlCharacters,
      );
      report_(exception, stack, flutterError: false);
    } catch (error, stack) {
      report_(error, stack);
      _parseFailure = HtmlDocumentErrorFailure(
        error,
        plainTextOfFailedSource(html, maxCharacters: config.maxHtmlCharacters),
      );
    }
    return _parsed;
  }

  // --- Inputs ---

  HtmlDocumentInputs? _inputs;
  int _generation = 0;
  CssMediaEnvironment? _media;

  /// The inputs of the current generation.
  HtmlDocumentInputs? get inputs => _inputs;

  /// The host's media features (without the width).
  CssMediaEnvironment? get media => _media;

  /// Changes whenever the message must be built again for the same width.
  int get generation => _generation;

  QuoteFoldHost? quoteFoldHost;
  HtmlFragmentRegistry? fragmentTargets;
  HtmlImageResolver? Function()? imageResolverOverride;

  /// Starts a new build generation.
  void invalidate() => _generation++;

  /// Reads the inputs of [document] in [context] and starts a new
  /// generation when they (or a media query result at [builtWidth])
  /// changed. Returns the inputs.
  HtmlDocumentInputs update(
    BuildContext context,
    ParsedEmail document, {
    double? builtWidth,
    HtmlMediaSignature? builtMedia,
  }) {
    final inputs = _readInputs(context, document);
    if (!_sameInputs(inputs, _inputs)) invalidate();
    _inputs = inputs;
    final media = _readMedia(context, inputs);
    final previous = _media;
    if (media != previous) {
      _media = media;
      if (builtWidth != null &&
          (!builtWidth.isFinite ||
              _breakpoints(
                    inputs,
                  ).signature(media.copyWith(width: builtWidth)) !=
                  builtMedia ||
              (document.usesViewportHeightUnits &&
                  media.height != previous?.height))) {
        invalidate();
      }
    }
    images.loading = inputs.config.imageLoading;
    images.animationsPaused = htmlImageAnimationsPaused(
      context,
      inputs.config.accessibility.imageAnimation,
      inputs.config.mediaFeatures?.prefersReducedMotion,
    );
    return inputs;
  }

  HtmlDocumentInputs _readInputs(BuildContext context, ParsedEmail document) {
    final config = this.config();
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
      linkDetectionLocale: config.linkDetector == null
          ? null
          : Localizations.maybeLocaleOf(context),
      highContrast:
          config.colorMode != HtmlEmailColorMode.original &&
          switch (config.accessibility.highContrast) {
            HtmlHighContrastMode.always => true,
            HtmlHighContrastMode.never => false,
            HtmlHighContrastMode.followPlatform =>
              config.mediaFeatures?.prefersHighContrast ??
                  MediaQuery.maybeHighContrastOf(context) ??
                  false,
          },
    );
  }

  static bool _sameInputs(HtmlDocumentInputs a, HtmlDocumentInputs? b) {
    if (b == null) return false;
    if (a == b) return true;
    if (a.config.mediaFeatures == b.config.mediaFeatures) return false;
    HtmlDocumentInputs withoutOverrides(HtmlDocumentInputs inputs) => (
      document: inputs.document,
      config: inputs.config.copyWith(clearMediaFeatures: true),
      brightness: inputs.brightness,
      fontFamily: inputs.fontFamily,
      textScaler: inputs.textScaler,
      linkDetectionLocale: inputs.linkDetectionLocale,
      highContrast: inputs.highContrast,
    );
    return withoutOverrides(a) == withoutOverrides(b);
  }

  CssMediaEnvironment _readMedia(
    BuildContext context,
    HtmlDocumentInputs inputs,
  ) {
    final overrides = inputs.config.mediaFeatures;
    final breakpoints = _breakpoints(inputs);
    bool reads(int bits) => breakpoints.dependsOn(bits);
    return CssMediaEnvironment.resolve(
      width: 0,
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

  /// The `@media` signature of the current inputs at [width].
  HtmlMediaSignature signatureAt(double width) {
    final inputs = _inputs!;
    return width.isFinite
        ? _breakpoints(inputs).signature(_media!.copyWith(width: width))
        : HtmlMediaSignature.none;
  }

  static HtmlMediaBreakpoints _breakpoints(HtmlDocumentInputs inputs) =>
      HtmlMediaBreakpoints.of(
        inputs.document.stylesheet,
        userSheet: CssUserStyles.of(inputs.config).sheet,
        includeFontFaces: inputs.config.fontLoader != null,
      );

  // --- Sessions ---

  /// Opens a build of the current inputs at [width] in [layoutContext]: the
  /// colour policy, the root style, the resolver and the tree builder,
  /// exactly as the view makes them. Nothing is built yet.
  HtmlDocumentSession openSession(
    BuildContext layoutContext,
    double width, {
    bool withoutAuthorCss = false,
    HtmlImageResolver? imageResolver,
  }) {
    debugSessionCount++;
    final inputs = _inputs!;
    final config = imageResolver == null
        ? inputs.config
        : inputs.config.copyWith(imageResolver: imageResolver);
    final media = _media!.copyWith(width: width);
    images.beginBuild(inputs.document);
    var parsed = inputs.document;
    if (withoutAuthorCss) {
      parsed = ParsedEmail(
        root: parsed.root,
        stylesheet: CssStylesheet(const []),
        colorScheme: parsed.colorScheme,
        lineHeightQuirk: parsed.lineHeightQuirk,
        allowDataUriImages: parsed.allowDataUriImages,
        limits: parsed.limits,
        facts: parsed.facts,
      );
    }
    final colors = resolveEmailColorPolicy(
      parsed,
      width: width,
      config: config,
      brightness: inputs.brightness ?? Brightness.light,
      media: media,
    );
    final userStyles = CssUserStyles.of(config);
    final fontAliases = _fonts.aliases(
      document: parsed,
      config: config,
      media: media.copyWith(colorScheme: colors.brightness),
      userSheet: userStyles.sheet,
      documentBase: HtmlLinkScope.documentBaseUri(config, inputs.document),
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
      registeredFontFamilies: fontAliases.isEmpty ? null : fontAliases,
      lineHeight: config.defaultLineHeight,
    );
    _reportUserSheetLimit(userStyles);
    HtmlTreeBuilder? builder;
    final resolver = StyleResolver(
      stylesheet: parsed.stylesheet,
      rootStyle: rootStyle,
      availableWidth: width,
      brightness: colors.brightness,
      matchContext: CssMatchContext(
        maxVisits: config.maxCssMatchVisits,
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
      contrastFloor: inputs.highContrast
          ? HtmlContrastFloor(config.accessibility)
          : null,
      honorsLightOnlyElements:
          config.lightOnlyPolicy != HtmlLightOnlyPolicy.ignore,
      paintsBackgroundImage: (url) {
        final session = builder?.session;
        return session == null ||
            session.resolveCssImageRequest(url, record: false).hasImage;
      },
      paintsElementBackgroundImage: (url, element, style) {
        final session = builder?.session;
        return session == null ||
            session
                .resolveCssImageRequest(
                  url,
                  element: element,
                  style: style,
                  record: false,
                )
                .hasImage;
      },
      linkColor: config.linkColor,
      documentColorScheme: parsed.colorScheme,
      userStyles: userStyles,
    );
    final tree = builder = HtmlTreeBuilder(
      config: builderConfig(config),
      buildContext: layoutContext,
      rootStyle: rootStyle,
      resolver: resolver,
      lineHeightQuirk: parsed.lineHeightQuirk,
      allowDataUriImages: parsed.allowDataUriImages,
      imageScope: images,
      baseUri: HtmlLinkScope.documentBaseUri(config, inputs.document),
      documentUri: config.baseUri,
      quoteFolds: quoteFoldHost?.bind(inputs.document),
    );
    tree.session.documentRoot = parsed.root;
    tree.session.imageResolverOverride = imageResolverOverride
        ?.call()
        ?.forDocument();
    HtmlImageConsentScope.peek(layoutContext)
      ?..beginBuild(config.imageResolver)
      ..adapted = colors.adapt;
    tree.session.fragmentTargets = fragmentTargets =
        HtmlFragmentRegistry.forRoot(parsed.root);
    // HtmlOverflowStrategy.scrollableBlocks: wide blocks scroll alone.
    tree.session.scrollableBlocks =
        config.overflow == HtmlOverflowStrategy.scrollableBlocks;
    return HtmlDocumentSession._(
      tree: tree,
      resolver: resolver,
      parsed: parsed,
      colors: colors,
      rootStyle: rootStyle,
      userStyles: userStyles,
      width: width,
      withoutAuthorCss: withoutAuthorCss,
    );
  }

  /// Computes [session]'s canvas (the colour policy's under the `html`
  /// element's background), reports the colour decision and the exhausted
  /// selector budget.
  void finishSession(HtmlDocumentSession session) {
    final resolver = session.resolver;
    if (resolver.matchLimitReached case final limit?) {
      report_(limit, StackTrace.current, flutterError: false);
    }
    var canvas = session.colors.canvas;
    final html = session.parsed.root.parent;
    if (html != null) {
      final background = resolver
          .resolve(html, session.rootStyle.inheritedOnly())
          .backgroundColor;
      if (background != null) canvas = Color.alphaBlend(background, canvas);
    }
    session.canvas = canvas;
    canvasColor.value = canvas;
    _reportColorDecision(session.colors.decision(canvasColor: canvas));
  }

  /// [root] (the built body) under the overflow strategy and on the canvas,
  /// as the view presents it.
  Widget presentRoot(HtmlDocumentSession session, Widget root) {
    final config = _inputs!.config;
    final tree = session.tree;
    final Widget rendered = switch (config.overflow) {
      HtmlOverflowStrategy.fitToWidth => HtmlInkOverflowClip(
        child: FitToWidth(
          declaredWidthHint: tree.maxDeclaredFixedWidth,
          minScale: config.fitToWidthMinScale,
          onLayout: onFitLayout,
          textScaleFactor: config.accessibility.textScaleLimitsFitToWidth
              ? ((_inputs!.textScaler?.scale(config.baseFontSize) ??
                        config.baseFontSize) /
                    config.baseFontSize)
              : 1,
          child: root,
        ),
      ),
      HtmlOverflowStrategy.horizontalScroll => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: FitToWidth(
          declaredWidthHint: tree.maxDeclaredFixedWidth,
          scaleDown: false,
          viewportWidth: session.width,
          onLayout: onFitLayout,
          child: root,
        ),
      ),
      HtmlOverflowStrategy.clip => HtmlInkOverflowClip(child: root),
      HtmlOverflowStrategy.scrollableBlocks => HtmlInkOverflowClip(child: root),
    };
    return RepaintBoundary(
      child: ColoredBox(color: session.canvas, child: rendered),
    );
  }

  /// Builds the whole message at [width]:
  /// degraded to its inline styles when the selector budget is exhausted,
  /// and the failure widget when building throws. Returns the widget and
  /// the session (null after a failure).
  ({Widget widget, HtmlDocumentSession? session}) buildWhole(
    BuildContext layoutContext,
    double width, {
    HtmlImageResolver? imageResolver,
    String? failureText,
    VoidCallback? onBuildAttempt,
  }) {
    const owner = #whole;
    lastBuildError = null;
    lastWholeSelectorLimit = null;
    disposeRecognizers(owner);
    ({Widget widget, HtmlDocumentSession? session}) build({
      bool withoutAuthorCss = false,
    }) {
      onBuildAttempt?.call();
      return _buildWhole(
        layoutContext,
        width,
        owner,
        withoutAuthorCss: withoutAuthorCss,
        imageResolver: imageResolver,
      );
    }

    ({Widget widget, HtmlDocumentSession? session}) failure(
      Object error,
      StackTrace stack,
    ) => (
      widget: buildFailure(layoutContext, error, stack, plainText: failureText),
      session: null,
    );

    try {
      return build();
    } on CssMatchLimitException catch (error, stack) {
      lastWholeSelectorLimit = error;
      report_(error, stack, flutterError: false);
      disposeRecognizers(owner);
      try {
        return build(withoutAuthorCss: true);
      } catch (error, stack) {
        return failure(error, stack);
      }
    } catch (error, stack) {
      return failure(error, stack);
    }
  }

  ({Widget widget, HtmlDocumentSession? session}) _buildWhole(
    BuildContext layoutContext,
    double width,
    Object owner, {
    bool withoutAuthorCss = false,
    HtmlImageResolver? imageResolver,
  }) {
    final session = openSession(
      layoutContext,
      width,
      withoutAuthorCss: withoutAuthorCss,
      imageResolver: imageResolver,
    );
    final Widget root;
    try {
      root = session.tree.buildRoot(session.parsed.root);
    } finally {
      keepRecognizers(owner, List.of(session.tree.recognizers));
    }
    finishSession(session);
    return (widget: presentRoot(session, root), session: session);
  }

  /// The failure widget of a message whose build threw [error].
  Widget buildFailure(
    BuildContext context,
    Object error,
    StackTrace stack, {
    String? plainText,
  }) {
    lastBuildError = error;
    disposeRecognizers(#whole);
    fragmentTargets = null;
    report_(error, stack);
    canvasColor.value = null;
    images.beginBuild();
    try {
      plainText ??= plainTextOfElement(_inputs!.document.root);
    } catch (_) {
      plainText = '';
    }
    return failureWidget(context, HtmlDocumentErrorFailure(error, plainText));
  }

  String? _reportedUserSheet;

  void _reportUserSheetLimit(CssUserStyles userStyles) {
    final limit = userStyles.sheetLimit;
    final text = config().userStyleSheet;
    if (limit == null || text == null || identical(text, _reportedUserSheet)) {
      return;
    }
    _reportedUserSheet = text;
    report_(limit, StackTrace.current, flutterError: false);
  }

  // --- Callbacks read at event time ---

  /// The config handed to the tree builder: its callbacks forward to the
  /// current widget's (installed only when the host's is set).
  HtmlRenderConfig builderConfig(HtmlRenderConfig config) {
    final links = config.links;
    final activates =
        links?.onTap != null ||
        links?.onActivate != null ||
        // ignore: deprecated_member_use_from_same_package
        config.onLinkTap != null;
    // Without a host tap handler, links into the message still scroll
    // there (when a fragment navigator is installed): only they get a tap
    // target.
    final email = _inputs?.document;
    if (!activates &&
        config.followFragmentLinks &&
        _navigator != null &&
        email != null &&
        htmlHasInMessageLinks(config, email)) {
      return _builderConfigWithFragments(config);
    }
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
      onImageLongPress: config.onImageLongPress == null
          ? null
          : _imageLongPress,
      onImageSecondaryTap: config.onImageSecondaryTap == null
          ? null
          : _imageSecondaryTap,
      onImageError: config.onImageError == null ? null : _imageErrorCallback,
      imageLoadingBuilder: config.imageLoadingBuilder == null
          ? null
          : _imageLoading,
      svgBuilder: config.svgBuilder == null ? null : _svg,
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

  /// [builderConfig] for a host without tap handlers on a message with
  /// links into itself: those links (only) are tappable and scroll.
  HtmlRenderConfig _builderConfigWithFragments(HtmlRenderConfig config) {
    final links = config.links;
    final built = config.copyWith(
      links: HtmlFragmentLinkCallbacks(
        onActivate: _activateLink,
        onLongPress: links?.onLongPress == null ? null : _linkCallbackLongPress,
        onSecondaryTap: links?.onSecondaryTap == null
            ? null
            : _linkCallbackSecondaryTap,
        onHover: links?.onHover == null ? null : _linkCallbackHover,
      ),
    );
    // The other callbacks forward like [builderConfig]'s.
    return builderConfig(
      built.copyWith(followFragmentLinks: false),
    ).copyWith(links: built.links, followFragmentLinks: true);
  }

  void _linkCallbackTap(HtmlLinkInfo link) => config().links?.onTap?.call(link);

  void _linkCallbackLongPress(HtmlLinkInfo link) =>
      config().links?.onLongPress?.call(link);

  void _linkCallbackSecondaryTap(HtmlLinkInfo link) =>
      config().links?.onSecondaryTap?.call(link);

  void _linkCallbackHover(HtmlLinkInfo? link) =>
      config().links?.onHover?.call(link);

  /// Scrolls to a fragment of the message; null until the widget installs
  /// one (`SliverHtmlEmail` does).
  HtmlFragmentNavigator? fragmentNavigator;

  HtmlFragmentNavigator? get _navigator =>
      HtmlFragmentNavigator.debugOverride ?? fragmentNavigator;

  bool _navigatesInMessage(HtmlLinkInfo link) {
    final fragment = link.fragment;
    if (fragment == null || !link.hasFragmentTarget) return false;
    final navigator = _navigator;
    return navigator != null && navigator.canNavigateTo(fragment);
  }

  bool _activateLink(HtmlLinkInfo link) {
    final config = this.config();
    final activate = config.links?.onActivate;
    if (activate != null) {
      FutureOr<bool> result;
      try {
        result = activate(link);
      } catch (error, stack) {
        report_(error, stack);
        return true;
      }
      if (result is Future<bool>) {
        final message = _messageEpoch;
        result.then(
          (handled) {
            if (!handled && mounted() && message == _messageEpoch) {
              _defaultLinkAction(link);
            }
          },
          onError: (Object error, StackTrace stack) {
            if (mounted() && message == _messageEpoch) report_(error, stack);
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
    if (legacy != null && Uri.tryParse(link.url) != null) {
      legacy(link.url, link.attributes);
    }
    return true;
  }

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
            report_(error, stack);
          },
        );
  }

  void _linkTap(String url, Map<String, String> attributes) =>
      // ignore: deprecated_member_use_from_same_package
      config().onLinkTap?.call(url, attributes);

  void _imageInfoTap(HtmlImageInfo info) => config().onImageInfoTap?.call(info);

  void _imageTap(String src, Map<String, String> attributes) =>
      // ignore: deprecated_member_use_from_same_package
      config().onImageTap?.call(src, attributes);

  void _imageLongPress(HtmlImageInfo info) =>
      config().onImageLongPress?.call(info);

  void _imageSecondaryTap(HtmlImageInfo info) =>
      config().onImageSecondaryTap?.call(info);

  void _imageErrorCallback(HtmlImageInfo info, Object error) =>
      config().onImageError?.call(info, error);

  Widget _imageLoading(
    BuildContext context,
    HtmlImageInfo info,
    ImageChunkEvent? progress,
  ) {
    final builder = HtmlDocumentHostBuilders.of(
      context,
      HtmlDocumentHostBuilder.imageLoading,
    )?.imageLoadingBuilder;
    if (builder == null) return const SizedBox.shrink();
    try {
      return builder(context, info, progress);
    } catch (error, stack) {
      report_(error, stack);
      return const SizedBox.shrink();
    }
  }

  Widget? _svg(BuildContext context, HtmlSvgImage svg) {
    final builder = HtmlDocumentHostBuilders.of(
      context,
      HtmlDocumentHostBuilder.svg,
    )?.svgBuilder;
    if (builder == null) return null;
    try {
      return builder(context, svg);
    } catch (error, stack) {
      report_(error, stack);
      return null;
    }
  }

  Widget _blockedImageInfo(BuildContext _, HtmlImageInfo info) => Builder(
    builder: (context) {
      final builder = HtmlDocumentHostBuilders.of(
        context,
        HtmlDocumentHostBuilder.blockedImageInfo,
      )?.blockedImageInfoBuilder;
      if (builder == null) return const SizedBox.shrink();
      try {
        return builder(context, info);
      } catch (error, stack) {
        report_(error, stack);
        return const SizedBox.shrink();
      }
    },
  );

  Widget _blockedImage(
    BuildContext _,
    String src,
    Map<String, String> attributes,
  ) => Builder(
    builder: (context) {
      // ignore: deprecated_member_use_from_same_package
      final builder = HtmlDocumentHostBuilders.of(
        context,
        HtmlDocumentHostBuilder.blockedImage,
      )?.blockedImageBuilder;
      if (builder == null) return const SizedBox.shrink();
      try {
        return builder(context, src, attributes);
      } catch (error, stack) {
        report_(error, stack);
        return const SizedBox.shrink();
      }
    },
  );

  Widget _imageError(BuildContext context, HtmlImageInfo info, Object error) {
    final builder = HtmlDocumentHostBuilders.of(
      context,
      HtmlDocumentHostBuilder.imageError,
    )?.imageErrorBuilder;
    if (builder == null) return const SizedBox.shrink();
    try {
      return builder(context, info, error);
    } catch (builderError, stack) {
      report_(builderError, stack);
      return const SizedBox.shrink();
    }
  }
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

final _spaces = RegExp('[ \\t\\r\\f ]+');
final _blankLines = RegExp(r'\n\s*\n\s*(\n\s*)+');

String _normalizePlainText(String text) => text
    .split('\n')
    .map((line) => line.replaceAll(_spaces, ' ').trim())
    .join('\n')
    .replaceAll(_blankLines, '\n\n')
    .trim();

/// A best-effort plain text of [root]: text content with line breaks at
/// block boundaries (the view's error fallback).
@internal
String plainTextOfElement(dom.Element root) {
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

// --- Host builders ---

/// The host builders a widget in the message can depend on.
@internal
enum HtmlDocumentHostBuilder {
  /// `blockedImageInfoBuilder`.
  blockedImageInfo,

  /// `blockedImageBuilder`.
  blockedImage,

  /// `imageErrorBuilder`.
  imageError,

  /// `imageLoadingBuilder`.
  imageLoading,

  /// `svgBuilder`.
  svg,
}

/// Gives the message's widgets the host's current builder callbacks (a
/// copy of the view's `_HostBuilders`).
@internal
class HtmlDocumentHostBuilders extends InheritedModel<HtmlDocumentHostBuilder> {
  /// Provides [config]'s builders to [child].
  const HtmlDocumentHostBuilders({
    super.key,
    required this.config,
    required super.child,
  });

  /// The current config.
  final HtmlRenderConfig config;

  Object? _builder(HtmlDocumentHostBuilder aspect) => switch (aspect) {
    HtmlDocumentHostBuilder.blockedImageInfo => config.blockedImageInfoBuilder,
    // ignore: deprecated_member_use_from_same_package
    HtmlDocumentHostBuilder.blockedImage => config.blockedImageBuilder,
    HtmlDocumentHostBuilder.imageError => config.imageErrorBuilder,
    HtmlDocumentHostBuilder.imageLoading => config.imageLoadingBuilder,
    HtmlDocumentHostBuilder.svg => config.svgBuilder,
  };

  /// The current config, registering [context] as depending on [aspect].
  static HtmlRenderConfig? of(
    BuildContext context,
    HtmlDocumentHostBuilder aspect,
  ) => InheritedModel.inheritFrom<HtmlDocumentHostBuilders>(
    context,
    aspect: aspect,
  )?.config;

  @override
  bool updateShouldNotify(HtmlDocumentHostBuilders oldWidget) =>
      HtmlDocumentHostBuilder.values.any(
        (aspect) => _builder(aspect) != oldWidget._builder(aspect),
      );

  @override
  bool updateShouldNotifyDependent(
    HtmlDocumentHostBuilders oldWidget,
    Set<HtmlDocumentHostBuilder> dependencies,
  ) => dependencies.any(
    (aspect) => _builder(aspect) != oldWidget._builder(aspect),
  );
}

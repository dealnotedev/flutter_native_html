import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../analysis/html_analysis_options.dart';
import '../analysis/html_email_analysis.dart';
import '../config/html_media_features.dart';
import '../config/html_preparation_config.dart';
import '../config/html_render_config.dart';
import '../css/css_media_query.dart' show CssMediaEnvironment;
import '../css/style_resolver.dart' show CascadeSnapshotData;
import '../parsing/html_email_parser.dart';
import 'plain_text_fallback.dart';
import 'preparation_worker.dart';
import 'prewarmed_cascade.dart';

/// What the host knows about where a message will be shown, so that
/// [prepareHtmlEmail] can compute its CSS cascade ahead of the build.
///
/// The cascade depends on the `@media` rules the message's stylesheet
/// selects, which depend on the layout [width], the colour appearance
/// ([brightness]) and the host's [media] features. A view that builds the
/// message in the same `@media` interval and appearance adopts the
/// prepared cascade and matches no selector in its first frame; any other
/// build matches selectors as usual, so the output is the same either way.
@immutable
class HtmlPreparationHints {
  /// Hints for a message laid out [width] logical pixels wide, in the
  /// [brightness] appearance, with the host's [media] features on
  /// [platform] (null: the current target platform, read on the calling
  /// isolate).
  const HtmlPreparationHints({
    required this.width,
    this.brightness = Brightness.light,
    this.media = const HtmlMediaFeatures(),
    this.platform,
  }) : assert(width > 0 && width < double.infinity);

  /// The hints for a view in [context]: the [MediaQuery] or [View] width
  /// (or [width]), the appearance an auto-mode view follows
  /// (the platform appearance or light, with [config]'s `colorMode` and
  /// `brightness` taking precedence), and the viewport height, pixel
  /// ratio, reduced motion, high contrast and platform pointer the view's
  /// `@media` queries see. [config]'s `mediaFeatures` overrides win when
  /// the cascade is computed.
  ///
  /// [context] depends on those [MediaQuery] aspects (and the appearance)
  /// afterwards: a change of any of them rebuilds it.
  factory HtmlPreparationHints.of(
    BuildContext context, {
    double? width,
    HtmlRenderConfig config = const HtmlRenderConfig(),
  }) => _of(context, width: width, config: config, listen: true);

  /// [HtmlPreparationHints.of] without making [context] depend on the
  /// [MediaQuery] aspects it reads: the views start a preparation with
  /// these hints, which only decide whether a build can adopt the prepared
  /// cascade, so a change of the viewport height or the pixel ratio must
  /// not rebuild (and plan again) a message whose stylesheet ignores it.
  /// Internal: the views call it.
  @internal
  static HtmlPreparationHints snapshotOf(
    BuildContext context, {
    double? width,
    HtmlRenderConfig config = const HtmlRenderConfig(),
  }) => _of(context, width: width, config: config, listen: false);

  static HtmlPreparationHints _of(
    BuildContext context, {
    required double? width,
    required HtmlRenderConfig config,
    required bool listen,
  }) {
    final data = listen
        ? null
        : context.getInheritedWidgetOfExactType<MediaQuery>()?.data;
    final size = listen ? MediaQuery.maybeSizeOf(context) : data?.size;
    var layoutWidth = width ?? size?.width;
    if (layoutWidth == null || !layoutWidth.isFinite || layoutWidth <= 0) {
      final view = View.maybeOf(context);
      layoutWidth = view == null || view.devicePixelRatio <= 0
          ? null
          : view.physicalSize.width / view.devicePixelRatio;
    }
    if (layoutWidth == null || !layoutWidth.isFinite || layoutWidth <= 0) {
      layoutWidth = 600;
    }
    final Brightness brightness = switch (config.colorMode) {
      HtmlEmailColorMode.original => Brightness.light,
      HtmlEmailColorMode.dark => Brightness.dark,
      HtmlEmailColorMode.auto =>
        config.brightness ??
            (listen
                ? MediaQuery.maybePlatformBrightnessOf(context)
                : data?.platformBrightness) ??
            Brightness.light,
    };
    final platform = defaultTargetPlatform;
    return HtmlPreparationHints(
      width: layoutWidth,
      brightness: brightness,
      media: HtmlMediaFeatures(
        viewportHeight: size?.height,
        devicePixelRatio: listen
            ? MediaQuery.maybeDevicePixelRatioOf(context)
            : data?.devicePixelRatio,
        prefersReducedMotion: listen
            ? MediaQuery.maybeDisableAnimationsOf(context)
            : data?.disableAnimations,
        prefersHighContrast: listen
            ? MediaQuery.maybeHighContrastOf(context)
            : data?.highContrast,
        pointer: CssMediaEnvironment.platformPointer(platform),
        hover: CssMediaEnvironment.platformHover(platform),
      ),
      platform: platform,
    );
  }

  /// The logical width the message will be laid out at. Finite and
  /// positive.
  final double width;

  /// The appearance the message is shown in: light, or dark (which the
  /// colour policy may adapt or decline in auto mode).
  final Brightness brightness;

  /// The host's media features (height, pixel ratio, motion, contrast,
  /// pointer); `HtmlRenderConfig.mediaFeatures` overrides win.
  final HtmlMediaFeatures media;

  /// The platform whose pointer and hover the queries see when [media]
  /// does not say; null for the current target platform.
  final TargetPlatform? platform;

  /// Returns a copy with the given fields replaced.
  HtmlPreparationHints copyWith({
    double? width,
    Brightness? brightness,
    HtmlMediaFeatures? media,
    TargetPlatform? platform,
  }) => HtmlPreparationHints(
    width: width ?? this.width,
    brightness: brightness ?? this.brightness,
    media: media ?? this.media,
    platform: platform ?? this.platform,
  );

  /// The media environment of these hints under [config]'s overrides,
  /// resolved on the calling isolate.
  CssMediaEnvironment _environment(HtmlRenderConfig config) {
    final host = media;
    final overrides = config.mediaFeatures;
    return CssMediaEnvironment.resolve(
      width: width,
      height: host.viewportHeight,
      devicePixelRatio: host.devicePixelRatio,
      disableAnimations: host.prefersReducedMotion,
      highContrast: host.prefersHighContrast,
      overrides: HtmlMediaFeatures(
        viewportHeight: overrides?.viewportHeight,
        deviceWidth: overrides?.deviceWidth ?? host.deviceWidth,
        deviceHeight: overrides?.deviceHeight ?? host.deviceHeight,
        devicePixelRatio: overrides?.devicePixelRatio,
        prefersReducedMotion: overrides?.prefersReducedMotion,
        prefersHighContrast: overrides?.prefersHighContrast,
        pointer: overrides?.pointer ?? host.pointer,
        hover: overrides?.hover ?? host.hover,
      ),
      platform: platform ?? defaultTargetPlatform,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlPreparationHints &&
      other.width == width &&
      other.brightness == brightness &&
      other.media == media &&
      other.platform == platform;

  @override
  int get hashCode => Object.hash(width, brightness, media, platform);

  @override
  String toString() =>
      'HtmlPreparationHints(width: $width, $brightness'
      '${platform == null ? '' : ', $platform'})';
}

/// What a preparation did and how long it took.
@immutable
class HtmlPreparationStats {
  /// Creates statistics.
  const HtmlPreparationStats({
    this.queued = Duration.zero,
    this.parse = Duration.zero,
    this.cascade = Duration.zero,
    this.elements = 0,
    this.stylesheetRules = 0,
    this.prewarmedCascades = 0,
    this.backgroundIsolate = false,
  });

  /// Time the job waited for a free worker.
  final Duration queued;

  /// Time spent parsing and sanitizing.
  final Duration parse;

  /// Time spent computing the prewarmed cascades.
  final Duration cascade;

  /// Elements of the document (its root element and the body's subtree);
  /// 0 for a [PreparedHtmlEmail.fromParsed] document.
  final int elements;

  /// Rules of the message's stylesheet.
  final int stylesheetRules;

  /// Cascades computed ahead of the build (one per colour variant the view
  /// may build; 0 without hints or when every pass ran out of budget).
  final int prewarmedCascades;

  /// Whether the job ran on a background isolate (false on the web, for a
  /// request that could not be sent, and for [prepareHtmlEmailSync]).
  final bool backgroundIsolate;

  @override
  bool operator ==(Object other) =>
      other is HtmlPreparationStats &&
      other.queued == queued &&
      other.parse == parse &&
      other.cascade == cascade &&
      other.elements == elements &&
      other.stylesheetRules == stylesheetRules &&
      other.prewarmedCascades == prewarmedCascades &&
      other.backgroundIsolate == backgroundIsolate;

  @override
  int get hashCode => Object.hash(
    queued,
    parse,
    cascade,
    elements,
    stylesheetRules,
    prewarmedCascades,
    backgroundIsolate,
  );

  @override
  String toString() =>
      'HtmlPreparationStats(queued: ${queued.inMicroseconds}us, '
      'parse: ${parse.inMicroseconds}us, '
      'cascade: ${cascade.inMicroseconds}us, elements: $elements, '
      'rules: $stylesheetRules, cascades: $prewarmedCascades, '
      '${backgroundIsolate ? 'background' : 'calling isolate'})';
}

/// Cancels preparations started with it ([prepareHtmlEmail]).
///
/// [cancel] stops every job of the token: a queued job is dropped and a
/// running background isolate is killed, and their futures fail with an
/// [HtmlPreparationCancelledException]. A cancelled token fails new jobs
/// at once; cancelling after the jobs completed changes nothing for them.
class HtmlPreparationCancelToken {
  /// Creates a token.
  HtmlPreparationCancelToken();

  bool _cancelled = false;
  final _jobs = <PreparationJob>{};

  /// Whether [cancel] was called.
  bool get isCancelled => _cancelled;

  /// Cancels the token's jobs.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final jobs = List.of(_jobs);
    _jobs.clear();
    for (final job in jobs) {
      job.cancel();
    }
  }
}

/// A preparation failed for a reason other than a content limit or a
/// cancellation.
class HtmlPreparationException implements Exception {
  /// Creates the exception.
  const HtmlPreparationException(this.error, this.plainText, [this.stackTrace]);

  /// The original error, or a `RemoteError` describing it when it could
  /// not be sent from the background isolate.
  final Object error;

  /// The message's plain text, for a fallback (`HtmlRenderConfig
  /// .errorBuilder` receives it).
  final String plainText;

  /// The error's stack trace, as text.
  final String? stackTrace;

  @override
  String toString() => 'HtmlPreparationException: $error';
}

/// A preparation was cancelled ([HtmlPreparationCancelToken.cancel]).
class HtmlPreparationCancelledException implements Exception {
  /// Creates the exception.
  const HtmlPreparationCancelledException();

  @override
  String toString() => 'HtmlPreparationCancelledException';
}

/// A message parsed, sanitized and (with hints) given its CSS cascade
/// ahead of rendering, by [prepareHtmlEmail] or [prepareHtmlEmailSync].
///
/// Show it with `HtmlEmailView.prepared` (or `HtmlEmailView.future`, or
/// `SliverHtmlEmail.prepared`). It renders exactly like `HtmlEmailView`
/// given the same HTML and config. It has identity semantics and follows
/// the immutability contract of [ParsedEmail]: it is safe to cache and to
/// show in several views at once, and its DOM must not be changed.
///
/// ```dart
/// // Outside build (in a controller or a FutureProvider):
/// final prepared = prepareHtmlEmail(
///   body,
///   config: config,
///   hints: HtmlPreparationHints.of(context, config: config),
/// );
/// // In build:
/// HtmlEmailView.future(future: prepared, config: config);
/// ```
class PreparedHtmlEmail {
  /// Wraps a document parsed synchronously (for example with
  /// `HtmlEmailParser.fromConfig(config).parse(html)`), with no cascade
  /// computed ahead.
  PreparedHtmlEmail.fromParsed(this.email)
    : hints = null,
      analysis = null,
      _cascades = const [],
      stats = HtmlPreparationStats(
        stylesheetRules: email.stylesheet.rules.length,
      );

  PreparedHtmlEmail._(
    this.email,
    this._cascades, {
    required this.hints,
    required this.stats,
    this.analysis,
  });

  /// The parsed and sanitized message.
  final ParsedEmail email;

  /// The hints the cascade was computed for; null without a prewarm.
  final HtmlPreparationHints? hints;

  /// What the preparation did.
  final HtmlPreparationStats stats;

  /// The message analysis computed with it (`prepareHtmlEmail(analyze:
  /// true)`), or null.
  final HtmlEmailAnalysis? analysis;

  final List<CascadeSnapshotData> _cascades;
  bool _adopted = false;

  /// Whether a complete cascade was computed ahead of the build.
  bool get hasPrewarmedCascade => _cascades.isNotEmpty;

  /// Makes the prewarmed cascades available to the builds of this
  /// message (once). Internal: the widgets call it.
  @internal
  void adoptCascade() {
    if (_adopted) return;
    _adopted = true;
    for (final cascade in _cascades) {
      cascade.adoptInto(email.stylesheet);
    }
  }

  /// The prewarmed cascades. Internal, for tests.
  @visibleForTesting
  List<CascadeSnapshotData> get debugCascades => _cascades;

  /// The prewarmed cascades. Internal: the sliver checks whether one
  /// matches its build.
  @internal
  List<CascadeSnapshotData> get cascades => _cascades;
}

/// The cascades to prewarm for [hints] under [config]; none when a host
/// style hook (a closure) takes part in the cascade.
List<CascadeVariant> _variantsFor(
  HtmlRenderConfig config,
  HtmlPreparationHints? hints,
) {
  if (hints == null || config.customStylesBuilder != null) return const [];
  final appearance = switch (config.colorMode) {
    HtmlEmailColorMode.original => Brightness.light,
    HtmlEmailColorMode.dark => Brightness.dark,
    HtmlEmailColorMode.auto => config.brightness ?? hints.brightness,
  };
  return cascadeVariantsFor(
    appearance,
    followsAppearance: config.colorMode == HtmlEmailColorMode.auto,
  );
}

PreparationRequest _requestOf(
  String html,
  HtmlRenderConfig config,
  HtmlPreparationHints? hints, {
  bool analyze = false,
  HtmlAnalysisOptions analysisOptions = const HtmlAnalysisOptions(),
}) {
  final variants = _variantsFor(config, hints);
  return PreparationRequest(
    html: html,
    sanitizer: config.sanitizer,
    maxHtmlCharacters: config.maxHtmlCharacters,
    maxDataUriCharacters: config.maxDataUriCharacters,
    maxDomNodes: config.maxDomNodes,
    maxDomDepth: config.maxDomDepth,
    maxCssCharacters: config.maxCssCharacters,
    maxCssRules: config.maxCssRules,
    maxCssMatchVisits: config.maxCssMatchVisits,
    media: variants.isEmpty ? null : hints!._environment(config),
    variants: variants,
    userStyleSheet: config.userStyleSheet,
    analyze: analyze,
    // The analysis inputs cross only for an analysis: a host link detector
    // holding a port, say, would otherwise keep every parse off the
    // background isolate although the parse never uses it.
    analysisOptions: analyze ? analysisOptions : const HtmlAnalysisOptions(),
    baseFontSize: analyze ? config.baseFontSize : 14,
    autoLinkify: analyze ? config.autoLinkify : true,
    linkDetector: analyze ? config.linkDetector : null,
    mediaFeatures: analyze ? config.mediaFeatures : null,
    documentDirection: analyze ? config.documentDirection : null,
    hasFontLoader: analyze && config.fontLoader != null,
    baseUri: analyze ? config.baseUri : null,
  );
}

/// The length check the view makes before parsing: `data:` payloads have
/// their own allowance.
HtmlContentLimitException? _lengthLimit(String html, HtmlRenderConfig config) {
  final length = html.length;
  if (length > config.maxHtmlCharacters + config.maxDataUriCharacters) {
    return HtmlContentLimitException(
      HtmlContentLimit.htmlCharacters,
      observed: length - config.maxDataUriCharacters,
      allowed: config.maxHtmlCharacters,
    );
  }
  return null;
}

PreparedHtmlEmail _preparedOf(
  PreparationSuccess success,
  HtmlPreparationHints? hints, {
  Duration queued = Duration.zero,
  required bool backgroundIsolate,
}) => PreparedHtmlEmail._(
  success.email,
  success.cascades,
  hints: success.cascades.isEmpty ? null : hints,
  analysis: success.analysis,
  stats: HtmlPreparationStats(
    queued: queued,
    parse: Duration(microseconds: success.parseMicros),
    cascade: Duration(microseconds: success.cascadeMicros),
    elements: success.elements,
    stylesheetRules: success.email.stylesheet.rules.length,
    prewarmedCascades: success.cascades.length,
    backgroundIsolate: backgroundIsolate,
  ),
);

/// Prepares [html] for rendering on a background isolate: exactly what
/// `HtmlEmailView` does before it builds a message (the length check, the
/// nesting pre-scan, the HTML5 parse, `<noscript>`, the node, depth and CSS
/// limits, the stylesheet and the sanitizer, `HtmlEmailParser.fromConfig`),
/// plus, with [hints], the message's complete CSS cascade for the
/// variants the view may build.
///
/// Only plain data crosses to the worker: the HTML, the sanitizer, the
/// limits, the media environment resolved here, the selector budget and the
/// colour mode. [config]'s callbacks, builders, handlers and image resolver
/// stay on the calling isolate. A config with a `customStylesBuilder`
/// (a closure taking part in the cascade) is parsed but not prewarmed.
///
/// At most three jobs (one less than the processors) run at once, in the
/// order they were started. [timeout] counts from the moment a worker
/// starts the job; when it expires the worker is killed and the future
/// fails with an [HtmlContentLimitException] of
/// [HtmlContentLimit.preparationTime] (null: no deadline).
/// [cancelToken] cancels it ([HtmlPreparationCancelledException]).
///
/// Errors: a content limit fails with its [HtmlContentLimitException]
/// (the length check runs here, before any isolate starts); any other
/// failure with an [HtmlPreparationException] carrying the message's plain
/// text. With [analyze], the message analysis (`analyzeParsedEmail` with
/// [analysisOptions]) is computed in the worker too
/// ([PreparedHtmlEmail.analysis]).
///
/// The job runs on the calling isolate instead, in phases that yield to
/// the event loop and check the deadline and the token between them (one
/// HTML5 parse cannot be interrupted), on the web, when the request cannot
/// be sent to an isolate (a custom sanitizer holding a port, say), or when
/// the result cannot be sent back. The result is the same.
///
/// Create the future outside `build` (it starts work), and show it with
/// `HtmlEmailView.future` or, once complete, `HtmlEmailView.prepared`.
Future<PreparedHtmlEmail> prepareHtmlEmail(
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlPreparationHints? hints,
  Duration? timeout = HtmlPreparationConfig.defaultTimeout,
  HtmlPreparationCancelToken? cancelToken,
  bool analyze = false,
  HtmlAnalysisOptions analysisOptions = const HtmlAnalysisOptions(),
}) {
  if (cancelToken?.isCancelled ?? false) {
    return Future.error(const HtmlPreparationCancelledException());
  }
  final limit = _lengthLimit(html, config);
  if (limit != null) return Future.error(limit);
  final request = _requestOf(
    html,
    config,
    hints,
    analyze: analyze,
    analysisOptions: analysisOptions,
  );
  final task = developer.TimelineTask()
    ..start('HtmlEmail prepare', arguments: {'characters': html.length});
  final job = PreparationScheduler.instance.submit(request, timeout: timeout);
  cancelToken?._jobs.add(job);
  return job.future.then((report) {
    cancelToken?._jobs.remove(job);
    task.finish(arguments: {'isolate': report.backgroundIsolate});
    return switch (report.outcome) {
      PreparationSuccess() && final success => _preparedOf(
        success,
        hints,
        queued: report.queued,
        backgroundIsolate: report.backgroundIsolate,
      ),
      PreparationLimit(:final exception) => throw exception,
      PreparationFailure(:final error, :final plainText, :final stackTrace) =>
        throw HtmlPreparationException(error, plainText, stackTrace),
      PreparationCancelled() || PreparationUntransferable() =>
        throw const HtmlPreparationCancelledException(),
    };
  });
}

/// [prepareHtmlEmail] on the calling isolate, synchronously: the same
/// parse and, with [hints], the same cascade. Throws the
/// [HtmlContentLimitException] of a limit, and an
/// [HtmlPreparationException] for any other failure.
PreparedHtmlEmail prepareHtmlEmailSync(
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlPreparationHints? hints,
}) {
  final limit = _lengthLimit(html, config);
  if (limit != null) throw limit;
  final request = _requestOf(html, config, hints);
  final PreparationSuccess success;
  try {
    success = runPreparation(request);
  } on HtmlContentLimitException {
    rethrow;
  } catch (error, stack) {
    throw HtmlPreparationException(
      error,
      plainTextOfFailedSource(html, maxCharacters: config.maxHtmlCharacters),
      stack.toString(),
    );
  }
  return _preparedOf(success, hints, backgroundIsolate: false);
}

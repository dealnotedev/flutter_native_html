import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextDirection, TextRange;
import 'package:html/dom.dart' as dom;

import '../config/html_image_resolver.dart';
import '../config/html_media_features.dart';
import '../config/html_render_config.dart';
import '../css/css_background_values.dart';
import '../css/css_length.dart';
import '../css/css_media_query.dart';
import '../css/css_parser.dart';
import '../css/html_style.dart';
import '../images/srcset.dart';
import '../parsing/html_email_parser.dart';
import '../parsing/html_sanitizer.dart';
import '../parsing/url_normalizer.dart';
import '../parsing/utf16.dart';
import '../rendering/fragment_targets.dart';
import '../rendering/handlers/handler_utils.dart' show attributesOf;
import '../rendering/html_link_info.dart';
import '../rendering/link_detector.dart';
import '../rendering/link_text.dart';
import 'email_color_policy.dart';
import 'html_analysis_options.dart';
import 'html_message_sections.dart';
import 'html_plain_text.dart';
import 'html_resource_reference.dart';
import 'html_tracker_heuristics.dart';

/// A link of an analysed message (see [HtmlEmailAnalysis.links]).
@immutable
class HtmlEmailLink {
  /// Creates a link entry.
  const HtmlEmailLink({
    required this.info,
    this.resolvedUri,
    this.isHidden = false,
    this.wrapsImage = false,
    this.imageAlt,
    this.isInQuote = false,
  });

  /// The link as `HtmlLinkCallbacks` report it: built with
  /// [HtmlLinkInfo.fromHref] from the same href, visible text and
  /// attributes, without a `globalRect`.
  final HtmlLinkInfo info;

  /// [HtmlLinkInfo.uri] when it is absolute (an authored link is already
  /// resolved against the document base URL, as the view resolves it: the
  /// message's `<base href>` resolved against [HtmlRenderConfig.baseUri],
  /// or that URL alone); otherwise null. Never fetched.
  final Uri? resolvedUri;

  /// Whether the link is in content the reader does not see (not rendered,
  /// or visually hidden).
  final bool isHidden;

  /// Whether the link contains an image.
  final bool wrapsImage;

  /// The `alt` of the first image of a link that shows only images.
  final String? imageAlt;

  /// Whether the link is inside a detected quoted section.
  final bool isInQuote;

  @override
  bool operator ==(Object other) =>
      other is HtmlEmailLink &&
      other.info == info &&
      other.resolvedUri == resolvedUri &&
      other.isHidden == isHidden &&
      other.wrapsImage == wrapsImage &&
      other.imageAlt == imageAlt &&
      other.isInQuote == isInQuote;

  @override
  int get hashCode =>
      Object.hash(info, resolvedUri, isHidden, wrapsImage, imageAlt, isInQuote);

  @override
  String toString() =>
      'HtmlEmailLink(${info.url}, "${info.text}"'
      '${info.isAutoDetected ? ', auto-detected' : ''}'
      '${info.isDeceptive ? ', deceptive' : ''}'
      '${isHidden ? ', hidden' : ''}'
      '${wrapsImage ? ', image' : ''}'
      '${isInQuote ? ', in quote' : ''})';
}

/// What an [HtmlAnalysisWarning] is about.
enum HtmlAnalysisWarningKind {
  /// Links whose text shows a different host than they open
  /// ([HtmlLinkInfo.isDeceptive]).
  deceptiveLinks,

  /// Authored links in content the reader does not see.
  hiddenLinks,

  /// Scripts, frames, objects, embeds or applets, `on*` event handlers or
  /// dangerous URLs the sanitizer removed.
  unsafeContentRemoved,

  /// Form controls (`input`, `select`, `textarea`, `option`) the sanitizer
  /// removed. Gmail treats forms in mail as a phishing signal.
  formControlsRemoved,

  /// `<link rel="stylesheet">` or `@import`, which are never fetched.
  remoteStylesheetIgnored,

  /// `@font-face` with a `url()`, which is never loaded.
  remoteFontIgnored,

  /// Relative image sources or links while the message has no document
  /// base URL (an absolute `<base href>`, or [HtmlRenderConfig.baseUri]).
  /// Fragment links (`#name`) do not count.
  relativeUrlsWithoutBase,

  /// A list was capped: [HtmlAnalysisWarning.detail] is `resources`,
  /// `links` or both.
  truncated,

  /// A section detector or the link detector threw:
  /// [HtmlAnalysisWarning.detail] names them.
  detectorFailed,
}

/// One kind of finding of an analysis, with how often it occurs.
@immutable
class HtmlAnalysisWarning {
  /// A warning of [kind] that occurs [count] times.
  const HtmlAnalysisWarning(this.kind, this.count, {this.detail});

  /// What the warning is about.
  final HtmlAnalysisWarningKind kind;

  /// How many occurrences (links, elements, entries, detectors).
  final int count;

  /// More detail for [HtmlAnalysisWarningKind.truncated] and
  /// [HtmlAnalysisWarningKind.detectorFailed].
  final String? detail;

  @override
  bool operator ==(Object other) =>
      other is HtmlAnalysisWarning &&
      other.kind == kind &&
      other.count == count &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, count, detail);

  @override
  String toString() =>
      'HtmlAnalysisWarning(${kind.name} × $count'
      '${detail == null ? '' : ', $detail'})';
}

/// How the author supports dark mode (see [HtmlEmailAnalysis.colorScheme]).
///
/// The same facts `HtmlEmailColorDecision.authorSupportsDark` and
/// `HtmlEmailColorDecision.senderPrefersLight` report. The analysis does not
/// choose a treatment: that depends on the host's brightness and colour
/// mode (see `HtmlRenderConfig.onColorDecision`).
@immutable
class HtmlAuthorColorScheme {
  /// Creates colour-scheme facts.
  const HtmlAuthorColorScheme({
    this.declared,
    this.supportsDark = false,
    this.onlyLight = false,
    this.hasDarkMediaRules = false,
    this.hasOutlookDarkSelectors = false,
  });

  /// The root `color-scheme`: CSS on `:root`, `html` or `body`, else the
  /// `color-scheme` (or `supported-color-schemes`) meta.
  final String? declared;

  /// Whether the author supplies dark styles: a `color-scheme` with `dark`,
  /// dark-only `@media` rules or Outlook.com dark selectors.
  final bool supportsDark;

  /// Whether the message declares `color-scheme: only light`.
  final bool onlyLight;

  /// Whether rules apply only under `prefers-color-scheme: dark` at the
  /// analysis width.
  final bool hasDarkMediaRules;

  /// Whether selectors test Outlook.com's dark-mode attributes
  /// (`data-ogsc`, `data-ogsb`, `data-ogac`, `data-ogab`).
  final bool hasOutlookDarkSelectors;

  @override
  bool operator ==(Object other) =>
      other is HtmlAuthorColorScheme &&
      other.declared == declared &&
      other.supportsDark == supportsDark &&
      other.onlyLight == onlyLight &&
      other.hasDarkMediaRules == hasDarkMediaRules &&
      other.hasOutlookDarkSelectors == hasOutlookDarkSelectors;

  @override
  int get hashCode => Object.hash(
    declared,
    supportsDark,
    onlyLight,
    hasDarkMediaRules,
    hasOutlookDarkSelectors,
  );

  @override
  String toString() =>
      'HtmlAuthorColorScheme(${declared ?? 'normal'}'
      '${supportsDark ? ', dark' : ''}${onlyLight ? ', only light' : ''}'
      '${hasDarkMediaRules ? ', dark rules' : ''}'
      '${hasOutlookDarkSelectors ? ', Outlook selectors' : ''})';
}

/// What a message contains, computed without rendering it: its resources
/// and trackers, links, preheader and preview, plain text, quoted history
/// and signatures, dark-mode support, and what the sanitizer and the
/// renderer drop.
///
/// Plain immutable data (no DOM references, unmodifiable collections,
/// value equality), so it can be returned from an isolate, cached and
/// compared. It contains message URLs and text: treat it like the message.
@immutable
class HtmlEmailAnalysis {
  /// Creates an analysis result; use [analyzeHtmlEmail].
  const HtmlEmailAnalysis({
    this.facts = HtmlDocumentFacts.none,
    this.resources = const [],
    this.links = const [],
    this.preheader,
    this.previewText = '',
    this.plainText = '',
    this.plainTextWithoutQuotes = '',
    this.colorScheme = const HtmlAuthorColorScheme(),
    this.quotedSections = const [],
    this.signatures = const [],
    this.warnings = const [],
    this.unsupportedFeatures = const [],
    this.limitsApplied = const {},
    this.rejectedBy,
    this.failure,
  });

  /// What the parser recorded before sanitization (title, base URL,
  /// language, charset, Outlook and Word markers, removals).
  final HtmlDocumentFacts facts;

  /// Every image-like reference the renderer could load, in document order
  /// (fonts first), one entry per occurrence; at most
  /// `HtmlAnalysisOptions.maxResources`. Independent of the image policy:
  /// the resolver is never asked.
  final List<HtmlResourceReference> resources;

  /// Authored links (`<a href>` that survived the sanitizer) and, when
  /// `HtmlRenderConfig.autoLinkify` is on, links detected in text, in
  /// document order; at most `HtmlAnalysisOptions.maxLinks`.
  final List<HtmlEmailLink> links;

  /// The text of the message's hidden preheader: the first visually hidden
  /// element with non-filler text before the first visible text. Null when
  /// there is none.
  final String? preheader;

  /// The inbox snippet: the [preheader] when present, otherwise the start
  /// of [plainTextWithoutQuotes] on one line, cut at a word boundary to at
  /// most `HtmlAnalysisOptions.previewLength` characters (no ellipsis).
  final String previewText;

  /// The message's text, following `innerText` (see
  /// `extractHtmlPlainText`).
  final String plainText;

  /// [plainText] without the [quotedSections] (signatures kept).
  final String plainTextWithoutQuotes;

  /// How the author supports dark mode.
  final HtmlAuthorColorScheme colorScheme;

  /// Quoted history and forwarded messages, in document order.
  final List<HtmlQuotedSection> quotedSections;

  /// Signatures outside quoted sections, in document order.
  final List<HtmlSignatureSection> signatures;

  /// Findings, one entry per kind.
  final List<HtmlAnalysisWarning> warnings;

  /// What the renderer ignores: the stylesheet level of
  /// [HtmlDocumentFacts.unsupportedFeatures] plus, with
  /// `HtmlAnalysisOptions.inlineCssDiagnostics`, the `style` attributes.
  final List<HtmlUnsupportedFeature> unsupportedFeatures;

  /// The content limits that changed the analysis (and the rendering):
  /// [HtmlContentLimit.domDepth] when nesting was flattened,
  /// [HtmlContentLimit.selectorBudget] when the selector budget ran out
  /// (the rules matched so far and inline styles were used).
  final Set<HtmlContentLimit> limitsApplied;

  /// The parse limit that rejected the message; every list is then empty
  /// and [plainText] comes from a bounded tag-stripping fallback.
  final HtmlContentLimitException? rejectedBy;

  /// The text of an unexpected error; the result is then the fallback.
  final String? failure;

  /// The message's `<title>` (the Subject header stays authoritative).
  String? get title => facts.title;

  /// The [resources] loaded from the network.
  List<HtmlResourceReference> get remoteResources =>
      List.unmodifiable(resources.where((resource) => resource.isRemote));

  /// Whether a remote resource would be loaded by the renderer: when to
  /// show a "images hidden — show images" banner (Gmail, Apple Mail's
  /// "Load Remote Content", Outlook).
  bool get hasRemoteContent =>
      resources.any((resource) => resource.isRemote && resource.rendererLoads);

  /// The number of distinct remote URLs.
  int get remoteResourceCount => {
    for (final resource in resources)
      if (resource.isRemote) resource.url,
  }.length;

  /// The number of distinct remote URLs that look like trackers, for a
  /// "N trackers blocked" notice.
  int get likelyTrackerCount => {
    for (final resource in resources)
      if (resource.isLikelyTracker) resource.url,
  }.length;

  /// The Content-IDs the message references. Gmail and Apple Mail leave
  /// such inline images out of the attachment list.
  Set<String> get referencedContentIds =>
      Set.unmodifiable({for (final resource in resources) ?resource.contentId});

  /// The [links] whose text disguises their target.
  List<HtmlEmailLink> get deceptiveLinks =>
      List.unmodifiable(links.where((link) => link.info.isDeceptive));

  @override
  bool operator ==(Object other) =>
      other is HtmlEmailAnalysis &&
      other.facts == facts &&
      listEquals(other.resources, resources) &&
      listEquals(other.links, links) &&
      other.preheader == preheader &&
      other.previewText == previewText &&
      other.plainText == plainText &&
      other.plainTextWithoutQuotes == plainTextWithoutQuotes &&
      other.colorScheme == colorScheme &&
      listEquals(other.quotedSections, quotedSections) &&
      listEquals(other.signatures, signatures) &&
      listEquals(other.warnings, warnings) &&
      listEquals(other.unsupportedFeatures, unsupportedFeatures) &&
      setEquals(other.limitsApplied, limitsApplied) &&
      other.rejectedBy?.limit == rejectedBy?.limit &&
      other.rejectedBy?.observed == rejectedBy?.observed &&
      other.rejectedBy?.allowed == rejectedBy?.allowed &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(
    facts,
    Object.hashAll(resources),
    Object.hashAll(links),
    preheader,
    previewText,
    plainText,
    plainTextWithoutQuotes,
    colorScheme,
    Object.hashAll(quotedSections),
    Object.hashAll(signatures),
    Object.hashAll(warnings),
    Object.hashAll(unsupportedFeatures),
    Object.hashAllUnordered(limitsApplied),
    rejectedBy?.limit,
    failure,
  );

  @override
  String toString() =>
      'HtmlEmailAnalysis('
      '${rejectedBy == null ? '' : 'rejected: ${rejectedBy!.limit.name}, '}'
      '${failure == null ? '' : 'failed, '}'
      'resources: ${resources.length} '
      '(remote: $remoteResourceCount, trackers: $likelyTrackerCount), '
      'links: ${links.length}, '
      'quotes: ${quotedSections.length}, signatures: ${signatures.length}, '
      'text: ${plainText.length} chars'
      '${warnings.isEmpty ? '' : ', warnings: ${warnings.map((w) => w.kind.name).join(', ')}'})';
}

/// Analyses the e-mail body [html] without rendering it: resources and
/// tracking pixels, links, preheader and inbox preview, plain text, quoted
/// history and signatures, dark-mode support, and what was removed or is
/// unsupported.
///
/// The message is parsed like `HtmlEmailView` parses it (see
/// `HtmlEmailParser.fromConfig`). Of [config] only the rendering inputs
/// are read: [HtmlRenderConfig.sanitizer], [HtmlRenderConfig.maxHtmlCharacters],
/// [HtmlRenderConfig.maxDataUriCharacters], [HtmlRenderConfig.maxDomNodes],
/// [HtmlRenderConfig.maxDomDepth], [HtmlRenderConfig.maxCssCharacters],
/// [HtmlRenderConfig.maxCssRules], [HtmlRenderConfig.maxCssMatchVisits],
/// [HtmlRenderConfig.baseFontSize], [HtmlRenderConfig.autoLinkify],
/// [HtmlRenderConfig.linkDetector], [HtmlRenderConfig.mediaFeatures],
/// [HtmlRenderConfig.documentDirection] and [HtmlRenderConfig.baseUri].
/// Callbacks, builders, the image
/// resolver and element handlers are ignored (an element with a custom
/// handler is analysed as plain HTML), so the result never depends on the
/// image consent: the same analysis serves before and after the user
/// allows remote images.
///
/// It is pure computation: no bindings, image cache, platform channels,
/// network or file access, and nothing is logged. It never throws: a
/// message over a parse limit gives [HtmlEmailAnalysis.rejectedBy] with a
/// plain-text fallback, and an unexpected error is reported to
/// [FlutterError.reportError] and gives [HtmlEmailAnalysis.failure].
///
/// ```dart
/// final analysis = analyzeHtmlEmail(html);
/// // Offer "Show images" only when something would load.
/// final showBanner = analysis.hasRemoteContent;
/// // An inbox row.
/// final snippet = analysis.previewText;
/// // A privacy notice.
/// final blocked = '${analysis.likelyTrackerCount} trackers blocked';
/// ```
///
/// To render the same message without parsing it twice, parse once and
/// share the document:
///
/// ```dart
/// final doc = HtmlEmailParser.fromConfig(config).parse(html);
/// final analysis = analyzeParsedEmail(doc, config: config);
/// HtmlEmailView.document(document: doc, config: config);
/// ```
HtmlEmailAnalysis analyzeHtmlEmail(
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlAnalysisOptions options = const HtmlAnalysisOptions(),
}) => _analyzeSource(html, analysisConfigOf(config), options, null);

/// Analyses an already parsed [email] (see [analyzeHtmlEmail]) without
/// parsing it again. [config] should be the one [email] was parsed with
/// (`HtmlEmailParser.fromConfig`).
HtmlEmailAnalysis analyzeParsedEmail(
  ParsedEmail email, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlAnalysisOptions options = const HtmlAnalysisOptions(),
}) => _analyzeParsedSafely(email, analysisConfigOf(config), options, null);

/// [analyzeHtmlEmail] on a background isolate (on the web, in a
/// microtask).
///
/// Only the rendering inputs listed on [analyzeHtmlEmail] and [options]
/// are copied into a plain-data request on the calling isolate, so a
/// [config] whose callbacks close over objects that cannot be sent (a
/// `BuildContext`, a `ReceivePort`) still works. A custom
/// [HtmlRenderConfig.linkDetector], [HtmlRenderConfig.sanitizer] or
/// section detector is sent along: when it cannot be sent, the future
/// completes with the `ArgumentError` of `Isolate.run`.
Future<HtmlEmailAnalysis> analyzeHtmlEmailInIsolate(
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
  HtmlAnalysisOptions options = const HtmlAnalysisOptions(),
}) {
  final request = _AnalysisRequest(
    html,
    _SendableConfig.of(config),
    options,
    defaultTargetPlatform,
  );
  if (kIsWeb) return Future.microtask(() => _runAnalysis(request));
  return _runInIsolate(request);
}

/// Runs [request] through [Isolate.run]; a separate function, so the
/// closure captures nothing but [request].
Future<HtmlEmailAnalysis> _runInIsolate(_AnalysisRequest request) =>
    Isolate.run(() => _runAnalysis(request));

/// The isolate entry point.
HtmlEmailAnalysis _runAnalysis(_AnalysisRequest request) => _analyzeSource(
  request.html,
  request.config.toConfig(),
  request.options,
  request.platform,
);

/// What an analysis isolate receives: plain data only.
final class _AnalysisRequest {
  _AnalysisRequest(this.html, this.config, this.options, this.platform);

  final String html;
  final _SendableConfig config;
  final HtmlAnalysisOptions options;
  final TargetPlatform platform;
}

/// The fields of [HtmlRenderConfig] the analysis reads.
final class _SendableConfig {
  _SendableConfig.of(HtmlRenderConfig config)
    : sanitizer = config.sanitizer,
      maxHtmlCharacters = config.maxHtmlCharacters,
      maxDataUriCharacters = config.maxDataUriCharacters,
      maxDomNodes = config.maxDomNodes,
      maxDomDepth = config.maxDomDepth,
      maxCssCharacters = config.maxCssCharacters,
      maxCssRules = config.maxCssRules,
      maxCssMatchVisits = config.maxCssMatchVisits,
      baseFontSize = config.baseFontSize,
      autoLinkify = config.autoLinkify,
      linkDetector = config.linkDetector,
      mediaFeatures = config.mediaFeatures,
      documentDirection = config.documentDirection,
      hasFontLoader = config.fontLoader != null,
      baseUri = config.baseUri;

  final HtmlSanitizer sanitizer;
  final int maxHtmlCharacters;
  final int maxDataUriCharacters;
  final int maxDomNodes;
  final int maxDomDepth;
  final int maxCssCharacters;
  final int maxCssRules;
  final int maxCssMatchVisits;
  final double baseFontSize;
  final bool autoLinkify;
  final HtmlLinkDetector? linkDetector;
  final HtmlMediaFeatures? mediaFeatures;
  final TextDirection? documentDirection;
  final bool hasFontLoader;
  final Uri? baseUri;

  HtmlRenderConfig toConfig() => HtmlRenderConfig(
    sanitizer: sanitizer,
    maxHtmlCharacters: maxHtmlCharacters,
    maxDataUriCharacters: maxDataUriCharacters,
    maxDomNodes: maxDomNodes,
    maxDomDepth: maxDomDepth,
    maxCssCharacters: maxCssCharacters,
    maxCssRules: maxCssRules,
    maxCssMatchVisits: maxCssMatchVisits,
    baseFontSize: baseFontSize,
    autoLinkify: autoLinkify,
    linkDetector: linkDetector,
    mediaFeatures: mediaFeatures,
    documentDirection: documentDirection,
    fontLoader: hasFontLoader ? (_) async => null : null,
    baseUri: baseUri,
  );
}

/// [config] reduced to the fields the analysis reads, so the synchronous
/// and the isolate analysis see the same inputs. Internal to the package.
@internal
HtmlRenderConfig analysisConfigOf(HtmlRenderConfig config) =>
    _SendableConfig.of(config).toConfig();

HtmlEmailAnalysis _analyzeSource(
  String html,
  HtmlRenderConfig config,
  HtmlAnalysisOptions options,
  TargetPlatform? platform,
) {
  try {
    // Inline data: images have their own allowance, as in the view.
    final length = html.length;
    if (length > config.maxHtmlCharacters + config.maxDataUriCharacters) {
      return _rejected(
        HtmlContentLimitException(
          HtmlContentLimit.htmlCharacters,
          observed: length - config.maxDataUriCharacters,
          allowed: config.maxHtmlCharacters,
        ),
        html,
        config,
        options,
      );
    }
    final ParsedEmail email;
    try {
      email = HtmlEmailParser.fromConfig(config).parse(html);
    } on HtmlContentLimitException catch (exception) {
      return _rejected(exception, html, config, options);
    }
    return _analyzeParsed(email, config, options, platform);
  } catch (error, stack) {
    _reportFailure(error, stack);
    return _fallback(
      error,
      plainTextOfHtmlSource(html, maxCharacters: config.maxHtmlCharacters),
      options,
    );
  }
}

HtmlEmailAnalysis _analyzeParsedSafely(
  ParsedEmail email,
  HtmlRenderConfig config,
  HtmlAnalysisOptions options,
  TargetPlatform? platform,
) {
  try {
    return _analyzeParsed(email, config, options, platform);
  } catch (error, stack) {
    _reportFailure(error, stack);
    String text;
    try {
      text = _boundedTextOf(email.root, config.maxHtmlCharacters);
    } catch (_) {
      text = '';
    }
    return _fallback(error, text, options, facts: email.facts);
  }
}

void _reportFailure(Object error, StackTrace stack) {
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'flutter_native_html',
      context: ErrorDescription('while analyzing an HTML email'),
    ),
  );
}

HtmlEmailAnalysis _rejected(
  HtmlContentLimitException exception,
  String html,
  HtmlRenderConfig config,
  HtmlAnalysisOptions options,
) {
  final text = _capped(
    plainTextOfHtmlSource(html, maxCharacters: config.maxHtmlCharacters),
    options.plainText.maxLength,
  );
  return HtmlEmailAnalysis(
    previewText: previewOf(text, options.previewLength),
    plainText: text,
    plainTextWithoutQuotes: text,
    rejectedBy: exception,
  );
}

HtmlEmailAnalysis _fallback(
  Object error,
  String plainText,
  HtmlAnalysisOptions options, {
  HtmlDocumentFacts facts = HtmlDocumentFacts.none,
}) {
  final text = _capped(plainText, options.plainText.maxLength);
  return HtmlEmailAnalysis(
    facts: facts,
    previewText: previewOf(text, options.previewLength),
    plainText: text,
    plainTextWithoutQuotes: text,
    failure: error.toString(),
  );
}

String _capped(String text, int? maxLength) =>
    maxLength == null || text.length <= maxLength
    ? text
    : htmlSafePrefix(text, maxLength).trimRight();

/// The text of [root] with line breaks at block boundaries, at most
/// [max] characters; for the failure fallback.
String _boundedTextOf(dom.Element root, int max) {
  final buffer = StringBuffer();
  final stack = <dom.Node>[root];
  while (stack.isNotEmpty && buffer.length < max) {
    final node = stack.removeLast();
    if (node is dom.Text) {
      buffer.write(node.data);
      continue;
    }
    if (node is! dom.Element) continue;
    if (isLineBlockTag(node.localName) || node.localName == 'br') {
      buffer.write('\n');
    }
    final children = node.nodes;
    for (var i = children.length - 1; i >= 0; i--) {
      stack.add(children[i]);
    }
  }
  return normalizePlainText(
    buffer
        .toString()
        .split('\n')
        .map((line) => line.replaceAll(_spaces, ' ').trim())
        .join('\n'),
  );
}

final RegExp _spaces = RegExp(r'[ \t\r\f]+');

/// The inbox preview of [text]: white space collapsed to single spaces,
/// cut at a word boundary to at most [length] characters, without an
/// ellipsis. Internal to the package.
@internal
String previewOf(String text, int length) {
  final line = text.replaceAll(_anyWhitespace, ' ').trim();
  if (line.length <= length) return line;
  var cut = length;
  if (cut > 0 && _isHighSurrogate(line.codeUnitAt(cut - 1))) cut--;
  if (line.codeUnitAt(cut) != 0x20) {
    final space = line.lastIndexOf(' ', cut);
    if (space > 0) cut = space;
  }
  return line.substring(0, cut).trimRight();
}

final RegExp _anyWhitespace = RegExp(r'\s+');

bool _isHighSurrogate(int unit) => unit >= 0xd800 && unit <= 0xdbff;

// --- The analysis ---

HtmlEmailAnalysis _analyzeParsed(
  ParsedEmail email,
  HtmlRenderConfig config,
  HtmlAnalysisOptions options,
  TargetPlatform? platform,
) {
  final context = HtmlAnalysisContext(
    email,
    config,
    width: options.width,
    colorScheme: options.colorScheme,
    platform: platform,
  );
  return _Analyzer(context, options).run();
}

final class _Analyzer {
  _Analyzer(this.context, this.options);

  final HtmlAnalysisContext context;
  final HtmlAnalysisOptions options;

  HtmlRenderConfig get config => context.config;
  ParsedEmail get email => context.email;
  HtmlDomOrder get order => context.order;

  final List<String> _failedDetectors = [];

  HtmlEmailAnalysis run() {
    final facts = email.facts;
    // Sections.
    final detected = detectSectionsIn(
      order,
      quoteDetectors: options.quoteDetectors,
      signatureDetectors: options.signatureDetectors,
      isHidden: context.isHiddenForSections,
      onDetectorError: (detector, _, _) => _failedDetectors.add(detector.id),
    );
    final ranges = <(int, int)>[
      for (final section in detected)
        (
          order.positionOf(section.startContainer, section.startOffset)!,
          order.positionOf(section.endContainer, section.endOffset)!,
        ),
    ];
    final quotes = [
      for (final section in detected)
        if (section.kind != HtmlMessageSectionKind.signature) section,
    ];
    // Plain text, with the sections' text offsets.
    final extraction = extractPlainText(
      context,
      options.plainText,
      quoteSections: options.plainText.quotePrefixes ? quotes : const [],
      positions: [
        for (final (start, end) in ranges) ...[start, end],
      ],
    );
    final plainText = extraction.text;
    // One walk for resources, links and content positions.
    final walk = _DocumentWalk(this, ranges, detected)..run();
    // Sections as data.
    final quoted = <HtmlQuotedSection>[];
    final signatures = <HtmlSignatureSection>[];
    final removed = <TextRange>[];
    for (var k = 0; k < detected.length; k++) {
      final section = detected[k];
      final (start, end) = ranges[k];
      final range = HtmlDomRange(
        HtmlDomBoundary.of(
              email.root,
              section.startContainer,
              section.startOffset,
            ) ??
            const HtmlDomBoundary([], 0),
        HtmlDomBoundary.of(
              email.root,
              section.endContainer,
              section.endOffset,
            ) ??
            HtmlDomBoundary(const [], email.root.nodes.length),
      );
      final textRange = _trimmedRange(
        plainText,
        extraction.offsets[2 * k],
        extraction.offsets[2 * k + 1],
      );
      final hasContentBefore = walk.hasContentBefore(start);
      final isTrailing = walk.isTrailing(end);
      final attribution = collapseSectionText(section.attribution);
      if (section.kind == HtmlMessageSectionKind.signature) {
        signatures.add(
          HtmlSignatureSection(
            detector: section.detector,
            attribution: attribution,
            range: range,
            plainTextRange: textRange,
            isTrailing: isTrailing,
            hasContentBefore: hasContentBefore,
          ),
        );
      } else {
        if (textRange.isValid) removed.add(textRange);
        quoted.add(
          HtmlQuotedSection(
            kind: section.kind,
            detector: section.detector,
            attribution: attribution,
            range: range,
            plainTextRange: textRange,
            isTrailing: isTrailing,
            hasContentBefore: hasContentBefore,
            nestedQuoteDepth: nestedQuoteDepthIn(order, start, end),
          ),
        );
      }
    }
    final withoutQuotes = removed.isEmpty
        ? plainText
        : normalizePlainText(_without(plainText, removed));
    // Preheader and preview.
    final preheader = _preheader();
    // Colour facts.
    final colorFacts = authorColorFacts(
      email,
      context.resolver,
      width: options.width,
      media: context.resolver.mediaEnvironment,
    );
    // Unsupported features.
    final features = _unsupportedFeatures(facts, walk.inlineDiagnostics);
    // Limits.
    final limits = <HtmlContentLimit>{
      ...email.limits.applied,
      if (context.resolver.matchLimitReached != null)
        HtmlContentLimit.selectorBudget,
    };
    return HtmlEmailAnalysis(
      facts: facts,
      resources: List.unmodifiable(walk.resources),
      links: List.unmodifiable(walk.links),
      preheader: preheader,
      previewText: preheader ?? previewOf(withoutQuotes, options.previewLength),
      plainText: plainText,
      plainTextWithoutQuotes: withoutQuotes,
      colorScheme: HtmlAuthorColorScheme(
        declared: colorFacts.rootScheme,
        supportsDark: colorFacts.supportsDark,
        onlyLight: colorFacts.onlyLight,
        hasDarkMediaRules: colorFacts.darkRules,
        hasOutlookDarkSelectors: colorFacts.outlookDarkSelectors,
      ),
      quotedSections: List.unmodifiable(quoted),
      signatures: List.unmodifiable(signatures),
      warnings: List.unmodifiable(_warnings(facts, walk, features)),
      unsupportedFeatures: features,
      limitsApplied: Set.unmodifiable(limits),
    );
  }

  static TextRange _trimmedRange(String text, int start, int end) {
    var a = start.clamp(0, text.length);
    var b = end.clamp(a, text.length);
    while (a < b && _isSpaceUnit(text.codeUnitAt(a))) {
      a++;
    }
    while (b > a && _isSpaceUnit(text.codeUnitAt(b - 1))) {
      b--;
    }
    return a < b ? TextRange(start: a, end: b) : TextRange.empty;
  }

  static bool _isSpaceUnit(int c) =>
      c == 0x20 || c == 0x0a || c == 0x09 || c == 0xa0;

  static String _without(String text, List<TextRange> ranges) {
    final sorted = [...ranges]..sort((a, b) => a.start.compareTo(b.start));
    final buffer = StringBuffer();
    var last = 0;
    for (final range in sorted) {
      if (range.start > last) {
        buffer.write(text.substring(last, range.start));
      }
      // Keep the paragraph break the quote took up.
      buffer.write('\n\n');
      if (range.end > last) last = range.end;
    }
    if (last < text.length) buffer.write(text.substring(last));
    return buffer.toString();
  }

  /// The text of the first visually hidden element with non-filler text
  /// before the first visible text.
  String? _preheader() {
    final nodes = order.nodes;
    var i = 0;
    while (i < nodes.length) {
      final node = nodes[i];
      if (node is! dom.Text) {
        i++;
        continue;
      }
      if (isBlankText(node.data)) {
        i++;
        continue;
      }
      final parent = node.parent;
      if (parent == null) {
        i++;
        continue;
      }
      final state = context.stateOf(parent);
      if (!state.textHidden) return null;
      final container = _hiddenContainerOf(parent, state);
      final text = _containerText(container);
      if (text.isNotEmpty) return text;
      final index = order.indexOf(container);
      i = index == null ? i + 1 : order.lastOf(index) + 1;
    }
    return null;
  }

  /// The outermost element around [element] that hides its text the same
  /// way: the box that is not rendered or visually hidden, or the element
  /// whose font size or colour makes its text invisible.
  dom.Element _hiddenContainerOf(dom.Element element, HtmlElementState state) {
    final boxHidden = state.notRendered || state.hidden;
    var container = element;
    while (!identical(container, email.root)) {
      final parent = container.parent;
      if (parent == null) break;
      final parentState = context.stateOf(parent);
      final hides = boxHidden
          ? parentState.notRendered || parentState.hidden
          : parentState.textHidden;
      if (!hides) break;
      container = parent;
    }
    return container;
  }

  String _containerText(dom.Element container) {
    final buffer = StringBuffer();
    final stack = <dom.Node>[container];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (node is dom.Text) {
        buffer
          ..write(node.data)
          ..write(' ');
        continue;
      }
      if (node is! dom.Element) continue;
      final children = node.nodes;
      for (var i = children.length - 1; i >= 0; i--) {
        stack.add(children[i]);
      }
    }
    return normalizePlainText(
      buffer.toString().replaceAll(_anyCollapsible, ' '),
    );
  }

  static final RegExp _anyCollapsible = RegExp(r'[ \t\n\r\f]+');

  List<HtmlUnsupportedFeature> _unsupportedFeatures(
    HtmlDocumentFacts facts,
    CssParseDiagnostics? inline,
  ) {
    if (inline == null ||
        (inline.unknownProperties.isEmpty && inline.rejectedValues.isEmpty)) {
      return facts.unsupportedFeatures;
    }
    final counts = <(HtmlUnsupportedFeatureKind, String), int>{
      for (final feature in facts.unsupportedFeatures)
        (feature.kind, feature.name): feature.count,
    };
    void add(HtmlUnsupportedFeatureKind kind, Map<String, int> entries) {
      for (final MapEntry(:key, :value) in entries.entries) {
        counts[(kind, key)] = (counts[(kind, key)] ?? 0) + value;
      }
    }

    add(HtmlUnsupportedFeatureKind.cssProperty, inline.unknownProperties);
    add(HtmlUnsupportedFeatureKind.cssValue, inline.rejectedValues);
    return HtmlUnsupportedFeature.listOf(counts);
  }

  List<HtmlAnalysisWarning> _warnings(
    HtmlDocumentFacts facts,
    _DocumentWalk walk,
    List<HtmlUnsupportedFeature> features,
  ) {
    final removed = facts.removedElements;
    int removedOf(Set<String> tags) =>
        tags.fold(0, (sum, tag) => sum + (removed[tag] ?? 0));
    int featureCount(HtmlUnsupportedFeatureKind kind, String name) {
      for (final feature in facts.unsupportedFeatures) {
        if (feature.kind == kind && feature.name == name) return feature.count;
      }
      return 0;
    }

    final deceptive = walk.links.where((link) => link.info.isDeceptive).length;
    final hidden = walk.links
        .where((link) => link.isHidden && !link.info.isAutoDetected)
        .length;
    final unsafe =
        removedOf(const {
          'script',
          'iframe',
          'frame',
          'frameset',
          'object',
          'embed',
          'applet',
        }) +
        facts.removedEventHandlers +
        facts.removedUrls;
    final forms = removedOf(const {'input', 'select', 'textarea', 'option'});
    final stylesheets =
        facts.remoteStylesheetLinks +
        featureCount(HtmlUnsupportedFeatureKind.atRule, 'import');
    final fonts = walk.fontsWithUrl;
    final truncated = [
      if (walk.droppedResources > 0) 'resources',
      if (walk.droppedLinks > 0) 'links',
    ];
    final failed = [..._failedDetectors, ...walk.failedDetectors];
    return [
      if (deceptive > 0)
        HtmlAnalysisWarning(HtmlAnalysisWarningKind.deceptiveLinks, deceptive),
      if (hidden > 0)
        HtmlAnalysisWarning(HtmlAnalysisWarningKind.hiddenLinks, hidden),
      if (unsafe > 0)
        HtmlAnalysisWarning(
          HtmlAnalysisWarningKind.unsafeContentRemoved,
          unsafe,
        ),
      if (forms > 0)
        HtmlAnalysisWarning(HtmlAnalysisWarningKind.formControlsRemoved, forms),
      if (stylesheets > 0)
        HtmlAnalysisWarning(
          HtmlAnalysisWarningKind.remoteStylesheetIgnored,
          stylesheets,
        ),
      if (fonts > 0 && config.fontLoader == null)
        HtmlAnalysisWarning(HtmlAnalysisWarningKind.remoteFontIgnored, fonts),
      if (walk.relativeWithoutBase > 0)
        HtmlAnalysisWarning(
          HtmlAnalysisWarningKind.relativeUrlsWithoutBase,
          walk.relativeWithoutBase,
        ),
      if (truncated.isNotEmpty)
        HtmlAnalysisWarning(
          HtmlAnalysisWarningKind.truncated,
          walk.droppedResources + walk.droppedLinks,
          detail: truncated.join(', '),
        ),
      if (failed.isNotEmpty)
        HtmlAnalysisWarning(
          HtmlAnalysisWarningKind.detectorFailed,
          failed.length,
          detail: failed.join(', '),
        ),
    ];
  }
}

/// The analysis' walk over the document: resources, links, content
/// positions and inline CSS diagnostics, each element's style resolved
/// through the shared context.
final class _DocumentWalk {
  _DocumentWalk(this.analyzer, this.sectionRanges, this.sections);

  final _Analyzer analyzer;
  final List<(int, int)> sectionRanges;
  final List<HtmlDetectedSection> sections;

  HtmlAnalysisContext get context => analyzer.context;
  HtmlAnalysisOptions get options => analyzer.options;
  HtmlDomOrder get order => context.order;

  final List<HtmlResourceReference> resources = [];
  final List<(int, HtmlEmailLink)> _links = [];
  List<HtmlEmailLink> get links => [for (final (_, link) in _links) link];
  int droppedResources = 0;
  int droppedLinks = 0;
  int relativeWithoutBase = 0;
  int fontsWithUrl = 0;
  final List<String> failedDetectors = [];
  CssParseDiagnostics? inlineDiagnostics;

  /// Positions of content outside sections: the first and the last.
  int? _firstContent;
  int? _lastContent;

  bool hasContentBefore(int start) =>
      _firstContent != null && _firstContent! < start;

  bool isTrailing(int end) => _lastContent == null || _lastContent! < end;

  /// The index of the section holding [position], or -1. The sections
  /// are in document order and never overlap, so a binary search finds
  /// it: a message of thousands of sections stays linear.
  int _sectionAt(int position) {
    var low = 0;
    var high = sectionRanges.length - 1;
    var found = -1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (sectionRanges[middle].$1 <= position) {
        found = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    if (found < 0 || position >= sectionRanges[found].$2) return -1;
    return found;
  }

  bool _outsideSections(int position) => _sectionAt(position) < 0;

  bool _inQuote(int position) {
    final k = _sectionAt(position);
    return k >= 0 && sections[k].kind != HtmlMessageSectionKind.signature;
  }

  void _content(int position) {
    if (!_outsideSections(position)) return;
    _firstContent ??= position;
    _lastContent = position;
  }

  /// What links resolve against, as in the view: the one document base
  /// URL, the message's own URL and its fragment targets.
  late final HtmlLinkScope _scope = HtmlLinkScope.of(
    context.config,
    context.email,
  );

  Uri? get _baseUri => _scope.baseUri;

  void run() {
    _fonts();
    if (options.inlineCssDiagnostics) inlineDiagnostics = CssParseDiagnostics();
    final nodes = order.nodes;
    // Open anchors and code elements, by the last index of their subtree.
    final anchors = <(int, dom.Element)>[];
    final code = <int>[];
    for (var i = 0; i < nodes.length; i++) {
      while (anchors.isNotEmpty && anchors.last.$1 < i) {
        anchors.removeLast();
      }
      while (code.isNotEmpty && code.last < i) {
        code.removeLast();
      }
      final node = nodes[i];
      final position = HtmlDomOrder.pack(i, 0);
      if (node is dom.Text) {
        final parent = node.parent;
        if (parent != null &&
            !isBlankText(node.data) &&
            !context.stateOf(parent).textHidden) {
          _content(position);
        }
        continue;
      }
      if (node is! dom.Element) continue;
      final state = context.stateOf(node);
      final tag = node.localName;
      final style = node.attributes['style'];
      final diagnostics = inlineDiagnostics;
      if (diagnostics != null && style != null && style.isNotEmpty) {
        CssParser.parseInlineDeclarations(style, diagnostics: diagnostics);
      }
      final anchor = anchors.isEmpty ? null : anchors.last.$2;
      switch (tag) {
        case 'img':
          _image(node, state, anchor, position);
        case 'a':
          anchors.add((order.lastOf(i), node));
          if (node.attributes['href'] != null) _anchor(node, state, i);
        case 'code' || 'pre' || 'kbd' || 'samp' || 'tt':
          code.add(order.lastOf(i));
      }
      _backgrounds(node, state, anchor);
      if (state.style.display == CssDisplay.listItem) {
        _listImage(node, state, anchor);
      }
      if (context.config.autoLinkify &&
          anchors.isEmpty &&
          !state.notRendered &&
          !state.boxHidden) {
        _autoLinks(node, state, code.isNotEmpty);
      }
    }
    _links.sort((a, b) => a.$1.compareTo(b.$1));
    if (_links.length > options.maxLinks) {
      droppedLinks = _links.length - options.maxLinks;
      _links.removeRange(options.maxLinks, _links.length);
    }
  }

  // --- Resources ---

  void _add(HtmlResourceReference resource) {
    if (resources.length >= options.maxResources) {
      droppedResources++;
      return;
    }
    resources.add(resource);
  }

  void _fonts() {
    for (final face in context.email.stylesheet.fontFaces) {
      final source = face.descriptors['src'];
      if (source == null) continue;
      final urls = _cssUrls(source);
      if (urls.isEmpty) continue;
      fontsWithUrl++;
      for (final url in urls) {
        _resource(url, HtmlResourceKind.font);
      }
    }
  }

  /// The `url()` arguments in a CSS value, scanned linearly.
  static List<String> _cssUrls(String value) {
    final urls = <String>[];
    final lower = value.toLowerCase();
    var at = lower.indexOf('url(');
    while (at >= 0) {
      var i = at + 4;
      while (i < value.length && value.codeUnitAt(i) <= 0x20) {
        i++;
      }
      if (i >= value.length) break;
      final quote = value.codeUnitAt(i);
      int end;
      String url;
      if (quote == 0x22 || quote == 0x27) {
        end = value.indexOf(String.fromCharCode(quote), i + 1);
        if (end < 0) break;
        url = value.substring(i + 1, end);
        end = value.indexOf(')', end);
        if (end < 0) end = value.length;
      } else {
        end = value.indexOf(')', i);
        if (end < 0) end = value.length;
        url = value.substring(i, end).trim();
      }
      if (url.isNotEmpty) urls.add(url);
      at = lower.indexOf('url(', end);
    }
    return urls;
  }

  HtmlResourceVisibility _visibility(HtmlElementState state) =>
      state.notRendered
      ? HtmlResourceVisibility.notRendered
      : state.hidden
      ? HtmlResourceVisibility.hidden
      : HtmlResourceVisibility.visible;

  void _resource(
    String raw,
    HtmlResourceKind kind, {
    HtmlElementState? state,
    double? width,
    double? height,
    String? alt,
    String? linkHref,
    bool relativeSize = false,
  }) {
    var described = describeResourceUrl(raw);
    // A relative URL loads from the document base, as the view requests it
    // (`HtmlImageRequest.documentBaseUri`, then the resolver's own base).
    final base = _resourceBase;
    if (described.origin == HtmlResourceOrigin.relative &&
        base != null &&
        described.url.isNotEmpty) {
      try {
        described = describeResourceUrl(base.resolve(described.url).toString());
      } on FormatException {
        // Kept relative.
      }
    }
    final visibility = state == null
        ? HtmlResourceVisibility.visible
        : _visibility(state);
    if (described.origin == HtmlResourceOrigin.relative &&
        _baseUri == null &&
        kind == HtmlResourceKind.image) {
      relativeWithoutBase++;
    }
    final image = kind != HtmlResourceKind.font;
    _add(
      HtmlResourceReference(
        url: described.url,
        uri: described.uri,
        kind: kind,
        origin: described.origin,
        visibility: visibility,
        declaredWidth: width,
        declaredHeight: height,
        alt: alt,
        linkHref: linkHref,
        dataLength: described.dataLength,
        contentId: described.contentId,
        trackerSignals: image
            ? HtmlTrackerHeuristics.classify(
                described.uri,
                declaredWidth: width,
                declaredHeight: height,
                hidden:
                    kind == HtmlResourceKind.image &&
                    visibility != HtmlResourceVisibility.visible,
                trackerHosts: options.trackerHosts,
                relativeSize: relativeSize,
              )
            : const {},
      ),
    );
  }

  /// The `href` of the link [anchor] as the view describes it
  /// (`HtmlImageInfo.linkHref`): normalized and resolved against the
  /// document base.
  String? _hrefOf(dom.Element? anchor) {
    final href = anchor?.attributes['href'];
    return href == null ? null : _scope.describe(href, text: '').url;
  }

  /// What relative resource URLs resolve against: the document base, else
  /// the default resolver's own `baseUri` (absolute `http` or `https`).
  late final Uri? _resourceBase = () {
    Uri? http(Uri? uri) =>
        uri != null &&
            uri.hasAuthority &&
            (uri.scheme == 'http' || uri.scheme == 'https')
        ? uri
        : null;
    final resolver = context.config.imageResolver;
    return http(_baseUri) ??
        (resolver is DefaultHtmlImageResolver ? http(resolver.baseUri) : null);
  }();

  /// The source [image] loads, as the view chooses it: a `<picture>`
  /// source or a `srcset` candidate for the analysis's width and the
  /// configured pixel ratio, else its `src`.
  String? _sourceOf(dom.Element image, HtmlStyle style) {
    final inPicture =
        (image.parent?.localName ?? '').toLowerCase() == 'picture';
    if (inPicture || (image.attributes['srcset']?.trim() ?? '').isNotEmpty) {
      final media = context.resolver.mediaEnvironment;
      final svg = context.config.svgBuilder != null;
      final chosen = htmlChooseImageSource(
        image,
        HtmlSourceEnvironment(
          devicePixelRatio: media.devicePixelRatio,
          viewportWidth: media.width.isFinite && media.width > 0
              ? media.width
              : context.width,
          fontSize: style.resolvedFontSize,
          rootFontSize: context.config.baseFontSize,
          mediaMatches: (text) {
            final query = CssMediaQuery.parse(text);
            return (
              matches: query.matches(media),
              readsSize: query.dependencies & CssMediaDependency.size != 0,
            );
          },
          supportsType: (type) => htmlSupportsSourceType(type, svg: svg),
        ),
      );
      if (chosen != null) return chosen.url;
    }
    return image.attributes['src'];
  }

  void _image(
    dom.Element image,
    HtmlElementState state,
    dom.Element? anchor,
    int position,
  ) {
    final style = state.style;
    final src = _sourceOf(image, style);
    final width = style.width?.isAuto ?? false
        ? null
        : _px(style.width, style) ?? _attribute(image, 'width');
    final height = style.height?.isAuto ?? false
        ? null
        : _px(style.height, style) ?? _attribute(image, 'height');
    if (!state.notRendered &&
        !state.hidden &&
        !_tiny(width) &&
        !_tiny(height)) {
      _content(position);
    }
    if (src == null || src.trim().isEmpty) return;
    _resource(
      src,
      HtmlResourceKind.image,
      state: state,
      width: width,
      height: height,
      alt: image.attributes['alt'],
      linkHref: _hrefOf(anchor),
      relativeSize: declaresRelativeImageSize(image, style.width, style.height),
    );
  }

  static bool _tiny(double? side) =>
      side != null && side <= HtmlTrackerHeuristics.maxTrackerSide;

  double? _px(CssLength? length, HtmlStyle style) {
    if (length == null ||
        length.isAuto ||
        length.unit == CssLengthUnit.percent) {
      return null;
    }
    return length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: context.config.baseFontSize,
    );
  }

  static final RegExp _pxSuffix = RegExp(r'px$', caseSensitive: false);

  static double? _attribute(dom.Element element, String name) {
    final raw = element.attributes[name]?.trim();
    if (raw == null || raw.isEmpty || raw.endsWith('%')) return null;
    final value = double.tryParse(raw.replaceAll(_pxSuffix, ''));
    return value == null || !value.isFinite || value < 0 || value > 1000000
        ? null
        : value;
  }

  void _backgrounds(
    dom.Element element,
    HtmlElementState state,
    dom.Element? anchor,
  ) {
    final style = state.style;
    final layers = style.backgroundLayers?.images;
    if (layers != null) {
      for (final image in layers) {
        if (image is CssUrlImage && image.url.trim().isNotEmpty) {
          _resource(
            image.url,
            HtmlResourceKind.cssBackground,
            state: state,
            linkHref: _hrefOf(anchor),
          );
        }
      }
      return;
    }
    final legacy = style.backgroundImage;
    if (legacy == null || legacy.trim().isEmpty) return;
    if (legacy.toLowerCase().contains('gradient(')) return;
    final attribute = element.attributes['background'];
    _resource(
      legacy,
      attribute != null && attribute == legacy
          ? HtmlResourceKind.backgroundAttribute
          : HtmlResourceKind.cssBackground,
      state: state,
      linkHref: _hrefOf(anchor),
    );
  }

  void _listImage(
    dom.Element element,
    HtmlElementState state,
    dom.Element? anchor,
  ) {
    final url = state.style.listStyleImage;
    if (url == null || url == 'none' || url.trim().isEmpty) return;
    _resource(
      url,
      HtmlResourceKind.listStyleImage,
      state: state,
      linkHref: _hrefOf(anchor),
    );
  }

  // --- Links ---

  void _link(int position, HtmlEmailLink link) {
    _links.add((position, link));
  }

  void _anchor(dom.Element anchor, HtmlElementState state, int index) {
    final href = anchor.attributes['href']!;
    final last = order.lastOf(index);
    final hidden = state.notRendered || state.hidden;
    // The text the view reports to the link callbacks for this link.
    var text = htmlLinkText(
      anchor,
      state.style,
      (child, parent) => context.stateOf(child).style,
    );
    // A hidden link has no rendered text; report what it would show.
    if (hidden && text.isEmpty) text = anchor.text;
    final info = _scope.describe(
      href,
      text: text,
      attributes: attributesOf(anchor),
    );
    dom.Element? firstImage;
    for (var k = index + 1; k <= last; k++) {
      final node = order.nodes[k];
      if (node is dom.Element && node.localName == 'img') {
        firstImage = node;
        break;
      }
    }
    final position = HtmlDomOrder.pack(index, 0);
    if (!hidden) _content(position);
    final normalized = HtmlNormalizedUrl.parse(href);
    if (normalized.isRelative && !normalized.isFragment && _baseUri == null) {
      relativeWithoutBase++;
    }
    final alt = firstImage?.attributes['alt']?.trim();
    _link(
      position,
      HtmlEmailLink(
        info: info,
        resolvedUri: _resolved(info),
        isHidden: hidden,
        wrapsImage: firstImage != null,
        imageAlt: firstImage != null && info.text.isEmpty && alt != null
            ? alt
            : null,
        isInQuote: _inQuote(position),
      ),
    );
  }

  Uri? _resolved(HtmlLinkInfo info) {
    final uri = info.uri;
    if (uri == null) return null;
    if (uri.hasScheme) return uri;
    final base = _baseUri;
    if (base == null || info.isFragment || info.url.isEmpty) return null;
    try {
      return base.resolveUri(uri);
    } on FormatException {
      return null;
    }
  }

  /// Links detected in the text children of [element], with the
  /// renderer's rules: text joined across `<wbr>`, white space collapsed,
  /// bare domains off inside code, schemes the sanitizer does not allow on
  /// links dropped.
  void _autoLinks(dom.Element element, HtmlElementState state, bool inCode) {
    final children = element.nodes;
    var i = 0;
    while (i < children.length) {
      final child = children[i];
      if (child is! dom.Text && !_isWordBreak(child)) {
        i++;
        continue;
      }
      // A run of text nodes and `<wbr>`s.
      var j = i;
      final buffer = StringBuffer();
      dom.Text? first;
      while (j < children.length &&
          (children[j] is dom.Text || _isWordBreak(children[j]))) {
        final node = children[j];
        if (node is dom.Text) {
          first ??= node;
          buffer.write(node.data);
        } else if (!context.stateOf(node as dom.Element).notRendered) {
          buffer.write('​');
        }
        j++;
      }
      i = j;
      if (first == null || state.style.visibilityHidden == true) continue;
      if (state.textHidden) continue;
      final raw = buffer.toString();
      final text = state.style.preservesWhitespace
          ? raw
          : state.style.preservesNewlines
          ? raw.replaceAll(_spaceRun, ' ').replaceAll(_spacedLineFeed, '\n')
          : raw.replaceAll(_whitespaceRun, ' ');
      if (isBlankText(text)) continue;
      _detect(text, order.indexOf(first)!, inCode);
    }
  }

  static final RegExp _whitespaceRun = RegExp(r'[ \t\n\r\f\v]+');
  static final RegExp _spaceRun = RegExp(r'[ \t\r\f\v]+');
  static final RegExp _spacedLineFeed = RegExp(r' ?\n ?');

  static bool _isWordBreak(dom.Node node) =>
      node is dom.Element && node.localName == 'wbr' && node.nodes.isEmpty;

  void _detect(String text, int index, bool inCode) {
    final config = context.config;
    var detector = config.linkDetector ?? const DefaultHtmlLinkDetector();
    if (inCode) detector = htmlLinkDetectorWithoutBareDomains(detector);
    List<HtmlDetectedLink> found;
    try {
      found = detector.detect(text).toList();
    } catch (_) {
      if (!failedDetectors.contains('linkDetector')) {
        failedDetectors.add('linkDetector');
      }
      return;
    }
    final sanitizer = config.sanitizer;
    var last = 0;
    final position = HtmlDomOrder.pack(index, 0);
    for (final link in found) {
      if (link.start < last || link.end > text.length || link.start < 0) {
        continue;
      }
      final url = HtmlNormalizedUrl.parse(link.url);
      final scheme = url.uri?.scheme.toLowerCase();
      // The sanitizer's `<a href>` policy, as the renderer applies it.
      if (scheme == null ||
          scheme.isEmpty ||
          !sanitizer.allowsLinkUrl(url.value)) {
        continue;
      }
      last = link.end;
      final info = HtmlLinkInfo.fromHref(
        url.value,
        text: text.substring(link.start, link.end),
        isAutoDetected: true,
        attributes: {'href': url.value, 'data-auto-link': link.kind.name},
      );
      _link(
        position,
        HtmlEmailLink(
          info: info,
          resolvedUri: _resolved(info),
          isInQuote: _inQuote(position),
        ),
      );
    }
  }
}

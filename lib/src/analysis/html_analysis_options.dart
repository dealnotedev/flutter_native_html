import 'package:flutter/foundation.dart';

import 'html_message_sections.dart';
import 'html_plain_text.dart';

/// What `analyzeHtmlEmail` computes, and at which media environment.
///
/// Immutable with value equality, so it can be part of a cache key.
@immutable
class HtmlAnalysisOptions {
  /// Creates analysis options; [width] must be finite and positive.
  const HtmlAnalysisOptions({
    this.width = 600,
    this.colorScheme = Brightness.light,
    this.plainText = const HtmlPlainTextOptions(),
    this.quoteDetectors = HtmlQuoteDetector.defaults,
    this.signatureDetectors = HtmlSignatureDetector.defaults,
    this.trackerHosts = const {},
    this.previewLength = 200,
    this.maxResources = 5000,
    this.maxLinks = 5000,
    this.inlineCssDiagnostics = true,
  }) : assert(width > 0 && width < double.infinity),
       assert(previewLength >= 0),
       assert(maxResources >= 0),
       assert(maxLinks >= 0);

  /// The layout width, in logical px, that `@media` queries are evaluated
  /// at (and that percentage-free decisions such as hidden boxes use).
  final double width;

  /// The `prefers-color-scheme` the message's `@media` queries see.
  final Brightness colorScheme;

  /// How `HtmlEmailAnalysis.plainText` is extracted.
  final HtmlPlainTextOptions plainText;

  /// The detectors of quoted history and forwarded messages, asked in
  /// order.
  final List<HtmlQuoteDetector> quoteDetectors;

  /// The signature detectors, asked in order after [quoteDetectors].
  final List<HtmlSignatureDetector> signatureDetectors;

  /// The host's own list of tracker domains (ASCII or Unicode; a domain
  /// also matches its subdomains). No list ships with the package.
  final Set<String> trackerHosts;

  /// The most characters of `HtmlEmailAnalysis.previewText` taken from the
  /// message's text when it has no preheader.
  final int previewLength;

  /// The most entries of `HtmlEmailAnalysis.resources`; more add a
  /// `truncated` warning.
  final int maxResources;

  /// The most entries of `HtmlEmailAnalysis.links`; more add a `truncated`
  /// warning.
  final int maxLinks;

  /// Whether `style` attributes are also parsed for
  /// `HtmlEmailAnalysis.unsupportedFeatures` (the stylesheet is always).
  final bool inlineCssDiagnostics;

  /// A copy with the given fields replaced.
  HtmlAnalysisOptions copyWith({
    double? width,
    Brightness? colorScheme,
    HtmlPlainTextOptions? plainText,
    List<HtmlQuoteDetector>? quoteDetectors,
    List<HtmlSignatureDetector>? signatureDetectors,
    Set<String>? trackerHosts,
    int? previewLength,
    int? maxResources,
    int? maxLinks,
    bool? inlineCssDiagnostics,
  }) => HtmlAnalysisOptions(
    width: width ?? this.width,
    colorScheme: colorScheme ?? this.colorScheme,
    plainText: plainText ?? this.plainText,
    quoteDetectors: quoteDetectors ?? this.quoteDetectors,
    signatureDetectors: signatureDetectors ?? this.signatureDetectors,
    trackerHosts: trackerHosts ?? this.trackerHosts,
    previewLength: previewLength ?? this.previewLength,
    maxResources: maxResources ?? this.maxResources,
    maxLinks: maxLinks ?? this.maxLinks,
    inlineCssDiagnostics: inlineCssDiagnostics ?? this.inlineCssDiagnostics,
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlAnalysisOptions &&
      other.width == width &&
      other.colorScheme == colorScheme &&
      other.plainText == plainText &&
      listEquals(other.quoteDetectors, quoteDetectors) &&
      listEquals(other.signatureDetectors, signatureDetectors) &&
      setEquals(other.trackerHosts, trackerHosts) &&
      other.previewLength == previewLength &&
      other.maxResources == maxResources &&
      other.maxLinks == maxLinks &&
      other.inlineCssDiagnostics == inlineCssDiagnostics;

  @override
  int get hashCode => Object.hash(
    width,
    colorScheme,
    plainText,
    Object.hashAll(quoteDetectors),
    Object.hashAll(signatureDetectors),
    Object.hashAllUnordered(trackerHosts),
    previewLength,
    maxResources,
    maxLinks,
    inlineCssDiagnostics,
  );

  @override
  String toString() =>
      'HtmlAnalysisOptions(width: $width, colorScheme: ${colorScheme.name}, '
      'previewLength: $previewLength, maxResources: $maxResources, '
      'maxLinks: $maxLinks)';
}

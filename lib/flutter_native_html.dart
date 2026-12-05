/// A native, no-WebView HTML renderer for email bodies.
///
/// Public API surface. Import this single file to use the widget and to build
/// custom configuration or element handlers:
///
/// ```dart
/// HtmlEmailView(
///   html: emailBody,
///   config: HtmlRenderConfig(
///     links: HtmlLinkCallbacks(
///       onTap: (link) {
///         if (link.uri != null) launchUrl(link.uri!);
///       },
///     ),
///     imageResolver: const DefaultHtmlImageResolver(allowRemoteImages: false),
///   ),
/// )
/// ```
library;

export 'src/fonts/html_font_loader.dart'
    show HtmlFontLoader, HtmlFontRequest, HtmlFontSourceKind;

// Widget
export 'src/widget/html_email_view.dart';
export 'src/widget/controller/capture.dart'
    show HtmlCaptureCancellationToken, HtmlCapturePixelLimitException;
export 'src/widget/html_email_controller.dart'
    show HtmlEmailController, HtmlFindHighlightStyle, HtmlFindResult;
export 'src/widget/sliver_html_email.dart'
    show HtmlEmailScrollView, HtmlSliverKeepAlive, SliverHtmlEmail;
export 'src/widget/html_email_zoom.dart'
    show
        HtmlEmailZoom,
        HtmlZoomController,
        HtmlZoomIntent,
        HtmlZoomStep,
        HtmlZoomValue;
export 'src/widget/html_quote_toggle.dart'
    show HtmlQuoteToggle, HtmlQuoteToggleInfo;
export 'src/widget/html_quoted_text_controller.dart'
    show HtmlQuotedTextController;

// Quoted text and plain-text bodies
export 'src/config/html_quoted_text_config.dart'
    show HtmlQuoteCollapse, HtmlQuotedTextConfig, HtmlQuoteToggleBuilder;
export 'src/plain_text/html_plain_text.dart'
    show
        HtmlPlainTextFormat,
        HtmlPlainTextStyle,
        normalizeHtmlPlainText,
        parsePlainTextEmail;

// Preparation ahead of rendering (background isolates, prewarmed cascade)
export 'src/preparation/prepare_html_email.dart';
export 'src/config/html_preparation_config.dart';
export 'src/config/html_memory_budget.dart';

// Configuration & policies
export 'src/config/html_render_config.dart';
export 'src/config/html_accessibility_config.dart';
export 'src/config/html_email_localizations.dart'
    show DefaultHtmlEmailLocalizations, HtmlEmailLocalizations;
export 'src/config/html_color_transform.dart' hide htmlRaiseColorContrast;
export 'src/config/html_image_resolver.dart'
    hide HtmlRemoteSourceDecision, htmlDecideRemoteSource;
export 'src/config/html_image_info.dart';
export 'src/config/html_media_features.dart';
export 'src/config/html_image_providers.dart'
    show
        HtmlBoundedImage,
        HtmlBoundedImageKey,
        HtmlDataUriImage,
        decodeHtmlDataUri,
        htmlDataUriFits;
export 'src/config/html_image_request.dart';
export 'src/config/html_remote_image_policy.dart';
export 'src/config/html_image_report.dart';
export 'src/config/html_image_bytes.dart' hide htmlImageBytesOf;
export 'src/config/html_image_loading.dart';
export 'src/config/html_svg.dart';
export 'src/parsing/html_sanitizer.dart' hide HtmlSanitizerLog;
export 'src/parsing/html_email_parser.dart';
export 'src/parsing/html_part_urls.dart' show rewriteHtmlPartUrls;
export 'src/parsing/url_normalizer.dart' show HtmlNormalizedUrl;
export 'src/rendering/html_link_info.dart';
export 'src/rendering/html_link_targets.dart' show HtmlMailtoInfo, HtmlTelInfo;
export 'src/rendering/link_detector.dart'
    show
        DefaultHtmlLinkDetector,
        HtmlCompositeLinkDetector,
        HtmlDetectedLink,
        HtmlDetectedLinkKind,
        HtmlLinkDetector;
export 'src/parsing/html_content_limit.dart';
export 'src/analysis/html_document_insets.dart' hide HtmlInsetsEstimator;
export 'src/analysis/html_page_layout.dart';
export 'src/parsing/html_document_facts.dart'
    show HtmlDocumentFacts, HtmlUnsupportedFeature, HtmlUnsupportedFeatureKind;

// Message analysis (no rendering) and render reports
export 'src/analysis/html_email_analysis.dart'
    show
        analyzeHtmlEmail,
        analyzeHtmlEmailInIsolate,
        analyzeParsedEmail,
        HtmlAnalysisWarning,
        HtmlAnalysisWarningKind,
        HtmlAuthorColorScheme,
        HtmlEmailAnalysis,
        HtmlEmailLink;
export 'src/analysis/html_analysis_options.dart';
export 'src/analysis/html_message_sections.dart'
    show
        detectHtmlSections,
        HtmlDetectedSection,
        HtmlDomBoundary,
        HtmlDomRange,
        HtmlMessageSection,
        HtmlMessageSectionKind,
        HtmlQuoteDetector,
        HtmlQuotedSection,
        HtmlSectionDetector,
        HtmlSectionMatch,
        HtmlSignatureDetector,
        HtmlSignatureSection,
        HtmlTextLine;
export 'src/analysis/html_plain_text.dart'
    show extractHtmlPlainText, HtmlPlainTextOptions;
export 'src/analysis/html_quote_text.dart';
export 'src/analysis/html_render_report.dart';
export 'src/analysis/html_resource_reference.dart'
    show
        HtmlResourceKind,
        HtmlResourceOrigin,
        HtmlResourceReference,
        HtmlResourceVisibility;
export 'src/analysis/html_tracker_heuristics.dart'
    hide declaresRelativeImageSize;

// Extension points (custom rendering)
export 'src/rendering/element_handler.dart';
export 'src/rendering/html_build_result.dart';
export 'src/rendering/html_render_context.dart';
export 'src/rendering/html_tree_builder.dart';

// Style model (for custom handlers)
export 'src/css/html_selector.dart' show HtmlSelector;
export 'src/css/html_style.dart';
export 'src/css/css_background_values.dart';
export 'src/css/css_flex_values.dart'
    show
        CssBoxAlign,
        CssBoxAlignKeyword,
        CssFlexContainer,
        CssFlexDirection,
        CssFlexWrap,
        CssFlexbox;
export 'src/css/css_length.dart';
export 'src/css/css_math.dart' show CssMathExpression, CssMathType;

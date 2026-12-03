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

// Widget
export 'src/widget/html_email_view.dart';
export 'src/widget/html_email_zoom.dart' show HtmlEmailZoom, HtmlZoomController;

// Configuration & policies
export 'src/config/html_render_config.dart';
export 'src/config/html_color_transform.dart';
export 'src/config/html_image_resolver.dart';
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
export 'src/parsing/html_sanitizer.dart';
export 'src/parsing/html_email_parser.dart';
export 'src/parsing/url_normalizer.dart' show HtmlNormalizedUrl;
export 'src/rendering/html_link_info.dart';
export 'src/rendering/link_detector.dart'
    show
        DefaultHtmlLinkDetector,
        HtmlDetectedLink,
        HtmlDetectedLinkKind,
        HtmlLinkDetector;
export 'src/parsing/html_content_limit.dart';
export 'src/analysis/html_document_insets.dart' hide HtmlInsetsEstimator;
export 'src/analysis/html_page_layout.dart';

// Extension points (custom rendering)
export 'src/rendering/element_handler.dart';
export 'src/rendering/html_build_result.dart';
export 'src/rendering/html_render_context.dart';
export 'src/rendering/html_tree_builder.dart';

// Style model (for custom handlers)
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

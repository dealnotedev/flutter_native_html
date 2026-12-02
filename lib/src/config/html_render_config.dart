import 'package:flutter/widgets.dart';

import '../parsing/html_sanitizer.dart';
import '../rendering/element_handler.dart';
import '../rendering/html_link_info.dart';
import '../rendering/link_detector.dart';
import 'html_image_info.dart';
import 'html_image_resolver.dart';

/// Called when the user taps an `<a href>` or an auto-detected link. The
/// widget never navigates on its own — the host app decides what to do with
/// the URL. Used by the deprecated [HtmlRenderConfig.onLinkTap]; see
/// [HtmlLinkCallbacks] for the richer replacement.
typedef HtmlLinkTapCallback =
    void Function(String url, Map<String, String> attributes);

/// Called when the user taps an `<img>`.
///
/// Superseded by [HtmlImageInfoTapCallback] (see
/// [HtmlRenderConfig.onImageInfoTap]), which also reports the image's size,
/// link and on-screen bounds.
typedef HtmlImageTapCallback =
    void Function(String src, Map<String, String> attributes);

/// Builds the placeholder shown in place of a remote image that was blocked for
/// privacy. Return your own "tap to load images" affordance here.
///
/// Superseded by [HtmlBlockedImageInfoBuilder] (see
/// [HtmlRenderConfig.blockedImageInfoBuilder]), which also receives the
/// image's resolved size and link.
typedef HtmlBlockedImageBuilder =
    Widget Function(
      BuildContext context,
      String src,
      Map<String, String> attributes,
    );

const Object _unsetConfigValue = Object();

/// How the message body responds to the application's appearance.
enum HtmlEmailColorMode {
  /// Use author dark styles, adapt simple text mail, preserve complex mail.
  auto,

  /// Use the author's light presentation with a white canvas and dark text.
  original,

  /// Request author dark styles, or heuristically adapt the message's colors.
  /// Image pixels are never inverted. Original mode remains the escape hatch.
  dark,
}

/// Pinch-to-zoom of the message body (see [HtmlRenderConfig.zoom]).
///
/// The zoom is visual: the email keeps its layout and is scaled around the
/// fingers, as mail apps do. Its reported height grows with the scale, so the
/// host's vertical scroll view keeps scrolling it with one finger.
@immutable
class HtmlZoomConfig {
  const HtmlZoomConfig({
    this.minScale = 1.0,
    this.maxScale = 3.0,
    this.doubleTapScale = 2.0,
  }) : assert(minScale > 0 && minScale <= maxScale),
       assert(maxScale < double.infinity),
       assert(
         doubleTapScale == null ||
             (doubleTapScale >= minScale && doubleTapScale <= maxScale),
       );

  final double minScale;
  final double maxScale;

  /// The scale a double tap zooms to (and back to [minScale] from a zoomed
  /// state). Null disables double tap; with it, a single tap on a link waits
  /// for the double-tap timeout before it fires.
  final double? doubleTapScale;

  @override
  bool operator ==(Object other) =>
      other is HtmlZoomConfig &&
      other.minScale == minScale &&
      other.maxScale == maxScale &&
      other.doubleTapScale == doubleTapScale;

  @override
  int get hashCode => Object.hash(minScale, maxScale, doubleTapScale);
}

/// Immutable configuration for [HtmlEmailView].
///
/// Holds the rendering policy (image loading, link handling), styling defaults,
/// the sanitizer, and any custom element handlers. Construct once and reuse.
@immutable
class HtmlRenderConfig {
  const HtmlRenderConfig({
    this.imageResolver = const DefaultHtmlImageResolver(),
    this.pauseOffscreenImageAnimations = false,
    this.sanitizer = const HtmlSanitizer(),
    this.handlers = const [],
    @Deprecated('Use links: HtmlLinkCallbacks(onTap: ...) instead.')
    this.onLinkTap,
    @Deprecated(
      'Use onImageInfoTap, which also reports the size, link and bounds. '
      'Deprecated in flutter_native_html 0.2.0.',
    )
    this.onImageTap,
    @Deprecated(
      'Use blockedImageInfoBuilder, which also receives the resolved size. '
      'Deprecated in flutter_native_html 0.2.0.',
    )
    this.blockedImageBuilder,
    this.baseFontSize = 14.0,
    this.defaultColor,
    this.defaultFontFamily,
    this.fallbackFontFamily = 'serif',
    this.linkColor,
    this.colorMode = HtmlEmailColorMode.auto,
    this.brightness,
    this.darkBackgroundColor = const Color(0xff181818),
    this.autoLinkify = true,
    this.autoLinkColor,
    this.maxImageWidth,
    this.imageMaxHeight,
    this.defaultTableCellSpacing = 0,
    this.fitToWidth = false,
    this.fitToWidthMinScale = 0.5,
    this.fallbackHorizontalPadding = 0,
    this.maxHtmlCharacters = 2 * 1024 * 1024,
    this.maxDomNodes = 50000,
    this.maxCssCharacters = 512 * 1024,
    this.maxCssRules = 10000,
    this.enableTextSelection = true,
    this.zoom,
    // --- tables lane ---
    this.maxLayoutNesting = 32,
    // --- end tables lane ---
    // --- links lane ---
    this.linkDetector,
    this.links,
    // --- end links lane ---
    // --- parse-depth lane ---
    this.maxDomDepth = 512,
    this.maxBoxNesting = 64,
    this.maxDataUriCharacters = 8 * 1024 * 1024,
    // --- end parse-depth lane ---
    // --- images lane ---
    this.blockedImagePlaceholder = HtmlBlockedImagePlaceholder.declaredBox,
    this.blockedImageInfoBuilder,
    this.onImageInfoTap,
    this.imageErrorBuilder,
    // --- end images lane ---
  }) : assert(
         fitToWidthMinScale > 0 && fitToWidthMinScale <= 1,
         'fitToWidthMinScale must be greater than 0 and at most 1',
       ),
       assert(baseFontSize > 0 && baseFontSize < double.infinity),
       assert(
         fallbackHorizontalPadding >= 0 &&
             fallbackHorizontalPadding < double.infinity,
         'fallbackHorizontalPadding must be finite and nonnegative',
       ),
       assert(
         defaultTableCellSpacing >= 0 &&
             defaultTableCellSpacing < double.infinity,
       ),
       assert(
         maxImageWidth == null ||
             (maxImageWidth > 0 && maxImageWidth < double.infinity),
       ),
       assert(
         imageMaxHeight == null ||
             (imageMaxHeight > 0 && imageMaxHeight < double.infinity),
       ),
       assert(maxHtmlCharacters > 0),
       assert(maxDomNodes > 0),
       assert(maxCssCharacters > 0),
       assert(maxCssRules > 0),
       // --- tables lane ---
       assert(maxLayoutNesting > 0, 'maxLayoutNesting must be positive'),
       // --- parse-depth lane ---
       assert(maxDomDepth > 0),
       assert(maxBoxNesting >= 0),
       assert(maxDataUriCharacters >= 0);

  /// Resolves `<img src>` to an image (or blocks it). Defaults to the
  /// privacy-first resolver that suppresses remote images.
  final HtmlImageResolver imageResolver;

  /// In native scroll views, pause images outside the viewport and isolate
  /// visible animation frames from the rest of the document's paint work.
  final bool pauseOffscreenImageAnimations;

  /// Strips unsafe/unsupported markup before rendering.
  final HtmlSanitizer sanitizer;

  /// Custom handlers; take precedence over built-ins for the same tag.
  final List<HtmlElementHandler> handlers;

  /// Called when the user taps a link, with the normalized target (see
  /// [HtmlLinkInfo.url]; `Uri.parse` accepts it) and the anchor's
  /// attributes.
  ///
  /// Superseded by [links], whose callbacks also report the link text,
  /// whether the link was auto-detected or looks deceptive, and its position.
  /// When [links] has an `onTap`, this callback is not called.
  @Deprecated(
    'Use links: HtmlLinkCallbacks(onTap: (link) => ...) instead. '
    'HtmlLinkInfo carries the normalized url, a parsed uri and the link text.',
  )
  final HtmlLinkTapCallback? onLinkTap;

  /// Called when the user taps an `<img>` that is not inside a link.
  /// Ignored when [onImageInfoTap] is set.
  @Deprecated(
    'Use onImageInfoTap, which also reports the size, link and bounds. '
    'Deprecated in flutter_native_html 0.2.0.',
  )
  final HtmlImageTapCallback? onImageTap;

  /// Builds the placeholder for a blocked remote image from its `src` and
  /// attributes. Ignored when [blockedImageInfoBuilder] is set.
  @Deprecated(
    'Use blockedImageInfoBuilder, which also receives the resolved size. '
    'Deprecated in flutter_native_html 0.2.0.',
  )
  final HtmlBlockedImageBuilder? blockedImageBuilder;

  /// Root font size (logical px) used as the basis for `em`/`%` and headings.
  final double baseFontSize;

  /// Default text color. Null selects dark text on the original light canvas
  /// or light text in dark mode. Explicit author colors still win the cascade;
  /// heuristic adaptation may adjust colors to maintain contrast.
  final Color? defaultColor;

  /// Default font family applied to the root when CSS doesn't specify one.
  final String? defaultFontFamily;

  /// Family tried after named CSS fonts when the email supplies no generic
  /// family. Use `system-ui` for the platform's standard UI font.
  final String fallbackFontFamily;

  /// Overrides the default link color (the UA blue) when set.
  final Color? linkColor;

  /// Body appearance, independent of the Flutter application's theme.
  final HtmlEmailColorMode colorMode;

  /// Preferred appearance in auto mode. Null follows Theme.of(context).
  /// Original and dark modes explicitly select light and dark respectively.
  final Brightness? brightness;

  /// Canvas and target for adapted light neutral backgrounds in dark mode.
  /// Use an opaque dark surface from the host theme. Author dark-theme colors,
  /// bitmap backdrops and Original mode retain their own backgrounds.
  final Color darkBackgroundColor;

  /// Auto-detects web addresses and email addresses in plain text and turns
  /// them into links (like Gmail). Detection uses [linkDetector]; taps and
  /// other gestures are reported through [links] with
  /// [HtmlLinkInfo.isAutoDetected] set.
  final bool autoLinkify;

  /// Color for auto-detected links (see [autoLinkify]).
  ///
  /// When null (the default), an auto-detected link looks like an unstyled
  /// link in a mail client: the default link blue, underlined. An email whose
  /// own stylesheet styles `a` elements restyles its auto-links the same way
  /// (`a {color: inherit; text-decoration: none}` makes them blend into the
  /// text), and an author `a {color}` recolors them.
  ///
  /// When set, auto-links use this color and an underline whatever the
  /// email's stylesheet says.
  final Color? autoLinkColor;

  /// Hard cap on rendered image width in logical px (in addition to the
  /// available container width). Null = only bounded by the container.
  final double? maxImageWidth;

  /// Optional cap on rendered image height in logical px.
  final double? imageMaxHeight;

  /// Spacing for tables without CSS border-spacing or a cellspacing hint.
  /// The email reset is zero; use 2 for a browser/Gmail host's default.
  final double defaultTableCellSpacing;

  /// Scales the whole email down to fit a narrow viewport, the way a mobile mail
  /// client (or a mobile browser's viewport) presents an oversized email: the
  /// layout is computed at its natural width, then the result is shrunk to fit.
  ///
  /// Responsive emails (those that adapt via `@media`, `width:100%`, etc.) reach
  /// the viewport width on their own and are left at scale 1; only content that
  /// stays wider than the viewport (fixed-width/legacy layouts) is scaled down,
  /// so it's shown whole instead of clipped on the right. Off by default
  /// (default rendering overflows like a desktop browser).
  final bool fitToWidth;

  /// Lower bound for the [fitToWidth] scale. Wider content is re-laid out at a
  /// narrower logical width once this floor is reached, keeping the painted
  /// result inside the viewport without making text unreadably small.
  final double fitToWidthMinScale;

  /// Optional host-selected space for sides without authored text gutters.
  ///
  /// Zero disables this behavior. Each side is checked independently using CSS
  /// inset estimates, then scaled text allocation when estimates are unknown.
  /// Existing positive author insets are preserved, even when smaller than this
  /// value. This is fallback padding, not a minimum inset for every document.
  ///
  /// The viewport is rechecked before accepting padding so responsive author
  /// spacing is not duplicated. Image-only/empty content, rejected documents
  /// and custom handlers retain their existing layout. With [fitToWidth], the
  /// content fits into the width remaining after the fallback padding.
  /// Hosts that already supply outer gutters should leave this at zero.
  final double fallbackHorizontalPadding;

  /// Hard limit applied before parsing untrusted HTML on the UI isolate.
  final int maxHtmlCharacters;
  final int maxDomNodes;
  final int maxCssCharacters;
  final int maxCssRules;

  /// Enables native text selection/copy across the rendered message.
  final bool enableTextSelection;

  /// Enables pinch-to-zoom (and double-tap zoom) of the message body. Null,
  /// the default, leaves the view unzoomable. Read or reset the zoom with
  /// [HtmlEmailView.zoomController].
  final HtmlZoomConfig? zoom;

  // --- tables lane ---

  /// How many layout containers (tables, `display:table` boxes and
  /// `display:flex` rows) may nest inside each other before deeper ones are
  /// rendered as plain block flow.
  ///
  /// Real email designs rarely nest more than about ten tables, but every
  /// container level adds layout and intrinsic-sizing work, and generated or
  /// hostile mail can nest hundreds. Up to this depth containers keep their
  /// grid or row layout; past it their rows, cells and items stack
  /// vertically, without table semantics, so all of their content still
  /// renders at linear cost. Must be positive.
  final int maxLayoutNesting;

  // --- end tables lane ---
  // --- links lane ---

  /// Finds links in plain text when [autoLinkify] is true. Null uses
  /// `const DefaultHtmlLinkDetector()`. Ignored when [autoLinkify] is false.
  ///
  /// Detected targets whose scheme the [sanitizer] does not allow on links
  /// are dropped.
  final HtmlLinkDetector? linkDetector;

  /// Handlers for taps, long presses, secondary clicks and hovering on links
  /// (authored `<a href>` and auto-detected ones). The widget never navigates
  /// by itself.
  ///
  /// Supersedes [onLinkTap]: when [links] has an `onTap`, [onLinkTap] is not
  /// called; otherwise taps still reach [onLinkTap].
  final HtmlLinkCallbacks? links;

  // --- end links lane ---
  // --- parse-depth lane ---

  /// Maximum element nesting depth, counted from the document (`<html>` is
  /// 1, `<body>` 2). Deeper elements are flattened, as Blink does at 512,
  /// rather than rejected: their text and images still render. Lower it to
  /// bound parsing and layout work further. See `HtmlEmailParser.maxDomDepth`.
  final int maxDomDepth;

  /// Maximum nesting of widget-producing boxes: inline-blocks, decorated or
  /// `nowrap` inline spans, `<sub>`/`<sup>`, decorated blocks, floats and
  /// flex containers. Each such level expands into several widget and render
  /// object levels, so a few hundred of them overflow the stack long before
  /// [maxDomDepth]. Deeper boxes render their content flat, without their
  /// own decoration (borders, backgrounds, padding, sizing). Zero renders
  /// every box flat.
  final int maxBoxNesting;

  /// A separate allowance for `data:` URLs in `src`, `href`, `background` and
  /// `poster` attributes (inline images), so they do not count against
  /// [maxHtmlCharacters]. Payload beyond it counts as ordinary HTML.
  final int maxDataUriCharacters;

  // --- end parse-depth lane ---
  // --- images lane ---

  /// How the default placeholder presents remote images blocked for privacy
  /// (see [HtmlBlockedImagePlaceholder]). Defaults to
  /// [HtmlBlockedImagePlaceholder.declaredBox], which keeps the layout the
  /// same as with images loaded. Custom builders ([blockedImageInfoBuilder])
  /// take precedence.
  final HtmlBlockedImagePlaceholder blockedImagePlaceholder;

  /// Builds the placeholder for a remote image blocked for privacy, given its
  /// [HtmlImageInfo] (source, alt, declared size, link). Return your own "tap
  /// to load images" affordance here. Gmail emoji images are still shown as
  /// their emoji text, and tracking pixels never reach the builder (see
  /// [HtmlBlockedImagePlaceholder]). Null uses the default placeholder.
  final HtmlBlockedImageInfoBuilder? blockedImageInfoBuilder;

  /// Called when the user taps an `<img>` that is not inside a link (taps on
  /// linked images follow the link), with the image's bounds in
  /// [HtmlImageInfo.globalRect].
  final HtmlImageInfoTapCallback? onImageInfoTap;

  /// Builds what is shown when an image fails to load or decode. The widget
  /// is laid out inside the image's declared box. Null shows the alt text.
  final HtmlImageErrorBuilder? imageErrorBuilder;

  // --- end images lane ---

  HtmlRenderConfig copyWith({
    HtmlImageResolver? imageResolver,
    bool? pauseOffscreenImageAnimations,
    HtmlSanitizer? sanitizer,
    List<HtmlElementHandler>? handlers,
    @Deprecated('Use links: HtmlLinkCallbacks(onTap: ...) instead.')
    Object? onLinkTap = _unsetConfigValue,
    Object? onImageTap = _unsetConfigValue,
    Object? blockedImageBuilder = _unsetConfigValue,
    double? baseFontSize,
    Object? defaultColor = _unsetConfigValue,
    Object? defaultFontFamily = _unsetConfigValue,
    String? fallbackFontFamily,
    Object? linkColor = _unsetConfigValue,
    HtmlEmailColorMode? colorMode,
    Object? brightness = _unsetConfigValue,
    Color? darkBackgroundColor,
    bool? autoLinkify,
    Object? autoLinkColor = _unsetConfigValue,
    Object? maxImageWidth = _unsetConfigValue,
    Object? imageMaxHeight = _unsetConfigValue,
    double? defaultTableCellSpacing,
    bool? fitToWidth,
    double? fitToWidthMinScale,
    double? fallbackHorizontalPadding,
    int? maxHtmlCharacters,
    int? maxDomNodes,
    int? maxCssCharacters,
    int? maxCssRules,
    bool? enableTextSelection,
    Object? zoom = _unsetConfigValue,
    // --- tables lane ---
    int? maxLayoutNesting,
    // --- end tables lane ---
    // --- links lane ---
    Object? linkDetector = _unsetConfigValue,
    Object? links = _unsetConfigValue,
    // --- end links lane ---
    // --- parse-depth lane ---
    int? maxDomDepth,
    int? maxBoxNesting,
    int? maxDataUriCharacters,
    // --- images lane ---
    HtmlBlockedImagePlaceholder? blockedImagePlaceholder,
    Object? blockedImageInfoBuilder = _unsetConfigValue,
    Object? onImageInfoTap = _unsetConfigValue,
    Object? imageErrorBuilder = _unsetConfigValue,
    // --- end images lane ---
  }) {
    return HtmlRenderConfig(
      imageResolver: imageResolver ?? this.imageResolver,
      pauseOffscreenImageAnimations:
          pauseOffscreenImageAnimations ?? this.pauseOffscreenImageAnimations,
      sanitizer: sanitizer ?? this.sanitizer,
      handlers: handlers ?? this.handlers,
      onLinkTap: identical(onLinkTap, _unsetConfigValue)
          ? this.onLinkTap
          : onLinkTap as HtmlLinkTapCallback?,
      // ignore: deprecated_member_use_from_same_package
      onImageTap: identical(onImageTap, _unsetConfigValue)
          // ignore: deprecated_member_use_from_same_package
          ? this.onImageTap
          : onImageTap as HtmlImageTapCallback?,
      // ignore: deprecated_member_use_from_same_package
      blockedImageBuilder: identical(blockedImageBuilder, _unsetConfigValue)
          // ignore: deprecated_member_use_from_same_package
          ? this.blockedImageBuilder
          : blockedImageBuilder as HtmlBlockedImageBuilder?,
      baseFontSize: baseFontSize ?? this.baseFontSize,
      defaultColor: identical(defaultColor, _unsetConfigValue)
          ? this.defaultColor
          : defaultColor as Color?,
      defaultFontFamily: identical(defaultFontFamily, _unsetConfigValue)
          ? this.defaultFontFamily
          : defaultFontFamily as String?,
      fallbackFontFamily: fallbackFontFamily ?? this.fallbackFontFamily,
      linkColor: identical(linkColor, _unsetConfigValue)
          ? this.linkColor
          : linkColor as Color?,
      colorMode: colorMode ?? this.colorMode,
      brightness: identical(brightness, _unsetConfigValue)
          ? this.brightness
          : brightness as Brightness?,
      darkBackgroundColor: darkBackgroundColor ?? this.darkBackgroundColor,
      autoLinkify: autoLinkify ?? this.autoLinkify,
      autoLinkColor: identical(autoLinkColor, _unsetConfigValue)
          ? this.autoLinkColor
          : autoLinkColor as Color?,
      maxImageWidth: identical(maxImageWidth, _unsetConfigValue)
          ? this.maxImageWidth
          : maxImageWidth as double?,
      imageMaxHeight: identical(imageMaxHeight, _unsetConfigValue)
          ? this.imageMaxHeight
          : imageMaxHeight as double?,
      defaultTableCellSpacing:
          defaultTableCellSpacing ?? this.defaultTableCellSpacing,
      fitToWidth: fitToWidth ?? this.fitToWidth,
      fitToWidthMinScale: fitToWidthMinScale ?? this.fitToWidthMinScale,
      fallbackHorizontalPadding:
          fallbackHorizontalPadding ?? this.fallbackHorizontalPadding,
      maxHtmlCharacters: maxHtmlCharacters ?? this.maxHtmlCharacters,
      maxDomNodes: maxDomNodes ?? this.maxDomNodes,
      maxCssCharacters: maxCssCharacters ?? this.maxCssCharacters,
      maxCssRules: maxCssRules ?? this.maxCssRules,
      enableTextSelection: enableTextSelection ?? this.enableTextSelection,
      zoom: identical(zoom, _unsetConfigValue)
          ? this.zoom
          : zoom as HtmlZoomConfig?,
      // --- tables lane ---
      maxLayoutNesting: maxLayoutNesting ?? this.maxLayoutNesting,
      // --- end tables lane ---
      // --- links lane ---
      linkDetector: identical(linkDetector, _unsetConfigValue)
          ? this.linkDetector
          : linkDetector as HtmlLinkDetector?,
      links: identical(links, _unsetConfigValue)
          ? this.links
          : links as HtmlLinkCallbacks?,
      // --- end links lane ---
      // --- parse-depth lane ---
      maxDomDepth: maxDomDepth ?? this.maxDomDepth,
      maxBoxNesting: maxBoxNesting ?? this.maxBoxNesting,
      maxDataUriCharacters: maxDataUriCharacters ?? this.maxDataUriCharacters,
      // --- images lane ---
      blockedImagePlaceholder:
          blockedImagePlaceholder ?? this.blockedImagePlaceholder,
      blockedImageInfoBuilder:
          identical(blockedImageInfoBuilder, _unsetConfigValue)
          ? this.blockedImageInfoBuilder
          : blockedImageInfoBuilder as HtmlBlockedImageInfoBuilder?,
      onImageInfoTap: identical(onImageInfoTap, _unsetConfigValue)
          ? this.onImageInfoTap
          : onImageInfoTap as HtmlImageInfoTapCallback?,
      imageErrorBuilder: identical(imageErrorBuilder, _unsetConfigValue)
          ? this.imageErrorBuilder
          : imageErrorBuilder as HtmlImageErrorBuilder?,
      // --- end images lane ---
    );
  }
}

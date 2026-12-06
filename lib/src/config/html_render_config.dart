import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../analysis/html_render_report.dart';
import '../fonts/html_font_loader.dart';
import '../parsing/html_content_limit.dart';
import '../parsing/html_sanitizer.dart';
import '../rendering/element_handler.dart';
import '../rendering/html_link_info.dart';
import '../rendering/link_detector.dart';
import 'html_accessibility_config.dart';
import 'html_color_transform.dart';
import 'html_email_localizations.dart';
import 'html_image_info.dart';
import 'html_image_loading.dart';
import 'html_memory_budget.dart';
import 'html_preparation_config.dart';
import 'html_image_report.dart';
import 'html_image_resolver.dart';
import 'html_svg.dart';
import 'html_media_features.dart';
import 'html_quoted_text_config.dart';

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
/// The [context] belongs to the placeholder itself, so inherited lookups such
/// as `MediaQuery.of(context)` rebuild only the placeholder, not the message.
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

/// Receives an exception that the view caught while parsing, styling or
/// building a message (including exceptions thrown by custom handlers and host
/// builders). The view also reports it through [FlutterError.reportError].
///
/// It is additionally called with an [HtmlContentLimitException] whose
/// [HtmlContentLimitException.limit] is [HtmlContentLimit.selectorBudget] when
/// the CSS selector budget ([HtmlRenderConfig.maxCssMatchVisits]) is
/// exhausted; the message is then rendered without its `<style>` rules
/// instead of failing.
///
/// A message rejected by a parse limit is passed as its
/// [HtmlContentLimitException] too (without [FlutterError.reportError]); the
/// view then shows [HtmlRenderConfig.contentLimitBuilder] or the notice.
///
/// The view builds the message during layout, so the callback can run inside
/// a build or layout phase: log or record the error, and defer any
/// `setState` (for example with a post-frame callback).
typedef HtmlRenderErrorCallback =
    void Function(Object error, StackTrace stackTrace);

/// Returns extra CSS declarations for [element] (property → value, such as
/// `{'max-width': '100%', 'color': '#c00 !important'}`), or null for none.
/// See [HtmlRenderConfig.customStylesBuilder].
typedef HtmlCustomStylesBuilder =
    Map<String, String>? Function(dom.Element element);

/// Builds the widget shown instead of a message that failed to render.
///
/// [plainText] is a best-effort text extraction of the message (empty when
/// nothing could be extracted), suitable for a "view as plain text" fallback.
typedef HtmlErrorWidgetBuilder =
    Widget Function(BuildContext context, Object error, String plainText);

/// Builds the widget shown instead of a message that exceeds a parsing limit
/// ([HtmlRenderConfig.maxHtmlCharacters] together with
/// [HtmlRenderConfig.maxDataUriCharacters], [HtmlRenderConfig.maxDomNodes],
/// [HtmlRenderConfig.maxCssCharacters] or [HtmlRenderConfig.maxCssRules]).
/// [HtmlContentLimitException.limit] says which one, with the observed and
/// allowed amounts.
///
/// For a plain-text fallback, `analyzeHtmlEmail(html).plainText` extracts
/// the text of a rejected message with a bounded, linear pass. Without a
/// builder the view shows [HtmlRenderConfig.contentLimitMessage] followed by
/// that text.
typedef HtmlContentLimitBuilder =
    Widget Function(BuildContext context, HtmlContentLimitException exception);

/// Called with the size the message lays out at (see
/// [HtmlRenderConfig.onContentSizeChanged]).
typedef HtmlContentSizeCallback = void Function(Size size);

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

/// What the view does with content wider than its own width (see
/// [HtmlRenderConfig.overflow]).
///
/// Whatever the strategy, the message never paints outside the view's bounds,
/// the way a WebView keeps a page inside its frame, with one exception for
/// [clip] and [fitToWidth] (see [clip]).
enum HtmlOverflowStrategy {
  /// Lay the message out at the view's width and clip anything that overflows
  /// it (for example a fixed 600px table on a phone, or a negative margin).
  ///
  /// The clip is extended vertically, never horizontally, by the padding,
  /// border and background of inline boxes (a padded link or span on the
  /// first or last line) that reach past the view's top or bottom, so they
  /// are drawn as Chrome draws them; the view's layout size does not
  /// change. A tap in that strip reaches the link drawn there only when
  /// the view's parent offers the position to the view: Flutter routes a
  /// pointer only through render boxes whose bounds contain it, so a parent
  /// larger than the view there (a `Padding`, a `Column`, a scroll view
  /// with spare viewport) works, and a host that sizes the view tightly (a
  /// `SizedBox`, a list item's `RepaintBoundary`) never offers those
  /// positions. Such hosts should give the view some bottom space, for
  /// example `Padding(padding: EdgeInsets.only(bottom: 8))`, the
  /// counterpart of Chrome's 8px body margin. Ink inside an
  /// `overflow: hidden` box of the message stays clipped by that box. With
  /// [HtmlRenderConfig.zoom] or [horizontalScroll] nothing is extended.
  clip,

  /// Scale an oversized message down to fit the view's width, like a mobile
  /// mail client. Equivalent to [HtmlRenderConfig.fitToWidth]. Its clip is
  /// extended by the ink of inline boxes like [clip]'s.
  fitToWidth,

  /// Lay the message out at the view's width and let the user pan
  /// horizontally across content that overflows it.
  horizontalScroll,

  /// Lay the message out at the view's width and clip it to the view, like
  /// [clip], but let the block-level boxes whose content is wider than the
  /// space they get scroll horizontally on their own, as a browser's
  /// `overflow-x: auto` boxes do.
  ///
  /// The candidates are `<pre>` and blocks the author's CSS gives a
  /// `white-space` of `pre` or `nowrap` (on the block itself: the blocks
  /// inside that inherit it scroll with it), tables (`<table>`,
  /// `display: table`), blocks with an authored `overflow-x` (or
  /// `overflow`) of `auto` or `scroll`, and blocks with a fixed pixel
  /// width. A candidate lays its content out at
  /// the larger of the space it gets, its content's min-content width and
  /// its declared fixed width, and counts as zero wide for the boxes around
  /// it, so they keep the width they have under [clip]: a wide `<pre>`
  /// inside a 100% wrapper table scrolls alone, and the innermost
  /// overflowing box is the one that scrolls. Floats, flex columns and
  /// inline tables are not candidates, and margins stay outside the
  /// scroller (margin collapsing is unchanged).
  ///
  /// A candidate whose content fits lays out exactly as under [clip] and
  /// claims no gestures, so a host `PageView` swipe across it still pages.
  /// One that overflows pans with the devices the ambient `ScrollBehavior`
  /// lets drag (touch, stylus and trackpad by default; a mouse drag still
  /// selects text) and with horizontal wheel or trackpad scrolling. When a
  /// block scroller reaches its edge, the drag does not continue into the
  /// pinch-zoom pan or a host pager once a drag is underway. A new drag
  /// toward an edge goes to the zoom pan or a host pager if it can move.
  /// Selection, copying, links and
  /// `HtmlEmailController.find` (which scrolls a match into view) work
  /// inside block scrollers.
  ///
  /// The clip is extended vertically by the ink of inline boxes, like
  /// [clip]'s.
  scrollableBlocks,
}

/// Pinch-to-zoom of the message body (see [HtmlRenderConfig.zoom]).
///
/// Zoom scales the existing layout for every input method. To reflow text
/// while enlarging it, set [MediaQueryData.textScaler] around the view.
/// The reported height grows with the scale, so a host vertical scroll view
/// keeps scrolling the message with one finger.
@immutable
class HtmlZoomConfig {
  /// Creates a zoom configuration. [minScale] must be positive and at most
  /// [maxScale]; [doubleTapScale], when set, must lie within those bounds.
  const HtmlZoomConfig({
    this.minScale = 1.0,
    this.maxScale = 3.0,
    this.doubleTapScale = 2.0,
    this.smartDoubleTap = true,
    this.wheelZoom = true,
    this.keyboardZoom = true,
    this.zoomLevels = defaultZoomLevels,
    this.animationDuration = const Duration(milliseconds: 250),
    this.semanticsLabel,
  }) : assert(minScale > 0 && minScale <= maxScale),
       assert(maxScale < double.infinity),
       assert(
         doubleTapScale == null ||
             (doubleTapScale >= minScale && doubleTapScale <= maxScale),
       );

  /// The smallest zoom factor (and the initial one).
  final double minScale;

  /// The largest zoom factor a pinch can reach.
  final double maxScale;

  /// The scale a double tap zooms to (and back to [minScale] from a zoomed
  /// state). Null disables double tap; with it, a single tap on a link waits
  /// for the double-tap timeout before it fires. Double tap responds to touch
  /// and stylus input only, so a mouse double-click keeps selecting words.
  final double? doubleTapScale;

  /// Fits the tapped block when its width makes it a useful zoom target.
  final bool smartDoubleTap;

  /// Enables Ctrl+wheel and pointer scale signals. Trackpad pinch events
  /// still zoom, just like touch pinch events.
  final bool wheelZoom;

  /// Enables Ctrl/Cmd with +, − and 0 while focus is inside the message.
  /// Host shortcuts can dispatch `HtmlZoomIntent` independently.
  final bool keyboardZoom;

  /// Stops for keyboard, accessibility and controller zoom steps. Stops
  /// outside the scale bounds are ignored, and the bounds are always stops.
  final List<double> zoomLevels;

  /// The default animation duration for double taps and zoom steps.
  final Duration animationDuration;

  /// Label for the screen reader zoom control, or null to omit the control.
  final String? semanticsLabel;

  /// Browser-style zoom stops before filtering by the configured bounds.
  static const List<double> defaultZoomLevels = [
    0.25,
    0.33,
    0.5,
    0.67,
    0.75,
    0.8,
    0.9,
    1.0,
    1.1,
    1.25,
    1.5,
    1.75,
    2.0,
    2.5,
    3.0,
    4.0,
    5.0,
  ];

  /// Copies this configuration with the supplied overrides. Use
  /// [clearDoubleTapScale] or [clearSemanticsLabel] to clear an optional value.
  HtmlZoomConfig copyWith({
    double? minScale,
    double? maxScale,
    double? doubleTapScale,
    bool clearDoubleTapScale = false,
    bool? smartDoubleTap,
    bool? wheelZoom,
    bool? keyboardZoom,
    List<double>? zoomLevels,
    Duration? animationDuration,
    String? semanticsLabel,
    bool clearSemanticsLabel = false,
  }) => HtmlZoomConfig(
    minScale: minScale ?? this.minScale,
    maxScale: maxScale ?? this.maxScale,
    doubleTapScale: clearDoubleTapScale
        ? null
        : doubleTapScale ?? this.doubleTapScale,
    smartDoubleTap: smartDoubleTap ?? this.smartDoubleTap,
    wheelZoom: wheelZoom ?? this.wheelZoom,
    keyboardZoom: keyboardZoom ?? this.keyboardZoom,
    zoomLevels: zoomLevels ?? this.zoomLevels,
    animationDuration: animationDuration ?? this.animationDuration,
    semanticsLabel: clearSemanticsLabel
        ? null
        : semanticsLabel ?? this.semanticsLabel,
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlZoomConfig &&
      other.minScale == minScale &&
      other.maxScale == maxScale &&
      other.doubleTapScale == doubleTapScale &&
      other.smartDoubleTap == smartDoubleTap &&
      other.wheelZoom == wheelZoom &&
      other.keyboardZoom == keyboardZoom &&
      listEquals(other.zoomLevels, zoomLevels) &&
      other.animationDuration == animationDuration &&
      other.semanticsLabel == semanticsLabel;

  @override
  int get hashCode => Object.hash(
    minScale,
    maxScale,
    doubleTapScale,
    smartDoubleTap,
    wheelZoom,
    keyboardZoom,
    Object.hashAll(zoomLevels),
    animationDuration,
    semanticsLabel,
  );
}

/// Text selection of the message body (see [HtmlRenderConfig.selection]).
///
/// Selection uses a [SelectableRegion] in any host with an [Overlay].
/// Hosts can supply their selection handles and context menu.
@immutable
class HtmlSelectionConfig {
  /// Creates a selection configuration.
  const HtmlSelectionConfig({
    this.enabled = true,
    this.contextMenuBuilder,
    this.onSelectionChanged,
    this.selectionColor,
    this.selectionControls,
  });

  /// Whether the message text can be selected and copied.
  final bool enabled;

  /// Builds the selection toolbar. Null uses the renderer's default menu
  /// with labels from the enclosing [WidgetsLocalizations].
  /// Read when the toolbar is shown, so a new closure takes effect without
  /// rebuilding the message.
  final SelectableRegionContextMenuBuilder? contextMenuBuilder;

  /// Called when the selected content changes (null when cleared). Read when
  /// the selection changes, so a new closure does not rebuild the message.
  final ValueChanged<SelectedContent?>? onSelectionChanged;

  /// Highlight colour for selected text. Null keeps the ambient
  /// [DefaultSelectionStyle].
  final Color? selectionColor;

  /// Builds the mobile selection handles. Null uses the renderer's controls.
  /// Use [TextSelectionHandleControls] so [contextMenuBuilder] handles menus.
  final TextSelectionControls? selectionControls;

  /// Callbacks are compared by presence only: they are always read at event
  /// time, so replacing a closure never needs a rebuild.
  @override
  bool operator ==(Object other) =>
      other is HtmlSelectionConfig &&
      other.enabled == enabled &&
      (other.contextMenuBuilder == null) == (contextMenuBuilder == null) &&
      (other.onSelectionChanged == null) == (onSelectionChanged == null) &&
      other.selectionColor == selectionColor &&
      other.selectionControls == selectionControls;

  @override
  int get hashCode => Object.hash(
    enabled,
    contextMenuBuilder == null,
    onSelectionChanged == null,
    selectionColor,
    selectionControls,
  );
}

/// Immutable configuration for [HtmlEmailView].
///
/// Holds the rendering policy (image loading, link handling), styling defaults,
/// the sanitizer, resource limits, and any custom element handlers.
///
/// Configs have value equality over every field that affects rendering, so a
/// host may create one inline in `build`: an equal config never rebuilds the
/// message. Callbacks and builders ([links], [onImageInfoTap],
/// [onImageLongPress], [onImageSecondaryTap], [onImageError],
/// [onImageReport], [blockedImageInfoBuilder], [imageErrorBuilder],
/// [imageLoadingBuilder], [svgBuilder], [onColorDecision],
/// [fontLoader], [onError], [onRenderReport], [onContentSizeChanged], [errorBuilder],
/// [contentLimitBuilder], the selection callbacks and the deprecated
/// [onLinkTap], [onImageTap] and [blockedImageBuilder]) are compared by
/// presence only, so a new closure never rebuilds the message: the view
/// reads the current callbacks when an event happens, and when a builder
/// changes (`!=`) it builds again only the widgets that builder made (the
/// placeholders, the loading or failed images, or the SVG images).
/// [imageResolver], [imageLoading], [sanitizer], [linkDetector], [handlers]
/// and [customStylesBuilder] are compared with `==` (a different closure
/// restyles the message).
@immutable
class HtmlRenderConfig {
  /// Creates a rendering configuration. The defaults are the privacy-first
  /// policy: remote images blocked, links reported through [links].
  const HtmlRenderConfig({
    this.imageResolver = const DefaultHtmlImageResolver(),
    this.fontLoader,
    this.pauseOffscreenImageAnimations = true,
    this.sanitizer = const HtmlSanitizer(),
    this.handlers = const [],
    this.links,
    @Deprecated('Use links: HtmlLinkCallbacks(onTap: ...) instead.')
    this.onLinkTap,
    this.accessibility = const HtmlAccessibilityConfig(),
    this.localizations,
    this.linkHitArea = HtmlLinkHitArea.borderBox,
    this.followFragmentLinks = true,
    this.baseUri,
    this.onImageInfoTap,
    @Deprecated(
      'Use onImageInfoTap, which also reports the size, link and bounds. '
      'Deprecated in flutter_native_html 0.2.0.',
    )
    this.onImageTap,
    this.blockedImagePlaceholder = HtmlBlockedImagePlaceholder.declaredBox,
    this.blockedImageInfoBuilder,
    @Deprecated(
      'Use blockedImageInfoBuilder, which also receives the resolved size. '
      'Deprecated in flutter_native_html 0.2.0.',
    )
    this.blockedImageBuilder,
    this.imageErrorBuilder,
    this.onImageLongPress,
    this.onImageSecondaryTap,
    this.onImageError,
    this.imageLoadingBuilder,
    this.onImageReport,
    this.svgBuilder,
    this.imageLoading = const HtmlImageLoading(),
    this.preparation,
    this.memoryBudget,
    this.baseFontSize = 14.0,
    this.defaultColor,
    this.defaultFontFamily,
    this.fallbackFontFamily = 'serif',
    this.fontFamilyFallback = const [],
    this.defaultLineHeight,
    this.linkColor,
    this.userStyleSheet,
    this.customStylesBuilder,
    this.colorMode = HtmlEmailColorMode.auto,
    this.brightness,
    this.darkBackgroundColor = const Color(0xff181818),
    this.colorTransform = const HtmlOklabColorTransform(),
    this.lightOnlyPolicy = HtmlLightOnlyPolicy.honorInAuto,
    this.darkImageTreatment = HtmlDarkImageTreatment.none,
    this.onColorDecision,
    this.mediaFeatures,
    this.autoLinkify = true,
    this.autoLinkColor,
    this.linkDetector,
    this.maxImageWidth,
    double? maxImageHeight,
    @Deprecated('Use maxImageHeight instead.') double? imageMaxHeight,
    this.defaultTableCellSpacing = 0,
    HtmlOverflowStrategy overflow = HtmlOverflowStrategy.clip,
    bool fitToWidth = false,
    this.fitToWidthMinScale = 0.5,
    this.fallbackHorizontalPadding = 0,
    this.documentDirection,
    this.maxHtmlCharacters = 2 * 1024 * 1024,
    this.maxDataUriCharacters = 8 * 1024 * 1024,
    this.maxDomNodes = 50000,
    this.maxDomDepth = 512,
    this.maxCssCharacters = 512 * 1024,
    this.maxCssRules = 10000,
    this.maxCssMatchVisits = 2000000,
    this.maxLayoutNesting = 32,
    this.maxBoxNesting = 64,
    this.enableTextSelection = true,
    this.selection,
    this.zoom,
    this.quotedText,
    this.onError,
    this.onRenderReport,
    this.onContentSizeChanged,
    this.errorBuilder,
    this.contentLimitBuilder,
    this.contentLimitMessage = defaultContentLimitMessage,
  }) : maxImageHeight = maxImageHeight ?? imageMaxHeight,
       overflow = fitToWidth ? HtmlOverflowStrategy.fitToWidth : overflow,
       assert(
         fitToWidthMinScale > 0 && fitToWidthMinScale <= 1,
         'fitToWidthMinScale must be greater than 0 and at most 1',
       ),
       assert(baseFontSize > 0 && baseFontSize < double.infinity),
       assert(
         defaultLineHeight == null ||
             (defaultLineHeight >= 0 && defaultLineHeight < double.infinity),
         'defaultLineHeight must be finite and nonnegative',
       ),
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
         maxImageHeight == null ||
             (maxImageHeight > 0 && maxImageHeight < double.infinity),
       ),
       assert(
         imageMaxHeight == null ||
             (imageMaxHeight > 0 && imageMaxHeight < double.infinity),
       ),
       assert(
         maxImageHeight == null || imageMaxHeight == null,
         'Pass maxImageHeight only; imageMaxHeight is its deprecated alias',
       ),
       assert(
         !fitToWidth || overflow != HtmlOverflowStrategy.horizontalScroll,
         'fitToWidth selects HtmlOverflowStrategy.fitToWidth',
       ),
       assert(maxHtmlCharacters > 0),
       assert(maxDataUriCharacters >= 0),
       assert(maxDomNodes > 0),
       assert(maxDomDepth > 0),
       assert(maxCssCharacters > 0),
       assert(maxCssRules > 0),
       assert(maxCssMatchVisits > 0),
       assert(maxLayoutNesting > 0, 'maxLayoutNesting must be positive'),
       assert(maxBoxNesting >= 0);

  /// Resolves `<img src>` to an image (or blocks it). Defaults to the
  /// privacy-first resolver that suppresses remote images.
  final HtmlImageResolver imageResolver;

  /// Loads CSS `@font-face` sources, or null to keep installed fonts only.
  /// Remote sources require the same consent and policy as remote images.
  /// Font parsing adds an attack surface. Opt in per trusted account or
  /// sender, and use [HtmlFontRequest.loadWithPolicy] to load bounded bytes.
  /// Flutter selects weight and style from the font file itself.
  final HtmlFontLoader? fontLoader;

  /// In native scroll views, pause images outside the viewport and isolate
  /// visible animation frames from the rest of the document's paint work.
  ///
  /// On by default, so an animated GIF neither repaints the whole message on
  /// every frame nor keeps running while it is scrolled away.
  final bool pauseOffscreenImageAnimations;

  /// Strips unsafe/unsupported markup before rendering.
  final HtmlSanitizer sanitizer;

  /// Custom handlers; take precedence over built-ins for the same tag.
  ///
  /// Handlers are chosen per element: for each element, the handlers whose
  /// `tags` contain its tag (or `'*'`, every element) are tried in list
  /// order, and the first whose [HtmlElementHandler.matches] accepts the
  /// element renders it. An element no handler matches keeps the built-in
  /// rendering. A handler can wrap that rendering with
  /// `HtmlRenderContext.buildDefault`.
  final List<HtmlElementHandler> handlers;

  // --- Links ---

  /// Handlers for taps, long presses, secondary clicks and hovering on links
  /// (authored `<a href>` and auto-detected ones). The widget never navigates
  /// by itself. Read when an event happens, so a new closure takes effect
  /// without rebuilding the message.
  ///
  /// Use [HtmlLinkCallbacks.onActivate] to report whether the host handled
  /// a link; links into the message (`#section`) then scroll there when the
  /// host returns false. [HtmlLinkInfo.mailto] and [HtmlLinkInfo.tel] parse
  /// `mailto:` and `tel:` links, and relative links resolve against
  /// [baseUri] and the message's `<base href>`. Which area of a link reports
  /// gestures is set by [linkHitArea].
  ///
  /// Supersedes [onLinkTap]: when [links] has an `onTap`, [onLinkTap] is not
  /// called; otherwise taps still reach [onLinkTap].
  final HtmlLinkCallbacks? links;

  /// Which area of a link reports taps, clicks, long presses and hovering.
  ///
  /// [HtmlLinkHitArea.borderBox] (the default) follows Chrome: a link's
  /// border box (content, padding, border) and anything its content draws,
  /// not its margins or the alignment space beside a centred link.
  /// [HtmlLinkHitArea.buttonCells] also makes a table cell whose only
  /// content is one link (an email button cell) that link across its whole
  /// padded box: larger mobile touch targets, but not browser behaviour.
  ///
  /// Before this option, button cells were always tappable across the
  /// cell; set [HtmlLinkHitArea.buttonCells] to keep that.
  final HtmlLinkHitArea linkHitArea;

  /// Whether a tap on a link into the message (`<a href="#section">`, see
  /// [HtmlLinkInfo.fragment]) scrolls the view to its target, as a browser
  /// does. True by default.
  ///
  /// When true and the fragment names an element the message renders (an
  /// `id`, else an `<a name>`; `''` and `top` mean the top of the message),
  /// the view scrolls there and neither [HtmlLinkCallbacks.onTap] nor the
  /// deprecated [onLinkTap] is called; such links are tappable (with a
  /// click cursor) even when the host set no link callbacks. A fragment
  /// without a rendered target reaches the host as before. Long presses,
  /// secondary clicks and hovering are unchanged. With
  /// [HtmlLinkCallbacks.onActivate], the host decides first and a `false`
  /// result scrolls.
  ///
  /// False leaves every fragment tap to the host, which may still scroll
  /// with `HtmlEmailController.scrollToFragment`. Navigation only scrolls:
  /// it never calls the host or opens a URL. Compared by value.
  final bool followFragmentLinks;

  /// The message's own URL, such as the MIME part's `Content-Location` or
  /// `Content-Base`; null (the default) when it has none.
  ///
  /// The document's base URL is the message's `<base href>` resolved
  /// against it (or that `<base href>` alone when it is absolute), otherwise
  /// [baseUri] itself. Only absolute `http` and `https` results count:
  /// `javascript:`, `data:`, `cid:` and `file:` bases, and a relative
  /// `<base href>` without [baseUri], are ignored.
  ///
  /// The base applies to authored link hrefs only: a relative href (not
  /// empty and not `#fragment`) is resolved, so [HtmlLinkInfo.url] and
  /// [HtmlLinkInfo.uri] are absolute and [HtmlLinkInfo.rawHref] stays as
  /// authored. Fragment-only hrefs are never resolved (a browser would
  /// leave the message; a mail view keeps a table of contents inside it),
  /// and a link to [baseUri] plus a fragment points into the message
  /// ([HtmlLinkInfo.fragment]). Auto-detected links, images and CSS are
  /// not resolved. Resolving never fetches anything.
  final Uri? baseUri;

  /// Called when the user taps a link, with the normalized target (see
  /// [HtmlLinkInfo.url]; `Uri.parse` accepts it) and the anchor's
  /// attributes. Read at tap time.
  ///
  /// Superseded by [links], whose callbacks also report the link text,
  /// whether the link was auto-detected or looks deceptive, and its position.
  /// When [links] has an `onTap`, this callback is not called.
  @Deprecated(
    'Use links: HtmlLinkCallbacks(onTap: (link) => ...) instead. '
    'HtmlLinkInfo carries the normalized url, a parsed uri and the link text.',
  )
  final HtmlLinkTapCallback? onLinkTap;

  // --- Images ---

  /// Called when the user taps an `<img>` that is not inside a link (taps on
  /// linked images follow the link), with the image's bounds in
  /// [HtmlImageInfo.globalRect]. Read at tap time.
  final HtmlImageInfoTapCallback? onImageInfoTap;

  /// Called when the user taps an `<img>` that is not inside a link. Read at
  /// tap time. Ignored when [onImageInfoTap] is set.
  @Deprecated(
    'Use onImageInfoTap, which also reports the size, link and bounds. '
    'Deprecated in flutter_native_html 0.2.0.',
  )
  final HtmlImageTapCallback? onImageTap;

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
  ///
  /// Invoked inside the placeholder's own build, so its inherited
  /// dependencies stay local. A different builder rebuilds the placeholders,
  /// not the message.
  final HtmlBlockedImageInfoBuilder? blockedImageInfoBuilder;

  /// Builds the placeholder for a blocked remote image from its `src` and
  /// attributes. Invoked inside the placeholder's own build, so its inherited
  /// dependencies stay local; a different builder rebuilds the placeholders,
  /// not the message. Ignored when [blockedImageInfoBuilder] is set.
  @Deprecated(
    'Use blockedImageInfoBuilder, which also receives the resolved size. '
    'Deprecated in flutter_native_html 0.2.0.',
  )
  final HtmlBlockedImageBuilder? blockedImageBuilder;

  /// Builds what is shown when an image fails to load or decode. The widget
  /// is laid out inside the image's declared box. Null shows the alt text.
  /// Invoked inside the failed image's build; a different builder rebuilds
  /// the failed images, not the message.
  ///
  /// Without one, an image that fails shows what a browser shows: a sized
  /// image a tile with a broken-image glyph and its alt text inside its box
  /// (an empty box for `alt=""`, nothing for images of 2 px or less), an
  /// unsized image its alt text inline.
  final HtmlImageErrorBuilder? imageErrorBuilder;

  /// Called when the user long-presses an `<img>` (or the placeholder of a
  /// blocked one), with its bounds in [HtmlImageInfo.globalRect]. Inside a
  /// link it takes precedence over `links.onLongPress` and the info carries
  /// the link ([HtmlImageInfo.link]), so one menu can offer the image and
  /// the link, like a browser's context menu. A long press on an image then
  /// never starts text selection. Read at event time.
  final HtmlImageInfoCallback? onImageLongPress;

  /// Like [onImageLongPress], for a secondary (right) mouse click.
  final HtmlImageInfoCallback? onImageSecondaryTap;

  /// Called once per failure when an image fails to load or decode. Read at
  /// event time.
  final HtmlImageErrorCallback? onImageError;

  /// Builds what fills the box of an image that is still loading (its
  /// declared or provisional box; an image that reserves no box shows
  /// nothing). Invoked inside the image's own build; a different builder
  /// rebuilds the images still loading, not the message.
  final HtmlImageLoadingBuilder? imageLoadingBuilder;

  /// Called with the message's [HtmlImageReport] after the frame of its
  /// first build ([HtmlImageReport.empty] for a message without images or
  /// one that failed to render), and again after any frame in which the
  /// report changed. Never called twice in a row with equal reports, except
  /// for a new message, which always reports. Read at call time.
  final HtmlImageReportCallback? onImageReport;

  /// Builds the widget for SVG images (see [HtmlSvgImage]). Null shows their
  /// fallback, the alt text or the broken-image tile. Invoked inside the
  /// image's own build; a different builder rebuilds the SVG images, not the
  /// message.
  final HtmlSvgBuilder? svgBuilder;

  /// When the message's images decode and release (see [HtmlImageLoading]).
  /// Downloads are never deferred.
  final HtmlImageLoading imageLoading;

  // --- Preparation and memory ---

  /// Background preparation of `HtmlEmailView(html:)` and
  /// `SliverHtmlEmail(html:)` messages (see [HtmlPreparationConfig]). Null,
  /// the default, parses every message in the frame that first shows it.
  /// Compared by value (its placeholder builder by presence); a change
  /// never parses the message again.
  final HtmlPreparationConfig? preparation;

  /// How much of a long message a `SliverHtmlEmail` keeps built (see
  /// [HtmlMemoryBudget]). Null, the default, uses `HtmlMemoryBudget()` in a
  /// sliver; `HtmlEmailView` builds a message in one piece and does not use
  /// it. Image memory has its own budget, [imageLoading]. Compared by value
  /// (its callback by presence); a change never parses the message again.
  final HtmlMemoryBudget? memoryBudget;

  // --- Styling ---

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

  /// Font families the app bundles for characters the message's fonts lack
  /// (emoji, CJK, brand fonts), tried in order after the message's CSS
  /// families and [fallbackFontFamily]. Empty by default; compared by
  /// value.
  final List<String> fontFamilyFallback;

  /// The line height of text without a CSS `line-height`, as a multiple of
  /// the font size (the root's `line-height`).
  ///
  /// Null (the default) is CSS `normal`, as in a browser: lines take the
  /// height the font's metrics give (about 1.15 for Arial or Roboto), so a
  /// message without line heights has the height a WebView shows. Set it
  /// (for example to 1.35) for looser lines in plain messages; author
  /// `line-height` values still win.
  final double? defaultLineHeight;

  /// The user-agent colour of links (`<a href>`), replacing the default
  /// blue when set.
  ///
  /// Like a browser's link colour it sits below the message's own styles:
  /// a `color` in the message's CSS, a `<body link>` colour and a
  /// `<font color>` inside the link all win. Anchors without `href`
  /// (bookmarks) are not links and keep the surrounding colour.
  final Color? linkColor;

  /// A style sheet of the user (the app), applied in the CSS cascade's user
  /// origin; null (the default) for none. Compared by value.
  ///
  /// Its normal declarations sit above the user-agent styles and below the
  /// message's presentational hints (`<font color>`, `width=`) and every
  /// author declaration; its `!important` declarations win over the
  /// author's `!important` ones (CSS Cascade 4). An author `revert` rolls
  /// back to the user value. `@media` queries see the same environment as
  /// the message's (width, `prefers-color-scheme`); `@import` and
  /// `@font-face` are ignored; `url()` values follow the image policy; its
  /// `a` rules also style auto-detected links.
  ///
  /// The sheet is parsed once per distinct text, under its own
  /// [maxCssCharacters] and [maxCssRules] limits; a sheet over a limit is
  /// ignored and reported to [onError] as an [HtmlContentLimitException].
  /// It never counts as the message's own dark-mode support.
  ///
  /// ```dart
  /// HtmlRenderConfig(userStyleSheet: 'img { max-width: 100% }')
  /// ```
  final String? userStyleSheet;

  /// Adds CSS declarations to elements of the rendered message, as if they
  /// were appended to the element's `style` attribute: above its normal
  /// inline declarations and, with `!important`, above its important
  /// inline ones. Null (the default) adds none.
  ///
  /// The builder receives sanitized elements of the rendered document
  /// (`<html>` and `<body>` included) and returns property → value
  /// declarations, or null. Keys are lower-cased; a trailing `!important`
  /// is honoured; custom properties and shorthands are allowed; invalid
  /// declarations are dropped like invalid author CSS; `url()` values follow
  /// the image policy. The declarations count everywhere author CSS does
  /// (`HtmlRenderContext.authoredValue`, dark mode and layout analyses).
  ///
  /// It runs lazily and is memoized per element and per style resolver, so
  /// it may run more than once per element. It must be pure and must not
  /// change the DOM. An exception is reported through
  /// `FlutterError.reportError` and [onError] and counts as null.
  ///
  /// Compared with `==`: pass a top-level or static function or a stored
  /// tear-off. An inline closure is a new value on every build and restyles
  /// the message each time.
  ///
  /// ```dart
  /// Map<String, String>? wideImages(dom.Element element) =>
  ///     element.localName == 'img' ? const {'max-width': '100%'} : null;
  ///
  /// HtmlRenderConfig(customStylesBuilder: wideImages)
  /// ```
  final HtmlCustomStylesBuilder? customStylesBuilder;

  /// Body appearance, independent of the Flutter application's theme.
  final HtmlEmailColorMode colorMode;

  /// Preferred appearance in auto mode. Null follows [MediaQuery.platformBrightnessOf].
  /// Apps with their own theme setting can pass that theme's brightness.
  /// Original and dark modes select light and dark respectively.
  final Brightness? brightness;

  /// Canvas and target for adapted light neutral backgrounds in dark mode.
  /// Use an opaque dark surface from the host theme. Author dark-theme colors,
  /// bitmap backdrops and Original mode retain their own backgrounds.
  final Color darkBackgroundColor;

  /// How the colours of a light message are adapted to the dark canvas
  /// when the view adapts it ([HtmlEmailColorMode.dark], and simple
  /// messages in [HtmlEmailColorMode.auto]). Defaults to the perceptual
  /// [HtmlOklabColorTransform]; pass one with other contrast targets, or
  /// your own [HtmlColorTransform].
  ///
  /// The author's own dark styles are not transformed: a message whose
  /// `color-scheme` includes `dark` is shown with them on the dark canvas,
  /// and in an adapted message the colours set by its
  /// `prefers-color-scheme: dark` rules are kept (text only while it stays
  /// readable). An adapted message also sees the markers Outlook.com's dark
  /// mode adds (`data-ogsc`, `data-ogsb`, `data-ogac` and `data-ogab`, on
  /// the root and `body` elements), so rules such as
  /// `[data-ogsc] .title { color: #fff !important }` apply and are kept.
  /// No other client's selectors are emulated: Gmail's `u + .body`
  /// targeting carries fixes for Gmail's own colour inversion, which this
  /// view does not perform.
  final HtmlColorTransform colorTransform;

  /// What a sender's `color-scheme: only light` means (see
  /// [HtmlLightOnlyPolicy]). By default auto mode keeps such a message
  /// light, and a forced dark mode adapts it anyway while keeping the
  /// original colours of elements that opt out themselves.
  final HtmlLightOnlyPolicy lightOnlyPolicy;

  /// How images are presented when the message is adapted to the dark
  /// canvas: an optional light backplate behind images on darkened
  /// surfaces (transparent logos with dark ink) and optional dimming of
  /// photos. Defaults to [HtmlDarkImageTreatment.none]; see
  /// [HtmlDarkImageTreatment.recommended].
  final HtmlDarkImageTreatment darkImageTreatment;

  /// Called with the colour presentation the view chose for the message
  /// (see [HtmlEmailColorDecision]): when it is first built and whenever the
  /// decision changes (a new message, a theme change, another width with
  /// other `@media` rules). Not called again for an equal decision.
  ///
  /// The view decides while it lays the message out and reports the
  /// decision after that frame, so the callback may call `setState`. Read
  /// when it is called, and compared by presence only, like the other
  /// callbacks.
  final HtmlEmailColorDecisionCallback? onColorDecision;

  /// Overrides for the media features the message's `@media` queries see,
  /// such as the viewport height, the pixel ratio, reduced motion or the
  /// pointer (see [HtmlMediaFeatures]). Null, or a null field, follows the
  /// host's [MediaQuery] and platform.
  ///
  /// The view rebuilds the message only when a change alters the result of
  /// one of its media queries.
  final HtmlMediaFeatures? mediaFeatures;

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

  /// Finds links in plain text when [autoLinkify] is true. Null uses
  /// `const DefaultHtmlLinkDetector()`. Ignored when [autoLinkify] is false.
  ///
  /// Detected targets whose scheme the [sanitizer] does not allow on links
  /// are dropped.
  final HtmlLinkDetector? linkDetector;

  // --- Layout ---

  /// Hard cap on rendered image width in logical px (in addition to the
  /// available container width). Null = only bounded by the container.
  final double? maxImageWidth;

  /// Optional cap on rendered image height in logical px.
  final double? maxImageHeight;

  /// Deprecated alias of [maxImageHeight].
  @Deprecated('Use maxImageHeight instead.')
  double? get imageMaxHeight => maxImageHeight;

  /// Spacing for tables without CSS border-spacing or a cellspacing hint.
  /// The email reset is zero; use 2 for a browser/Gmail host's default.
  final double defaultTableCellSpacing;

  /// What happens to content wider than the view. Defaults to
  /// [HtmlOverflowStrategy.clip]; `fitToWidth: true` selects
  /// [HtmlOverflowStrategy.fitToWidth].
  final HtmlOverflowStrategy overflow;

  /// Scales the whole email down to fit a narrow viewport, the way a mobile mail
  /// client (or a mobile browser's viewport) presents an oversized email: the
  /// layout is computed at its natural width, then the result is shrunk to fit.
  ///
  /// Responsive emails (those that adapt via `@media`, `width:100%`, etc.) reach
  /// the viewport width on their own and are left at scale 1; only content that
  /// stays wider than the viewport (fixed-width/legacy layouts) is scaled down,
  /// so it's shown whole instead of clipped on the right. Off by default
  /// (overflow is clipped, see [overflow]).
  ///
  /// The same as `overflow: HtmlOverflowStrategy.fitToWidth`.
  bool get fitToWidth => overflow == HtmlOverflowStrategy.fitToWidth;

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
  /// content fits into the width remaining after the fallback padding. The
  /// gutters are painted with the message's canvas colour.
  /// Hosts that already supply outer gutters should leave this at zero.
  final double fallbackHorizontalPadding;

  /// Base direction of the message when its HTML does not set `dir`.
  ///
  /// Null renders left-to-right, as browsers and WebViews do, regardless of
  /// the host's [Directionality]. Pass `Directionality.of(context)` to follow
  /// the app instead.
  final TextDirection? documentDirection;

  // --- Resource limits ---

  /// Hard limit applied before parsing untrusted HTML on the UI isolate.
  /// `data:` URL payloads first use [maxDataUriCharacters].
  final int maxHtmlCharacters;

  /// A separate allowance for `data:` URLs in `src`, `href`, `background` and
  /// `poster` attributes (inline images), so they do not count against
  /// [maxHtmlCharacters]. Payload beyond it counts as ordinary HTML.
  final int maxDataUriCharacters;

  /// Maximum number of DOM nodes a message may contain.
  final int maxDomNodes;

  /// Maximum element nesting depth, counted from the document (`<html>` is
  /// 1, `<body>` 2). Deeper elements are flattened, as Blink does at 512,
  /// rather than rejected: their text and images still render. Lower it to
  /// bound parsing and layout work further. See `HtmlEmailParser.maxDomDepth`.
  final int maxDomDepth;

  /// Maximum total length of the message's `<style>` blocks.
  final int maxCssCharacters;

  /// Maximum number of CSS rules in the message's `<style>` blocks.
  final int maxCssRules;

  /// Work budget for matching `<style>` selectors in one render pass. When a
  /// pathological stylesheet exhausts it, the message still renders
  /// (and [onError] is told a `CssMatchLimitException`): the elements
  /// styled before the budget ran out keep their stylesheet rules, and the
  /// rest get their inline styles only. Elements sharing a parent, tag and
  /// attributes share one match, so a long list of identical rows costs
  /// one. The dark-mode colour analysis has a budget of its own.
  final int maxCssMatchVisits;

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

  /// Maximum nesting of widget-producing boxes: inline-blocks, decorated,
  /// horizontally padded or `nowrap` inline spans, `<sub>`/`<sup>`,
  /// decorated blocks, floats and flex containers. Each such level expands into several widget and render
  /// object levels, so a few hundred of them overflow the stack long before
  /// [maxDomDepth]. Deeper boxes render their content flat, without their
  /// own decoration (borders, backgrounds, padding, sizing). Zero renders
  /// every box flat.
  final int maxBoxNesting;

  // --- Interaction ---

  /// Enables native text selection/copy across the rendered message.
  /// Ignored when [selection] is set.
  final bool enableTextSelection;

  /// Text selection settings. Null follows [enableTextSelection] with the
  /// renderer's default toolbar and handles.
  final HtmlSelectionConfig? selection;

  /// Enables pinch-to-zoom (and double-tap zoom) of the message body. Null,
  /// the default, leaves the message at normal scale. Read or reset the
  /// zoom with the message widget's `zoomController`.
  /// Message viewport tags and CSS never restrict the host's zoom settings.
  final HtmlZoomConfig? zoom;

  /// Folds quoted history (and optionally forwarded messages and
  /// signatures) behind toggles, like Gmail's "trimmed content" (see
  /// [HtmlQuotedTextConfig]). Null, the default, folds nothing: the message
  /// renders as a browser renders it and no section is detected.
  ///
  /// The "collapseQuotes" switch is [HtmlQuotedTextConfig.collapse] and the
  /// "quoteToggleBuilder" is [HtmlQuotedTextConfig.toggleBuilder]. Which
  /// sections are shown is kept in [HtmlEmailView.quotedTextController]
  /// (else in the view's `HtmlEmailController.quotedText`).
  /// A folded section that was never expanded is not built: its images are
  /// not requested and the handlers of its elements are not called. Its
  /// first expansion builds the message once more; later toggles only show
  /// or hide it. A sliver builds the expanded section as one chunk.
  final HtmlQuotedTextConfig? quotedText;

  // --- Errors ---

  /// Receives exceptions caught while rendering (see [HtmlRenderErrorCallback]).
  final HtmlRenderErrorCallback? onError;

  /// Called with an [HtmlRenderReport] of the message: whether it rendered,
  /// was rejected or failed, its laid-out size, the fit-to-width scale, the
  /// content limits that changed it, its colour decision and timings.
  ///
  /// The view reports after the frame that shows the result (so the
  /// callback may call `setState`). A sliver reports its content size once
  /// every chunk has been laid out. A report follows the first layout of each build
  /// (a new message, a configuration change, a rebuild at a new width or
  /// `@media` interval), again after a frame in which the message's size
  /// changed by half a pixel or more (an image decoded), and once for a
  /// rejected or failed message. A report equal to the last one is not
  /// delivered again, except for a new message. Never for intrinsic or dry
  /// layouts, and not after the view is disposed.
  ///
  /// Read when it is called and compared by presence only, like the other
  /// callbacks: a new closure receives the next report without a rebuild.
  /// While it is null, nothing is recorded. An exception it throws is
  /// reported like one from [onColorDecision].
  ///
  /// ```dart
  /// HtmlRenderConfig(
  ///   onRenderReport: (report) {
  ///     if (report.limitsApplied.isNotEmpty) {
  ///       // Show "This message was simplified".
  ///     }
  ///     debugPrint('built in ${report.timings.build.inMilliseconds} ms');
  ///   },
  /// )
  /// ```
  final HtmlRenderReportCallback? onRenderReport;

  /// Called after a frame in which the size the view lays its content out
  /// at changed: first after the first layout, then when a width change,
  /// an image that resizes the message or an expanded quote changes it.
  /// Never called for an equal size or for a pinch zoom (the size is the
  /// one at zoom scale 1), and never during build, layout or paint, so it
  /// may call `setState`.
  ///
  /// The size is the one [HtmlRenderReport.contentSize] reports: the
  /// message after `HtmlOverflowStrategy.fitToWidth` scaling, without
  /// [fallbackHorizontalPadding]; content panned sideways by
  /// `HtmlOverflowStrategy.horizontalScroll` or a block scroller is not
  /// counted. Sliver measurements include the fallback gutters and wait
  /// until all chunks are measured. The error and content-limit fallbacks
  /// report their own size.
  /// `HtmlEmailController.contentSize` holds the same value.
  ///
  /// Read when it is called and compared by presence only, like the other
  /// callbacks: a new closure never rebuilds the message.
  final HtmlContentSizeCallback? onContentSizeChanged;

  /// Builds the replacement for a message that failed to render. Null shows
  /// the message's plain text.
  final HtmlErrorWidgetBuilder? errorBuilder;

  /// Builds the replacement for a message rejected by a parsing limit (see
  /// [HtmlContentLimitException]). Null shows [contentLimitMessage] followed
  /// by the message's plain text (a bounded tag-stripping extraction of at
  /// most [maxHtmlCharacters] characters, selectable when [selection]
  /// allows).
  final HtmlContentLimitBuilder? contentLimitBuilder;

  /// The built-in content limit notice.
  static const defaultContentLimitMessage =
      'Email content is too large to render.';

  /// The notice for a message rejected by a parsing limit. The English
  /// default follows [localizations]. Supply [contentLimitBuilder] for a
  /// custom widget.
  final String contentLimitMessage;

  /// Platform-aware accessibility settings for the rendered message.
  final HtmlAccessibilityConfig accessibility;

  /// Message-specific translations. Null uses the ambient Flutter delegate
  /// or the built-in English strings.
  final HtmlEmailLocalizations? localizations;

  /// The text selection settings in effect: [selection], or one derived from
  /// [enableTextSelection].
  HtmlSelectionConfig get effectiveSelection =>
      selection ?? HtmlSelectionConfig(enabled: enableTextSelection);

  /// The document base direction in effect ([documentDirection] or LTR).
  TextDirection get effectiveDocumentDirection =>
      documentDirection ?? TextDirection.ltr;

  /// Returns a copy with the given fields replaced.
  ///
  /// A nullable field keeps its value when its argument is omitted or null;
  /// set the matching `clear…` flag to reset it to null.
  HtmlRenderConfig copyWith({
    HtmlImageResolver? imageResolver,
    HtmlFontLoader? fontLoader,
    bool clearFontLoader = false,
    bool? pauseOffscreenImageAnimations,
    HtmlSanitizer? sanitizer,
    List<HtmlElementHandler>? handlers,
    HtmlLinkCallbacks? links,
    bool clearLinks = false,
    @Deprecated('Use links: HtmlLinkCallbacks(onTap: ...) instead.')
    HtmlLinkTapCallback? onLinkTap,
    bool clearOnLinkTap = false,
    HtmlLinkHitArea? linkHitArea,
    bool? followFragmentLinks,
    Uri? baseUri,
    bool clearBaseUri = false,
    HtmlImageInfoTapCallback? onImageInfoTap,
    bool clearOnImageInfoTap = false,
    @Deprecated('Use onImageInfoTap instead.') HtmlImageTapCallback? onImageTap,
    bool clearOnImageTap = false,
    HtmlBlockedImagePlaceholder? blockedImagePlaceholder,
    HtmlBlockedImageInfoBuilder? blockedImageInfoBuilder,
    bool clearBlockedImageInfoBuilder = false,
    @Deprecated('Use blockedImageInfoBuilder instead.')
    HtmlBlockedImageBuilder? blockedImageBuilder,
    bool clearBlockedImageBuilder = false,
    HtmlImageErrorBuilder? imageErrorBuilder,
    bool clearImageErrorBuilder = false,
    HtmlImageInfoCallback? onImageLongPress,
    bool clearOnImageLongPress = false,
    HtmlImageInfoCallback? onImageSecondaryTap,
    bool clearOnImageSecondaryTap = false,
    HtmlImageErrorCallback? onImageError,
    bool clearOnImageError = false,
    HtmlImageLoadingBuilder? imageLoadingBuilder,
    bool clearImageLoadingBuilder = false,
    HtmlImageReportCallback? onImageReport,
    bool clearOnImageReport = false,
    HtmlSvgBuilder? svgBuilder,
    bool clearSvgBuilder = false,
    HtmlImageLoading? imageLoading,
    HtmlPreparationConfig? preparation,
    bool clearPreparation = false,
    HtmlMemoryBudget? memoryBudget,
    bool clearMemoryBudget = false,
    double? baseFontSize,
    Color? defaultColor,
    bool clearDefaultColor = false,
    String? defaultFontFamily,
    bool clearDefaultFontFamily = false,
    String? fallbackFontFamily,
    List<String>? fontFamilyFallback,
    double? defaultLineHeight,
    bool clearDefaultLineHeight = false,
    Color? linkColor,
    bool clearLinkColor = false,
    String? userStyleSheet,
    bool clearUserStyleSheet = false,
    HtmlCustomStylesBuilder? customStylesBuilder,
    bool clearCustomStylesBuilder = false,
    HtmlEmailColorMode? colorMode,
    Brightness? brightness,
    bool clearBrightness = false,
    Color? darkBackgroundColor,
    HtmlColorTransform? colorTransform,
    HtmlLightOnlyPolicy? lightOnlyPolicy,
    HtmlDarkImageTreatment? darkImageTreatment,
    HtmlEmailColorDecisionCallback? onColorDecision,
    bool clearOnColorDecision = false,
    HtmlMediaFeatures? mediaFeatures,
    bool clearMediaFeatures = false,
    bool? autoLinkify,
    Color? autoLinkColor,
    bool clearAutoLinkColor = false,
    HtmlLinkDetector? linkDetector,
    bool clearLinkDetector = false,
    double? maxImageWidth,
    bool clearMaxImageWidth = false,
    double? maxImageHeight,
    @Deprecated('Use maxImageHeight instead.') double? imageMaxHeight,
    bool clearMaxImageHeight = false,
    double? defaultTableCellSpacing,
    HtmlOverflowStrategy? overflow,
    bool? fitToWidth,
    double? fitToWidthMinScale,
    double? fallbackHorizontalPadding,
    TextDirection? documentDirection,
    bool clearDocumentDirection = false,
    int? maxHtmlCharacters,
    int? maxDataUriCharacters,
    int? maxDomNodes,
    int? maxDomDepth,
    int? maxCssCharacters,
    int? maxCssRules,
    int? maxCssMatchVisits,
    int? maxLayoutNesting,
    int? maxBoxNesting,
    bool? enableTextSelection,
    HtmlSelectionConfig? selection,
    bool clearSelection = false,
    HtmlZoomConfig? zoom,
    bool clearZoom = false,
    HtmlQuotedTextConfig? quotedText,
    bool clearQuotedText = false,
    HtmlRenderErrorCallback? onError,
    bool clearOnError = false,
    HtmlRenderReportCallback? onRenderReport,
    bool clearOnRenderReport = false,
    HtmlContentSizeCallback? onContentSizeChanged,
    bool clearOnContentSizeChanged = false,
    HtmlErrorWidgetBuilder? errorBuilder,
    bool clearErrorBuilder = false,
    HtmlContentLimitBuilder? contentLimitBuilder,
    bool clearContentLimitBuilder = false,
    String? contentLimitMessage,
    HtmlAccessibilityConfig? accessibility,
    HtmlEmailLocalizations? localizations,
    bool clearLocalizations = false,
  }) {
    T? pick<T>(T? value, T? current, bool clear) =>
        clear ? null : (value ?? current);
    var resolvedOverflow = overflow ?? this.overflow;
    if (overflow == null && fitToWidth != null) {
      if (fitToWidth) {
        resolvedOverflow = HtmlOverflowStrategy.fitToWidth;
      } else if (resolvedOverflow == HtmlOverflowStrategy.fitToWidth) {
        resolvedOverflow = HtmlOverflowStrategy.clip;
      }
    }
    return HtmlRenderConfig(
      imageResolver: imageResolver ?? this.imageResolver,
      fontLoader: pick(fontLoader, this.fontLoader, clearFontLoader),
      pauseOffscreenImageAnimations:
          pauseOffscreenImageAnimations ?? this.pauseOffscreenImageAnimations,
      sanitizer: sanitizer ?? this.sanitizer,
      handlers: handlers ?? this.handlers,
      links: pick(links, this.links, clearLinks),
      // ignore: deprecated_member_use_from_same_package
      onLinkTap: pick(onLinkTap, this.onLinkTap, clearOnLinkTap),
      linkHitArea: linkHitArea ?? this.linkHitArea,
      followFragmentLinks: followFragmentLinks ?? this.followFragmentLinks,
      baseUri: pick(baseUri, this.baseUri, clearBaseUri),
      onImageInfoTap: pick(
        onImageInfoTap,
        this.onImageInfoTap,
        clearOnImageInfoTap,
      ),
      // ignore: deprecated_member_use_from_same_package
      onImageTap: pick(onImageTap, this.onImageTap, clearOnImageTap),
      blockedImagePlaceholder:
          blockedImagePlaceholder ?? this.blockedImagePlaceholder,
      blockedImageInfoBuilder: pick(
        blockedImageInfoBuilder,
        this.blockedImageInfoBuilder,
        clearBlockedImageInfoBuilder,
      ),
      // ignore: deprecated_member_use_from_same_package
      blockedImageBuilder: pick(
        blockedImageBuilder,
        // ignore: deprecated_member_use_from_same_package
        this.blockedImageBuilder,
        clearBlockedImageBuilder,
      ),
      imageErrorBuilder: pick(
        imageErrorBuilder,
        this.imageErrorBuilder,
        clearImageErrorBuilder,
      ),
      onImageLongPress: pick(
        onImageLongPress,
        this.onImageLongPress,
        clearOnImageLongPress,
      ),
      onImageSecondaryTap: pick(
        onImageSecondaryTap,
        this.onImageSecondaryTap,
        clearOnImageSecondaryTap,
      ),
      onImageError: pick(onImageError, this.onImageError, clearOnImageError),
      imageLoadingBuilder: pick(
        imageLoadingBuilder,
        this.imageLoadingBuilder,
        clearImageLoadingBuilder,
      ),
      onImageReport: pick(
        onImageReport,
        this.onImageReport,
        clearOnImageReport,
      ),
      svgBuilder: pick(svgBuilder, this.svgBuilder, clearSvgBuilder),
      imageLoading: imageLoading ?? this.imageLoading,
      preparation: pick(preparation, this.preparation, clearPreparation),
      memoryBudget: pick(memoryBudget, this.memoryBudget, clearMemoryBudget),
      baseFontSize: baseFontSize ?? this.baseFontSize,
      defaultColor: pick(defaultColor, this.defaultColor, clearDefaultColor),
      defaultFontFamily: pick(
        defaultFontFamily,
        this.defaultFontFamily,
        clearDefaultFontFamily,
      ),
      fallbackFontFamily: fallbackFontFamily ?? this.fallbackFontFamily,
      fontFamilyFallback: fontFamilyFallback ?? this.fontFamilyFallback,
      defaultLineHeight: pick(
        defaultLineHeight,
        this.defaultLineHeight,
        clearDefaultLineHeight,
      ),
      linkColor: pick(linkColor, this.linkColor, clearLinkColor),
      userStyleSheet: pick(
        userStyleSheet,
        this.userStyleSheet,
        clearUserStyleSheet,
      ),
      customStylesBuilder: pick(
        customStylesBuilder,
        this.customStylesBuilder,
        clearCustomStylesBuilder,
      ),
      colorMode: colorMode ?? this.colorMode,
      brightness: pick(brightness, this.brightness, clearBrightness),
      darkBackgroundColor: darkBackgroundColor ?? this.darkBackgroundColor,
      colorTransform: colorTransform ?? this.colorTransform,
      lightOnlyPolicy: lightOnlyPolicy ?? this.lightOnlyPolicy,
      darkImageTreatment: darkImageTreatment ?? this.darkImageTreatment,
      onColorDecision: pick(
        onColorDecision,
        this.onColorDecision,
        clearOnColorDecision,
      ),
      mediaFeatures: pick(
        mediaFeatures,
        this.mediaFeatures,
        clearMediaFeatures,
      ),
      autoLinkify: autoLinkify ?? this.autoLinkify,
      autoLinkColor: pick(
        autoLinkColor,
        this.autoLinkColor,
        clearAutoLinkColor,
      ),
      linkDetector: pick(linkDetector, this.linkDetector, clearLinkDetector),
      maxImageWidth: pick(
        maxImageWidth,
        this.maxImageWidth,
        clearMaxImageWidth,
      ),
      maxImageHeight: pick(
        maxImageHeight ?? imageMaxHeight,
        this.maxImageHeight,
        clearMaxImageHeight,
      ),
      defaultTableCellSpacing:
          defaultTableCellSpacing ?? this.defaultTableCellSpacing,
      overflow: resolvedOverflow,
      fitToWidthMinScale: fitToWidthMinScale ?? this.fitToWidthMinScale,
      fallbackHorizontalPadding:
          fallbackHorizontalPadding ?? this.fallbackHorizontalPadding,
      documentDirection: pick(
        documentDirection,
        this.documentDirection,
        clearDocumentDirection,
      ),
      maxHtmlCharacters: maxHtmlCharacters ?? this.maxHtmlCharacters,
      maxDataUriCharacters: maxDataUriCharacters ?? this.maxDataUriCharacters,
      maxDomNodes: maxDomNodes ?? this.maxDomNodes,
      maxDomDepth: maxDomDepth ?? this.maxDomDepth,
      maxCssCharacters: maxCssCharacters ?? this.maxCssCharacters,
      maxCssRules: maxCssRules ?? this.maxCssRules,
      maxCssMatchVisits: maxCssMatchVisits ?? this.maxCssMatchVisits,
      maxLayoutNesting: maxLayoutNesting ?? this.maxLayoutNesting,
      maxBoxNesting: maxBoxNesting ?? this.maxBoxNesting,
      enableTextSelection: enableTextSelection ?? this.enableTextSelection,
      selection: pick(selection, this.selection, clearSelection),
      zoom: pick(zoom, this.zoom, clearZoom),
      quotedText: pick(quotedText, this.quotedText, clearQuotedText),
      onError: pick(onError, this.onError, clearOnError),
      onRenderReport: pick(
        onRenderReport,
        this.onRenderReport,
        clearOnRenderReport,
      ),
      onContentSizeChanged: pick(
        onContentSizeChanged,
        this.onContentSizeChanged,
        clearOnContentSizeChanged,
      ),
      errorBuilder: pick(errorBuilder, this.errorBuilder, clearErrorBuilder),
      contentLimitBuilder: pick(
        contentLimitBuilder,
        this.contentLimitBuilder,
        clearContentLimitBuilder,
      ),
      contentLimitMessage: contentLimitMessage ?? this.contentLimitMessage,
      accessibility: accessibility ?? this.accessibility,
      localizations: clearLocalizations
          ? null
          : localizations ?? this.localizations,
    );
  }

  /// Which of [links]' handlers are set (null when none is). The view decides
  /// at build time whether links get gesture recognizers and hover tracking,
  /// so presence is what affects rendering; the handlers themselves are read
  /// at event time.
  static (bool, bool, bool, bool, bool)? _linkHandlers(
    HtmlLinkCallbacks? links,
  ) => links == null || links.isEmpty
      ? null
      : (
          links.onTap != null,
          links.onLongPress != null,
          links.onSecondaryTap != null,
          links.onHover != null,
          links.onActivate != null,
        );

  /// Value equality over every field that affects rendering. Callbacks and
  /// builders are compared by presence only (see the class documentation).
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HtmlRenderConfig &&
        other.imageResolver == imageResolver &&
        (other.fontLoader == null) == (fontLoader == null) &&
        other.pauseOffscreenImageAnimations == pauseOffscreenImageAnimations &&
        other.sanitizer == sanitizer &&
        listEquals(other.handlers, handlers) &&
        _linkHandlers(other.links) == _linkHandlers(links) &&
        // ignore: deprecated_member_use_from_same_package
        (other.onLinkTap == null) == (onLinkTap == null) &&
        other.linkHitArea == linkHitArea &&
        other.followFragmentLinks == followFragmentLinks &&
        other.baseUri == baseUri &&
        (other.onImageInfoTap == null) == (onImageInfoTap == null) &&
        // ignore: deprecated_member_use_from_same_package
        (other.onImageTap == null) == (onImageTap == null) &&
        other.blockedImagePlaceholder == blockedImagePlaceholder &&
        (other.blockedImageInfoBuilder == null) ==
            (blockedImageInfoBuilder == null) &&
        // ignore: deprecated_member_use_from_same_package
        (other.blockedImageBuilder == null) == (blockedImageBuilder == null) &&
        (other.imageErrorBuilder == null) == (imageErrorBuilder == null) &&
        (other.onImageLongPress == null) == (onImageLongPress == null) &&
        (other.onImageSecondaryTap == null) == (onImageSecondaryTap == null) &&
        (other.onImageError == null) == (onImageError == null) &&
        (other.imageLoadingBuilder == null) == (imageLoadingBuilder == null) &&
        (other.onImageReport == null) == (onImageReport == null) &&
        (other.svgBuilder == null) == (svgBuilder == null) &&
        other.imageLoading == imageLoading &&
        other.preparation == preparation &&
        other.memoryBudget == memoryBudget &&
        other.baseFontSize == baseFontSize &&
        other.defaultColor == defaultColor &&
        other.defaultFontFamily == defaultFontFamily &&
        other.fallbackFontFamily == fallbackFontFamily &&
        listEquals(other.fontFamilyFallback, fontFamilyFallback) &&
        other.defaultLineHeight == defaultLineHeight &&
        other.linkColor == linkColor &&
        other.userStyleSheet == userStyleSheet &&
        other.customStylesBuilder == customStylesBuilder &&
        other.colorMode == colorMode &&
        other.brightness == brightness &&
        other.darkBackgroundColor == darkBackgroundColor &&
        other.colorTransform == colorTransform &&
        other.lightOnlyPolicy == lightOnlyPolicy &&
        other.darkImageTreatment == darkImageTreatment &&
        (other.onColorDecision == null) == (onColorDecision == null) &&
        other.mediaFeatures == mediaFeatures &&
        other.autoLinkify == autoLinkify &&
        other.autoLinkColor == autoLinkColor &&
        other.linkDetector == linkDetector &&
        other.maxImageWidth == maxImageWidth &&
        other.maxImageHeight == maxImageHeight &&
        other.defaultTableCellSpacing == defaultTableCellSpacing &&
        other.overflow == overflow &&
        other.fitToWidthMinScale == fitToWidthMinScale &&
        other.fallbackHorizontalPadding == fallbackHorizontalPadding &&
        other.documentDirection == documentDirection &&
        other.maxHtmlCharacters == maxHtmlCharacters &&
        other.maxDataUriCharacters == maxDataUriCharacters &&
        other.maxDomNodes == maxDomNodes &&
        other.maxDomDepth == maxDomDepth &&
        other.maxCssCharacters == maxCssCharacters &&
        other.maxCssRules == maxCssRules &&
        other.maxCssMatchVisits == maxCssMatchVisits &&
        other.maxLayoutNesting == maxLayoutNesting &&
        other.maxBoxNesting == maxBoxNesting &&
        other.enableTextSelection == enableTextSelection &&
        other.selection == selection &&
        other.zoom == zoom &&
        other.quotedText == quotedText &&
        (other.onError == null) == (onError == null) &&
        (other.onRenderReport == null) == (onRenderReport == null) &&
        (other.onContentSizeChanged == null) ==
            (onContentSizeChanged == null) &&
        (other.errorBuilder == null) == (errorBuilder == null) &&
        (other.contentLimitBuilder == null) == (contentLimitBuilder == null) &&
        other.contentLimitMessage == contentLimitMessage &&
        other.accessibility == accessibility &&
        other.localizations == localizations;
  }

  @override
  int get hashCode => Object.hashAll([
    imageResolver,
    fontLoader == null,
    pauseOffscreenImageAnimations,
    sanitizer,
    Object.hashAll(handlers),
    _linkHandlers(links),
    // ignore: deprecated_member_use_from_same_package
    onLinkTap == null,
    linkHitArea,
    followFragmentLinks,
    baseUri,
    onImageInfoTap == null,
    // ignore: deprecated_member_use_from_same_package
    onImageTap == null,
    blockedImagePlaceholder,
    blockedImageInfoBuilder == null,
    // ignore: deprecated_member_use_from_same_package
    blockedImageBuilder == null,
    imageErrorBuilder == null,
    onImageLongPress == null,
    onImageSecondaryTap == null,
    onImageError == null,
    imageLoadingBuilder == null,
    onImageReport == null,
    svgBuilder == null,
    imageLoading,
    preparation,
    memoryBudget,
    baseFontSize,

    defaultColor,
    defaultFontFamily,
    fallbackFontFamily,
    Object.hashAll(fontFamilyFallback),
    defaultLineHeight,
    linkColor,
    userStyleSheet,
    customStylesBuilder,
    colorMode,
    brightness,
    darkBackgroundColor,
    colorTransform,
    lightOnlyPolicy,
    darkImageTreatment,
    onColorDecision == null,
    mediaFeatures,
    autoLinkify,
    autoLinkColor,
    linkDetector,
    maxImageWidth,
    maxImageHeight,
    defaultTableCellSpacing,
    overflow,
    fitToWidthMinScale,
    fallbackHorizontalPadding,
    documentDirection,
    maxHtmlCharacters,
    maxDataUriCharacters,
    maxDomNodes,
    maxDomDepth,
    maxCssCharacters,
    maxCssRules,
    maxCssMatchVisits,
    maxLayoutNesting,
    maxBoxNesting,
    enableTextSelection,
    selection,
    zoom,
    quotedText,
    onError == null,
    onRenderReport == null,
    onContentSizeChanged == null,
    errorBuilder == null,
    contentLimitBuilder == null,
    contentLimitMessage,
    accessibility,
    localizations,
  ]);
}

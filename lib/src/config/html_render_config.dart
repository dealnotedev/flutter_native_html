import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/widgets.dart';

import '../parsing/html_email_parser.dart';
import '../parsing/html_sanitizer.dart';
import '../rendering/element_handler.dart';
import 'html_image_resolver.dart';

/// Called when the user taps an `<a href>`. The widget never navigates on its
/// own — the host app decides what to do with the URL.
typedef HtmlLinkTapCallback =
    void Function(String url, Map<String, String> attributes);

/// Called when the user taps an `<img>`.
typedef HtmlImageTapCallback =
    void Function(String src, Map<String, String> attributes);

/// Builds the placeholder shown in place of a remote image that was blocked for
/// privacy. Return your own "tap to load images" affordance here.
///
/// The [context] belongs to the placeholder itself, so inherited lookups such
/// as `MediaQuery.of(context)` rebuild only the placeholder, not the message.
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
/// It is additionally called with a `CssMatchLimitException` when the CSS
/// selector budget ([HtmlRenderConfig.maxCssMatchVisits]) is exhausted; the
/// message is then rendered without its `<style>` rules instead of failing.
///
/// The view builds the message during layout, so the callback can run inside
/// a build or layout phase: log or record the error, and defer any
/// `setState` (for example with a post-frame callback).
typedef HtmlRenderErrorCallback =
    void Function(Object error, StackTrace stackTrace);

/// Builds the widget shown instead of a message that failed to render.
///
/// [plainText] is a best-effort text extraction of the message (empty when
/// nothing could be extracted), suitable for a "view as plain text" fallback.
typedef HtmlErrorWidgetBuilder =
    Widget Function(BuildContext context, Object error, String plainText);

/// Builds the widget shown instead of a message that exceeds a parsing limit
/// ([HtmlRenderConfig.maxHtmlCharacters], [HtmlRenderConfig.maxDomNodes],
/// [HtmlRenderConfig.maxCssCharacters] or [HtmlRenderConfig.maxCssRules]).
typedef HtmlContentLimitBuilder =
    Widget Function(BuildContext context, HtmlContentLimitException exception);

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
/// the way a WebView keeps a page inside its frame.
enum HtmlOverflowStrategy {
  /// Lay the message out at the view's width and clip anything that overflows
  /// it (for example a fixed 600px table on a phone, or a negative margin).
  clip,

  /// Scale an oversized message down to fit the view's width, like a mobile
  /// mail client. Equivalent to [HtmlRenderConfig.fitToWidth].
  fitToWidth,

  /// Lay the message out at the view's width and let the user pan
  /// horizontally across content that overflows it.
  horizontalScroll,
}

/// Pinch-to-zoom of the message body (see [HtmlRenderConfig.zoom]).
///
/// The zoom is visual: the email keeps its layout and is scaled around the
/// fingers, as mail apps do. Its reported height grows with the scale, so the
/// host's vertical scroll view keeps scrolling it with one finger.
@immutable
class HtmlZoomConfig {
  /// Creates a zoom configuration. [minScale] must be positive and at most
  /// [maxScale]; [doubleTapScale], when set, must lie within those bounds.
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

  /// The smallest zoom factor (and the initial one).
  final double minScale;

  /// The largest zoom factor a pinch can reach.
  final double maxScale;

  /// The scale a double tap zooms to (and back to [minScale] from a zoomed
  /// state). Null disables double tap; with it, a single tap on a link waits
  /// for the double-tap timeout before it fires. Double tap responds to touch
  /// and stylus input only, so a mouse double-click keeps selecting words.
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

/// Text selection of the message body (see [HtmlRenderConfig.selection]).
///
/// Selection works under `MaterialApp`, `CupertinoApp` and a plain
/// `WidgetsApp`: without Material localizations the view falls back to a
/// platform selection region (Cupertino controls when Cupertino localizations
/// exist, otherwise keyboard/mouse selection without a toolbar).
@immutable
class HtmlSelectionConfig {
  /// Creates a selection configuration.
  const HtmlSelectionConfig({
    this.enabled = true,
    this.contextMenuBuilder,
    this.onSelectionChanged,
    this.selectionColor,
  });

  /// Whether the message text can be selected and copied.
  final bool enabled;

  /// Builds the selection toolbar. Null uses the platform's adaptive toolbar
  /// when the host provides the localizations it needs, and no toolbar
  /// otherwise. Read when the toolbar is shown, so a new closure takes effect
  /// without rebuilding the message.
  final SelectableRegionContextMenuBuilder? contextMenuBuilder;

  /// Called when the selected content changes (null when cleared). Read when
  /// the selection changes, so a new closure does not rebuild the message.
  final ValueChanged<SelectedContent?>? onSelectionChanged;

  /// Highlight colour for selected text. Null keeps the ambient
  /// [DefaultSelectionStyle].
  final Color? selectionColor;

  /// Callbacks are compared by presence only: they are always read at event
  /// time, so replacing a closure never needs a rebuild.
  @override
  bool operator ==(Object other) =>
      other is HtmlSelectionConfig &&
      other.enabled == enabled &&
      (other.contextMenuBuilder == null) == (contextMenuBuilder == null) &&
      (other.onSelectionChanged == null) == (onSelectionChanged == null) &&
      other.selectionColor == selectionColor;

  @override
  int get hashCode => Object.hash(
    enabled,
    contextMenuBuilder == null,
    onSelectionChanged == null,
    selectionColor,
  );
}

/// Immutable configuration for [HtmlEmailView].
///
/// Holds the rendering policy (image loading, link handling), styling defaults,
/// the sanitizer, and any custom element handlers.
///
/// Configs have value equality over every field that affects rendering, so a
/// host may create one inline in `build`: an equal config never rebuilds the
/// message. Callbacks ([onLinkTap], [onImageTap], [blockedImageBuilder],
/// [onError], [errorBuilder], [contentLimitBuilder] and the selection
/// callbacks) are compared by presence only — the view reads the current ones
/// when an event happens, so a new closure takes effect without a rebuild.
/// [imageResolver], [sanitizer] and [handlers] are compared with `==`.
@immutable
class HtmlRenderConfig {
  /// Creates a rendering configuration. The defaults are the privacy-first
  /// policy: remote images blocked, links reported through [onLinkTap].
  const HtmlRenderConfig({
    this.imageResolver = const DefaultHtmlImageResolver(),
    this.pauseOffscreenImageAnimations = true,
    this.sanitizer = const HtmlSanitizer(),
    this.handlers = const [],
    this.onLinkTap,
    this.onImageTap,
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
    @Deprecated('Use maxImageHeight instead.') double? imageMaxHeight,
    this.defaultTableCellSpacing = 0,
    bool fitToWidth = false,
    this.fitToWidthMinScale = 0.5,
    this.fallbackHorizontalPadding = 0,
    this.maxHtmlCharacters = 2 * 1024 * 1024,
    this.maxDomNodes = 50000,
    this.maxCssCharacters = 512 * 1024,
    this.maxCssRules = 10000,
    this.enableTextSelection = true,
    this.zoom,
    // --- view-core lane ---
    double? maxImageHeight,
    HtmlOverflowStrategy overflow = HtmlOverflowStrategy.clip,
    this.selection,
    this.documentDirection,
    this.onError,
    this.errorBuilder,
    this.contentLimitBuilder,
    this.contentLimitMessage = 'Email content is too large to render.',
    this.maxCssMatchVisits = 2000000,
    // --- end view-core lane ---
  }) : maxImageHeight = maxImageHeight ?? imageMaxHeight,
       overflow = fitToWidth ? HtmlOverflowStrategy.fitToWidth : overflow,
       assert(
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
       // --- view-core lane ---
       assert(
         maxImageHeight == null ||
             (maxImageHeight > 0 && maxImageHeight < double.infinity),
       ),
       assert(
         maxImageHeight == null || imageMaxHeight == null,
         'Pass maxImageHeight only; imageMaxHeight is its deprecated alias',
       ),
       assert(
         !fitToWidth || overflow != HtmlOverflowStrategy.horizontalScroll,
         'fitToWidth selects HtmlOverflowStrategy.fitToWidth',
       ),
       assert(maxCssMatchVisits > 0);
  // --- end view-core lane ---

  /// Resolves `<img src>` to an image (or blocks it). Defaults to the
  /// privacy-first resolver that suppresses remote images.
  final HtmlImageResolver imageResolver;

  /// In native scroll views, pause images outside the viewport and isolate
  /// visible animation frames from the rest of the document's paint work.
  ///
  /// On by default, so an animated GIF neither repaints the whole message on
  /// every frame nor keeps running while it is scrolled away.
  final bool pauseOffscreenImageAnimations;

  /// Strips unsafe/unsupported markup before rendering.
  final HtmlSanitizer sanitizer;

  /// Custom handlers; take precedence over built-ins for the same tag.
  final List<HtmlElementHandler> handlers;

  /// Called when the user taps a link. Read at tap time.
  final HtmlLinkTapCallback? onLinkTap;

  /// Called when the user taps an image that is not inside a link. Read at
  /// tap time.
  final HtmlImageTapCallback? onImageTap;

  /// Builds blocked remote image placeholders. Invoked inside the
  /// placeholder's own build, so its inherited dependencies stay local.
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

  /// Preferred appearance in auto mode. Null follows the host: the Material
  /// or Cupertino theme when one is present, otherwise the platform
  /// brightness. Original and dark modes explicitly select light and dark
  /// respectively.
  final Brightness? brightness;

  /// Canvas and target for adapted light neutral backgrounds in dark mode.
  /// Use an opaque dark surface from the host theme. Author dark-theme colors,
  /// bitmap backdrops and Original mode retain their own backgrounds.
  final Color darkBackgroundColor;

  /// Auto-detects bare email addresses and URLs in text and turns them into
  /// tappable links (like Gmail). Matches on the host via [onLinkTap].
  final bool autoLinkify;

  /// Color for auto-detected links (see [autoLinkify]). When null (the
  /// default), auto-links keep the surrounding text's appearance and are merely
  /// tappable — matching how the bare address looked in the source. Set a color
  /// to render them Gmail-style (colored + underlined).
  final Color? autoLinkColor;

  /// Hard cap on rendered image width in logical px (in addition to the
  /// available container width). Null = only bounded by the container.
  final double? maxImageWidth;

  /// Deprecated alias of [maxImageHeight].
  @Deprecated('Use maxImageHeight instead.')
  double? get imageMaxHeight => maxImageHeight;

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

  /// Hard limit applied before parsing untrusted HTML on the UI isolate.
  final int maxHtmlCharacters;

  /// Maximum number of DOM nodes a message may contain.
  final int maxDomNodes;

  /// Maximum total length of the message's `<style>` blocks.
  final int maxCssCharacters;

  /// Maximum number of CSS rules in the message's `<style>` blocks.
  final int maxCssRules;

  /// Enables native text selection/copy across the rendered message.
  /// Ignored when [selection] is set.
  final bool enableTextSelection;

  /// Enables pinch-to-zoom (and double-tap zoom) of the message body. Null,
  /// the default, leaves the view unzoomable. Read or reset the zoom with
  /// [HtmlEmailView.zoomController].
  final HtmlZoomConfig? zoom;

  // --- view-core lane ---

  /// Optional cap on rendered image height in logical px.
  final double? maxImageHeight;

  /// What happens to content wider than the view. Defaults to
  /// [HtmlOverflowStrategy.clip]; `fitToWidth: true` selects
  /// [HtmlOverflowStrategy.fitToWidth].
  final HtmlOverflowStrategy overflow;

  /// Text selection settings. Null follows [enableTextSelection] with the
  /// platform's default toolbar.
  final HtmlSelectionConfig? selection;

  /// Base direction of the message when its HTML does not set `dir`.
  ///
  /// Null renders left-to-right, as browsers and WebViews do, regardless of
  /// the host's [Directionality]. Pass `Directionality.of(context)` to follow
  /// the app instead.
  final TextDirection? documentDirection;

  /// Receives exceptions caught while rendering (see [HtmlRenderErrorCallback]).
  final HtmlRenderErrorCallback? onError;

  /// Builds the replacement for a message that failed to render. Null shows
  /// the message's plain text.
  final HtmlErrorWidgetBuilder? errorBuilder;

  /// Builds the replacement for a message rejected by a parsing limit. Null
  /// shows [contentLimitMessage].
  final HtmlContentLimitBuilder? contentLimitBuilder;

  /// The default notice for a message rejected by a parsing limit. Localize
  /// it, or supply [contentLimitBuilder] for a custom widget.
  final String contentLimitMessage;

  /// Work budget for matching `<style>` selectors in one render pass. When a
  /// pathological stylesheet exhausts it, the message is rendered with its
  /// inline styles only (and [onError] is told) instead of being refused. The
  /// dark-mode colour analysis has a budget of its own.
  final int maxCssMatchVisits;

  /// The text selection settings in effect: [selection], or one derived from
  /// [enableTextSelection].
  HtmlSelectionConfig get effectiveSelection =>
      selection ?? HtmlSelectionConfig(enabled: enableTextSelection);

  /// The document base direction in effect ([documentDirection] or LTR).
  TextDirection get effectiveDocumentDirection =>
      documentDirection ?? TextDirection.ltr;

  // --- end view-core lane ---

  /// Returns a copy with the given fields replaced.
  ///
  /// A nullable field keeps its value when its argument is omitted or null;
  /// set the matching `clear…` flag to reset it to null.
  HtmlRenderConfig copyWith({
    HtmlImageResolver? imageResolver,
    bool? pauseOffscreenImageAnimations,
    HtmlSanitizer? sanitizer,
    List<HtmlElementHandler>? handlers,
    HtmlLinkTapCallback? onLinkTap,
    bool clearOnLinkTap = false,
    HtmlImageTapCallback? onImageTap,
    bool clearOnImageTap = false,
    HtmlBlockedImageBuilder? blockedImageBuilder,
    bool clearBlockedImageBuilder = false,
    double? baseFontSize,
    Color? defaultColor,
    bool clearDefaultColor = false,
    String? defaultFontFamily,
    bool clearDefaultFontFamily = false,
    String? fallbackFontFamily,
    Color? linkColor,
    bool clearLinkColor = false,
    HtmlEmailColorMode? colorMode,
    Brightness? brightness,
    bool clearBrightness = false,
    Color? darkBackgroundColor,
    bool? autoLinkify,
    Color? autoLinkColor,
    bool clearAutoLinkColor = false,
    double? maxImageWidth,
    bool clearMaxImageWidth = false,
    @Deprecated('Use maxImageHeight instead.') double? imageMaxHeight,
    double? defaultTableCellSpacing,
    bool? fitToWidth,
    double? fitToWidthMinScale,
    double? fallbackHorizontalPadding,
    int? maxHtmlCharacters,
    int? maxDomNodes,
    int? maxCssCharacters,
    int? maxCssRules,
    bool? enableTextSelection,
    HtmlZoomConfig? zoom,
    bool clearZoom = false,
    // --- view-core lane ---
    double? maxImageHeight,
    bool clearMaxImageHeight = false,
    HtmlOverflowStrategy? overflow,
    HtmlSelectionConfig? selection,
    bool clearSelection = false,
    TextDirection? documentDirection,
    bool clearDocumentDirection = false,
    HtmlRenderErrorCallback? onError,
    bool clearOnError = false,
    HtmlErrorWidgetBuilder? errorBuilder,
    bool clearErrorBuilder = false,
    HtmlContentLimitBuilder? contentLimitBuilder,
    bool clearContentLimitBuilder = false,
    String? contentLimitMessage,
    int? maxCssMatchVisits,
    // --- end view-core lane ---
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
      pauseOffscreenImageAnimations:
          pauseOffscreenImageAnimations ?? this.pauseOffscreenImageAnimations,
      sanitizer: sanitizer ?? this.sanitizer,
      handlers: handlers ?? this.handlers,
      onLinkTap: pick(onLinkTap, this.onLinkTap, clearOnLinkTap),
      onImageTap: pick(onImageTap, this.onImageTap, clearOnImageTap),
      blockedImageBuilder: pick(
        blockedImageBuilder,
        this.blockedImageBuilder,
        clearBlockedImageBuilder,
      ),
      baseFontSize: baseFontSize ?? this.baseFontSize,
      defaultColor: pick(defaultColor, this.defaultColor, clearDefaultColor),
      defaultFontFamily: pick(
        defaultFontFamily,
        this.defaultFontFamily,
        clearDefaultFontFamily,
      ),
      fallbackFontFamily: fallbackFontFamily ?? this.fallbackFontFamily,
      linkColor: pick(linkColor, this.linkColor, clearLinkColor),
      colorMode: colorMode ?? this.colorMode,
      brightness: pick(brightness, this.brightness, clearBrightness),
      darkBackgroundColor: darkBackgroundColor ?? this.darkBackgroundColor,
      autoLinkify: autoLinkify ?? this.autoLinkify,
      autoLinkColor: pick(
        autoLinkColor,
        this.autoLinkColor,
        clearAutoLinkColor,
      ),
      maxImageWidth: pick(
        maxImageWidth,
        this.maxImageWidth,
        clearMaxImageWidth,
      ),
      defaultTableCellSpacing:
          defaultTableCellSpacing ?? this.defaultTableCellSpacing,
      fitToWidthMinScale: fitToWidthMinScale ?? this.fitToWidthMinScale,
      fallbackHorizontalPadding:
          fallbackHorizontalPadding ?? this.fallbackHorizontalPadding,
      maxHtmlCharacters: maxHtmlCharacters ?? this.maxHtmlCharacters,
      maxDomNodes: maxDomNodes ?? this.maxDomNodes,
      maxCssCharacters: maxCssCharacters ?? this.maxCssCharacters,
      maxCssRules: maxCssRules ?? this.maxCssRules,
      enableTextSelection: enableTextSelection ?? this.enableTextSelection,
      zoom: pick(zoom, this.zoom, clearZoom),
      maxImageHeight: pick(
        maxImageHeight ?? imageMaxHeight,
        this.maxImageHeight,
        clearMaxImageHeight,
      ),
      overflow: resolvedOverflow,
      selection: pick(selection, this.selection, clearSelection),
      documentDirection: pick(
        documentDirection,
        this.documentDirection,
        clearDocumentDirection,
      ),
      onError: pick(onError, this.onError, clearOnError),
      errorBuilder: pick(errorBuilder, this.errorBuilder, clearErrorBuilder),
      contentLimitBuilder: pick(
        contentLimitBuilder,
        this.contentLimitBuilder,
        clearContentLimitBuilder,
      ),
      contentLimitMessage: contentLimitMessage ?? this.contentLimitMessage,
      maxCssMatchVisits: maxCssMatchVisits ?? this.maxCssMatchVisits,
    );
  }

  /// Value equality over every field that affects rendering. Callbacks and
  /// builders are compared by presence only (see the class documentation).
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HtmlRenderConfig &&
        other.imageResolver == imageResolver &&
        other.pauseOffscreenImageAnimations == pauseOffscreenImageAnimations &&
        other.sanitizer == sanitizer &&
        listEquals(other.handlers, handlers) &&
        (other.onLinkTap == null) == (onLinkTap == null) &&
        (other.onImageTap == null) == (onImageTap == null) &&
        (other.blockedImageBuilder == null) == (blockedImageBuilder == null) &&
        other.baseFontSize == baseFontSize &&
        other.defaultColor == defaultColor &&
        other.defaultFontFamily == defaultFontFamily &&
        other.fallbackFontFamily == fallbackFontFamily &&
        other.linkColor == linkColor &&
        other.colorMode == colorMode &&
        other.brightness == brightness &&
        other.darkBackgroundColor == darkBackgroundColor &&
        other.autoLinkify == autoLinkify &&
        other.autoLinkColor == autoLinkColor &&
        other.maxImageWidth == maxImageWidth &&
        other.defaultTableCellSpacing == defaultTableCellSpacing &&
        other.fitToWidthMinScale == fitToWidthMinScale &&
        other.fallbackHorizontalPadding == fallbackHorizontalPadding &&
        other.maxHtmlCharacters == maxHtmlCharacters &&
        other.maxDomNodes == maxDomNodes &&
        other.maxCssCharacters == maxCssCharacters &&
        other.maxCssRules == maxCssRules &&
        other.enableTextSelection == enableTextSelection &&
        other.zoom == zoom &&
        // --- view-core lane ---
        other.maxImageHeight == maxImageHeight &&
        other.overflow == overflow &&
        other.selection == selection &&
        other.documentDirection == documentDirection &&
        (other.onError == null) == (onError == null) &&
        (other.errorBuilder == null) == (errorBuilder == null) &&
        (other.contentLimitBuilder == null) == (contentLimitBuilder == null) &&
        other.contentLimitMessage == contentLimitMessage &&
        other.maxCssMatchVisits == maxCssMatchVisits;
    // --- end view-core lane ---
  }

  @override
  int get hashCode => Object.hashAll([
    imageResolver,
    pauseOffscreenImageAnimations,
    sanitizer,
    Object.hashAll(handlers),
    onLinkTap == null,
    onImageTap == null,
    blockedImageBuilder == null,
    baseFontSize,
    defaultColor,
    defaultFontFamily,
    fallbackFontFamily,
    linkColor,
    colorMode,
    brightness,
    darkBackgroundColor,
    autoLinkify,
    autoLinkColor,
    maxImageWidth,
    defaultTableCellSpacing,
    fitToWidthMinScale,
    fallbackHorizontalPadding,
    maxHtmlCharacters,
    maxDomNodes,
    maxCssCharacters,
    maxCssRules,
    enableTextSelection,
    zoom,
    // --- view-core lane ---
    maxImageHeight,
    overflow,
    selection,
    documentDirection,
    onError == null,
    errorBuilder == null,
    contentLimitBuilder == null,
    contentLimitMessage,
    maxCssMatchVisits,
    // --- end view-core lane ---
  ]);
}

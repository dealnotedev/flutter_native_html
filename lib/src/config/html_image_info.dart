import 'dart:ui' show Color, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageChunkEvent, ImageProvider;
import 'package:flutter/widgets.dart' show BuildContext, Widget;

import '../rendering/html_link_info.dart';
import 'html_image_request.dart';

/// How a remote image blocked for privacy is shown by the default
/// placeholder (see `HtmlRenderConfig.blockedImagePlaceholder`).
///
/// Whatever the mode, Gmail emoji images are shown as their emoji text, and
/// these images never paint a placeholder:
/// - tracking pixels: no declared side larger than 2 px (a spacer that is
///   larger along its other side keeps its transparent box in
///   [declaredBox] mode, as the loaded image would);
/// - `opacity: 0` or `visibility: hidden` images (they keep a declared box in
///   [declaredBox] mode and take no space otherwise);
/// - decorative images (`alt=""`) without a declared size.
enum HtmlBlockedImagePlaceholder {
  /// Reserves exactly the box the loaded image would occupy (its declared
  /// width and height, scaled down to the available width) and paints a muted
  /// tile with an image icon and the alt text inside it, wrapped and
  /// ellipsized to fit. Images without a declared size get a small icon/alt
  /// chip whose minimum intrinsic width is 0. Keeps the layout the same as
  /// when images are loaded.
  declaredBox,

  /// Ignores the declared size and shows a small inline chip (an icon plus a
  /// single ellipsized line of alt text). Saves space at the cost of layout
  /// fidelity.
  compact,

  /// Blocked images take no space and paint nothing.
  hidden,
}

/// Describes one `<img>` element for callbacks and builders.
///
/// Sizes are the element's used CSS content-box size in logical pixels, as
/// resolved from CSS and the `width`/`height` attributes (with `box-sizing`
/// applied). They are null when the size is unknown, `auto`, or a percentage.
@immutable
class HtmlImageInfo {
  /// Creates a description of an `<img>` element.
  const HtmlImageInfo({
    required this.src,
    this.alt,
    this.attributes = const {},
    this.width,
    this.height,
    this.linkHref,
    this.globalRect,
    this.backdropColor,
    this.textColor,
    this.provider,
    this.naturalSize,
    this.isBlocked = false,
    this.blockReason,
    this.link,
    this.documentBaseUri,
  });

  /// The image source, normalized like a link target (see
  /// `HtmlNormalizedUrl`): protocol-relative sources (`//host/path`) are
  /// reported with an `https:` scheme, and line breaks inside the URL,
  /// backslashes and Unicode host names are repaired. `data:` URLs are
  /// reported as authored (trimmed).
  final String src;

  /// The `alt` attribute, or null when it is missing. An empty string means
  /// the author marked the image as decorative.
  final String? alt;

  /// All attributes of the element, as authored.
  final Map<String, String> attributes;

  /// The declared content-box width in logical pixels, if known.
  final double? width;

  /// The declared content-box height in logical pixels, if known.
  final double? height;

  /// The `href` of the enclosing `<a>`, when the image is a link, normalized
  /// the same way as the link's `HtmlLinkInfo.url`.
  final String? linkHref;

  /// The image's on-screen bounds in global coordinates. Only set for tap
  /// callbacks; null for builders, which run before layout.
  final Rect? globalRect;

  /// The opaque colour the image is painted over, as the message shows it:
  /// the surface it sits on or the canvas, after any dark adaptation. A
  /// placeholder builder can match the message's scheme with it (in auto
  /// mode a complex message stays light inside a dark app, so the app's
  /// theme is the wrong signal). Null when unknown.
  final Color? backdropColor;

  /// The text colour at the image, after any dark adaptation. Null when
  /// unknown.
  final Color? textColor;

  /// The image's provider as resolved, without the decode width the layout
  /// chose (an `HtmlBoundedImage` without a target width), so a full-screen
  /// viewer can show it at full resolution. Null when the image is blocked
  /// or unavailable.
  final ImageProvider? provider;

  /// The decoded image's intrinsic size in logical px (its pixels divided by
  /// its `srcset` density). Set only in callbacks, once the image decoded.
  final Size? naturalSize;

  /// Whether the remote image policy refused the image (see [blockReason]).
  final bool isBlocked;

  /// Why the image was refused, when [isBlocked].
  final HtmlImageBlockReason? blockReason;

  /// The enclosing link (`<a href>`), with its text and attributes, when the
  /// image is a link: a context menu can offer "open image" and "copy link"
  /// together, as browsers do. [linkHref] is its normalized URL.
  final HtmlLinkInfo? link;

  /// The message's document base ([src] resolves against it when it is
  /// relative): its `<base href>` resolved against the host's base. Null
  /// when the message has none. `resolveHtmlImageBytes` uses it.
  final Uri? documentBaseUri;

  /// Whether [backdropColor] is dark (null when it is unknown).
  bool? get onDarkBackdrop {
    final color = backdropColor;
    return color == null ? null : color.computeLuminance() < 0.18;
  }

  /// Returns a copy with [globalRect] replaced.
  HtmlImageInfo withGlobalRect(Rect? globalRect) => HtmlImageInfo(
    src: src,
    alt: alt,
    attributes: attributes,
    width: width,
    height: height,
    linkHref: linkHref,
    globalRect: globalRect,
    backdropColor: backdropColor,
    textColor: textColor,
    provider: provider,
    naturalSize: naturalSize,
    isBlocked: isBlocked,
    blockReason: blockReason,
    link: link,
    documentBaseUri: documentBaseUri,
  );

  /// Returns a copy with [naturalSize] replaced.
  HtmlImageInfo withNaturalSize(Size? naturalSize) => HtmlImageInfo(
    src: src,
    alt: alt,
    attributes: attributes,
    width: width,
    height: height,
    linkHref: linkHref,
    globalRect: globalRect,
    backdropColor: backdropColor,
    textColor: textColor,
    provider: provider,
    naturalSize: naturalSize,
    isBlocked: isBlocked,
    blockReason: blockReason,
    link: link,
    documentBaseUri: documentBaseUri,
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlImageInfo &&
      other.src == src &&
      other.alt == alt &&
      mapEquals(other.attributes, attributes) &&
      other.width == width &&
      other.height == height &&
      other.linkHref == linkHref &&
      other.globalRect == globalRect &&
      other.backdropColor == backdropColor &&
      other.textColor == textColor &&
      other.provider == provider &&
      other.naturalSize == naturalSize &&
      other.isBlocked == isBlocked &&
      other.blockReason == blockReason &&
      other.link == link &&
      other.documentBaseUri == documentBaseUri;

  @override
  int get hashCode => Object.hash(
    src,
    alt,
    Object.hashAllUnordered(
      attributes.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    width,
    height,
    linkHref,
    globalRect,
    backdropColor,
    textColor,
    provider,
    naturalSize,
    isBlocked,
    blockReason,
    link,
    documentBaseUri,
  );

  @override
  String toString() {
    final source =
        src.length > 5 && src.substring(0, 5).toLowerCase() == 'data:'
        ? 'data: (${src.length} chars)'
        : src;
    return 'HtmlImageInfo(src: $source, alt: $alt, width: $width, '
        'height: $height, linkHref: $linkHref, globalRect: $globalRect'
        '${naturalSize == null ? '' : ', natural: $naturalSize'}'
        '${isBlocked ? ', blocked: ${blockReason?.name}' : ''})';
  }
}

/// Builds the placeholder shown in place of a remote image that was blocked
/// for privacy, given a description of the image (its declared size included).
///
/// The widget is laid out at its own size (give it [HtmlImageInfo.width] and
/// [HtmlImageInfo.height] to match the image's box) and scaled down when the
/// image's slot is narrower than it. Tracking pixels and spacers (at most 2 px
/// on a side) and hidden or decorative images without a declared size never
/// reach the builder.
typedef HtmlBlockedImageInfoBuilder =
    Widget Function(BuildContext context, HtmlImageInfo info);

/// Called with an `<img>` the user interacted with (a tap, a long press, a
/// secondary click). The info's [HtmlImageInfo.globalRect] holds the image's
/// bounds.
typedef HtmlImageInfoCallback = void Function(HtmlImageInfo info);

/// Called when the user taps an `<img>` that is not inside a link. The info's
/// [HtmlImageInfo.globalRect] holds the tapped image's bounds. The same
/// signature as [HtmlImageInfoCallback].
typedef HtmlImageInfoTapCallback = HtmlImageInfoCallback;

/// Called once per failure when an image fails to load or decode, with the
/// error (an `HtmlImageLoadException` for the package's remote images).
typedef HtmlImageErrorCallback =
    void Function(HtmlImageInfo info, Object error);

/// Builds what fills the box of an image that is still loading. [progress]
/// carries the bytes received so far for remote images, and is null when
/// they are unknown.
typedef HtmlImageLoadingBuilder =
    Widget Function(
      BuildContext context,
      HtmlImageInfo info,
      ImageChunkEvent? progress,
    );

/// Builds what is shown in place of an image that failed to load or decode.
///
/// The widget is laid out inside the image's declared box (when it has one).
typedef HtmlImageErrorBuilder =
    Widget Function(BuildContext context, HtmlImageInfo info, Object error);

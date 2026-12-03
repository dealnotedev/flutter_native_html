import 'dart:ui' show Color, Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext, Widget;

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
      other.textColor == textColor;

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
  );

  @override
  String toString() =>
      'HtmlImageInfo(src: $src, alt: $alt, width: $width, height: $height, '
      'linkHref: $linkHref, globalRect: $globalRect)';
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

/// Called when the user taps an `<img>` that is not inside a link. The info's
/// [HtmlImageInfo.globalRect] holds the tapped image's bounds.
typedef HtmlImageInfoTapCallback = void Function(HtmlImageInfo info);

/// Builds what is shown in place of an image that failed to load or decode.
///
/// The widget is laid out inside the image's declared box (when it has one).
typedef HtmlImageErrorBuilder =
    Widget Function(BuildContext context, HtmlImageInfo info, Object error);

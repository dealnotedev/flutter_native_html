import 'package:flutter/widgets.dart';

import 'html_image_info.dart';

/// Builds the widget showing an SVG image (see `HtmlRenderConfig.svgBuilder`),
/// or returns null to show the image's fallback (its alt text or the broken
/// image tile), as without a builder.
///
/// The package draws no SVG itself and adds no dependency: a host renders
/// [HtmlSvgImage.markup] with its own library, for example
/// `SvgPicture.string(svg.markup)` from `flutter_svg`.
typedef HtmlSvgBuilder =
    Widget? Function(BuildContext context, HtmlSvgImage svg);

/// An SVG image of the message, for [HtmlSvgBuilder].
///
/// The [markup] is sanitized before it reaches the host: no script, no
/// `foreignObject`, no animation, no event handler attributes, and no
/// reference that could load anything (external `href`s and `url()`s are
/// removed; `data:` bitmaps inside `<image>` are kept). Rendering it never
/// makes a network request.
///
/// Inline `<svg>` elements are converted to such images by the sanitizer
/// (with `allowDataUriImages`); `data:image/svg+xml` sources, and `cid:` and
/// remote images whose bytes turn out to be SVG, are recognised too.
@immutable
class HtmlSvgImage {
  /// Describes an SVG image.
  const HtmlSvgImage({
    required this.markup,
    required this.info,
    this.intrinsicSize,
    this.aspectRatio,
  });

  /// The sanitized SVG document.
  final String markup;

  /// The `<img>` the SVG is shown for.
  final HtmlImageInfo info;

  /// The size the image is laid out at, in logical px, when known: the
  /// declared size, else the root `<svg>`'s absolute `width` and `height`.
  final Size? intrinsicSize;

  /// The width / height ratio of the root `<svg>`'s `viewBox` (or of its
  /// size), when known.
  final double? aspectRatio;

  @override
  bool operator ==(Object other) =>
      other is HtmlSvgImage &&
      other.markup == markup &&
      other.info == info &&
      other.intrinsicSize == intrinsicSize &&
      other.aspectRatio == aspectRatio;

  @override
  int get hashCode => Object.hash(markup, info, intrinsicSize, aspectRatio);

  @override
  String toString() =>
      'HtmlSvgImage(${markup.length} chars, $intrinsicSize, $aspectRatio)';
}

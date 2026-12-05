import 'package:flutter/foundation.dart';

/// When the images of a message are decoded and released (see
/// `HtmlRenderConfig.imageLoading`).
///
/// Downloads are never deferred: every allowed remote image is fetched when
/// the message opens, wherever it is, as in a WebView. Loading images only
/// as the reader scrolls would tell the sender how far the message was read.
///
/// The encoded bytes stay in memory while the message is shown, so the box
/// of an image is known (from its header) before its pixels are decoded and
/// the layout never waits for a decode. With [deferDecoding], the pixels are
/// decoded only once the image comes within [decodeDistance] logical pixels
/// of the nearest scroll view's viewport (Chrome's lazy-loading distance is
/// 1250 to 2500 px), and a decoded image farther than [releaseDistance]
/// gives its bitmap back to the image cache, keeping its box. When it comes
/// back, it is decoded again from the bytes in memory, never downloaded
/// again while the view is shown. [maxDecodedBytes] bounds the decoded
/// bitmaps of one view, releasing the images farthest from the viewport
/// first and never visible ones; on memory pressure every image outside the
/// viewport is released.
///
/// This applies to the package's own images (`data:`, `cid:` and remote
/// images behind `HtmlBoundedImage`), including CSS background layers
/// and the legacy `background` attribute, on native platforms. Images of a custom
/// resolver's providers, and every image on the web, decode eagerly. A view
/// without a scroll view around it counts every image as visible.
@immutable
class HtmlImageLoading {
  /// Describes when images decode and release.
  const HtmlImageLoading({
    this.deferDecoding = true,
    this.decodeDistance = 1500,
    this.releaseDistance = 5000,
    this.maxDecodedBytes,
  }) : assert(decodeDistance >= 0),
       assert(releaseDistance > decodeDistance),
       assert(maxDecodedBytes == null || maxDecodedBytes > 0);

  /// Decodes every image as soon as its bytes are available and never
  /// releases one while the message is shown.
  static const eager = HtmlImageLoading(
    deferDecoding: false,
    releaseDistance: double.infinity,
  );

  /// Whether an image is decoded only near the viewport.
  final bool deferDecoding;

  /// How close (logical px) to the viewport an image must come to decode.
  final double decodeDistance;

  /// How far (logical px) from the viewport a decoded image must go to be
  /// released. Larger than [decodeDistance], so an image does not flip
  /// between the two while the reader scrolls back and forth.
  final double releaseDistance;

  /// The most decoded bitmap memory (width x height x 4 bytes per image) one
  /// view keeps, or null for no budget.
  final int? maxDecodedBytes;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageLoading &&
      other.deferDecoding == deferDecoding &&
      other.decodeDistance == decodeDistance &&
      other.releaseDistance == releaseDistance &&
      other.maxDecodedBytes == maxDecodedBytes;

  @override
  int get hashCode => Object.hash(
    deferDecoding,
    decodeDistance,
    releaseDistance,
    maxDecodedBytes,
  );

  @override
  String toString() =>
      'HtmlImageLoading(${deferDecoding ? 'deferred' : 'eager'}, '
      'decode: $decodeDistance, release: $releaseDistance'
      '${maxDecodedBytes == null ? '' : ', max: $maxDecodedBytes B'})';
}

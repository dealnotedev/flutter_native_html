import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Size;

import '../analysis/html_tracker_heuristics.dart';

/// What an image request paints.
enum HtmlImageKind {
  /// An `<img>` element: its `src`, or the candidate chosen from its
  /// `srcset` or a `<picture>` source, and the converted inline `<svg>` and
  /// `<video poster>` images.
  image,

  /// A CSS background layer (`background-image`, the `background`
  /// shorthand) or the legacy HTML `background` attribute.
  background,

  /// A `list-style-image` marker.
  listMarker,
}

/// Why a remote image was not loaded.
///
/// Reported by [HtmlImageRequest] resolution in
/// `HtmlImageResolution.blockReason`, in `HtmlImageInfo.blockReason` and in
/// `HtmlImageLoadException.blockReason`.
enum HtmlImageBlockReason {
  /// Remote images are off (`HtmlRemoteImageMode.block`), the privacy
  /// default: the reader has not asked to load them.
  remoteContent,

  /// The policy allows only listed hosts and senders, and neither matched.
  notAllowListed,

  /// The image's host is in `HtmlRemoteImagePolicy.blockedHosts`.
  blockedHost,

  /// The image looks like a tracking pixel
  /// ([HtmlImageRequest.looksLikeTracker]) and the policy skips trackers.
  tracker,

  /// The host is a loopback, private, link-local or otherwise non-public
  /// address (or resolves to one), which a message must not reach.
  privateNetwork,

  /// The URL names a port on the Fetch standard's list of bad ports (for
  /// example SMTP's 25), which browsers refuse too.
  unsafePort,

  /// The image would be fetched over plain `http` where the policy demands
  /// `https`, or a redirect left `https` for `http`.
  insecure,

  /// The host's URL rewriter (`HtmlImageUrlRewriter`) refused the image.
  refused,
}

/// One image the message asks to load, as the renderer sees it.
///
/// The renderer builds a request for every `<img>` (after the `srcset` and
/// `<picture>` choice), every CSS background layer and every
/// `list-style-image`, and asks `HtmlImageResolver.resolveRequest` for it.
/// Requests compare by value (the attributes by content), so a resolver can
/// cache its answers per request.
@immutable
class HtmlImageRequest {
  /// Describes an image to load.
  ///
  /// [src] is the source as loaded: the renderer passes it through
  /// `htmlImageSourceForLoading` first (a protocol-relative `//host/path`
  /// becomes `https:`, stray whitespace and backslashes are repaired, and a
  /// `data:` URL is only trimmed).
  const HtmlImageRequest({
    required this.src,
    this.kind = HtmlImageKind.image,
    this.tag,
    this.attributes = const {},
    this.declaredWidth,
    this.declaredHeight,
    this.isHidden = false,
    this.documentBaseUri,
    this.relativeSize = false,
  });

  /// The source as loaded (see the constructor).
  final String src;

  /// What the image paints.
  final HtmlImageKind kind;

  /// The lower-case tag name of the element that asks for the image (`img`
  /// for images, the painting element for backgrounds, `li` or the list for
  /// markers), or null when unknown.
  final String? tag;

  /// The element's attributes, as authored.
  final Map<String, String> attributes;

  /// The declared content-box width in CSS px, from CSS or the `width`
  /// attribute. Null when it is unknown, `auto` or a percentage.
  final double? declaredWidth;

  /// The declared content-box height in CSS px, from CSS or the `height`
  /// attribute. Null when it is unknown, `auto` or a percentage.
  final double? declaredHeight;

  /// Whether the element is invisible: `visibility: hidden`, or an `opacity`
  /// of 0 or less. A `display: none` subtree is never built, so its images
  /// are never requested.
  final bool isHidden;

  /// The message's document base URL: its `<base href>` resolved against
  /// the host's base, absolute `http` or `https` only. Relative sources
  /// resolve against it before the resolver's own base. Null when the
  /// message has none.
  final Uri? documentBaseUri;

  /// Whether a side is declared relative to the container (a percentage,
  /// such as `width="100%"` or `width:50%`), so the image takes its
  /// container's size: a full-width `width="100%" height="1"` divider is
  /// no tracking pixel (see [looksLikeTracker]).
  final bool relativeSize;

  /// The declared size, when both sides are known.
  Size? get declaredSize {
    final width = declaredWidth;
    final height = declaredHeight;
    return width == null || height == null ? null : Size(width, height);
  }

  /// [src] parsed as a URI, or null when it does not parse.
  Uri? get uri => Uri.tryParse(src);

  /// The lower-case scheme of [src], or null for a relative source.
  String? get scheme {
    final colon = src.indexOf(':');
    if (colon <= 0) return null;
    final slash = src.indexOf(RegExp('[/?#]'));
    if (slash >= 0 && slash < colon) return null;
    final scheme = src.substring(0, colon).toLowerCase();
    return RegExp(r'^[a-z][a-z0-9+.-]*$').hasMatch(scheme) ? scheme : null;
  }

  /// Whether the source is fetched from the network (`http` or `https`).
  bool get isRemote {
    final scheme = this.scheme;
    return scheme == 'http' || scheme == 'https';
  }

  /// Whether this looks like a tracking pixel.
  ///
  /// Only images ([HtmlImageKind.image]) can be trackers; backgrounds and
  /// list markers never are. An image is one when it is hidden ([isHidden])
  /// or when its declared size is a tracking pixel's
  /// ([HtmlTrackerHeuristics.isTrackerSize]: at least one side is declared
  /// and every declared side is at most
  /// [HtmlTrackerHeuristics.maxTrackerSide] CSS px). So `1x1`, `0x0`, a lone
  /// `width=1` and a lone `height=1` are trackers, while a `1x20` spacer, a
  /// `600x1` rule and a full-width `width="100%" height="1"` rule
  /// ([relativeSize]) are not.
  ///
  /// These are the size and hidden signals of [HtmlTrackerHeuristics.classify],
  /// which the message analysis uses. Its URL and tracker-host signals are
  /// not applied here, so the policy never skips an image only for its URL.
  bool get looksLikeTracker =>
      kind == HtmlImageKind.image &&
      (isHidden ||
          HtmlTrackerHeuristics.isTrackerSize(
            declaredWidth: declaredWidth,
            declaredHeight: declaredHeight,
            relativeSize: relativeSize,
          ));

  /// A copy with the given fields replaced.
  HtmlImageRequest copyWith({
    String? src,
    HtmlImageKind? kind,
    String? tag,
    Map<String, String>? attributes,
    double? declaredWidth,
    double? declaredHeight,
    bool? isHidden,
    Uri? documentBaseUri,
    bool? relativeSize,
  }) => HtmlImageRequest(
    src: src ?? this.src,
    kind: kind ?? this.kind,
    tag: tag ?? this.tag,
    attributes: attributes ?? this.attributes,
    declaredWidth: declaredWidth ?? this.declaredWidth,
    declaredHeight: declaredHeight ?? this.declaredHeight,
    isHidden: isHidden ?? this.isHidden,
    documentBaseUri: documentBaseUri ?? this.documentBaseUri,
    relativeSize: relativeSize ?? this.relativeSize,
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlImageRequest &&
      other.src == src &&
      other.kind == kind &&
      other.tag == tag &&
      other.declaredWidth == declaredWidth &&
      other.declaredHeight == declaredHeight &&
      other.isHidden == isHidden &&
      other.documentBaseUri == documentBaseUri &&
      other.relativeSize == relativeSize &&
      (identical(other.attributes, attributes) ||
          mapEquals(other.attributes, attributes));

  @override
  int get hashCode => Object.hash(
    src,
    kind,
    tag,
    declaredWidth,
    declaredHeight,
    isHidden,
    documentBaseUri,
    relativeSize,
    Object.hashAllUnordered(
      attributes.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() {
    final source =
        src.length > 5 && src.substring(0, 5).toLowerCase() == 'data:'
        ? 'data: (${src.length} chars)'
        : src;
    return 'HtmlImageRequest($source, ${kind.name}'
        '${tag == null ? '' : ', <$tag>'}'
        '${declaredWidth == null && declaredHeight == null ? '' : ', ${declaredWidth ?? '-'}x${declaredHeight ?? '-'}'}'
        '${isHidden ? ', hidden' : ''})';
  }
}

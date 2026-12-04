import 'package:flutter/foundation.dart';

import '../parsing/url_normalizer.dart';
import 'html_tracker_heuristics.dart';

/// Where a [HtmlResourceReference] occurs.
enum HtmlResourceKind {
  /// An `<img src>`, including the `<video poster>` the sanitizer turns
  /// into an image.
  image,

  /// The legacy `background` attribute of `<body>`, `<table>`, `<td>` or
  /// `<th>`.
  backgroundAttribute,

  /// A `url()` layer of the computed `background-image`.
  cssBackground,

  /// The computed `list-style-image` of a list item.
  listStyleImage,

  /// An `@font-face` source. The renderer never loads fonts.
  font,
}

/// Where a [HtmlResourceReference] would be loaded from.
enum HtmlResourceOrigin {
  /// The network: `http:`, `https:` or protocol-relative (`//host/…`).
  remote,

  /// The message itself: a `data:` URI.
  inline,

  /// An attachment of the message: a `cid:` reference.
  attachment,

  /// A relative URL without a document base (no `<base href>` and no
  /// `HtmlRenderConfig.baseUri`), so the renderer cannot load it. With a
  /// base, the resource is reported resolved against it.
  relative,

  /// Any other scheme.
  unsupported,
}

/// Whether a [HtmlResourceReference] is seen by the reader.
enum HtmlResourceVisibility {
  /// Rendered and visible.
  visible,

  /// Rendered but not visible: `visibility: hidden`, `opacity: 0`, or
  /// inside a zero-height or zero-width box that hides its overflow.
  hidden,

  /// Not rendered: `display: none` on the element or an ancestor.
  notRendered,
}

/// One image-like reference in a message (see `HtmlEmailAnalysis.resources`):
/// what it is, where it would load from, whether the reader sees it, and
/// whether it looks like a tracking pixel.
///
/// Plain immutable data; it never holds the payload of a `data:` URI.
@immutable
class HtmlResourceReference {
  /// Creates a reference to [url].
  const HtmlResourceReference({
    required this.url,
    this.uri,
    required this.kind,
    required this.origin,
    this.visibility = HtmlResourceVisibility.visible,
    this.declaredWidth,
    this.declaredHeight,
    this.alt,
    this.linkHref,
    this.dataLength = 0,
    this.contentId,
    this.trackerSignals = const {},
  });

  /// The URL normalized with [HtmlNormalizedUrl] (`//host` becomes
  /// `https:`) and, when relative, resolved against the document base as
  /// the view requests it. For an image, the source the view chooses from
  /// its `<picture>` sources or `srcset`. For a `data:` URI only its header
  /// (`data:<type>[;base64]`) is kept, never the payload.
  final String url;

  /// [url] parsed; null for a `data:` URI and for a URL that does not
  /// parse.
  final Uri? uri;

  /// What references the resource.
  final HtmlResourceKind kind;

  /// Where it would be loaded from.
  final HtmlResourceOrigin origin;

  /// Whether the reader sees it.
  final HtmlResourceVisibility visibility;

  /// The declared width in logical px: the computed CSS width when it is a
  /// length, else a numeric `width` attribute; null for percentages, `auto`
  /// and resources other than images.
  final double? declaredWidth;

  /// The declared height, like [declaredWidth].
  final double? declaredHeight;

  /// The image's `alt` text.
  final String? alt;

  /// The `href` of the link around the image, if any, normalized and
  /// resolved against the document base like `HtmlImageInfo.linkHref`.
  final String? linkHref;

  /// The number of payload characters of a `data:` URI; 0 otherwise.
  final int dataLength;

  /// The Content-ID a `cid:` URL references, decoded and without `<>`.
  final String? contentId;

  /// Why the resource looks like a tracking pixel (see
  /// [HtmlTrackerHeuristics.classify]).
  final Set<HtmlTrackerSignal> trackerSignals;

  /// Whether the resource is loaded from the network.
  bool get isRemote => origin == HtmlResourceOrigin.remote;

  /// Whether the resource is remote and has a tracker signal.
  bool get isLikelyTracker => isRemote && trackerSignals.isNotEmpty;

  /// Whether this renderer would request the resource once remote images
  /// are allowed: it is not a font and it is rendered. (Chrome fetches a
  /// `display: none` `<img>` but not a `display: none` background; this
  /// renderer builds neither.)
  bool get rendererLoads =>
      kind != HtmlResourceKind.font &&
      visibility != HtmlResourceVisibility.notRendered;

  @override
  bool operator ==(Object other) =>
      other is HtmlResourceReference &&
      other.url == url &&
      other.uri == uri &&
      other.kind == kind &&
      other.origin == origin &&
      other.visibility == visibility &&
      other.declaredWidth == declaredWidth &&
      other.declaredHeight == declaredHeight &&
      other.alt == alt &&
      other.linkHref == linkHref &&
      other.dataLength == dataLength &&
      other.contentId == contentId &&
      setEquals(other.trackerSignals, trackerSignals);

  @override
  int get hashCode => Object.hash(
    url,
    uri,
    kind,
    origin,
    visibility,
    declaredWidth,
    declaredHeight,
    alt,
    linkHref,
    dataLength,
    contentId,
    Object.hashAllUnordered(trackerSignals),
  );

  @override
  String toString() =>
      'HtmlResourceReference(${kind.name}, ${origin.name}, $url'
      '${visibility == HtmlResourceVisibility.visible ? '' : ', ${visibility.name}'}'
      '${trackerSignals.isEmpty ? '' : ', ${trackerSignals.map((s) => s.name).join('+')}'})';
}

/// The normalized form of a resource URL as authored. Internal to the
/// package.
@internal
typedef HtmlResourceUrl = ({
  String url,
  Uri? uri,
  HtmlResourceOrigin origin,
  int dataLength,
  String? contentId,
});

/// Describes the authored resource URL [raw] without copying a `data:`
/// payload. Internal to the package.
@internal
HtmlResourceUrl describeResourceUrl(String raw) {
  var start = 0;
  while (start < raw.length && raw.codeUnitAt(start) <= 0x20) {
    start++;
  }
  if (raw.length - start >= 5 &&
      raw.substring(start, start + 5).toLowerCase() == 'data:') {
    var end = raw.length;
    while (end > start && raw.codeUnitAt(end - 1) <= 0x20) {
      end--;
    }
    final comma = raw.indexOf(',', start);
    final headerEnd = comma < 0 || comma > end ? end : comma;
    final header = raw
        .substring(start, headerEnd > start + 256 ? start + 256 : headerEnd)
        .replaceAll(_whitespace, '')
        .toLowerCase();
    return (
      url: header,
      uri: null,
      origin: HtmlResourceOrigin.inline,
      dataLength: comma < 0 || comma >= end ? 0 : end - comma - 1,
      contentId: null,
    );
  }
  final normalized = HtmlNormalizedUrl.parse(raw);
  final url = normalized.value;
  final colon = _schemeEnd(url);
  final scheme = colon < 0 ? null : url.substring(0, colon).toLowerCase();
  switch (scheme) {
    case null:
      return (
        url: url,
        uri: normalized.uri,
        origin: HtmlResourceOrigin.relative,
        dataLength: 0,
        contentId: null,
      );
    case 'http' || 'https':
      return (
        url: url,
        uri: normalized.uri,
        origin: HtmlResourceOrigin.remote,
        dataLength: 0,
        contentId: null,
      );
    case 'cid':
      var id = url.substring(colon + 1);
      try {
        id = Uri.decodeComponent(id);
      } on ArgumentError {
        // Keep the raw id.
      }
      id = id.trim();
      if (id.startsWith('<')) id = id.substring(1);
      if (id.endsWith('>')) id = id.substring(0, id.length - 1);
      return (
        url: url,
        uri: normalized.uri,
        origin: HtmlResourceOrigin.attachment,
        dataLength: 0,
        contentId: id,
      );
    default:
      return (
        url: url,
        uri: normalized.uri,
        origin: HtmlResourceOrigin.unsupported,
        dataLength: 0,
        contentId: null,
      );
  }
}

final RegExp _whitespace = RegExp(r'\s+');

/// The index of the colon that ends [url]'s scheme, or -1 without one.
int _schemeEnd(String url) {
  for (var i = 0; i < url.length; i++) {
    final c = url.codeUnitAt(i);
    if (c == 0x3a) return i == 0 ? -1 : i;
    final letter = (c >= 0x61 && c <= 0x7a) || (c >= 0x41 && c <= 0x5a);
    final other =
        (c >= 0x30 && c <= 0x39) || c == 0x2b || c == 0x2d || c == 0x2e;
    if (!letter && !(i > 0 && other)) return -1;
  }
  return -1;
}

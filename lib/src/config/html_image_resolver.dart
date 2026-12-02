import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'html_image_providers.dart';
import 'remote_image_provider.dart';

/// The result of resolving an `<img src>` to something renderable.
@immutable
class HtmlImageResolution {
  const HtmlImageResolution.image(this.provider) : blockedRemote = false;
  const HtmlImageResolution.blocked() : provider = null, blockedRemote = true;
  const HtmlImageResolution.unavailable()
    : provider = null,
      blockedRemote = false;

  /// The image to paint, or `null` when nothing should be shown.
  final ImageProvider? provider;

  /// True when a remote image was intentionally suppressed (privacy) — the UI
  /// can show a "load images" affordance for these.
  final bool blockedRemote;

  bool get hasImage => provider != null;
}

/// Decides how an `<img>` source is turned into an [ImageProvider].
///
/// Implement this to customize loading (e.g. authenticated fetches, disk
/// caching, custom `cid:` resolution). The default
/// [DefaultHtmlImageResolver] blocks remote images for privacy.
abstract class HtmlImageResolver {
  const HtmlImageResolver();

  HtmlImageResolution resolve(String src, Map<String, String> attributes);
}

extension HtmlImageResolverDocumentScope on HtmlImageResolver {
  /// A document-local resolver. Custom implementations retain their attribute-
  /// dependent behaviour; the default implementation reuses resolutions of
  /// repeated sources within the document.
  HtmlImageResolver forDocument() {
    final resolver = this;
    return resolver is DefaultHtmlImageResolver &&
            resolver.runtimeType == DefaultHtmlImageResolver
        ? _DocumentImageResolver(resolver)
        : resolver;
  }
}

/// Privacy-first resolver suited to email:
/// - `data:` URIs are decoded inline (lazily, when the image is shown).
/// - `cid:` references resolve against [inlineAttachments] (Content-ID → bytes).
/// - `http(s):` and protocol-relative (`//host/path`, loaded over https)
///   images are **blocked** unless [allowRemoteImages] is true, so tracking
///   pixels don't phone home until the user opts in.
/// - Relative sources cannot be resolved and are reported as unavailable.
///
/// Images are decoded no larger than they are laid out (layout width times
/// the device pixel ratio, see [decodeAtLayoutSize]), and never beyond
/// [maxDecodedImageDimension] per side or [maxDecodedImagePixels] in area.
///
/// Two resolvers with the same configuration are equal, so render
/// configurations holding them can be compared.
class DefaultHtmlImageResolver extends HtmlImageResolver {
  const DefaultHtmlImageResolver({
    this.allowRemoteImages = false,
    this.inlineAttachments = const {},
    this.maxInlineImageBytes = 5 * 1024 * 1024,
    this.maxRemoteImageBytes = 8 * 1024 * 1024,
    this.maxDecodedImageDimension = 8192,
    this.maxDecodedImagePixels = 16 * 1024 * 1024,
    this.decodeAtLayoutSize = true,
  }) : assert(maxInlineImageBytes > 0),
       assert(maxRemoteImageBytes > 0),
       assert(maxDecodedImageDimension > 0),
       assert(maxDecodedImagePixels > 0);

  final bool allowRemoteImages;

  /// Content-ID (without the `cid:` prefix or surrounding `<>`) → image bytes.
  final Map<String, Uint8List> inlineAttachments;

  /// Maximum decoded size of a data URI or CID attachment accepted in memory.
  final int maxInlineImageBytes;

  /// Maximum response bytes for a remote image on native platforms.
  final int maxRemoteImageBytes;

  /// Upper bound, in pixels, on the longer side of a decoded image.
  final int maxDecodedImageDimension;

  /// Upper bound on the decoded area (width x height) of an image. Bounding
  /// the area instead of each side keeps tall email slices (for example
  /// 1200x8000) at full horizontal resolution.
  final int maxDecodedImagePixels;

  /// Whether `<img>` elements decode at most at their layout width times the
  /// device pixel ratio (rounded up to a coarse step) instead of their
  /// intrinsic size. A 4000 px photo shown 400 px wide then keeps a bitmap
  /// sized for the screen. Disable to keep full-resolution bitmaps, for
  /// example when the host shows the same provider in a zoomable viewer.
  final bool decodeAtLayoutSize;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    final value = htmlImageSourceForLoading(src);
    if (value.isEmpty) return const HtmlImageResolution.unavailable();

    final scheme = _schemeOf(value);
    switch (scheme) {
      case 'data':
        return htmlDataUriFits(value, maxInlineImageBytes)
            ? HtmlImageResolution.image(
                _bounded(
                  HtmlDataUriImage(value, maxBytes: maxInlineImageBytes),
                ),
              )
            : const HtmlImageResolution.unavailable();
      case 'cid':
        final String id;
        try {
          id = Uri.decodeComponent(
            value.substring(4),
          ).replaceAll(RegExp(r'^<|>$'), '');
        } on ArgumentError {
          return const HtmlImageResolution.unavailable();
        }
        final bytes = inlineAttachments[id];
        return bytes == null || bytes.length > maxInlineImageBytes
            ? const HtmlImageResolution.unavailable()
            : HtmlImageResolution.image(_bounded(MemoryImage(bytes)));
      case 'http':
      case 'https':
        if (!allowRemoteImages) return const HtmlImageResolution.blocked();
        final uri = Uri.tryParse(value);
        return uri == null || !uri.hasAuthority || uri.host.isEmpty
            ? const HtmlImageResolution.unavailable()
            : HtmlImageResolution.image(
                _bounded(remoteImageProvider(uri, maxRemoteImageBytes)),
              );
      default:
        return const HtmlImageResolution.unavailable();
    }
  }

  static String? _schemeOf(String url) {
    final idx = url.indexOf(':');
    if (idx <= 0) return null;
    return url.substring(0, idx).toLowerCase();
  }

  ImageProvider _bounded(ImageProvider provider) => HtmlBoundedImage(
    provider,
    maxDimension: maxDecodedImageDimension,
    maxPixels: maxDecodedImagePixels,
    layoutSized: decodeAtLayoutSize,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other.runtimeType == runtimeType &&
        other is DefaultHtmlImageResolver &&
        other.allowRemoteImages == allowRemoteImages &&
        other.maxInlineImageBytes == maxInlineImageBytes &&
        other.maxRemoteImageBytes == maxRemoteImageBytes &&
        other.maxDecodedImageDimension == maxDecodedImageDimension &&
        other.maxDecodedImagePixels == maxDecodedImagePixels &&
        other.decodeAtLayoutSize == decodeAtLayoutSize &&
        _sameAttachments(other.inlineAttachments, inlineAttachments);
  }

  @override
  int get hashCode => Object.hash(
    runtimeType,
    allowRemoteImages,
    maxInlineImageBytes,
    maxRemoteImageBytes,
    maxDecodedImageDimension,
    maxDecodedImagePixels,
    decodeAtLayoutSize,
    Object.hashAllUnordered(
      inlineAttachments.entries.map((e) => Object.hash(e.key, e.value.length)),
    ),
  );

  // Attachments compare by content: hosts commonly rebuild the map (and even
  // the byte buffers) on every build. Identical buffers short-circuit.
  static bool _sameAttachments(
    Map<String, Uint8List> a,
    Map<String, Uint8List> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      final other = b[key];
      if (other == null) return false;
      if (!identical(other, value) && !listEquals(other, value)) return false;
    }
    return true;
  }
}

/// Bounded LRU storage for resolutions. Never shared across documents or
/// resolvers, so an image consent or CID-map change cannot reuse a result
/// prepared under another policy. Providers themselves compare by value
/// (a data URI by its text), so the image cache is shared across documents.
class _DocumentImageResolver extends HtmlImageResolver {
  _DocumentImageResolver(this.delegate);

  final DefaultHtmlImageResolver delegate;
  final _cache = <String, ({HtmlImageResolution value, int bytes})>{};
  static const _maxBytes = 10 * 1024 * 1024;
  static const _maxEntries = 256;
  int _bytes = 0;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    final key = src.trim();
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return cached.value;
    }
    final result = delegate.resolve(key, attributes);
    final cost = key.length * 2 + 128;
    if (cost <= _maxBytes) {
      while (_cache.isNotEmpty &&
          (_bytes + cost > _maxBytes || _cache.length >= _maxEntries)) {
        _bytes -= _cache.remove(_cache.keys.first)!.bytes;
      }
      _cache[key] = (value: result, bytes: cost);
      _bytes += cost;
    }
    return result;
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../images/encoded_bytes.dart';
import '../images/image_size_memory.dart';
import '../images/image_sniff.dart';
import '../images/svg_payload.dart';
import '../parsing/url_normalizer.dart';
import 'html_remote_image_policy.dart';

/// Granularity (device pixels) of layout-size decode targets. Rounding the
/// target up keeps the image cache key stable across small width changes
/// (fallback-padding passes, a few pixels of resize) so a rebuild never starts
/// a second decode of the same image.
const int htmlDecodeWidthStep = 128;

/// Rounds a layout width in device pixels up to the decode bucket.
int htmlDecodeWidthBucket(double devicePixels) {
  final steps = (devicePixels / htmlDecodeWidthStep).ceil();
  return math.max(1, steps) * htmlDecodeWidthStep;
}

/// The source an `<img>` loads, normalized like a browser's URL parser (see
/// [HtmlNormalizedUrl], which links use too): a protocol-relative source
/// (`//host/path`) resolves to `https:`, the scheme a mail client renders the
/// message under, and stray whitespace, backslashes and Unicode host names
/// are repaired. A `data:` URL is only trimmed: its payload can be megabytes
/// long, and the data URL decoder skips whitespace itself.
String htmlImageSourceForLoading(String src) {
  final value = src.trim();
  if (value.length >= 5 && value.substring(0, 5).toLowerCase() == 'data:') {
    return value;
  }
  return HtmlNormalizedUrl.parse(value).value;
}

/// The decoded size for an image of the given intrinsic size.
///
/// The image keeps its intrinsic size unless one of the limits applies; it is
/// never upscaled and always keeps its aspect ratio:
/// - [targetWidth] (device px, usually layout width x device pixel ratio)
///   shrinks wider images to that width;
/// - [maxDimension] bounds the longer side;
/// - [maxPixels] bounds the area, so a tall email slice (1200x8000) keeps its
///   full horizontal resolution while a huge photo is still bounded.
ui.TargetImageSize htmlDecodeTargetSize(
  int intrinsicWidth,
  int intrinsicHeight, {
  int? targetWidth,
  required int maxDimension,
  required int maxPixels,
}) {
  if (intrinsicWidth <= 0 || intrinsicHeight <= 0) {
    return const ui.TargetImageSize();
  }
  final width = intrinsicWidth.toDouble();
  final height = intrinsicHeight.toDouble();
  var scale = 1.0;
  if (targetWidth != null && targetWidth > 0 && width > targetWidth) {
    scale = targetWidth / width;
  }
  final longest = math.max(width, height) * scale;
  if (longest > maxDimension) scale *= maxDimension / longest;
  final area = width * height * scale * scale;
  if (area > maxPixels) scale *= math.sqrt(maxPixels / area);
  if (scale >= 1) return const ui.TargetImageSize();
  return ui.TargetImageSize(
    width: math.max(1, (width * scale).floor()),
    height: math.max(1, (height * scale).floor()),
  );
}

/// Cache key of [HtmlBoundedImage]: the wrapped provider's key plus the decode
/// limits and the density, so differently sized decodes of one source never
/// collide.
@immutable
class HtmlBoundedImageKey {
  const HtmlBoundedImageKey._(
    this.providerKey,
    this.targetWidth,
    this.maxDimension,
    this.maxPixels, [
    this.scale = 1,
  ]);

  /// The wrapped provider's cache key.
  final Object providerKey;

  /// Decode width bound in device pixels, or null for intrinsic width.
  final int? targetWidth;

  /// Bound on the longer decoded side.
  final int maxDimension;

  /// Bound on the decoded area.
  final int maxPixels;

  /// The image's density (see [HtmlBoundedImage.scale]).
  final double scale;

  @override
  bool operator ==(Object other) =>
      other is HtmlBoundedImageKey &&
      other.providerKey == providerKey &&
      other.targetWidth == targetWidth &&
      other.maxDimension == maxDimension &&
      other.maxPixels == maxPixels &&
      other.scale == scale;

  @override
  int get hashCode =>
      Object.hash(providerKey, targetWidth, maxDimension, maxPixels, scale);

  @override
  String toString() =>
      'HtmlBoundedImageKey($providerKey, width: $targetWidth, '
      'side: $maxDimension, pixels: $maxPixels'
      '${scale == 1 ? '' : ', scale: $scale'})';
}

/// Decodes [imageProvider] no larger than its layout needs and evicts its own
/// cache entry when loading fails, so a later request retries instead of
/// replaying the error.
///
/// The bitmap keeps its aspect ratio and is never upscaled: it is shrunk to
/// [targetWidth] device pixels when wider, its longer side to [maxDimension],
/// and its area to [maxPixels]. Bounding the area rather than each side keeps
/// a tall email slice (say 1200x8000) at full horizontal resolution.
///
/// [DefaultHtmlImageResolver] returns its images wrapped in this provider,
/// and `<img>` elements set [targetWidth] from their layout width. A custom
/// resolver can wrap its own providers to get the same behaviour.
///
/// A bitmap decoded smaller than its intrinsic size keeps its intrinsic CSS
/// size: the frame's [ImageInfo.scale] compensates. This holds for the
/// package's own `data:`, `cid:` and remote images, whose decode the wrapper
/// runs itself.
class HtmlBoundedImage extends ImageProvider<HtmlBoundedImageKey> {
  /// Wraps [imageProvider] with decode limits.
  const HtmlBoundedImage(
    this.imageProvider, {
    required this.maxDimension,
    required this.maxPixels,
    this.targetWidth,
    this.layoutSized = true,
    this.scale = 1,
  }) : assert(scale > 0);

  /// The provider that loads the encoded bytes.
  final ImageProvider imageProvider;

  /// Bound on the longer decoded side.
  final int maxDimension;

  /// Bound on the decoded area.
  final int maxPixels;

  /// Decode width bound in device pixels, or null for intrinsic width.
  final int? targetWidth;

  /// Whether the renderer may set [targetWidth] from the layout.
  final bool layoutSized;

  /// The image's density, the `2x` of a `srcset` candidate: an unsized image
  /// lays out at its intrinsic size divided by this, as in browsers. Applies
  /// to the package's own `data:`, `cid:` and remote images.
  final double scale;

  /// A copy decoding at most [width] device pixels wide. Returns this provider
  /// unchanged when layout sizing is disabled or the width is unchanged.
  HtmlBoundedImage withTargetWidth(int? width) =>
      !layoutSized || width == targetWidth
      ? this
      : HtmlBoundedImage(
          imageProvider,
          maxDimension: maxDimension,
          maxPixels: maxPixels,
          targetWidth: width,
          scale: scale,
        );

  /// A copy with the density [scale].
  HtmlBoundedImage withScale(double scale) => scale == this.scale
      ? this
      : HtmlBoundedImage(
          imageProvider,
          maxDimension: maxDimension,
          maxPixels: maxPixels,
          targetWidth: targetWidth,
          layoutSized: layoutSized,
          scale: scale,
        );

  @override
  Future<HtmlBoundedImageKey> obtainKey(ImageConfiguration configuration) {
    Completer<HtmlBoundedImageKey>? completer;
    SynchronousFuture<HtmlBoundedImageKey>? result;
    imageProvider.obtainKey(configuration).then(
      (Object key) {
        final bounded = HtmlBoundedImageKey._(
          key,
          targetWidth,
          maxDimension,
          maxPixels,
          scale,
        );
        if (completer == null) {
          result = SynchronousFuture(bounded);
        } else {
          completer.complete(bounded);
        }
      },
      onError: (Object error, StackTrace stack) =>
          completer?.completeError(error, stack),
    );
    if (result != null) return result!;
    completer = Completer<HtmlBoundedImageKey>();
    return completer.future;
  }

  @override
  ImageStreamCompleter loadImage(
    HtmlBoundedImageKey key,
    ImageDecoderCallback decode,
  ) {
    if (htmlReadsEncodedBytes(imageProvider)) {
      final completer = _loadEncoded(key, decode);
      _evictOnError(completer, key);
      return completer;
    }
    Future<ui.Codec> decodeBounded(
      ui.ImmutableBuffer buffer, {
      ui.TargetImageSizeCallback? getTargetSize,
    }) {
      assert(
        getTargetSize == null,
        'HtmlBoundedImage cannot wrap a provider that sets its own target size.',
      );
      return decode(
        buffer,
        getTargetSize: (width, height) {
          HtmlImageSizeMemory.instance.remember(
            imageProvider,
            Size(width.toDouble(), height.toDouble()),
          );
          return htmlDecodeTargetSize(
            width,
            height,
            targetWidth: key.targetWidth,
            maxDimension: key.maxDimension,
            maxPixels: key.maxPixels,
          );
        },
      );
    }

    final completer = imageProvider.loadImage(key.providerKey, decodeBounded);
    // The image cache stores this provider's (outer) key, so evicting the
    // wrapped provider's own key would never match.
    _evictOnError(completer, key);
    return completer;
  }

  /// Decodes the package's own image from its encoded bytes: the bytes are
  /// shared with header reads and `resolveHtmlImageBytes`, an SVG document
  /// fails with its markup (for the host's SVG builder), and the frame's
  /// scale keeps the intrinsic CSS size whatever the decode size.
  ImageStreamCompleter _loadEncoded(
    HtmlBoundedImageKey key,
    ImageDecoderCallback decode,
  ) {
    final chunks = StreamController<ImageChunkEvent>();
    late final _HtmlBoundedCompleter completer;
    Future<ui.Codec> codec() async {
      try {
        // Never decode in the build that asked for the image.
        await Future<void>.value();
        final encoded = await htmlLoadEncodedBytes(
          imageProvider,
          onProgress: (received, total) {
            if (!chunks.isClosed) {
              chunks.add(
                ImageChunkEvent(
                  cumulativeBytesLoaded: received,
                  expectedTotalBytes: total,
                ),
              );
            }
          },
        );
        if (htmlLooksLikeSvg(encoded.bytes, contentType: encoded.contentType)) {
          throw HtmlSvgPayload(encoded.bytes);
        }
        final buffer = await ui.ImmutableBuffer.fromUint8List(encoded.bytes);
        try {
          return await decode(
            buffer,
            getTargetSize: (width, height) {
              final natural = Size(width.toDouble(), height.toDouble());
              completer.natural = natural;
              HtmlImageSizeMemory.instance.remember(imageProvider, natural);
              return htmlDecodeTargetSize(
                width,
                height,
                targetWidth: key.targetWidth,
                maxDimension: key.maxDimension,
                maxPixels: key.maxPixels,
              );
            },
          );
        } catch (error) {
          if (encoded.uri == null) rethrow;
          throw HtmlImageLoadException(
            HtmlImageLoadFailure.undecodable,
            uri: encoded.uri,
            message: '$error',
          );
        }
      } finally {
        unawaited(chunks.close());
      }
    }

    completer = _HtmlBoundedCompleter(
      codec: codec(),
      chunkEvents: chunks.stream,
      density: key.scale,
      debugLabel: kReleaseMode ? null : '$imageProvider',
    );
    return completer;
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlBoundedImage &&
      other.imageProvider == imageProvider &&
      other.maxDimension == maxDimension &&
      other.maxPixels == maxPixels &&
      other.targetWidth == targetWidth &&
      other.layoutSized == layoutSized &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(
    imageProvider,
    maxDimension,
    maxPixels,
    targetWidth,
    layoutSized,
    scale,
  );

  @override
  String toString() =>
      'HtmlBoundedImage($imageProvider, width: $targetWidth, '
      'side: $maxDimension, pixels: $maxPixels'
      '${scale == 1 ? '' : ', scale: $scale'})';
}

/// The frames of an image decoded by [HtmlBoundedImage]: their scale keeps
/// the image's intrinsic size divided by its [density], whatever size the
/// bitmap was decoded at.
class _HtmlBoundedCompleter extends MultiFrameImageStreamCompleter {
  _HtmlBoundedCompleter({
    required super.codec,
    required super.chunkEvents,
    required this.density,
    super.debugLabel,
  }) : super(scale: density);

  final double density;

  /// The intrinsic size, known once the header was read.
  Size? natural;

  @override
  void setImage(ImageInfo image) {
    final width = natural?.width;
    if (width == null || width <= 0 || image.image.width == width) {
      super.setImage(image);
      return;
    }
    super.setImage(
      ImageInfo(
        image: image.image,
        scale: image.image.width * density / width,
        debugLabel: image.debugLabel,
      ),
    );
  }
}

/// An image embedded as a `data:` URI.
///
/// Keyed by the URI text, so every rebuild, every document and every reopened
/// message showing the same payload shares one image cache entry. The payload
/// is decoded only when the image is actually loaded.
class HtmlDataUriImage extends ImageProvider<HtmlDataUriImage> {
  /// Creates a provider for [uri] accepting at most [maxBytes] decoded bytes.
  const HtmlDataUriImage(this.uri, {required this.maxBytes});

  /// The full `data:` URI.
  final String uri;

  /// Upper bound on the decoded payload.
  final int maxBytes;

  @override
  Future<HtmlDataUriImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    HtmlDataUriImage key,
    ImageDecoderCallback decode,
  ) {
    final completer = MultiFrameImageStreamCompleter(
      codec: _load(key, decode),
      scale: 1,
      debugLabel: kReleaseMode ? null : 'data URI (${key.uri.length} chars)',
    );
    _evictOnError(completer, key);
    return completer;
  }

  static Future<ui.Codec> _load(
    HtmlDataUriImage key,
    ImageDecoderCallback decode,
  ) async {
    final Uint8List? bytes;
    if (key.uri.length > htmlDataUriBackgroundThreshold) {
      bytes = await compute(_decodeInBackground, (
        key.uri,
        key.maxBytes,
      ), debugLabel: 'Decode data URI image');
    } else {
      // Defer the base64 work out of the build that requested the image.
      await Future<void>.value();
      bytes = decodeHtmlDataUri(key.uri, key.maxBytes);
    }
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('Invalid data URI image');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  static Uint8List? _decodeInBackground((String, int) request) =>
      decodeHtmlDataUri(request.$1, request.$2);

  @override
  bool operator ==(Object other) =>
      other is HtmlDataUriImage &&
      other.maxBytes == maxBytes &&
      other.uri == uri;

  @override
  int get hashCode => Object.hash(uri, maxBytes);

  @override
  String toString() => 'HtmlDataUriImage(${uri.length} chars)';
}

/// URI length above which a `data:` payload is decoded on a background
/// isolate.
const int htmlDataUriBackgroundThreshold = 512 * 1024;

/// Removes [key] from the image cache when [completer] fails, so the next
/// request loads the image again instead of replaying the error.
void _evictOnError(ImageStreamCompleter completer, Object key) {
  completer.addEphemeralErrorListener((_, _) {
    final cache = PaintingBinding.instance.imageCache;
    if (cache.containsKey(key)) {
      cache.evict(key);
    } else {
      // A synchronous failure is reported before the cache tracks the key.
      scheduleMicrotask(() => cache.evict(key));
    }
  });
}

/// Whether [uri] is a well-formed `data:` URI whose payload decodes to at most
/// [maxBytes] bytes. Scans the text without allocating the decoded buffer.
bool htmlDataUriFits(String uri, int maxBytes) {
  final comma = uri.indexOf(',');
  if (comma < 5) return false;
  final isBase64 = uri.substring(5, comma).toLowerCase().contains(';base64');
  var bytes = 0;
  var symbols = 0;
  var padding = 0;
  for (var i = comma + 1; i < uri.length; i++) {
    var unit = uri.codeUnitAt(i);
    var escaped = false;
    if (unit == 0x25 /* % */ ) {
      if (i + 2 >= uri.length ||
          !_isHex(uri.codeUnitAt(i + 1)) ||
          !_isHex(uri.codeUnitAt(i + 2))) {
        return false;
      }
      unit = int.parse(uri.substring(i + 1, i + 3), radix: 16);
      escaped = true;
      i += 2;
    }
    if (!isBase64) {
      // An escape is one byte; other characters are UTF-8 encoded (each half
      // of a surrogate pair accounts for two of the pair's four bytes).
      bytes += escaped || unit < 0x80
          ? 1
          : unit < 0x800 || (unit >= 0xD800 && unit <= 0xDFFF)
          ? 2
          : 3;
      if (bytes > maxBytes) return false;
      continue;
    }
    if (_isAsciiWhitespace(unit)) continue;
    if (unit == 0x3D /* = */ ) {
      padding++;
      continue;
    }
    if (padding > 0 || !_isBase64Symbol(unit)) return false;
    symbols++;
    if (symbols ~/ 4 * 3 > maxBytes) return false;
  }
  if (!isBase64) return true;
  if (padding > 2 || symbols % 4 == 1) return false;
  if (padding > 0 && (symbols + padding) % 4 != 0) return false;
  return symbols * 6 ~/ 8 <= maxBytes;
}

/// Decodes the payload of a `data:` URI the way browsers do: percent escapes
/// are decoded, and base64 payloads accept whitespace and missing `=` padding
/// (forgiving-base64). Returns null when the URI is malformed or decodes to
/// more than [maxBytes] bytes.
Uint8List? decodeHtmlDataUri(String uri, int maxBytes) {
  final comma = uri.indexOf(',');
  if (comma < 5) return null;
  final meta = uri.substring(5, comma); // after "data:"
  final data = uri.substring(comma + 1);
  // Reject before allocating the decoded buffer. Base64 is at least 4/3 of
  // its decoded size; percent-encoded input can only decode smaller.
  final isBase64 = meta.toLowerCase().contains(';base64');
  if (data.length > (isBase64 ? maxBytes * 4 ~/ 3 + 16 : maxBytes * 3)) {
    return null;
  }
  try {
    if (isBase64) {
      var text = Uri.decodeFull(data).replaceAll(RegExp(r'[\t\n\f\r ]'), '');
      if (text.length % 4 == 0 && text.endsWith('=')) {
        text = text.substring(0, text.length - (text.endsWith('==') ? 2 : 1));
      }
      if (text.length % 4 == 1 || text.contains('=')) return null;
      final padded = text.padRight((text.length + 3) ~/ 4 * 4, '=');
      final bytes = base64.decode(padded);
      return bytes.length <= maxBytes ? bytes : null;
    }
    // URI data may contain arbitrary binary bytes, not necessarily UTF-8.
    final bytes = UriData.parse(uri).contentAsBytes();
    return bytes.length <= maxBytes ? bytes : null;
  } catch (_) {
    return null;
  }
}

bool _isHex(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x46) ||
    (unit >= 0x61 && unit <= 0x66);

bool _isAsciiWhitespace(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0A ||
    unit == 0x0C ||
    unit == 0x0D;

bool _isBase64Symbol(int unit) =>
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    (unit >= 0x30 && unit <= 0x39) ||
    unit == 0x2B ||
    unit == 0x2F ||
    unit == 0x2D ||
    unit == 0x5F;

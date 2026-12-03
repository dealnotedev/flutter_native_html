import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../images/encoded_image_cache.dart';
import '../images/image_fetcher.dart';
import '../images/image_sniff.dart';
import '../images/image_transport.dart';
import '../images/svg_payload.dart';
import 'html_remote_image_policy.dart';

/// The package's provider of the remote image [fetch] (the URL after any
/// rewriting) for [original] (the message's URL).
ImageProvider remoteImageProvider(
  Uri fetch, {
  required Uri original,
  required HtmlImageTransport transport,
  required int maxBytes,
}) => HtmlRemoteImage(
  fetch,
  original: original,
  transport: transport,
  maxBytes: maxBytes,
);

/// Whether [provider] is the package's own remote image.
bool isHtmlRemoteImage(ImageProvider provider) => provider is HtmlRemoteImage;

/// A remote image fetched through the shared transport (see
/// `HtmlRemoteImagePolicy`). Keyed by the fetched URL, the original URL, the
/// transport settings (headers included) and the byte cap.
class HtmlRemoteImage extends ImageProvider<HtmlRemoteImage> {
  const HtmlRemoteImage(
    this.uri, {
    required this.original,
    required this.transport,
    required this.maxBytes,
  });

  /// The URL fetched.
  final Uri uri;

  /// The message's URL (before any rewriting).
  final Uri original;

  /// The transport settings.
  final HtmlImageTransport transport;

  /// The largest response accepted (decompressed).
  final int maxBytes;

  /// The image's encoded bytes: cached, joined with a fetch in flight, or
  /// fetched. A view's [scope] lets its disposal cancel the fetch; with
  /// [join] a fetch without a scope never pins one started by a view.
  Future<HtmlEncodedImage> loadEncoded({
    Object? scope,
    bool join = false,
    void Function(int received, int? total)? onProgress,
  }) {
    final cache = HtmlEncodedImageCache.instance;
    final cached = cache.peek(this);
    if (cached != null) return SynchronousFuture(cached);
    if (cache.isLoading(this)) {
      htmlJoinRemoteImage(
        uri,
        transport,
        maxBytes,
        scope: scope,
        onProgress: onProgress,
      );
    }
    return cache.load(
      this,
      () => htmlFetchRemoteImage(
        uri,
        transport,
        maxBytes,
        scope: scope,
        join: join,
        onProgress: onProgress,
      ),
    );
  }

  /// Moves this image's queued fetch ahead (it is near the viewport).
  void prioritize() => htmlPrioritizeRemoteImage(uri, transport, maxBytes);

  @override
  Future<HtmlRemoteImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    HtmlRemoteImage key,
    ImageDecoderCallback decode,
  ) {
    final chunks = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: key._load(decode, chunks),
      chunkEvents: chunks.stream,
      scale: 1,
      debugLabel: kReleaseMode ? null : key.original.toString(),
    );
  }

  Future<ui.Codec> _load(
    ImageDecoderCallback decode,
    StreamController<ImageChunkEvent> chunks,
  ) async {
    // Failures are evicted by the HtmlBoundedImage wrapper, whose (outer) key
    // is the one the image cache stores; this provider's own key never is.
    try {
      final encoded = await loadEncoded(
        join: true,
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
        return await decode(buffer);
      } catch (error) {
        throw HtmlImageLoadException(
          HtmlImageLoadFailure.undecodable,
          uri: encoded.uri ?? uri,
          message: '$error',
        );
      }
    } finally {
      unawaited(chunks.close());
    }
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlRemoteImage &&
      other.uri == uri &&
      other.original == original &&
      other.transport == transport &&
      other.maxBytes == maxBytes;

  @override
  int get hashCode => Object.hash(uri, original, transport, maxBytes);

  @override
  String toString() => 'HtmlRemoteImage($uri)';
}

/// The encoded bytes of the package's remote image [provider] (from the
/// in-memory cache, the host's byte cache or the network), or null for
/// another provider. A view's [scope] retains the fetch (see
/// [HtmlRemoteImage.loadEncoded]).
Future<HtmlEncodedImage?> htmlRemoteEncodedBytes(
  ImageProvider provider, {
  Object? scope,
  void Function(int received, int? total)? onProgress,
}) {
  if (provider is! HtmlRemoteImage) return SynchronousFuture(null);
  return provider.loadEncoded(scope: scope, onProgress: onProgress);
}

/// Moves the queued fetch of the remote image [provider] ahead (it is near
/// the viewport).
void htmlPrioritizeRemote(ImageProvider provider) {
  if (provider is HtmlRemoteImage) provider.prioritize();
}

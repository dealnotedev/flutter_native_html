import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../config/html_image_providers.dart';
import '../config/remote_image_provider.dart';
import 'attachment_image.dart';
import 'encoded_image_cache.dart';
import 'image_transport.dart';

/// The provider behind an [HtmlBoundedImage], or [provider] itself.
ImageProvider htmlInnerProvider(ImageProvider provider) =>
    provider is HtmlBoundedImage ? provider.imageProvider : provider;

/// Whether the package reads the encoded bytes of [provider] itself: its
/// `data:` URIs, `cid:` attachments and (on native platforms) remote images.
/// Those images can be sized from their header before they decode, have
/// their decode deferred, and hand out their bytes.
bool htmlReadsEncodedBytes(ImageProvider provider) {
  final inner = htmlInnerProvider(provider);
  return inner is HtmlDataUriImage ||
      inner is HtmlAttachmentImage ||
      isHtmlRemoteImage(inner);
}

/// The key the encoded bytes of [provider] are cached (and pinned) under in
/// [HtmlEncodedImageCache], or null when they are not cached there.
Object? htmlEncodedKeyOf(ImageProvider provider) {
  final inner = htmlInnerProvider(provider);
  if (inner is HtmlAttachmentImage && inner.bytes != null) return null;
  return htmlReadsEncodedBytes(inner) ? inner : null;
}

/// The encoded bytes of the package's own [provider] (see
/// [htmlReadsEncodedBytes]). A view's [scope] retains a remote fetch, so
/// disposing the view cancels it; [onProgress] reports download progress.
Future<HtmlEncodedImage> htmlLoadEncodedBytes(
  ImageProvider provider, {
  Object? scope,
  void Function(int received, int? total)? onProgress,
}) async {
  final inner = htmlInnerProvider(provider);
  if (inner is HtmlDataUriImage) return htmlDataUriEncoded(inner);
  if (inner is HtmlAttachmentImage) return inner.loadEncoded();
  final remote = await htmlRemoteEncodedBytes(
    inner,
    scope: scope,
    onProgress: onProgress,
  );
  if (remote == null) {
    throw ArgumentError.value(provider, 'provider', 'has no readable bytes');
  }
  return remote;
}

/// The encoded bytes of [provider] when they are available without waiting
/// (cached, or given), else null.
HtmlEncodedImage? htmlPeekEncodedBytes(ImageProvider provider) {
  final inner = htmlInnerProvider(provider);
  if (inner is HtmlAttachmentImage && inner.bytes != null) {
    return HtmlEncodedImage(inner.bytes!);
  }
  return htmlReadsEncodedBytes(inner)
      ? HtmlEncodedImageCache.instance.peek(inner)
      : null;
}

/// Starts loading the bytes of [provider] for a view ([scope]) without
/// waiting: a remote image is downloaded when the message opens, wherever it
/// is, as in a browser. Failures are reported to [onMissingAttachment] (an
/// attachment the loader did not find) or ignored here (the image itself
/// reports them).
void htmlPrefetchImage(
  ImageProvider provider, {
  required Object scope,
  void Function(String contentId)? onMissingAttachment,
}) {
  final inner = htmlInnerProvider(provider);
  if (inner is HtmlAttachmentImage) {
    if (inner.bytes != null) return;
    inner.loadEncoded().then<void>(
      (_) {},
      onError: (Object error) {
        if (error is HtmlMissingAttachment) {
          onMissingAttachment?.call(error.contentId);
        }
      },
    );
    return;
  }
  if (!isHtmlRemoteImage(inner)) return;
  htmlRemoteEncodedBytes(
    inner,
    scope: scope,
  ).then<void>((_) {}, onError: (Object _) {});
}

/// Whether [error] means the fetch was cancelled because its view went away.
bool htmlIsCancellation(Object error) => error is HtmlImageFetchCancelled;

/// The decoded bytes of [provider]'s `data:` URI, cached like the other
/// encoded bytes. A large payload is decoded on a background isolate.
Future<HtmlEncodedImage> htmlDataUriEncoded(HtmlDataUriImage provider) =>
    HtmlEncodedImageCache.instance.load(provider, () async {
      final Uint8List? bytes;
      if (provider.uri.length > htmlDataUriBackgroundThreshold) {
        bytes = await compute(_decodeInBackground, (
          provider.uri,
          provider.maxBytes,
        ), debugLabel: 'Decode data URI image');
      } else {
        // Never decode in the build that asked for the image.
        await Future<void>.value();
        bytes = decodeHtmlDataUri(provider.uri, provider.maxBytes);
      }
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Invalid data URI image');
      }
      return HtmlEncodedImage(bytes, contentType: _dataUriType(provider.uri));
    });

Uint8List? _decodeInBackground((String, int) request) =>
    decodeHtmlDataUri(request.$1, request.$2);

String? _dataUriType(String uri) {
  final comma = uri.indexOf(',');
  if (comma < 5) return null;
  final type = uri.substring(5, comma).split(';').first.trim().toLowerCase();
  return type.isEmpty ? null : type;
}

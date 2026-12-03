import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../config/html_image_providers.dart';
import '../config/remote_image_provider.dart';
import 'attachment_image.dart';

/// Encoded bytes read from a provider, with what is known about them.
@immutable
class HtmlReadImageBytes {
  const HtmlReadImageBytes(
    this.bytes, {
    this.mimeType,
    this.uri,
    this.contentId,
  });

  final Uint8List bytes;

  /// The declared media type (a data URI's or the HTTP `Content-Type`).
  final String? mimeType;

  /// The URL the bytes came from (remote images).
  final Uri? uri;

  /// The Content-ID (attachments).
  final String? contentId;
}

/// The encoded bytes of [provider] when it is one the package can read:
/// [HtmlBoundedImage] is unwrapped; data URIs, attachments, [MemoryImage]
/// and (on native platforms) remote images give their bytes. Null for other
/// providers and failed loads.
Future<HtmlReadImageBytes?> htmlReadProviderBytes(
  ImageProvider provider,
) async {
  final inner = provider is HtmlBoundedImage
      ? provider.imageProvider
      : provider;
  try {
    if (inner is HtmlDataUriImage) {
      final bytes = decodeHtmlDataUri(inner.uri, inner.maxBytes);
      if (bytes == null || bytes.isEmpty) return null;
      return HtmlReadImageBytes(
        bytes,
        mimeType: htmlDataUriMimeType(inner.uri),
      );
    }
    if (inner is HtmlAttachmentImage) {
      final encoded = await inner.loadEncoded();
      return HtmlReadImageBytes(encoded.bytes, contentId: inner.contentId);
    }
    if (inner is MemoryImage) return HtmlReadImageBytes(inner.bytes);
    final remote = await htmlRemoteEncodedBytes(inner);
    if (remote == null) return null;
    return HtmlReadImageBytes(
      remote.bytes,
      mimeType: remote.contentType,
      uri: remote.uri,
    );
  } catch (_) {
    return null;
  }
}

/// The media type a `data:` URI declares (lower case, without parameters),
/// or null.
String? htmlDataUriMimeType(String uri) {
  final comma = uri.indexOf(',');
  if (comma < 5) return null;
  final type = uri.substring(5, comma).split(';').first.trim().toLowerCase();
  return type.isEmpty ? null : type;
}

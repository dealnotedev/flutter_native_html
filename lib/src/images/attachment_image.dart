import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'encoded_image_cache.dart';
import 'image_sniff.dart';
import 'svg_payload.dart';

/// Loads the bytes of an attachment by Content-ID (the resolver's
/// `HtmlAttachmentLoader`).
typedef HtmlAttachmentBytesLoader =
    Future<Uint8List?> Function(String contentId);

/// A `cid:` image: the bytes of an inline attachment, either given
/// ([bytes], from `inlineAttachments`) or loaded on demand ([loader]).
///
/// Its bytes go through the shared encoded-image cache, so the image can be
/// sized from its header before it decodes, and SVG attachments are
/// recognised by sniffing and handed to the host's SVG builder.
class HtmlAttachmentImage extends ImageProvider<HtmlAttachmentImage> {
  const HtmlAttachmentImage(
    this.contentId, {
    this.bytes,
    this.loader,
    required this.maxBytes,
  }) : assert(bytes != null || loader != null);

  /// The Content-ID, without `cid:` or angle brackets.
  final String contentId;

  /// The attachment's bytes, when the host passed them.
  final Uint8List? bytes;

  /// Loads the attachment when [bytes] is null.
  final HtmlAttachmentBytesLoader? loader;

  /// The largest attachment accepted.
  final int maxBytes;

  /// The attachment's encoded bytes.
  Future<HtmlEncodedImage> loadEncoded() {
    final given = bytes;
    if (given != null) return SynchronousFuture(HtmlEncodedImage(given));
    return HtmlEncodedImageCache.instance.load(this, () async {
      final loaded = await loader!(contentId);
      if (loaded == null || loaded.isEmpty) {
        throw HtmlMissingAttachment(contentId);
      }
      if (loaded.length > maxBytes) {
        throw StateError('Attachment $contentId exceeds its byte limit');
      }
      return HtmlEncodedImage(loaded);
    });
  }

  @override
  Future<HtmlAttachmentImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    HtmlAttachmentImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: 1,
    debugLabel: kReleaseMode ? null : 'cid:${key.contentId}',
  );

  static Future<ui.Codec> _load(
    HtmlAttachmentImage key,
    ImageDecoderCallback decode,
  ) async {
    // Never decode in the build that asked for the image.
    await Future<void>.value();
    final encoded = await key.loadEncoded();
    if (htmlLooksLikeSvg(encoded.bytes)) throw HtmlSvgPayload(encoded.bytes);
    return decode(await ui.ImmutableBuffer.fromUint8List(encoded.bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlAttachmentImage &&
      other.contentId == contentId &&
      other.maxBytes == maxBytes &&
      other.loader == loader &&
      (identical(other.bytes, bytes) ||
          (other.bytes != null &&
              bytes != null &&
              other.bytes!.length == bytes!.length &&
              listEquals(other.bytes, bytes)));

  @override
  int get hashCode => Object.hash(contentId, maxBytes, loader, bytes?.length);

  @override
  String toString() => 'HtmlAttachmentImage(cid:$contentId)';
}

/// A `cid:` reference found neither in the attachment map nor through the
/// loader.
class HtmlMissingAttachment implements Exception {
  const HtmlMissingAttachment(this.contentId);

  /// The missing Content-ID.
  final String contentId;

  @override
  String toString() => 'HtmlMissingAttachment(cid:$contentId)';
}

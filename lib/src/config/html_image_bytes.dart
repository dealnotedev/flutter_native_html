import 'package:flutter/foundation.dart';

import '../images/image_bytes_reader.dart';
import '../images/image_sniff.dart';
import 'html_image_info.dart';
import 'html_image_request.dart';
import 'html_image_resolver.dart';

/// The encoded bytes of an image, for saving or sharing it.
@immutable
class HtmlImageBytes {
  /// Describes an image's bytes.
  const HtmlImageBytes({required this.bytes, this.mimeType, this.fileName});

  /// The encoded bytes, as the source delivered them.
  final Uint8List bytes;

  /// The media type, for example `image/png`: the `data:` URI's or the HTTP
  /// `Content-Type`, corrected by the bytes' magic number when they
  /// disagree. Null when unknown.
  final String? mimeType;

  /// A safe file name for the bytes: the URL's last path segment
  /// (percent-decoded, only `A-Z a-z 0-9 . _ -`, at most 128 characters)
  /// with an extension matching [mimeType]; otherwise `<content-id>.<ext>`
  /// for attachments, or `image.<ext>`.
  final String? fileName;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageBytes &&
      other.mimeType == mimeType &&
      other.fileName == fileName &&
      (identical(other.bytes, bytes) || listEquals(other.bytes, bytes));

  @override
  int get hashCode => Object.hash(bytes.length, mimeType, fileName);

  @override
  String toString() =>
      'HtmlImageBytes(${bytes.length} bytes, $mimeType, $fileName)';
}

/// The encoded bytes of [image] (from a callback such as
/// `HtmlRenderConfig.onImageLongPress`), for a "save image" or "share"
/// action, or null when they cannot be read.
///
/// Resolves the image again under [resolver] (pass the view's): a blocked
/// or unavailable image returns null and is never fetched. See
/// [HtmlImageResolver.loadBytes] for the sources that can be read. On the
/// web, remote images return null (the browser loads them).
Future<HtmlImageBytes?> resolveHtmlImageBytes(
  HtmlImageInfo image, {
  HtmlImageResolver resolver = const DefaultHtmlImageResolver(),
}) => resolver.loadBytes(
  HtmlImageRequest(
    src: image.src,
    tag: 'img',
    attributes: image.attributes,
    declaredWidth: image.width,
    declaredHeight: image.height,
    documentBaseUri: image.documentBaseUri,
  ),
);

/// [read] as [HtmlImageBytes]: its media type corrected by sniffing and a
/// file name derived from the URL, the Content-ID or a default.
@internal
HtmlImageBytes htmlImageBytesOf(
  HtmlReadImageBytes read, {
  required String source,
}) {
  final sniffed = htmlSniffImageType(read.bytes);
  final mimeType = sniffed ?? read.mimeType;
  final extension = htmlImageExtension(mimeType);
  String? base;
  final uri = read.uri ?? Uri.tryParse(source);
  if (uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.pathSegments.isNotEmpty) {
    base = _safeName(uri.pathSegments.last);
  }
  if (base == null && read.contentId != null) {
    base = _safeName(read.contentId!);
  }
  base ??= 'image';
  return HtmlImageBytes(
    bytes: read.bytes,
    mimeType: mimeType,
    fileName: _withExtension(base, extension),
  );
}

/// [segment] percent-decoded and reduced to `A-Z a-z 0-9 . _ -`, without
/// leading dots, or null when nothing usable is left.
String? _safeName(String segment) {
  var text = segment;
  try {
    text = Uri.decodeComponent(text);
  } on ArgumentError {
    // Keep the raw segment.
  }
  text = text.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
  text = text.replaceFirst(RegExp(r'^\.+'), '');
  // Without its extension the name must still say something.
  final dot = text.lastIndexOf('.');
  final stem = dot > 0 ? text.substring(0, dot) : text;
  if (stem.replaceAll(RegExp('[._-]'), '').isEmpty) return null;
  return text;
}

String _withExtension(String name, String extension) {
  final dot = name.lastIndexOf('.');
  var stem = dot > 0 ? name.substring(0, dot) : name;
  final current = dot > 0 ? name.substring(dot + 1).toLowerCase() : null;
  final matches =
      current == extension ||
      (extension == 'jpg' && current == 'jpeg') ||
      (extension == 'heic' && current == 'heif');
  final suffix = matches ? current! : extension;
  final limit = 128 - suffix.length - 1;
  if (stem.length > limit) stem = stem.substring(0, limit);
  return '$stem.$suffix';
}

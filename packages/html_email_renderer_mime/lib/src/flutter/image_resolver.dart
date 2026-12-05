import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_native_html/flutter_native_html.dart';

import '../parsing/mime_email.dart';

/// Resolves a message's CID and Content-Location images before applying
/// the ordinary renderer image policy to all other requests.
class MimeEmailImageResolver extends DefaultHtmlImageResolver {
  /// Creates a resolver with the message's related resource mappings.
  const MimeEmailImageResolver({
    this.contentIds = const {},
    this.contentLocations = const {},
    this.locationBase,
    this.relatedParts = const {},
    super.allowRemoteImages,
    super.remoteImages,
    super.inlineAttachments,
    super.attachmentLoader,
    super.baseUri,
    super.maxInlineImageBytes,
    super.maxRemoteImageBytes,
    super.maxDecodedImageDimension,
    super.maxDecodedImagePixels,
    super.decodeAtLayoutSize,
  });

  /// Lowercase CIDs mapped to canonical attachment keys.
  final Map<String, String> contentIds;

  /// Normalized Content-Location URLs mapped to canonical attachment keys.
  final Map<String, String> contentLocations;

  /// The message's base for resolving relative related resource URLs.
  final Uri? locationBase;

  /// Metadata for related resources, by their canonical attachment keys.
  final Map<String, MimeEmailInlinePart> relatedParts;

  String? _canonical(String source, Uri? documentBaseUri) {
    if (_authoredCid(source) case final id?) {
      return inlineAttachments.containsKey(id)
          ? id
          : contentIds[id.toLowerCase()];
    }
    return contentLocations[_location(source, documentBaseUri ?? locationBase)];
  }

  static String _cidSource(String id) => 'cid:${Uri.encodeComponent(id)}';

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final canonical = _canonical(request.src, request.documentBaseUri);
    return super.resolveRequest(
      canonical == null
          ? request
          : request.copyWith(src: _cidSource(canonical)),
    );
  }

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    final canonical = _canonical(src, null);
    return super.resolve(
      canonical == null ? src : _cidSource(canonical),
      attributes,
    );
  }

  @override
  Future<HtmlImageBytes?> loadBytes(HtmlImageRequest request) async {
    final canonical = _canonical(request.src, request.documentBaseUri);
    final result = await super.loadBytes(request);
    final metadata = relatedParts[canonical];
    if (result == null || metadata == null) return result;
    return HtmlImageBytes(
      bytes: result.bytes,
      mimeType:
          result.mimeType ??
          (metadata.mediaType.startsWith('image/') ? metadata.mediaType : null),
      fileName: metadata.safeFileName,
    );
  }

  @override
  MimeEmailImageResolver copyWith({
    bool? allowRemoteImages,
    HtmlRemoteImagePolicy? remoteImages,
    bool clearRemoteImages = false,
    Map<String, Uint8List>? inlineAttachments,
    HtmlAttachmentLoader? attachmentLoader,
    bool clearAttachmentLoader = false,
    Uri? baseUri,
    bool clearBaseUri = false,
    int? maxInlineImageBytes,
    int? maxRemoteImageBytes,
    int? maxDecodedImageDimension,
    int? maxDecodedImagePixels,
    bool? decodeAtLayoutSize,
  }) => MimeEmailImageResolver(
    contentIds: contentIds,
    contentLocations: contentLocations,
    locationBase: locationBase,
    relatedParts: relatedParts,
    allowRemoteImages: allowRemoteImages ?? this.allowRemoteImages,
    remoteImages: clearRemoteImages ? null : remoteImages ?? this.remoteImages,
    inlineAttachments: inlineAttachments ?? this.inlineAttachments,
    attachmentLoader: clearAttachmentLoader
        ? null
        : attachmentLoader ?? this.attachmentLoader,
    baseUri: clearBaseUri ? null : baseUri ?? this.baseUri,
    maxInlineImageBytes: maxInlineImageBytes ?? this.maxInlineImageBytes,
    maxRemoteImageBytes: maxRemoteImageBytes ?? this.maxRemoteImageBytes,
    maxDecodedImageDimension:
        maxDecodedImageDimension ?? this.maxDecodedImageDimension,
    maxDecodedImagePixels: maxDecodedImagePixels ?? this.maxDecodedImagePixels,
    decodeAtLayoutSize: decodeAtLayoutSize ?? this.decodeAtLayoutSize,
  );

  @override
  bool operator ==(Object other) =>
      other is MimeEmailImageResolver &&
      super == other &&
      mapEquals(other.contentIds, contentIds) &&
      mapEquals(other.contentLocations, contentLocations) &&
      other.locationBase == locationBase &&
      mapEquals(other.relatedParts, relatedParts);

  @override
  int get hashCode => Object.hash(
    super.hashCode,
    Object.hashAllUnordered(
      contentIds.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      contentLocations.entries.map(
        (entry) => Object.hash(entry.key, entry.value),
      ),
    ),
    locationBase,
    Object.hashAllUnordered(
      relatedParts.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

String? _authoredCid(String source) {
  if (source.length < 4 || source.substring(0, 4).toLowerCase() != 'cid:') {
    return null;
  }
  var id = source.substring(4);
  try {
    id = Uri.decodeComponent(id);
  } on FormatException {
    // Leave a malformed escape literal.
  } on ArgumentError {
    // Leave a malformed escape literal.
  }
  id = id.trim();
  if (id.startsWith('<') && id.endsWith('>')) {
    id = id.substring(1, id.length - 1).trim();
  }
  return id;
}

String? _location(String value, Uri? base) {
  try {
    final uri = Uri.parse(value);
    return (uri.hasScheme
            ? uri
            : (base ?? Uri.parse('thismessage:/')).resolveUri(uri))
        .removeFragment()
        .normalizePath()
        .toString();
  } on FormatException {
    return null;
  }
}

class _InlineIndex {
  _InlineIndex(MimeEmail email) {
    final imageBytes = <String, Uint8List>{};
    final contentIds = <String, String>{};
    final contentLocations = <String, String>{};
    final relatedParts = <String, MimeEmailInlinePart>{};
    for (final (index, part) in email.inlineParts.indexed) {
      final key =
          part.scopedContentId ??
          part.contentId ??
          '$index.location@html-email-renderer-mime.invalid';
      imageBytes.putIfAbsent(key, () => part.bytes);
      relatedParts.putIfAbsent(key, () => part);
      if (part.scopedContentId != null) {
        contentIds.putIfAbsent(key.toLowerCase(), () => key);
        continue;
      }
      if (part.contentId != null) {
        contentIds.putIfAbsent(key.toLowerCase(), () => key);
      }
      if (part.contentLocation case final location?) {
        if (_location(location, email.htmlLocation) case final normalized?) {
          contentLocations.putIfAbsent(normalized, () => key);
        }
      }
    }
    bytes = Map.unmodifiable(imageBytes);
    ids = Map.unmodifiable(contentIds);
    locations = Map.unmodifiable(contentLocations);
    parts = Map.unmodifiable(relatedParts);
  }

  late final Map<String, Uint8List> bytes;
  late final Map<String, String> ids;
  late final Map<String, String> locations;
  late final Map<String, MimeEmailInlinePart> parts;
}

final _indexes = Expando<_InlineIndex>();

/// Builds reusable image resolvers and looks up local inline resources.
extension MimeEmailImages on MimeEmail {
  /// Creates an image resolver retaining this message's inline data.
  MimeEmailImageResolver imageResolver({
    bool allowRemoteImages = false,
    HtmlRemoteImagePolicy? remoteImages,
    HtmlAttachmentLoader? attachmentLoader,
    Uri? baseUri,
    int maxInlineImageBytes = 5 * 1024 * 1024,
    int maxRemoteImageBytes = 8 * 1024 * 1024,
    int maxDecodedImageDimension = 8192,
    int maxDecodedImagePixels = 16 * 1024 * 1024,
    bool decodeAtLayoutSize = true,
  }) {
    final index = _indexes[this] ??= _InlineIndex(this);
    return MimeEmailImageResolver(
      inlineAttachments: index.bytes,
      contentIds: index.ids,
      contentLocations: index.locations,
      relatedParts: index.parts,
      locationBase: htmlLocation,
      baseUri: baseUri ?? htmlLocation,
      allowRemoteImages: allowRemoteImages,
      remoteImages: remoteImages,
      attachmentLoader: attachmentLoader,
      maxInlineImageBytes: maxInlineImageBytes,
      maxRemoteImageBytes: maxRemoteImageBytes,
      maxDecodedImageDimension: maxDecodedImageDimension,
      maxDecodedImagePixels: maxDecodedImagePixels,
      decodeAtLayoutSize: decodeAtLayoutSize,
    );
  }

  /// Returns a local part's encoded bytes without a network request. An
  /// authored CID in a mixed body is also accepted when it identifies just
  /// one resource.
  HtmlImageBytes? inlineImageBytes(String src, {Uri? documentBaseUri}) {
    final resolver = imageResolver();
    final id = resolver._canonical(src, documentBaseUri);
    var part = resolver.relatedParts[id];
    if (_authoredCid(src)?.toLowerCase() case final original?
        when part == null) {
      final matches = inlineParts
          .where((image) => image.contentId?.toLowerCase() == original)
          .iterator;
      if (matches.moveNext()) {
        final first = matches.current;
        if (!matches.moveNext()) part = first;
      }
    }
    return part == null
        ? null
        : HtmlImageBytes(
            bytes: part.bytes,
            mimeType: part.mediaType.startsWith('image/')
                ? part.mediaType
                : null,
            fileName: part.safeFileName,
          );
  }
}

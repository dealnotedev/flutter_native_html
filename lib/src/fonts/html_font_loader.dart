import 'package:flutter/foundation.dart';

import '../config/html_image_resolver.dart';
import '../config/remote_image_provider.dart';

/// Loads one allowed source for an email's CSS font. Return null to try the
/// next source. Errors also reach the renderer's error callback.
typedef HtmlFontLoader = Future<Uint8List?> Function(HtmlFontRequest request);

/// Where the bytes of a CSS font come from.
enum HtmlFontSourceKind {
  /// A decoded data URI.
  inline,

  /// A MIME content-ID attachment.
  attachment,

  /// An HTTP(S) source admitted by the current remote-image policy.
  remote,
}

/// A single source in the email's CSS font-face declaration.
@immutable
class HtmlFontRequest {
  /// Creates a request without the package's vetted remote connection.
  HtmlFontRequest({
    required this.family,
    required this.source,
    required this.originalSource,
    required this.kind,
    this.format,
    this.weight,
    this.style,
    this.unicodeRange,
    Uint8List? inlineBytes,
  }) : inlineBytes = inlineBytes?.asUnmodifiableView(),
       _remote = null,
       _attachments = null,
       _fetchScope = null,
       _isActive = null;

  /// Supplies the document's vetted transport and attachment sources.
  @internal
  HtmlFontRequest.forDocument({
    required this.family,
    required this.source,
    required this.originalSource,
    required this.kind,
    this.format,
    this.weight,
    this.style,
    this.unicodeRange,
    Uint8List? inlineBytes,
    this._remote,
    this._attachments,
    this._fetchScope,
    this._isActive,
  }) : inlineBytes = inlineBytes?.asUnmodifiableView();

  /// The family as written in the stylesheet, with quotes removed.
  final String family;

  /// The source to load, after an allowed remote URL has been rewritten.
  final String source;

  /// The source from the stylesheet before resolution or rewriting.
  final String originalSource;

  /// Whether the source is inline, attached or remote.
  final HtmlFontSourceKind kind;

  /// The lowercase CSS format hint, if present.
  final String? format;

  /// The CSS font-weight descriptor, if present.
  final String? weight;

  /// The CSS font-style descriptor, if present.
  final String? style;

  /// The CSS unicode-range descriptor, if present.
  final String? unicodeRange;

  /// Bytes decoded from a data URI, available for inline sources only.
  final Uint8List? inlineBytes;

  final HtmlRemoteSourceDecision? _remote;
  final DefaultHtmlImageResolver? _attachments;
  final Object? _fetchScope;
  final bool Function()? _isActive;

  /// The maximum encoded bytes accepted per face.
  static const int maxFaceBytes = 4 * 1024 * 1024;

  /// The maximum eligible faces attempted for one message.
  static const int maxFacesPerMessage = 16;

  /// Gets a remote source through the transport that admitted the request.
  /// This uses the host's policy, including its byte cache and TLS settings.
  /// It returns null for host-created requests, other sources and on the web.
  Future<Uint8List?> fetchWithPolicy() async {
    final decision = _remote;
    if (kIsWeb ||
        kind != HtmlFontSourceKind.remote ||
        decision == null ||
        _isActive?.call() == false) {
      return null;
    }
    final bytes = await htmlRemoteEncodedBytes(
      remoteImageProvider(
        decision.fetch!,
        original: decision.original!,
        transport: decision.transport!,
        maxBytes: maxFaceBytes,
      ),
      scope: _fetchScope,
    );
    return bytes?.bytes;
  }

  /// Uses the package's bounded data, attachment and remote byte loaders.
  static Future<Uint8List?> loadWithPolicy(HtmlFontRequest request) async {
    if (request._isActive?.call() == false) return null;
    switch (request.kind) {
      case HtmlFontSourceKind.inline:
        return request.inlineBytes;
      case HtmlFontSourceKind.remote:
        return request.fetchWithPolicy();
      case HtmlFontSourceKind.attachment:
        final resolver = request._attachments;
        if (resolver == null) return null;
        final id = htmlFontAttachmentId(request.source);
        if (id == null) return null;
        final bytes =
            resolver.inlineAttachments[id] ??
            await resolver.attachmentLoader?.call(id);
        return bytes == null || bytes.length > maxFaceBytes ? null : bytes;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlFontRequest &&
      other.family == family &&
      other.source == source &&
      other.originalSource == originalSource &&
      other.kind == kind &&
      other.format == format &&
      other.weight == weight &&
      other.style == style &&
      other.unicodeRange == unicodeRange &&
      listEquals(other.inlineBytes, inlineBytes);

  @override
  int get hashCode => Object.hash(
    family,
    source,
    originalSource,
    kind,
    format,
    weight,
    style,
    unicodeRange,
    inlineBytes == null ? null : Object.hashAll(inlineBytes!),
  );

  @override
  String toString() =>
      'HtmlFontRequest($family, ${kind.name}, '
      '${kind == HtmlFontSourceKind.inline ? "data:…" : source})';
}

/// A CID's decoded, unwrapped attachment ID.
@internal
String? htmlFontAttachmentId(String source) {
  try {
    final id = Uri.decodeComponent(
      source.substring(4),
    ).replaceAll(RegExp(r'^<|>$'), '');
    return id.isEmpty ? null : id;
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../images/attachment_image.dart';
import '../images/image_bytes_reader.dart';
import '../images/image_transport.dart';
import '../images/network_address.dart';
import 'html_image_bytes.dart';
import 'html_image_providers.dart';
import 'html_image_request.dart';
import 'html_remote_image_policy.dart';
import 'remote_image_provider.dart';

/// The result of resolving an image request to something renderable.
@immutable
class HtmlImageResolution {
  /// An image to paint. [intrinsicSize] is an optional hint (logical px at
  /// density 1) used to lay the image out until its bitmap reports its own
  /// size.
  const HtmlImageResolution.image(this.provider, {this.intrinsicSize})
    : blockedRemote = false,
      blockReason = null;

  /// A remote image that is not loaded, for [reason].
  const HtmlImageResolution.blocked([
    HtmlImageBlockReason this.blockReason = HtmlImageBlockReason.remoteContent,
  ]) : provider = null,
       blockedRemote = true,
       intrinsicSize = null;

  /// An image that cannot be shown (a relative source without a base, a
  /// missing attachment, an unsupported scheme).
  const HtmlImageResolution.unavailable()
    : provider = null,
      blockedRemote = false,
      blockReason = null,
      intrinsicSize = null;

  /// The image to paint, or `null` when nothing should be shown.
  final ImageProvider? provider;

  /// True when a remote image was intentionally suppressed (privacy) — the UI
  /// can show a "load images" affordance for these.
  final bool blockedRemote;

  /// Why the image was blocked; non-null exactly when [blockedRemote].
  final HtmlImageBlockReason? blockReason;

  /// A host hint of the image's intrinsic size in logical px at density 1.
  /// It shapes the pending box until the bitmap reports its own size, which
  /// always wins.
  final Size? intrinsicSize;

  /// Whether [provider] is set.
  bool get hasImage => provider != null;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageResolution &&
      other.provider == provider &&
      other.blockedRemote == blockedRemote &&
      other.blockReason == blockReason &&
      other.intrinsicSize == intrinsicSize;

  @override
  int get hashCode =>
      Object.hash(provider, blockedRemote, blockReason, intrinsicSize);

  @override
  String toString() => provider != null
      ? 'HtmlImageResolution.image($provider)'
      : blockedRemote
      ? 'HtmlImageResolution.blocked(${blockReason?.name})'
      : 'HtmlImageResolution.unavailable()';
}

/// Decides how an image source is turned into an [ImageProvider].
///
/// Implement this to customize loading (e.g. authenticated fetches, disk
/// caching, custom `cid:` resolution). The default
/// [DefaultHtmlImageResolver] blocks remote images for privacy.
///
/// The renderer calls only [resolveRequest], which describes the image
/// (its kind, element, declared size and visibility). Its default forwards
/// the source and attributes to [resolve], so a resolver written before
/// requests existed keeps working.
abstract class HtmlImageResolver {
  /// Const constructor for subclasses.
  const HtmlImageResolver();

  /// Resolves an image source with its element's attributes.
  HtmlImageResolution resolve(String src, Map<String, String> attributes);

  /// Resolves [request]. The renderer calls only this method. The default
  /// forwards to [resolve].
  HtmlImageResolution resolveRequest(HtmlImageRequest request) =>
      resolve(request.src, request.attributes);

  /// The encoded bytes of [request], for saving or sharing the image (see
  /// `resolveHtmlImageBytes`).
  ///
  /// The default resolves the request first: a blocked or unavailable image
  /// returns null, so a blocked image is never fetched. It then reads the
  /// bytes of the package's own providers: `data:` URIs, `cid:` attachments
  /// (the map or the loader) and, on native platforms, remote images
  /// through the shared transport (its caches first, with the same safety
  /// checks and byte cap). [HtmlBoundedImage] is unwrapped and a
  /// [MemoryImage] gives its bytes. Other providers return null; a custom
  /// resolver overrides this method to read them.
  Future<HtmlImageBytes?> loadBytes(HtmlImageRequest request) async {
    final resolution = resolveRequest(request);
    final provider = resolution.provider;
    if (provider == null) return null;
    final read = await htmlReadProviderBytes(provider);
    if (read == null) return null;
    return htmlImageBytesOf(read, source: request.src);
  }

  /// Whether the renderer may cache this resolver's answers per request for
  /// the lifetime of one document build (see
  /// [HtmlImageResolverDocumentScope.forDocument]). False by default: a
  /// custom resolver may answer differently for equal requests.
  bool get cachesResolutions => false;

  /// The resolver to use once the reader agreed to load this message's
  /// remote images (`HtmlEmailController.loadRemoteImages`), or null (the
  /// default) when this resolver cannot load them.
  ///
  /// [DefaultHtmlImageResolver] returns a copy that allows remote images
  /// and keeps every other rule of its policy (https only, blocked hosts,
  /// private networks, trackers, the proxy and the byte cache). A custom
  /// resolver that wraps another one can forward to it; one that never
  /// loads remote images keeps the default.
  HtmlImageResolver? allowingRemoteImages() => null;
}

/// Document-local resolvers.
extension HtmlImageResolverDocumentScope on HtmlImageResolver {
  /// A document-local resolver. When [HtmlImageResolver.cachesResolutions]
  /// is true (as for [DefaultHtmlImageResolver] and its subclasses), equal
  /// requests within the document share one resolution; other resolvers
  /// are returned unchanged.
  HtmlImageResolver forDocument() =>
      cachesResolutions ? _DocumentImageResolver(this) : this;
}

/// Loads the bytes of a `cid:` attachment that is not in
/// [DefaultHtmlImageResolver.inlineAttachments], for example a MIME part
/// fetched lazily from an IMAP server. Returns null when the message has no
/// such part.
typedef HtmlAttachmentLoader = Future<Uint8List?> Function(String contentId);

/// Privacy-first resolver suited to email:
/// - `data:` URIs are decoded inline (lazily, when the image is shown).
/// - `cid:` references resolve against [inlineAttachments] (Content-ID →
///   bytes), then through [attachmentLoader].
/// - `http(s):` and protocol-relative (`//host/path`, loaded over https)
///   images follow [effectiveRemoteImages]: **blocked** by default, so
///   tracking pixels don't phone home until the user opts in.
/// - Relative sources resolve against the message's `<base href>` or
///   [baseUri] and then follow the remote policy; without a base they are
///   reported as unavailable.
///
/// Images are decoded no larger than they are laid out (layout width times
/// the device pixel ratio, see [decodeAtLayoutSize]), and never beyond
/// [maxDecodedImageDimension] per side or [maxDecodedImagePixels] in area.
///
/// Two resolvers with the same configuration are equal, so render
/// configurations holding them can be compared.
class DefaultHtmlImageResolver extends HtmlImageResolver {
  /// Creates the default resolver.
  const DefaultHtmlImageResolver({
    this.allowRemoteImages = false,
    this.remoteImages,
    this.inlineAttachments = const {},
    this.attachmentLoader,
    this.baseUri,
    this.maxInlineImageBytes = 5 * 1024 * 1024,
    this.maxRemoteImageBytes = 8 * 1024 * 1024,
    this.maxDecodedImageDimension = 8192,
    this.maxDecodedImagePixels = 16 * 1024 * 1024,
    this.decodeAtLayoutSize = true,
  }) : assert(maxInlineImageBytes > 0),
       assert(maxRemoteImageBytes > 0),
       assert(maxDecodedImageDimension > 0),
       assert(maxDecodedImagePixels > 0);

  /// Shorthand for [remoteImages]: true means [HtmlRemoteImagePolicy.allowAll]
  /// (trackers skipped, private networks and bad ports refused), false
  /// means [HtmlRemoteImagePolicy.block]. Ignored when [remoteImages] is set.
  final bool allowRemoteImages;

  /// Which remote images load and how they are fetched. Wins over
  /// [allowRemoteImages].
  final HtmlRemoteImagePolicy? remoteImages;

  /// Content-ID (without the `cid:` prefix or surrounding `<>`) → image bytes.
  final Map<String, Uint8List> inlineAttachments;

  /// Loads `cid:` attachments missing from [inlineAttachments]. Its bytes
  /// are bounded by [maxInlineImageBytes].
  ///
  /// Compared by identity: keep the same function for the same message
  /// (store it, do not create a closure on every build), or every rebuild
  /// of the host starts a new message build.
  final HtmlAttachmentLoader? attachmentLoader;

  /// The absolute `http` or `https` URL relative image sources resolve
  /// against (after the message's own `<base href>`). The result then
  /// follows the remote policy. Null keeps relative sources unavailable.
  final Uri? baseUri;

  /// Maximum decoded size of a data URI or CID attachment accepted in memory.
  final int maxInlineImageBytes;

  /// Maximum response bytes for a remote image on native platforms. The
  /// decompressed size counts.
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

  /// The remote image policy in force: [remoteImages], or the policy
  /// [allowRemoteImages] stands for. While the resolver answers for its
  /// [allowingRemoteImages] variant, the policy has mode
  /// [HtmlRemoteImageMode.allow].
  HtmlRemoteImagePolicy get effectiveRemoteImages {
    final policy =
        remoteImages ??
        (allowRemoteImages
            ? HtmlRemoteImagePolicy.allowAll
            : HtmlRemoteImagePolicy.block);
    return identical(_consenting, this)
        ? policy.copyWith(mode: HtmlRemoteImageMode.allow)
        : policy;
  }

  /// The resolver answering for its [allowingRemoteImages] variant right
  /// now (resolution is synchronous).
  static DefaultHtmlImageResolver? _consenting;

  /// A variant that loads remote images: [effectiveRemoteImages] with mode
  /// [HtmlRemoteImageMode.allow], keeping every other rule (https only,
  /// blocked hosts, private networks, trackers, the proxy and the byte
  /// cache).
  ///
  /// For a [DefaultHtmlImageResolver] it is a [copyWith] copy. A subclass
  /// keeps its overrides: its variant answers through the subclass itself,
  /// with the policy in mode allow while it does.
  @override
  DefaultHtmlImageResolver allowingRemoteImages() {
    if (runtimeType == DefaultHtmlImageResolver) {
      return copyWith(
        allowRemoteImages: true,
        remoteImages: effectiveRemoteImages.copyWith(
          mode: HtmlRemoteImageMode.allow,
        ),
      );
    }
    return _ConsentingSubclassResolver(this);
  }

  @override
  bool get cachesResolutions => true;

  /// A copy with the given fields replaced. The `clear…` flags reset the
  /// nullable fields to null.
  DefaultHtmlImageResolver copyWith({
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
  }) => DefaultHtmlImageResolver(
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

  /// The request [resolveRequest] is answering, so that [resolve] (which a
  /// subclass may override and call through `super`) still sees its kind,
  /// declared size and visibility.
  static HtmlImageRequest? _active;

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final previous = _active;
    _active = request;
    try {
      return resolve(request.src, request.attributes);
    } finally {
      _active = previous;
    }
  }

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    final active = _active;
    _active = null;
    final value = htmlImageSourceForLoading(src);
    final request = active != null && identical(active.attributes, attributes)
        ? (active.src == value ? active : active.copyWith(src: value))
        : HtmlImageRequest(src: value, attributes: attributes);
    return _resolve(request);
  }

  HtmlImageResolution _resolve(HtmlImageRequest request) {
    final value = request.src;
    if (value.isEmpty) return const HtmlImageResolution.unavailable();

    final scheme = request.scheme;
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
        if (bytes != null) {
          return bytes.length > maxInlineImageBytes
              ? const HtmlImageResolution.unavailable()
              : HtmlImageResolution.image(
                  _bounded(
                    HtmlAttachmentImage(
                      id,
                      bytes: bytes,
                      maxBytes: maxInlineImageBytes,
                    ),
                  ),
                );
        }
        final loader = attachmentLoader;
        return loader == null || id.isEmpty
            ? const HtmlImageResolution.unavailable()
            : HtmlImageResolution.image(
                _bounded(
                  HtmlAttachmentImage(
                    id,
                    loader: loader,
                    maxBytes: maxInlineImageBytes,
                  ),
                ),
              );
      case 'http':
      case 'https':
        return _resolveRemote(request, Uri.tryParse(value));
      case null:
        // A relative source: the document base first, then the host's.
        final base = _httpBase(request.documentBaseUri) ?? _httpBase(baseUri);
        if (base == null) return const HtmlImageResolution.unavailable();
        final Uri resolved;
        try {
          resolved = base.resolve(value);
        } on FormatException {
          return const HtmlImageResolution.unavailable();
        }
        final absolute = htmlImageSourceForLoading(resolved.toString());
        return _resolveRemote(
          request.copyWith(src: absolute),
          Uri.tryParse(absolute),
        );
      default:
        return const HtmlImageResolution.unavailable();
    }
  }

  static Uri? _httpBase(Uri? uri) =>
      uri != null &&
          uri.hasAuthority &&
          (uri.scheme == 'http' || uri.scheme == 'https')
      ? uri
      : null;

  /// The policy's decision for a remote image, in the documented order. No
  /// I/O and no DNS happen here.
  HtmlImageResolution _resolveRemote(HtmlImageRequest request, Uri? parsed) {
    final decision = parsed == null
        ? null
        : htmlDecideRemoteSource(
            effectiveRemoteImages,
            parsed,
            imageRequest: request,
          );
    if (decision == null) return const HtmlImageResolution.unavailable();
    if (decision.blockReason case final reason?) {
      return HtmlImageResolution.blocked(reason);
    }
    return HtmlImageResolution.image(
      _bounded(
        remoteImageProvider(
          decision.fetch!,
          original: decision.original!,
          transport: decision.transport!,
          maxBytes: maxRemoteImageBytes,
        ),
      ),
    );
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
        other.remoteImages == remoteImages &&
        other.attachmentLoader == attachmentLoader &&
        other.baseUri == baseUri &&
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
    remoteImages,
    attachmentLoader,
    baseUri,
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

/// Bounded LRU storage for resolutions, keyed by the whole request. Never
/// shared across documents or resolvers, so an image consent or CID-map
/// change cannot reuse a result prepared under another policy. Providers
/// themselves compare by value (a data URI by its text), so the image cache
/// is shared across documents.
class _DocumentImageResolver extends HtmlImageResolver {
  _DocumentImageResolver(this.delegate);

  final HtmlImageResolver delegate;
  final _cache = <HtmlImageRequest, ({HtmlImageResolution value, int bytes})>{};
  static const _maxBytes = 10 * 1024 * 1024;
  static const _maxEntries = 256;
  int _bytes = 0;

  @override
  bool get cachesResolutions => false;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      resolveRequest(
        HtmlImageRequest(
          src: htmlImageSourceForLoading(src),
          attributes: attributes,
        ),
      );

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final cached = _cache.remove(request);
    if (cached != null) {
      _cache[request] = cached;
      return cached.value;
    }
    final result = delegate.resolveRequest(request);
    var cost = request.src.length * 2 + 128;
    for (final MapEntry(:key, :value) in request.attributes.entries) {
      cost += (key.length + value.length) * 2;
    }
    if (cost <= _maxBytes) {
      while (_cache.isNotEmpty &&
          (_bytes + cost > _maxBytes || _cache.length >= _maxEntries)) {
        _bytes -= _cache.remove(_cache.keys.first)!.bytes;
      }
      _cache[request] = (value: result, bytes: cost);
      _bytes += cost;
    }
    return result;
  }

  @override
  Future<HtmlImageBytes?> loadBytes(HtmlImageRequest request) =>
      delegate.loadBytes(request);
}

/// The [DefaultHtmlImageResolver.allowingRemoteImages] variant of a
/// subclass: its fields describe the consenting policy, and it answers
/// through the subclass [inner], so the subclass's overrides keep
/// applying, with [inner]'s policy in mode allow while it does.
final class _ConsentingSubclassResolver extends DefaultHtmlImageResolver {
  _ConsentingSubclassResolver(this.inner)
    : super(
        allowRemoteImages: true,
        remoteImages: inner.effectiveRemoteImages.copyWith(
          mode: HtmlRemoteImageMode.allow,
        ),
        inlineAttachments: inner.inlineAttachments,
        attachmentLoader: inner.attachmentLoader,
        baseUri: inner.baseUri,
        maxInlineImageBytes: inner.maxInlineImageBytes,
        maxRemoteImageBytes: inner.maxRemoteImageBytes,
        maxDecodedImageDimension: inner.maxDecodedImageDimension,
        maxDecodedImagePixels: inner.maxDecodedImagePixels,
        decodeAtLayoutSize: inner.decodeAtLayoutSize,
      );

  /// The subclass that answers.
  final DefaultHtmlImageResolver inner;

  T _consenting<T>(T Function() answer) {
    final previous = DefaultHtmlImageResolver._consenting;
    DefaultHtmlImageResolver._consenting = inner;
    try {
      return answer();
    } finally {
      DefaultHtmlImageResolver._consenting = previous;
    }
  }

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      _consenting(() => inner.resolve(src, attributes));

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) =>
      _consenting(() => inner.resolveRequest(request));

  @override
  Future<HtmlImageBytes?> loadBytes(HtmlImageRequest request) =>
      _consenting(() => inner.loadBytes(request));

  @override
  bool get cachesResolutions => inner.cachesResolutions;

  @override
  DefaultHtmlImageResolver allowingRemoteImages() => this;

  @override
  bool operator ==(Object other) =>
      other is _ConsentingSubclassResolver && other.inner == inner;

  @override
  int get hashCode => Object.hash(_ConsentingSubclassResolver, inner);
}

/// A shared policy decision for an image or a font URL. A null decision
/// means the source was unavailable. A refusal carries only its reason.
@internal
class HtmlRemoteSourceDecision {
  const HtmlRemoteSourceDecision.allowed(
    this.original,
    this.fetch,
    this.transport,
  ) : blockReason = null;

  const HtmlRemoteSourceDecision.blocked(this.blockReason)
    : original = null,
      fetch = null,
      transport = null;

  final Uri? original;
  final Uri? fetch;
  final HtmlImageTransport? transport;
  final HtmlImageBlockReason? blockReason;
}

/// Decides whether a known HTTP(S) source can be requested, with no I/O.
/// Images supply their original request for tracker detection and rewriting.
@internal
HtmlRemoteSourceDecision? htmlDecideRemoteSource(
  HtmlRemoteImagePolicy policy,
  Uri input, {
  HtmlImageRequest? imageRequest,
}) {
  var uri = input;
  if (!uri.hasAuthority ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  if (policy.httpsOnly && uri.scheme == 'http') {
    uri = Uri(
      scheme: 'https',
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.hasPort && uri.port != 80 ? uri.port : null,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
      fragment: uri.hasFragment ? uri.fragment : null,
    );
  }
  if (htmlHasBadPort(uri)) {
    return const HtmlRemoteSourceDecision.blocked(
      HtmlImageBlockReason.unsafePort,
    );
  }
  if (policy.blockPrivateNetworks && htmlIsPrivateLiteralHost(uri.host)) {
    return const HtmlRemoteSourceDecision.blocked(
      HtmlImageBlockReason.privateNetwork,
    );
  }
  if (policy.blocksHost(uri.host)) {
    return const HtmlRemoteSourceDecision.blocked(
      HtmlImageBlockReason.blockedHost,
    );
  }
  if (policy.skipTrackers && (imageRequest?.looksLikeTracker ?? false)) {
    return const HtmlRemoteSourceDecision.blocked(HtmlImageBlockReason.tracker);
  }
  switch (policy.mode) {
    case HtmlRemoteImageMode.block:
      return const HtmlRemoteSourceDecision.blocked(
        HtmlImageBlockReason.remoteContent,
      );
    case HtmlRemoteImageMode.allowListed:
      if (!policy.trustsSender && !policy.allowsHost(uri.host)) {
        return const HtmlRemoteSourceDecision.blocked(
          HtmlImageBlockReason.notAllowListed,
        );
      }
    case HtmlRemoteImageMode.allow:
      break;
  }
  var fetch = uri;
  String? exemptHost;
  final rewriter = policy.urlRewriter;
  if (rewriter != null) {
    final rewritten = rewriter.rewrite(
      uri,
      imageRequest ?? HtmlImageRequest(src: input.toString()),
    );
    if (rewritten == null ||
        !rewritten.hasAuthority ||
        (rewritten.scheme != 'http' && rewritten.scheme != 'https')) {
      return const HtmlRemoteSourceDecision.blocked(
        HtmlImageBlockReason.refused,
      );
    }
    fetch = rewritten;
    exemptHost = htmlNormalizeHost(rewritten.host);
  }
  return HtmlRemoteSourceDecision.allowed(
    uri,
    fetch,
    HtmlImageTransport.of(policy, exemptHost: exemptHost),
  );
}

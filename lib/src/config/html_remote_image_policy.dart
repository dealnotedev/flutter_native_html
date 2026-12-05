import 'package:flutter/foundation.dart';

import '../images/network_address.dart';
import 'html_image_request.dart';

/// Which remote (`http`/`https`) images an [HtmlRemoteImagePolicy] lets load.
enum HtmlRemoteImageMode {
  /// No remote image loads: the privacy default of mail clients until the
  /// reader asks to load images.
  block,

  /// Every remote image the other rules allow loads.
  allow,

  /// Only images from [HtmlRemoteImagePolicy.allowedHosts], or every image
  /// of a message from one of [HtmlRemoteImagePolicy.trustedSenders], loads.
  allowListed,
}

/// How the built-in image resolver fetches allowed remote images.
enum HtmlRemoteImageTransport {
  /// The Dart HTTP client enforces the policy's transport options, including
  /// DNS and redirect checks and the encoded response size limit.
  nativeHttp,

  /// The browser manages the request, redirects and caching. The renderer
  /// applies its initial URL policy before handing the URL to the browser.
  browser,
}

/// Rewrites the URL a remote image is fetched from, for example to route it
/// through an image proxy ([HtmlImageProxy]).
///
/// The policy's allow lists, blocked hosts and tracker rule are evaluated on
/// the original URL; when an image is rewritten, the device never contacts or
/// resolves the original host. Implementations should have value equality,
/// since the policy (and the render configuration holding it) compares them
/// with `==`.
abstract class HtmlImageUrlRewriter {
  /// Const constructor for subclasses.
  const HtmlImageUrlRewriter();

  /// The URL to fetch instead of [source], or null to refuse the image
  /// (it is then blocked with `HtmlImageBlockReason.refused`).
  Uri? rewrite(Uri source, HtmlImageRequest request);
}

/// Routes remote images through an image proxy, as Gmail and Apple Mail
/// Privacy Protection do: the sender's server sees the proxy, not the
/// reader's address, and the proxy can strip cookies and cache images.
///
/// The fetched URL is [endpoint] with `parameter=<original URL>` and
/// [parameters] added to its query.
@immutable
class HtmlImageProxy implements HtmlImageUrlRewriter {
  /// A proxy at [endpoint] receiving the original URL in [parameter].
  const HtmlImageProxy(
    this.endpoint, {
    this.parameter = 'url',
    this.parameters = const {},
  });

  /// The proxy's URL. Its own query parameters are kept.
  final Uri endpoint;

  /// The query parameter carrying the original URL.
  final String parameter;

  /// Extra query parameters, for example a signature or a size hint.
  final Map<String, String> parameters;

  @override
  Uri? rewrite(Uri source, HtmlImageRequest request) => endpoint.replace(
    queryParameters: {
      ...endpoint.queryParametersAll,
      ...parameters,
      parameter: source.toString(),
    },
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlImageProxy &&
      other.endpoint == endpoint &&
      other.parameter == parameter &&
      mapEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(
    endpoint,
    parameter,
    Object.hashAllUnordered(
      parameters.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// A persistent (for example on-disk) cache of remote image bytes, provided
/// by the host. The package never writes to disk itself.
///
/// It is consulted only after the policy has allowed an image, keyed by the
/// URL actually fetched (after any [HtmlImageUrlRewriter]), and written only
/// for `200` responses without `Cache-Control: no-store`. Native platforms
/// only.
abstract class HtmlImageByteCache {
  /// Const constructor for subclasses.
  const HtmlImageByteCache();

  /// The cached bytes of [url], or null on a miss.
  Future<Uint8List?> read(Uri url);

  /// Stores [bytes] for [url]. [maxAge] comes from the response's
  /// `Cache-Control: max-age`, when it has one.
  Future<void> write(Uri url, Uint8List bytes, {Duration? maxAge});
}

/// Why a remote image failed to load (see [HtmlImageLoadException]).
enum HtmlImageLoadFailure {
  /// The server answered with a status other than 200.
  httpStatus,

  /// The response is larger than the resolver's `maxRemoteImageBytes`.
  tooLarge,

  /// Connecting took longer than `connectionTimeout`, or no bytes arrived
  /// for `idleTimeout`.
  timedOut,

  /// A safety rule refused the request or one of its redirects (see
  /// [HtmlImageLoadException.blockReason]).
  blocked,

  /// The server redirected more than `maxRedirects` times.
  redirectLimit,

  /// The response had no body.
  emptyBody,

  /// The bytes are not an image the platform can decode.
  undecodable,

  /// The connection failed: the host name did not resolve, the connection
  /// was refused or reset, or the TLS handshake failed
  /// ([HtmlImageLoadException.message] has the details).
  connectionFailed,
}

/// A remote image that could not be loaded. Every network failure of the
/// package's remote images is one of these.
class HtmlImageLoadException implements Exception {
  /// Describes a failed load.
  const HtmlImageLoadException(
    this.failure, {
    this.uri,
    this.statusCode,
    this.blockReason,
    this.message,
  });

  /// What went wrong.
  final HtmlImageLoadFailure failure;

  /// The URL being fetched when the load failed (a redirect target, say).
  final Uri? uri;

  /// The HTTP status, for [HtmlImageLoadFailure.httpStatus].
  final int? statusCode;

  /// The rule that refused the load, for [HtmlImageLoadFailure.blocked].
  final HtmlImageBlockReason? blockReason;

  /// A diagnostic detail, if any.
  final String? message;

  @override
  String toString() =>
      'HtmlImageLoadException(${failure.name}'
      '${statusCode == null ? '' : ', status $statusCode'}'
      '${blockReason == null ? '' : ', ${blockReason!.name}'}'
      '${message == null ? '' : ', $message'}, $uri)';
}

/// Decides which remote (`http`/`https`) images a message may load, and how
/// they are fetched.
///
/// Set it as `DefaultHtmlImageResolver.remoteImages`. Every decision is made
/// before any network or DNS activity, in this order:
///
/// 1. relative sources are resolved against the document's or the
///    resolver's base URL; [httpsOnly] upgrades `http:` to `https:`;
/// 2. a port on the Fetch standard's bad-port list is refused
///    (`HtmlImageBlockReason.unsafePort`);
/// 3. with [blockPrivateNetworks], a literal loopback, private, link-local,
///    unspecified or multicast host (and the names `localhost`, `*.local`,
///    `*.home.arpa`, `*.internal`) is refused, like Chrome's Private Network
///    Access does for public pages (`privateNetwork`);
/// 4. a [blockedHosts] match is refused (`blockedHost`);
/// 5. with [skipTrackers], a tracking pixel
///    ([HtmlImageRequest.looksLikeTracker]) is refused in every mode
///    (`tracker`); it still takes its declared box;
/// 6. [mode] [HtmlRemoteImageMode.block] refuses the rest
///    (`remoteContent`), and [HtmlRemoteImageMode.allowListed] refuses
///    images whose host is not in [allowedHosts] unless the message's
///    [sender] is one of the [trustedSenders] (`notAllowListed`), like
///    Thunderbird's per-sender remote content exceptions;
/// 7. a [urlRewriter] that returns null refuses the image (`refused`);
///    otherwise the image is fetched from the rewritten URL, as Gmail's image
///    proxy does.
///
/// On native platforms the package fetches allowed images itself through one
/// shared `HttpClient` per transport setting: without cookies, `Referer` or
/// `Accept-Language`, following at most [maxRedirects] redirects (each hop is
/// checked again: no `https` to `http`, no bad port, no blocked or private
/// host), resolving each host once and refusing it when any address is
/// non-public, and pinning the connection to a vetted address so a DNS
/// rebinding cannot reach the local network. The rewriter's own endpoint
/// host is exempt from the private-network check (the host app chose it);
/// its redirects are not.
///
/// The shared client is created through the app's `HttpOverrides`, so its
/// proxy (`findProxy`, by default the `http_proxy` environment) applies:
/// through a proxy the client tunnels `https` itself, with the overrides'
/// `SecurityContext` and `badCertificateCallback`, and the host is still
/// refused when it resolves locally to a non-public address (the proxy
/// resolves a host that does not). [trustedCertificates], [trustSystemRoots]
/// and [onBadCertificate] configure both pinned and client-secured TLS.
/// With the defaults, pins verify against `SecurityContext.defaultContext`,
/// and client-secured connections keep the existing `HttpOverrides` trust.
///
/// The transport options ([headers], [userAgent], [maxRedirects],
/// [maxConcurrentRequests], [maxConnectionsPerHost], [connectionTimeout],
/// [idleTimeout], [byteCache], the DNS checks and the byte cap) apply on
/// native platforms only. On the web the browser fetches the image (an
/// `<img>` element when the CDN sends no CORS headers) and sends the app's
/// origin as `Referer` unless the host page sets
/// `<meta name="referrer" content="no-referrer">`.
@immutable
class HtmlRemoteImagePolicy {
  /// The transport the built-in resolver uses on the current platform, for
  /// example when choosing whether to require a host-managed image proxy.
  static HtmlRemoteImageTransport get transport => kIsWeb
      ? HtmlRemoteImageTransport.browser
      : HtmlRemoteImageTransport.nativeHttp;

  /// Creates a policy. The defaults block every remote image.
  const HtmlRemoteImagePolicy({
    this.mode = HtmlRemoteImageMode.block,
    this.allowedHosts = const {},
    this.trustedSenders = const {},
    this.sender,
    this.blockedHosts = const {},
    this.httpsOnly = false,
    this.blockPrivateNetworks = true,
    this.skipTrackers = true,
    this.maxRedirects = 5,
    this.maxConcurrentRequests = 6,
    this.maxConnectionsPerHost = 4,
    this.connectionTimeout = const Duration(seconds: 15),
    this.idleTimeout = const Duration(seconds: 15),
    this.headers = const {},
    this.userAgent = defaultUserAgent,
    this.urlRewriter,
    this.byteCache,
    this.pinConnections = true,
    this.trustedCertificates = const [],
    this.trustSystemRoots = true,
    this.onBadCertificate,
  }) : assert(maxRedirects >= 0),
       assert(maxConcurrentRequests >= 1),
       assert(maxConnectionsPerHost >= 1),
       assert(trustSystemRoots || trustedCertificates.length > 0);

  /// Blocks every remote image (the default).
  static const block = HtmlRemoteImagePolicy();

  /// Loads every remote image the safety rules allow (trackers skipped,
  /// private networks and bad ports refused).
  static const allowAll = HtmlRemoteImagePolicy(
    mode: HtmlRemoteImageMode.allow,
  );

  /// The `User-Agent` sent by default: a generic browser token that does not
  /// identify the app.
  static const String defaultUserAgent = 'Mozilla/5.0';

  /// Which remote images load.
  final HtmlRemoteImageMode mode;

  /// Hosts whose images load in [HtmlRemoteImageMode.allowListed] mode.
  ///
  /// Entries are normalized like URL hosts (lower case, punycode, without a
  /// trailing dot). `example.com`, `.example.com` and `*.example.com` all
  /// match `example.com` and its subdomains. IP literals match exactly.
  /// Ports are ignored.
  final Set<String> allowedHosts;

  /// Senders whose messages load every remote image in
  /// [HtmlRemoteImageMode.allowListed] mode.
  ///
  /// An entry is a full address (`news@example.com`, compared exactly and
  /// case-insensitively) or a domain (`example.com` or `@example.com`),
  /// which matches the sender's domain and its subdomains. Internationalized
  /// domains are compared in punycode.
  final Set<String> trustedSenders;

  /// The address of the message's sender, matched against
  /// [trustedSenders].
  ///
  /// Pass it only when the client trusts the `From` address (for example
  /// when it is DMARC-aligned): a forged `From` would otherwise unlock the
  /// images of a trusted sender.
  final String? sender;

  /// Hosts whose images never load, in every mode. Patterns work like
  /// [allowedHosts]. Also applied to every redirect.
  final Set<String> blockedHosts;

  /// Whether images are fetched over `https` only: `http:` sources are
  /// upgraded (an explicit `:80` is dropped), and a redirect to `http` fails.
  final bool httpsOnly;

  /// Whether hosts on the loopback, private, link-local or otherwise
  /// non-public networks are refused (see the class documentation).
  final bool blockPrivateNetworks;

  /// Whether tracking pixels ([HtmlImageRequest.looksLikeTracker]) are never
  /// requested, in every mode. A skipped tracker lays out exactly like the
  /// loaded image (its declared box, painting nothing).
  final bool skipTrackers;

  /// How many redirects a remote image may follow. Native platforms only.
  final int maxRedirects;

  /// How many remote images are fetched at once. Native platforms only.
  final int maxConcurrentRequests;

  /// How many connections are opened to one host. Native platforms only.
  final int maxConnectionsPerHost;

  /// How long connecting to a server may take; must be positive. Native
  /// platforms only.
  final Duration connectionTimeout;

  /// How long a response may send no bytes before it is abandoned (must be
  /// positive). A slow
  /// but steady download (a large GIF) is never cut off. Native platforms
  /// only.
  final Duration idleTimeout;

  /// Extra request headers (for example an authorization token for the
  /// host's own image proxy). They are dropped once a redirect leaves the
  /// first request's host. `Host`, `Content-Length`, `Connection` and
  /// `Transfer-Encoding` are ignored. Native platforms only.
  final Map<String, String> headers;

  /// The `User-Agent` header. Native platforms only.
  final String userAgent;

  /// Rewrites the fetched URL, for example through an [HtmlImageProxy].
  final HtmlImageUrlRewriter? urlRewriter;

  /// The host's persistent cache of image bytes. Native platforms only.
  final HtmlImageByteCache? byteCache;

  /// Whether [blockPrivateNetworks] pins each direct connection to an
  /// address it checked (the default), so that a DNS answer that changes
  /// between the check and the connection (DNS rebinding) cannot reach the
  /// local network. Trust for a pinned connection is set with
  /// [trustedCertificates], [trustSystemRoots] and [onBadCertificate].
  ///
  /// With false, image hosts are connected by name through the app's
  /// `HttpClient` (its `HttpOverrides` apply in full) after the same check
  /// of their addresses, which leaves that DNS rebinding window open.
  /// Native platforms only.
  final bool pinConnections;

  /// Additional trusted roots for image connections, each in PEM format.
  /// Native platforms only.
  final List<String> trustedCertificates;

  /// Whether the system's trusted roots are used. Provide at least one
  /// [trustedCertificates] entry when this is false. Native platforms only.
  final bool trustSystemRoots;

  /// Decides whether to accept a certificate that failed verification.
  /// Keep a stable callback when rebuilding the policy. Native platforms only.
  final HtmlImageCertificateCallback? onBadCertificate;

  /// Whether [host] matches [blockedHosts].
  bool blocksHost(String host) => htmlHostMatches(host, blockedHosts);

  /// Whether [host] matches [allowedHosts].
  bool allowsHost(String host) => htmlHostMatches(host, allowedHosts);

  /// Whether [sender] is one of the [trustedSenders].
  bool get trustsSender {
    final address = sender?.trim();
    if (address == null || address.isEmpty) return false;
    final at = address.lastIndexOf('@');
    final local = at < 0 ? '' : address.substring(0, at).toLowerCase();
    final domain = htmlNormalizeHost(
      at < 0 ? address : address.substring(at + 1),
    );
    for (final raw in trustedSenders) {
      final entry = raw.trim();
      if (entry.isEmpty) continue;
      final entryAt = entry.lastIndexOf('@');
      if (entryAt > 0) {
        if (at < 0) continue;
        final entryLocal = entry.substring(0, entryAt).toLowerCase();
        final entryDomain = htmlNormalizeHost(entry.substring(entryAt + 1));
        if (entryLocal == local && entryDomain == domain) return true;
        continue;
      }
      final pattern = htmlNormalizeHost(
        entryAt == 0 ? entry.substring(1) : entry,
      );
      if (pattern.isEmpty) continue;
      if (domain == pattern || domain.endsWith('.$pattern')) return true;
    }
    return false;
  }

  /// A copy with the given fields replaced. The `clear…` flags reset the
  /// nullable fields to null.
  HtmlRemoteImagePolicy copyWith({
    HtmlRemoteImageMode? mode,
    Set<String>? allowedHosts,
    Set<String>? trustedSenders,
    String? sender,
    bool clearSender = false,
    Set<String>? blockedHosts,
    bool? httpsOnly,
    bool? blockPrivateNetworks,
    bool? skipTrackers,
    int? maxRedirects,
    int? maxConcurrentRequests,
    int? maxConnectionsPerHost,
    Duration? connectionTimeout,
    Duration? idleTimeout,
    Map<String, String>? headers,
    String? userAgent,
    HtmlImageUrlRewriter? urlRewriter,
    bool clearUrlRewriter = false,
    HtmlImageByteCache? byteCache,
    bool clearByteCache = false,
    bool? pinConnections,
    List<String>? trustedCertificates,
    bool? trustSystemRoots,
    HtmlImageCertificateCallback? onBadCertificate,
    bool clearOnBadCertificate = false,
  }) => HtmlRemoteImagePolicy(
    mode: mode ?? this.mode,
    allowedHosts: allowedHosts ?? this.allowedHosts,
    trustedSenders: trustedSenders ?? this.trustedSenders,
    sender: clearSender ? null : sender ?? this.sender,
    blockedHosts: blockedHosts ?? this.blockedHosts,
    httpsOnly: httpsOnly ?? this.httpsOnly,
    blockPrivateNetworks: blockPrivateNetworks ?? this.blockPrivateNetworks,
    skipTrackers: skipTrackers ?? this.skipTrackers,
    maxRedirects: maxRedirects ?? this.maxRedirects,
    maxConcurrentRequests: maxConcurrentRequests ?? this.maxConcurrentRequests,
    maxConnectionsPerHost: maxConnectionsPerHost ?? this.maxConnectionsPerHost,
    connectionTimeout: connectionTimeout ?? this.connectionTimeout,
    idleTimeout: idleTimeout ?? this.idleTimeout,
    headers: headers ?? this.headers,
    userAgent: userAgent ?? this.userAgent,
    urlRewriter: clearUrlRewriter ? null : urlRewriter ?? this.urlRewriter,
    byteCache: clearByteCache ? null : byteCache ?? this.byteCache,
    pinConnections: pinConnections ?? this.pinConnections,
    trustedCertificates: trustedCertificates ?? this.trustedCertificates,
    trustSystemRoots: trustSystemRoots ?? this.trustSystemRoots,
    onBadCertificate: clearOnBadCertificate
        ? null
        : onBadCertificate ?? this.onBadCertificate,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HtmlRemoteImagePolicy &&
          other.mode == mode &&
          setEquals(other.allowedHosts, allowedHosts) &&
          setEquals(other.trustedSenders, trustedSenders) &&
          other.sender == sender &&
          setEquals(other.blockedHosts, blockedHosts) &&
          other.httpsOnly == httpsOnly &&
          other.blockPrivateNetworks == blockPrivateNetworks &&
          other.skipTrackers == skipTrackers &&
          other.maxRedirects == maxRedirects &&
          other.maxConcurrentRequests == maxConcurrentRequests &&
          other.maxConnectionsPerHost == maxConnectionsPerHost &&
          other.connectionTimeout == connectionTimeout &&
          other.idleTimeout == idleTimeout &&
          mapEquals(other.headers, headers) &&
          other.userAgent == userAgent &&
          other.urlRewriter == urlRewriter &&
          other.byteCache == byteCache &&
          other.pinConnections == pinConnections &&
          listEquals(other.trustedCertificates, trustedCertificates) &&
          other.trustSystemRoots == trustSystemRoots &&
          other.onBadCertificate == onBadCertificate;

  @override
  int get hashCode => Object.hash(
    mode,
    Object.hashAllUnordered(allowedHosts),
    Object.hashAllUnordered(trustedSenders),
    sender,
    Object.hashAllUnordered(blockedHosts),
    httpsOnly,
    blockPrivateNetworks,
    skipTrackers,
    maxRedirects,
    maxConcurrentRequests,
    maxConnectionsPerHost,
    connectionTimeout,
    idleTimeout,
    Object.hashAllUnordered(
      headers.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    userAgent,
    urlRewriter,
    byteCache,
    pinConnections,
    Object.hash(
      Object.hashAll(trustedCertificates),
      trustSystemRoots,
      onBadCertificate,
    ),
  );

  @override
  String toString() =>
      'HtmlRemoteImagePolicy(${mode.name}'
      '${allowedHosts.isEmpty ? '' : ', allowedHosts: $allowedHosts'}'
      '${blockedHosts.isEmpty ? '' : ', blockedHosts: $blockedHosts'}'
      '${httpsOnly ? ', httpsOnly' : ''}'
      '${urlRewriter == null ? '' : ', rewriter: $urlRewriter'}'
      '${trustedCertificates.isEmpty && trustSystemRoots && onBadCertificate == null ? '' : ', tls'})';
}

/// Verifies a failed certificate for an image connection. Return true only
/// when the certificate for [host] and [port] is trusted by the app.
typedef HtmlImageCertificateCallback =
    bool Function(HtmlImageCertificate certificate, String host, int port);

/// A peer's certificate as seen by the native image transport.
@immutable
class HtmlImageCertificate {
  /// Creates the certificate description.
  const HtmlImageCertificate({
    required this.der,
    required this.pem,
    required this.subject,
    required this.issuer,
    required this.startValidity,
    required this.endValidity,
  });

  /// The certificate's DER-encoded bytes.
  final Uint8List der;

  /// The certificate in PEM format.
  final String pem;

  /// The identity the certificate names.
  final String subject;

  /// The certificate's issuer.
  final String issuer;

  /// The beginning of the certificate's validity.
  final DateTime startValidity;

  /// The end of the certificate's validity.
  final DateTime endValidity;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageCertificate && listEquals(der, other.der);

  @override
  int get hashCode => Object.hashAll(der);
}

import 'package:flutter/foundation.dart';

import '../config/html_remote_image_policy.dart';

/// The transport settings of one remote image fetch, taken from its
/// [HtmlRemoteImagePolicy]. Part of the remote provider's cache key, so
/// images fetched under different settings never share a result.
@immutable
class HtmlImageTransport {
  const HtmlImageTransport({
    this.userAgent = HtmlRemoteImagePolicy.defaultUserAgent,
    this.headers = const {},
    this.connectionTimeout = const Duration(seconds: 15),
    this.idleTimeout = const Duration(seconds: 15),
    this.maxRedirects = 5,
    this.maxConcurrentRequests = 6,
    this.maxConnectionsPerHost = 4,
    this.httpsOnly = false,
    this.blockPrivateNetworks = true,
    this.blockedHosts = const {},
    this.byteCache,
    this.exemptHost,
    this.pinConnections = true,
    this.tls = const HtmlImageTlsSettings(),
  });

  /// The settings of [policy]. [exemptHost] is the host of the URL
  /// rewriter's endpoint, which the private-network check skips.
  factory HtmlImageTransport.of(
    HtmlRemoteImagePolicy policy, {
    String? exemptHost,
  }) => HtmlImageTransport(
    userAgent: policy.userAgent,
    headers: policy.headers,
    connectionTimeout: policy.connectionTimeout,
    idleTimeout: policy.idleTimeout,
    maxRedirects: policy.maxRedirects,
    maxConcurrentRequests: policy.maxConcurrentRequests,
    maxConnectionsPerHost: policy.maxConnectionsPerHost,
    httpsOnly: policy.httpsOnly,
    blockPrivateNetworks: policy.blockPrivateNetworks,
    blockedHosts: policy.blockedHosts,
    byteCache: policy.byteCache,
    exemptHost: exemptHost,
    pinConnections: policy.pinConnections,
    tls: HtmlImageTlsSettings(
      trustedCertificates: List.unmodifiable(policy.trustedCertificates),
      trustSystemRoots: policy.trustSystemRoots,
      onBadCertificate: policy.onBadCertificate,
    ),
  );

  final String userAgent;
  final Map<String, String> headers;
  final Duration connectionTimeout;
  final Duration idleTimeout;
  final int maxRedirects;
  final int maxConcurrentRequests;
  final int maxConnectionsPerHost;
  final bool httpsOnly;
  final bool blockPrivateNetworks;
  final Set<String> blockedHosts;
  final HtmlImageByteCache? byteCache;
  final String? exemptHost;

  /// See [HtmlRemoteImagePolicy.pinConnections].
  final bool pinConnections;

  final HtmlImageTlsSettings tls;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageTransport &&
      other.userAgent == userAgent &&
      mapEquals(other.headers, headers) &&
      other.connectionTimeout == connectionTimeout &&
      other.idleTimeout == idleTimeout &&
      other.maxRedirects == maxRedirects &&
      other.maxConcurrentRequests == maxConcurrentRequests &&
      other.maxConnectionsPerHost == maxConnectionsPerHost &&
      other.httpsOnly == httpsOnly &&
      other.blockPrivateNetworks == blockPrivateNetworks &&
      setEquals(other.blockedHosts, blockedHosts) &&
      other.byteCache == byteCache &&
      other.exemptHost == exemptHost &&
      other.pinConnections == pinConnections &&
      other.tls == tls;

  @override
  int get hashCode => Object.hash(
    userAgent,
    Object.hashAllUnordered(
      headers.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    connectionTimeout,
    idleTimeout,
    maxRedirects,
    maxConcurrentRequests,
    maxConnectionsPerHost,
    httpsOnly,
    blockPrivateNetworks,
    Object.hashAllUnordered(blockedHosts),
    byteCache,
    exemptHost,
    pinConnections,
    tls,
  );
}

/// The TLS options that must match when reusing a connection or result.
@immutable
class HtmlImageTlsSettings {
  const HtmlImageTlsSettings({
    this.trustedCertificates = const [],
    this.trustSystemRoots = true,
    this.onBadCertificate,
  });

  final List<String> trustedCertificates;
  final bool trustSystemRoots;
  final HtmlImageCertificateCallback? onBadCertificate;

  bool get isDefault =>
      trustedCertificates.isEmpty &&
      trustSystemRoots &&
      onBadCertificate == null;

  @override
  bool operator ==(Object other) =>
      other is HtmlImageTlsSettings &&
      listEquals(other.trustedCertificates, trustedCertificates) &&
      other.trustSystemRoots == trustSystemRoots &&
      other.onBadCertificate == onBadCertificate;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(trustedCertificates),
    trustSystemRoots,
    onBadCertificate,
  );
}

/// The error a cancelled fetch completes with. It never reaches the host:
/// the image that asked for it is gone.
class HtmlImageFetchCancelled implements Exception {
  const HtmlImageFetchCancelled();

  @override
  String toString() => 'HtmlImageFetchCancelled';
}

import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../config/html_image_request.dart';
import '../config/html_remote_image_policy.dart';
import 'encoded_image_cache.dart';
import 'image_transport.dart';
import 'network_address.dart';

/// Resolves a host name to its addresses.
typedef HtmlImageLookup = Future<List<InternetAddress>> Function(String host);

Future<List<InternetAddress>> _systemLookup(String host) =>
    InternetAddress.lookup(host);

/// The DNS lookup of the remote image transport. Tests replace it so that
/// no real lookup happens.
@visibleForTesting
HtmlImageLookup debugHtmlImageLookup = _systemLookup;

/// Maps an address after vetting it, for loopback TLS tests.
@visibleForTesting
InternetAddress Function(InternetAddress vetted)? debugHtmlImageConnectAddress;

/// Connects to the first of [targets] that accepts a connection on [port],
/// as the transport's vetted connections do. For tests.
@visibleForTesting
Future<Socket> debugHtmlImageConnectAny(
  List<InternetAddress> targets,
  int port,
) => _ConnectAttempt(targets, port).socket;

/// Closes the shared clients and clears the transport's queues and caches.
@visibleForTesting
void debugResetHtmlImageNetwork() {
  _HtmlImageNetwork.instance.reset();
  HtmlEncodedImageCache.instance.clear();
}

/// How many shared HTTP clients exist (for tests).
@visibleForTesting
int get debugHtmlImageClientCount => _HtmlImageNetwork.instance._clients.length;

/// The largest number of requests that were open at once since the last
/// [debugResetHtmlImageNetwork] (for tests).
@visibleForTesting
int get debugHtmlImagePeakActiveRequests =>
    _HtmlImageNetwork.instance._peakActive;

/// The fetches in flight or queued, with whether each is retained by no
/// view (for tests).
@visibleForTesting
List<({Uri uri, bool pinned, int scopes})> get debugHtmlImageFetches => [
  for (final entry in _HtmlImageNetwork.instance._entries.values)
    (uri: entry.uri, pinned: entry.pinned, scopes: entry.scopes.length),
];

/// Fetches the remote image [uri] under [transport], at most [maxBytes]
/// long. Concurrent fetches of one URL with equal settings share one
/// request. A fetch started for a view's [scope] is cancelled when every
/// scope interested in it is released before it completes; a fetch without
/// a scope is never cancelled unless [join] is set, in which case it only
/// joins a fetch in flight (starting a fetch of its own otherwise).
Future<HtmlEncodedImage> htmlFetchRemoteImage(
  Uri uri,
  HtmlImageTransport transport,
  int maxBytes, {
  Object? scope,
  bool join = false,
  void Function(int received, int? total)? onProgress,
}) => _HtmlImageNetwork.instance.fetch(
  uri,
  transport,
  maxBytes,
  scope: scope,
  join: join,
  onProgress: onProgress,
);

/// Adds [scope] and [onProgress] to the fetch of [uri] in flight, if any.
/// Returns whether one was in flight.
bool htmlJoinRemoteImage(
  Uri uri,
  HtmlImageTransport transport,
  int maxBytes, {
  Object? scope,
  void Function(int received, int? total)? onProgress,
}) => _HtmlImageNetwork.instance.join(
  (uri, transport, maxBytes),
  scope: scope,
  onProgress: onProgress,
);

/// Releases every fetch [scope] retained (a disposed view): fetches no
/// other scope wants are aborted, or dropped from the queue.
void htmlReleaseImageScope(Object scope) =>
    _HtmlImageNetwork.instance.releaseScope(scope);

/// Moves a queued fetch to the front of its queue (an image near the
/// viewport).
void htmlPrioritizeRemoteImage(
  Uri uri,
  HtmlImageTransport transport,
  int maxBytes,
) => _HtmlImageNetwork.instance.prioritize((uri, transport, maxBytes));

typedef _FetchKey = (Uri, HtmlImageTransport, int);
typedef _ClientKey = (
  String,
  Duration,
  int,
  int,
  bool,
  String?,
  bool,
  HtmlImageTlsSettings,
);

enum _State { waiting, queued, active, done }

class _Entry {
  _Entry(this.key);

  final _FetchKey key;
  final completer = Completer<HtmlEncodedImage>();
  final scopes = <Object>{};
  final progress = <void Function(int, int?)>[];
  bool pinned = false;
  _State state = _State.waiting;
  bool cancelled = false;
  HttpClientRequest? request;
  StreamSubscription<List<int>>? subscription;

  /// Ends the body read in flight when the fetch is cancelled.
  VoidCallback? abortBody;
  _Client? client;

  Uri get uri => key.$1;
  HtmlImageTransport get transport => key.$2;
  int get maxBytes => key.$3;
}

class _Client {
  _Client(this.key, this.http, this._newDirect);

  final _ClientKey key;

  /// The client of every request (its connections are vetted when private
  /// networks are blocked).
  final HttpClient http;

  final HttpClient Function() _newDirect;

  /// The client of first requests to the transport's exempt host (the
  /// image proxy the host app chose): connected by name like any
  /// `HttpClient`, so the app's `HttpOverrides` (its `SecurityContext` and
  /// `badCertificateCallback`) apply to it.
  HttpClient get direct => _direct ??= _newDirect();
  HttpClient? _direct;

  void close({bool force = false}) {
    http.close(force: force);
    _direct?.close(force: force);
  }

  final queue = Queue<_Entry>();
  final priority = Queue<_Entry>();
  int active = 0;
  Timer? idle;

  int get maxActive => key.$4;

  /// Whether the client's `findProxy` sent a connection through a proxy.
  bool proxied = false;
}

class _HtmlImageNetwork {
  _HtmlImageNetwork._();

  static final instance = _HtmlImageNetwork._();

  /// A client is closed after this long without requests.
  static const _idleClose = Duration(seconds: 60);

  final _clients = <_ClientKey, _Client>{};
  final _entries = <_FetchKey, _Entry>{};
  final _scopes = <Object, Set<_Entry>>{};
  int _peakActive = 0;

  void reset() {
    for (final entry in List.of(_entries.values)) {
      _cancel(entry);
    }
    _entries.clear();
    _scopes.clear();
    for (final client in _clients.values) {
      client.idle?.cancel();
      client.close(force: true);
    }
    _clients.clear();
    _peakActive = 0;
  }

  Future<HtmlEncodedImage> fetch(
    Uri uri,
    HtmlImageTransport transport,
    int maxBytes, {
    Object? scope,
    bool join = false,
    void Function(int, int?)? onProgress,
  }) {
    final key = (uri, transport, maxBytes);
    var entry = _entries[key];
    final isNew = entry == null;
    if (entry == null) {
      entry = _Entry(key);
      _entries[key] = entry;
      if (scope == null) entry.pinned = true;
    } else if (scope == null && !join) {
      entry.pinned = true;
    }
    if (scope != null) {
      entry.scopes.add(scope);
      (_scopes[scope] ??= {}).add(entry);
    }
    if (onProgress != null) entry.progress.add(onProgress);
    if (isNew) _start(entry);
    return entry.completer.future;
  }

  bool join(
    _FetchKey key, {
    Object? scope,
    void Function(int, int?)? onProgress,
  }) {
    final entry = _entries[key];
    if (entry == null) return false;
    if (scope != null) {
      entry.scopes.add(scope);
      (_scopes[scope] ??= {}).add(entry);
    }
    if (onProgress != null) entry.progress.add(onProgress);
    return true;
  }

  void releaseScope(Object scope) {
    final entries = _scopes.remove(scope);
    if (entries == null) return;
    for (final entry in entries) {
      entry.scopes.remove(scope);
      if (entry.scopes.isEmpty && !entry.pinned && entry.state != _State.done) {
        _cancel(entry);
      }
    }
  }

  void prioritize(_FetchKey key) {
    final entry = _entries[key];
    final client = entry?.client;
    if (entry == null || client == null || entry.state != _State.queued) {
      return;
    }
    if (client.queue.remove(entry)) client.priority.addLast(entry);
  }

  void _cancel(_Entry entry) {
    if (entry.cancelled || entry.state == _State.done) return;
    entry.cancelled = true;
    final client = entry.client;
    if (entry.state == _State.queued && client != null) {
      client.queue.remove(entry);
      client.priority.remove(entry);
    }
    entry.request?.abort(const HtmlImageFetchCancelled());
    unawaited(entry.subscription?.cancel());
    entry.abortBody?.call();
    _finish(entry, error: const HtmlImageFetchCancelled());
  }

  void _finish(
    _Entry entry, {
    HtmlEncodedImage? result,
    Object? error,
    StackTrace? stack,
  }) {
    if (entry.state == _State.done) return;
    entry.state = _State.done;
    if (identical(_entries[entry.key], entry)) _entries.remove(entry.key);
    for (final scope in entry.scopes) {
      _scopes[scope]?.remove(entry);
    }
    entry.progress.clear();
    if (error != null) {
      entry.completer.future.ignore();
      entry.completer.completeError(error, stack);
    } else {
      entry.completer.complete(result);
    }
  }

  Future<void> _start(_Entry entry) async {
    final cache = entry.transport.byteCache;
    if (cache != null) {
      try {
        final hit = await cache.read(entry.uri);
        if (entry.cancelled || entry.state == _State.done) return;
        if (hit != null && hit.isNotEmpty) {
          _finish(entry, result: HtmlEncodedImage(hit, uri: entry.uri));
          return;
        }
      } catch (_) {
        // A failing cache is a miss.
      }
      if (entry.cancelled) return;
    }
    final _Client client;
    try {
      client = _clientFor(entry.transport);
    } catch (error, stack) {
      _finish(entry, error: _networkFailure(error, entry.uri), stack: stack);
      return;
    }
    entry
      ..client = client
      ..state = _State.queued;
    client.idle?.cancel();
    client.idle = null;
    client.queue.addLast(entry);
    _pump(client);
  }

  _Client _clientFor(HtmlImageTransport transport) {
    final pinned = _pins(transport);
    final key = (
      transport.userAgent,
      transport.connectionTimeout,
      transport.maxConnectionsPerHost,
      transport.maxConcurrentRequests,
      transport.blockPrivateNetworks,
      transport.blockPrivateNetworks ? transport.exemptHost : null,
      pinned,
      transport.tls,
    );
    final existing = _clients[key];
    if (existing != null) return existing;
    final context = _securityContext(transport.tls);
    final callback = _certificateCallback(transport.tls.onBadCertificate);
    late final _Client client;
    client = _Client(
      key,
      _newClient(
        transport,
        context: context,
        callback: callback,
        vetted: pinned,
        onProxied: () => client.proxied = true,
      ),
      () => _newClient(
        transport,
        context: context,
        callback: callback,
        vetted: false,
      ),
    );
    return _clients[key] = client;
  }

  /// Whether the connections of [transport] are pinned to vetted addresses.
  static bool _pins(HtmlImageTransport transport) =>
      transport.blockPrivateNetworks && transport.pinConnections;

  static SecurityContext? _securityContext(HtmlImageTlsSettings tls) {
    if (tls.trustSystemRoots && tls.trustedCertificates.isEmpty) return null;
    if (tls.trustedCertificates.isEmpty) {
      throw ArgumentError(
        'trustedCertificates is required without system roots',
      );
    }
    final context = SecurityContext(withTrustedRoots: tls.trustSystemRoots);
    try {
      for (final pem in tls.trustedCertificates) {
        context.setTrustedCertificatesBytes(pem.codeUnits);
      }
    } catch (_) {
      throw ArgumentError(
        'Invalid PEM in HtmlRemoteImagePolicy.trustedCertificates',
      );
    }
    return context;
  }

  static bool Function(X509Certificate, String, int)? _certificateCallback(
    HtmlImageCertificateCallback? callback,
  ) {
    if (callback == null) return null;
    return (certificate, host, port) => callback(
      HtmlImageCertificate(
        der: certificate.der.asUnmodifiableView(),
        pem: certificate.pem,
        subject: certificate.subject,
        issuer: certificate.issuer,
        startValidity: certificate.startValidity,
        endValidity: certificate.endValidity,
      ),
      host,
      port,
    );
  }

  /// A client made through the app's `HttpOverrides` (its proxy, and for
  /// the connections it secures itself its TLS settings). A [vetted] client
  /// opens its connections through [_vettedConnection], or through
  /// [_proxiedConnection] when its `findProxy` names a proxy.
  HttpClient _newClient(
    HtmlImageTransport transport, {
    required SecurityContext? context,
    required bool Function(X509Certificate, String, int)? callback,
    required bool vetted,
    void Function()? onProxied,
  }) {
    final http = HttpClient(context: context)
      ..userAgent = transport.userAgent
      ..connectionTimeout = transport.connectionTimeout
      ..maxConnectionsPerHost = transport.maxConnectionsPerHost
      ..autoUncompress = true;
    if (callback != null) http.badCertificateCallback = callback;
    if (vetted) {
      http.connectionFactory = (url, proxyHost, proxyPort) =>
          proxyHost == null || proxyPort == null
          ? _vettedConnection(
              url,
              transport.exemptHost,
              transport.connectionTimeout,
              context,
              callback,
              reportOverride:
                  transport.tls.isDefault && HttpOverrides.current != null,
            )
          : _proxiedConnection(
              url,
              proxyHost,
              proxyPort,
              transport.exemptHost,
              transport.connectionTimeout,
              onProxied,
            );
    }
    return http;
  }

  /// The addresses of [url]'s host, every one of them public: a literal
  /// non-public address, a local host name or any non-public answer is
  /// refused. The lookup counts against [timeout]. [exemptHost] (the URL
  /// rewriter's endpoint, which the host app chose) is not checked.
  ///
  /// With [lenient], a host that does not resolve here gives null instead
  /// of failing: the app's proxy or client resolves it.
  static Future<List<InternetAddress>?> _vettedTargets(
    Uri url,
    String? exemptHost,
    Duration? timeout, {
    bool lenient = false,
  }) async {
    final host = htmlNormalizeHost(url.host);
    final exempt = exemptHost != null && host == exemptHost;
    final literal = htmlIpLiteral(host);
    if (literal != null) {
      if (!exempt && htmlIsNonPublicAddress(literal)) throw _private(url);
      return [InternetAddress.fromRawAddress(Uint8List.fromList(literal))];
    }
    if (!exempt && htmlIsLocalHostName(host)) throw _private(url);
    final List<InternetAddress> addresses;
    try {
      final lookup = debugHtmlImageLookup(url.host);
      addresses = timeout == null
          ? await lookup
          : await lookup.timeout(
              timeout,
              onTimeout: () => throw SocketException(
                'HTTP connection timed out after $timeout (host lookup of '
                '${url.host})',
              ),
            );
    } on SocketException {
      if (lenient) return null;
      rethrow;
    }
    if (addresses.isEmpty) {
      if (lenient) return null;
      throw SocketException('No address for ${url.host}');
    }
    if (!exempt && addresses.any((a) => htmlIsNonPublicAddress(a.rawAddress))) {
      throw _private(url);
    }
    return addresses;
  }

  /// Connects to a vetted address of [url]'s host: every resolved address
  /// must be public, and the socket is opened to an address that was
  /// checked, so a DNS answer cannot change between the check and the
  /// connection. The addresses are tried in order, a new attempt starting
  /// when the previous one failed or has not connected within 250 ms (as
  /// `Socket.connect` by name does), so a host whose first address is
  /// unreachable (a broken IPv6 route) still loads. The lookup counts
  /// against [timeout]. TLS is verified against the URL's host with
  /// `SecurityContext.defaultContext`: dart:io gives a connection factory
  /// no access to the client's `SecurityContext` or `badCertificateCallback`
  /// (the client secures only the connections it opens itself and its
  /// tunnels through a proxy), so an `HttpOverrides`' TLS settings cannot
  /// apply here (see `HtmlRemoteImagePolicy.pinConnections`).
  ///
  /// [exemptHost] (the URL rewriter's endpoint, which the host app chose) is
  /// not checked.
  static Future<ConnectionTask<Socket>> _vettedConnection(
    Uri url,
    String? exemptHost,
    Duration? timeout,
    SecurityContext? context,
    bool Function(X509Certificate, String, int)? callback, {
    required bool reportOverride,
  }) async {
    final targets = (await _vettedTargets(url, exemptHost, timeout))!;
    final mapTarget = debugHtmlImageConnectAddress;
    final attempt = _ConnectAttempt(
      mapTarget == null ? targets : targets.map(mapTarget).toList(),
      url.port,
    );
    final connected = attempt.socket;
    if (url.scheme != 'https') {
      return ConnectionTask.fromSocket(connected, attempt.cancel);
    }
    final secured = connected.then((socket) async {
      try {
        return await SecureSocket.secure(
          socket,
          host: url.host,
          context: context,
          onBadCertificate: callback == null
              ? null
              : (certificate) => callback(certificate, url.host, url.port),
        );
      } on TlsException catch (error) {
        if (!reportOverride) rethrow;
        throw HtmlImageLoadException(
          HtmlImageLoadFailure.connectionFailed,
          uri: url,
          message:
              '$error. Pinned image connections do not use HttpOverrides '
              'TLS settings; set HtmlRemoteImagePolicy.trustedCertificates '
              'or onBadCertificate, or pinConnections: false.',
        );
      }
    });
    return ConnectionTask.fromSocket(secured, attempt.cancel);
  }

  /// Connects to the app's proxy at [proxyHost] and [proxyPort] (its
  /// `findProxy`, which the app chose: not checked) for [url], whose host is
  /// checked first like a direct connection's ([_vettedTargets]), except
  /// that a host that does not resolve here is left to the proxy. The
  /// client then sends the request through the proxy, or tunnels `https`
  /// through it with its own TLS settings (the app's `HttpOverrides`).
  ///
  /// [onProxied] marks the client as one that uses a proxy: a plain `http`
  /// connection to the proxy would carry the requests to every host, so
  /// [_run] does not keep it, and each request's host is checked here.
  static Future<ConnectionTask<Socket>> _proxiedConnection(
    Uri url,
    String proxyHost,
    int proxyPort,
    String? exemptHost,
    Duration? timeout,
    void Function()? onProxied,
  ) async {
    onProxied?.call();
    await _vettedTargets(url, exemptHost, timeout, lenient: true);
    return Socket.startConnect(proxyHost, proxyPort);
  }

  static HtmlImageLoadException _private(Uri url) => HtmlImageLoadException(
    HtmlImageLoadFailure.blocked,
    uri: url,
    blockReason: HtmlImageBlockReason.privateNetwork,
  );

  void _pump(_Client client) {
    while (client.active < client.maxActive &&
        (client.priority.isNotEmpty || client.queue.isNotEmpty)) {
      final entry = client.priority.isNotEmpty
          ? client.priority.removeFirst()
          : client.queue.removeFirst();
      if (entry.cancelled) continue;
      client.active++;
      var open = 0;
      for (final c in _clients.values) {
        open += c.active;
      }
      if (open > _peakActive) _peakActive = open;
      entry.state = _State.active;
      _run(client, entry).whenComplete(() {
        client.active--;
        _pump(client);
        _scheduleIdle(client);
      });
    }
  }

  void _scheduleIdle(_Client client) {
    if (client.active > 0 ||
        client.queue.isNotEmpty ||
        client.priority.isNotEmpty) {
      return;
    }
    client.idle?.cancel();
    // A root-zone timer: an idle client must not hold a test's fake clock.
    client.idle = Zone.root.createTimer(_idleClose, () {
      if (client.active > 0 ||
          client.queue.isNotEmpty ||
          client.priority.isNotEmpty ||
          !identical(_clients[client.key], client)) {
        return;
      }
      _clients.remove(client.key);
      client.close();
    });
  }

  static const _accept =
      'image/webp,image/png,image/jpeg,image/gif,image/*;q=0.8,*/*;q=0.5';

  static const _ignoredHeaders = {
    'host',
    'content-length',
    'connection',
    'transfer-encoding',
  };

  Future<void> _run(_Client client, _Entry entry) async {
    final transport = entry.transport;
    var current = entry.uri;
    final firstHost = htmlNormalizeHost(current.host);
    var sendHeaders = true;
    try {
      for (var hop = 0; ; hop++) {
        _checkHop(current, transport, first: hop == 0);
        // The host app's own image proxy is connected by name (it is not
        // vetted), so the app's TLS configuration applies to it.
        final direct =
            hop == 0 &&
            transport.blockPrivateNetworks &&
            transport.exemptHost != null &&
            htmlNormalizeHost(current.host) == transport.exemptHost;
        if (!direct && transport.blockPrivateNetworks && !_pins(transport)) {
          // Connected by name through the app's client: the host's
          // addresses are checked before each hop's connection.
          await _vettedTargets(
            current,
            transport.exemptHost,
            transport.connectionTimeout,
            lenient: true,
          );
          if (entry.cancelled) return;
        }
        final http = direct ? client.direct : client.http;
        final request = await http.getUrl(current);
        if (entry.cancelled) {
          request.abort(const HtmlImageFetchCancelled());
          return;
        }
        entry.request = request;
        request
          ..followRedirects = false
          // A vetted client's plain `http` connection to the app's proxy
          // carries requests for any host: it is not kept, so each
          // request's host is checked as its connection opens. (A tunnel
          // for `https` belongs to its host.)
          ..persistentConnection =
              !(client.proxied && !direct && current.scheme == 'http');
        request.headers.set(HttpHeaders.acceptHeader, _accept);
        request.headers.removeAll(HttpHeaders.acceptLanguageHeader);
        if (sendHeaders) {
          for (final MapEntry(:key, :value) in transport.headers.entries) {
            final name = key.toLowerCase();
            assert(
              !_ignoredHeaders.contains(name),
              'HtmlRemoteImagePolicy.headers cannot set $key',
            );
            if (_ignoredHeaders.contains(name) ||
                name == 'cookie' ||
                name == 'referer') {
              continue;
            }
            request.headers.set(key, value);
          }
        }
        // No response headers for idleTimeout: the server stalled.
        final response = await request.close().timeout(
          transport.idleTimeout,
          onTimeout: () {
            request.abort();
            throw TimeoutException('No response', transport.idleTimeout);
          },
        );
        if (entry.cancelled) {
          // The response arrived as the fetch was cancelled: cancelling its
          // body closes the connection.
          unawaited(response.listen(null).cancel());
          return;
        }
        final status = response.statusCode;
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (_isRedirect(status) && location != null) {
          unawaited(response.listen(null).cancel());
          if (hop >= transport.maxRedirects) {
            throw HtmlImageLoadException(
              HtmlImageLoadFailure.redirectLimit,
              uri: current,
              statusCode: status,
            );
          }
          final Uri next;
          try {
            next = current.resolve(location.trim());
          } on FormatException {
            throw HtmlImageLoadException(
              HtmlImageLoadFailure.httpStatus,
              uri: current,
              statusCode: status,
            );
          }
          if ((current.scheme == 'https' || transport.httpsOnly) &&
              next.scheme == 'http') {
            throw HtmlImageLoadException(
              HtmlImageLoadFailure.blocked,
              uri: next,
              blockReason: HtmlImageBlockReason.insecure,
            );
          }
          if (htmlNormalizeHost(next.host) != firstHost) sendHeaders = false;
          current = next;
          continue;
        }
        if (status != HttpStatus.ok) {
          unawaited(response.listen(null).cancel());
          throw HtmlImageLoadException(
            HtmlImageLoadFailure.httpStatus,
            uri: current,
            statusCode: status,
          );
        }
        final declared = response.contentLength;
        if (declared > entry.maxBytes) {
          request.abort();
          throw HtmlImageLoadException(
            HtmlImageLoadFailure.tooLarge,
            uri: current,
          );
        }
        final bytes = await _readBody(entry, response, current);
        if (bytes == null) return; // cancelled
        if (bytes.isEmpty) {
          throw HtmlImageLoadException(
            HtmlImageLoadFailure.emptyBody,
            uri: current,
          );
        }
        final contentType = response.headers.contentType?.mimeType
            .toLowerCase();
        _writeCache(entry, response, bytes);
        _finish(
          entry,
          result: HtmlEncodedImage(
            bytes,
            contentType: contentType,
            uri: current,
          ),
        );
        return;
      }
    } on HtmlImageLoadException catch (error, stack) {
      _finish(entry, error: error, stack: stack);
    } on TimeoutException catch (_, stack) {
      _finish(
        entry,
        error: HtmlImageLoadException(
          HtmlImageLoadFailure.timedOut,
          uri: current,
        ),
        stack: stack,
      );
    } catch (error, stack) {
      if (entry.cancelled) return;
      // A refusal raised inside the connection factory arrives wrapped.
      final blocked = _unwrapBlocked(error);
      _finish(
        entry,
        error: blocked ?? _networkFailure(error, current),
        stack: stack,
      );
    } finally {
      entry
        ..request = null
        ..subscription = null
        ..abortBody = null;
    }
  }

  /// [error] (a socket, TLS or HTTP failure) as the
  /// [HtmlImageLoadException] every network failure is: a connect or
  /// lookup timeout is [HtmlImageLoadFailure.timedOut], anything else
  /// [HtmlImageLoadFailure.connectionFailed].
  static HtmlImageLoadException _networkFailure(Object error, Uri uri) {
    if (error is HtmlImageLoadException) return error;
    final timedOut =
        error is TimeoutException ||
        (error is SocketException && '$error'.contains('timed out'));
    return HtmlImageLoadException(
      timedOut
          ? HtmlImageLoadFailure.timedOut
          : HtmlImageLoadFailure.connectionFailed,
      uri: uri,
      message: '$error',
    );
  }

  static HtmlImageLoadException? _unwrapBlocked(Object error) {
    if (error is HtmlImageLoadException) return error;
    final text = error.toString();
    if (text.contains('HtmlImageLoadException(blocked, privateNetwork')) {
      return const HtmlImageLoadException(
        HtmlImageLoadFailure.blocked,
        blockReason: HtmlImageBlockReason.privateNetwork,
      );
    }
    return null;
  }

  static bool _isRedirect(int status) =>
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308;

  /// The safety rules every hop must pass: http(s) only, no bad port, no
  /// blocked or literal private host. The allow list applies to the first
  /// URL only (the resolver checked it).
  void _checkHop(Uri uri, HtmlImageTransport transport, {required bool first}) {
    HtmlImageLoadException blocked(HtmlImageBlockReason reason) =>
        HtmlImageLoadException(
          HtmlImageLoadFailure.blocked,
          uri: uri,
          blockReason: reason,
        );
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw blocked(HtmlImageBlockReason.refused);
    }
    if (!uri.hasAuthority || uri.host.isEmpty) {
      throw blocked(HtmlImageBlockReason.refused);
    }
    if (transport.httpsOnly && uri.scheme == 'http') {
      throw blocked(HtmlImageBlockReason.insecure);
    }
    if (htmlHasBadPort(uri)) throw blocked(HtmlImageBlockReason.unsafePort);
    final host = htmlNormalizeHost(uri.host);
    if (htmlHostMatches(host, transport.blockedHosts)) {
      throw blocked(HtmlImageBlockReason.blockedHost);
    }
    final exempt = first && host == transport.exemptHost;
    if (transport.blockPrivateNetworks &&
        !exempt &&
        htmlIsPrivateLiteralHost(host)) {
      throw blocked(HtmlImageBlockReason.privateNetwork);
    }
  }

  Future<Uint8List?> _readBody(
    _Entry entry,
    HttpClientResponse response,
    Uri uri,
  ) {
    final completer = Completer<Uint8List?>();
    final builder = BytesBuilder(copy: false);
    final total = response.contentLength >= 0 ? response.contentLength : null;
    late final StreamSubscription<List<int>> subscription;
    subscription = response
        .timeout(entry.transport.idleTimeout)
        .listen(
          (chunk) {
            if (chunk.length > entry.maxBytes - builder.length) {
              unawaited(subscription.cancel());
              entry.request?.abort();
              if (!completer.isCompleted) {
                completer.completeError(
                  HtmlImageLoadException(
                    HtmlImageLoadFailure.tooLarge,
                    uri: uri,
                  ),
                );
              }
              return;
            }
            builder.add(chunk);
            for (final listener in List.of(entry.progress)) {
              listener(builder.length, total);
            }
          },
          onError: (Object error, StackTrace stack) {
            unawaited(subscription.cancel());
            if (completer.isCompleted) return;
            completer.completeError(
              error is TimeoutException
                  ? HtmlImageLoadException(
                      HtmlImageLoadFailure.timedOut,
                      uri: uri,
                    )
                  : error,
              stack,
            );
          },
          onDone: () {
            if (!completer.isCompleted) {
              completer.complete(entry.cancelled ? null : builder.takeBytes());
            }
          },
          cancelOnError: true,
        );
    entry
      ..subscription = subscription
      ..abortBody = () {
        if (!completer.isCompleted) completer.complete(null);
      };
    if (entry.cancelled) {
      unawaited(subscription.cancel());
      return Future.value();
    }
    return completer.future;
  }

  void _writeCache(_Entry entry, HttpClientResponse response, Uint8List bytes) {
    final cache = entry.transport.byteCache;
    if (cache == null) return;
    final control = (response.headers[HttpHeaders.cacheControlHeader] ?? [])
        .join(',')
        .toLowerCase();
    if (control.contains('no-store')) return;
    Duration? maxAge;
    final match = RegExp(r'max-age\s*=\s*(\d+)').firstMatch(control);
    if (match != null) maxAge = Duration(seconds: int.parse(match.group(1)!));
    unawaited(
      cache.write(entry.uri, bytes, maxAge: maxAge).catchError((Object _) {}),
    );
  }
}

/// Connects to the first of [targets] that accepts a connection on [port].
/// An attempt starts when the previous one failed or has not connected
/// within [stagger]; the first socket wins and the other attempts are
/// cancelled.
class _ConnectAttempt {
  _ConnectAttempt(this.targets, this.port) {
    _next();
  }

  static const stagger = Duration(milliseconds: 250);

  final List<InternetAddress> targets;
  final int port;
  final _completer = Completer<Socket>();
  final _tasks = <ConnectionTask<Socket>>[];
  Timer? _timer;
  var _started = 0;
  var _failed = 0;
  Object? _error;
  StackTrace? _stack;

  /// The connected socket.
  Future<Socket> get socket => _completer.future;

  bool get _done => _completer.isCompleted;

  void _next() {
    _timer?.cancel();
    if (_done || _started >= targets.length) return;
    final target = targets[_started++];
    if (_started < targets.length) _timer = Timer(stagger, _next);
    Socket.startConnect(target, port).then((task) {
      if (_done) {
        task.cancel();
        return;
      }
      _tasks.add(task);
      task.socket.then((socket) {
        if (_done) {
          socket.destroy();
          return;
        }
        _timer?.cancel();
        for (final other in _tasks) {
          if (!identical(other, task)) other.cancel();
        }
        _completer.complete(socket);
      }, onError: _failure);
    }, onError: _failure);
  }

  void _failure(Object error, StackTrace stack) {
    _failed++;
    _error ??= error;
    _stack ??= stack;
    if (_done) return;
    if (_failed >= targets.length) {
      _timer?.cancel();
      _completer.completeError(_error!, _stack);
    } else if (_failed >= _started) {
      // Every attempt so far failed: start the next one now.
      _next();
    }
  }

  /// Cancels every attempt.
  void cancel() {
    _timer?.cancel();
    for (final task in _tasks) {
      task.cancel();
    }
    if (!_done) {
      _completer.completeError(const SocketException('Connection cancelled'));
    }
  }
}

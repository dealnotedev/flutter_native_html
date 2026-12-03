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

/// The TLS context of the remote image transport's pinned connections
/// (null: the platform's trusted roots). For loopback TLS tests.
@visibleForTesting
SecurityContext? debugHtmlImageSecurityContext;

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
typedef _ClientKey = (String, Duration, int, int, bool, String?);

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
  _Client(this.key, this.http);

  final _ClientKey key;
  final HttpClient http;
  final queue = Queue<_Entry>();
  final priority = Queue<_Entry>();
  int active = 0;
  Timer? idle;

  int get maxActive => key.$4;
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
      client.http.close(force: true);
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
    if (entry == null) {
      entry = _Entry(key);
      _entries[key] = entry;
      if (scope == null) entry.pinned = true;
      _start(entry);
    } else if (scope == null && !join) {
      entry.pinned = true;
    }
    if (scope != null) {
      entry.scopes.add(scope);
      (_scopes[scope] ??= {}).add(entry);
    }
    if (onProgress != null) entry.progress.add(onProgress);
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
    final client = _clientFor(entry.transport);
    entry
      ..client = client
      ..state = _State.queued;
    client.idle?.cancel();
    client.idle = null;
    client.queue.addLast(entry);
    _pump(client);
  }

  _Client _clientFor(HtmlImageTransport transport) {
    final key = (
      transport.userAgent,
      transport.connectionTimeout,
      transport.maxConnectionsPerHost,
      transport.maxConcurrentRequests,
      transport.blockPrivateNetworks,
      transport.blockPrivateNetworks ? transport.exemptHost : null,
    );
    return _clients[key] ??= _Client(key, _newClient(transport));
  }

  HttpClient _newClient(HtmlImageTransport transport) {
    final http = HttpClient()
      ..userAgent = transport.userAgent
      ..connectionTimeout = transport.connectionTimeout
      ..maxConnectionsPerHost = transport.maxConnectionsPerHost
      ..autoUncompress = true;
    if (transport.blockPrivateNetworks) {
      http
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (url, proxyHost, proxyPort) =>
            _vettedConnection(url, transport.exemptHost);
    }
    return http;
  }

  /// Connects to a vetted address of [url]'s host: every resolved address
  /// must be public, and the socket is opened to the address that was
  /// checked, so a DNS answer cannot change between the check and the
  /// connection. TLS is verified against the URL's host.
  ///
  /// [exemptHost] (the URL rewriter's endpoint, which the host app chose) is
  /// not checked.
  static Future<ConnectionTask<Socket>> _vettedConnection(
    Uri url,
    String? exemptHost,
  ) async {
    final host = htmlNormalizeHost(url.host);
    final exempt = exemptHost != null && host == exemptHost;
    final InternetAddress target;
    final literal = htmlIpLiteral(host);
    if (literal != null) {
      if (!exempt && htmlIsNonPublicAddress(literal)) throw _private(url);
      target = InternetAddress.fromRawAddress(Uint8List.fromList(literal));
    } else {
      if (!exempt && htmlIsLocalHostName(host)) throw _private(url);
      final addresses = await debugHtmlImageLookup(url.host);
      if (addresses.isEmpty) {
        throw SocketException('No address for ${url.host}');
      }
      if (!exempt &&
          addresses.any((a) => htmlIsNonPublicAddress(a.rawAddress))) {
        throw _private(url);
      }
      target = addresses.first;
    }
    final task = await Socket.startConnect(target, url.port);
    if (url.scheme != 'https') return task;
    final secured = task.socket.then(
      (socket) => SecureSocket.secure(
        socket,
        host: url.host,
        context: debugHtmlImageSecurityContext,
      ),
    );
    return ConnectionTask.fromSocket(secured, task.cancel);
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
      client.http.close();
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
        final request = await client.http.getUrl(current);
        if (entry.cancelled) {
          request.abort(const HtmlImageFetchCancelled());
          return;
        }
        entry.request = request;
        request
          ..followRedirects = false
          ..persistentConnection = true;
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
      _finish(entry, error: blocked ?? error, stack: stack);
    } finally {
      entry
        ..request = null
        ..subscription = null
        ..abortBody = null;
    }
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

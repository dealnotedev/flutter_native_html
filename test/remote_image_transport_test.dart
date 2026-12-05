import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/remote_image_provider_io.dart';
import 'package:flutter_native_html/src/images/encoded_image_cache.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_native_html/src/images/image_transport.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/perf_budget.dart';

// Private CA and server certificate for the synthetic proxy.example.test host.
// The fixed June 2019 start date keeps the fixture valid across test runs
// under macOS's validity limit for certificates issued after July 1, 2019.
const _rootPem = '''
-----BEGIN CERTIFICATE-----
MIIDHzCCAgegAwIBAgICEAAwDQYJKoZIhvcNAQELBQAwLzEtMCsGA1UEAwwkRmx1
dHRlciBOYXRpdmUgSFRNTCBMb29wYmFjayBUZXN0IENBMB4XDTE5MDYwMTAwMDAw
MFoXDTQ5MDYwMTAwMDAwMFowLzEtMCsGA1UEAwwkRmx1dHRlciBOYXRpdmUgSFRN
TCBMb29wYmFjayBUZXN0IENBMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKC
AQEA7SxRpVHJS1gsI/MmbLffHlZgwOtVYnKt+uuNrf/e0CmdtcMPnPEFqj0V0/Yz
b9tckhsRo8F4tipXp5mgUiLAcvzRYKSH9wfI+vqQ68Ngcqun4/VwcBpnpToJxr0k
ib1Sxrznr9dLN6xV5Zcvm91Zo3IZgxcB0SfunTvsRWwtH7o7wvDf+M/vsPqrnrVi
00vAD9U+EvONNecHJnlW0re63dWG7ZR3FG88HNdLrg4AsK9lN2o/zZ70fdU4QVQy
3SWkaNu0agyF7EmcU7XnUXtulFaFw1/78b/rsVfJgtF2iTbewkhINx6LzW0n41nC
dKRm8cE27I+qYmIpVAzN/GW9JQIDAQABo0UwQzASBgNVHRMBAf8ECDAGAQH/AgEA
MA4GA1UdDwEB/wQEAwIBBjAdBgNVHQ4EFgQURf5tZcClxhin1qR5e1Lqd/ArEUww
DQYJKoZIhvcNAQELBQADggEBAAdFK5q+Y1+Oav2n32tQ0kF3Wo1O8dU2vgCugBCK
Jqur7TFWzCqQq+rhcZGXv5Logx4zAmlz4OMwSUdzzRnRwlB29duaNmGADOd/qmSA
S3x/cW02USuc6B5fZBZDriiCG6krdvMLouZ6iy7motMYDddNmLgTZslwIUk7lOmd
wxJk6vucVgnjN45tyvQLYoIaV8s0Rfzief1GkV3XQdYSKJmnbRIb90+8smsKOP5j
NA551zFE8/lot3yI5iwVHjUxn0BJyoXEKYiWaBM+PUKQ2cp13o5+JRRjUcXVfbTG
pxvrka3DigJ8ubvDZUd4R2oks8GuNk4zOJs84EtgvnDeG6w=
-----END CERTIFICATE-----
''';

const _certPem = '''
-----BEGIN CERTIFICATE-----
MIIDXjCCAkagAwIBAgICEAEwDQYJKoZIhvcNAQELBQAwLzEtMCsGA1UEAwwkRmx1
dHRlciBOYXRpdmUgSFRNTCBMb29wYmFjayBUZXN0IENBMB4XDTE5MDYwMjAwMDAw
MFoXDTQ5MDYwMTAwMDAwMFowHTEbMBkGA1UEAwwScHJveHkuZXhhbXBsZS50ZXN0
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsDhW8rpQAjRzeNBZO0+d
BY6oZ4PWHSlNZUfXB534n48NuW69tlKzGUQ/VHWqGSvcQ0tA62no2vh4LH4JzySB
ilCRd0ArFEmAAAjpNFj1+2kYye85l3qkChBORKQTc0zYYTEI2cr94xvCrtMW7+bq
ytF8iTZYgiN7qJ2oW/Tzlo1SDZVM7Q+ntVuCh93EXPJVPtqxQsqmnOfLTw0fwAIY
ETsIRr7QvxMa60S1GCkCYBOK/khKgpNe3XTwGiLLl6MblbVt3cD44EUrzszf2oMX
59vvVPxNucsawuqCY/5Z8LPzTdPejDs5qbPJQDieu4DMXofrU/E99JACr+B+7Hcc
aQIDAQABo4GVMIGSMAwGA1UdEwEB/wQCMAAwDgYDVR0PAQH/BAQDAgWgMBMGA1Ud
JQQMMAoGCCsGAQUFBwMBMB0GA1UdEQQWMBSCEnByb3h5LmV4YW1wbGUudGVzdDAd
BgNVHQ4EFgQU2zqJ01epyr2kWEPCZnsTQxhhel4wHwYDVR0jBBgwFoAURf5tZcCl
xhin1qR5e1Lqd/ArEUwwDQYJKoZIhvcNAQELBQADggEBAELGe/vejIBCJ530ggd9
uvI1wbgOZpzzHRhiSt0KcewXioHjsNv9+seJvGanJLPC6ETbJGOIZszK6ADAe97U
7ti8nD7X3EDJ/vaKqFkktFhhIcLb8ZcO2Ls58K0fKsGqQSqdNVN129Wvo3c/gq7d
Pl0349noKEYspnqnh3ud2OjxwVamNxMeAZ6xgGRzDAiQIFQFqiB1o7TuZWjYwVuh
o8KJhXfXDuzqwCSwB5n8ae5LbBuP/RKVygAdnsIv12DKkVjPtokEsajfeMwP9lPP
9IHIZjufmDRC5bV8SJvxoN/lQE5qXp1kM/aEoDlY2I/Fp6LrL0hGBAZ3DfkXDaYr
x6E=
-----END CERTIFICATE-----
''';

const _keyPem = '''
-----BEGIN PRIVATE KEY-----
MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQCwOFbyulACNHN4
0Fk7T50Fjqhng9YdKU1lR9cHnfifjw25br22UrMZRD9UdaoZK9xDS0Draeja+Hgs
fgnPJIGKUJF3QCsUSYAACOk0WPX7aRjJ7zmXeqQKEE5EpBNzTNhhMQjZyv3jG8Ku
0xbv5urK0XyJNliCI3uonahb9POWjVINlUztD6e1W4KH3cRc8lU+2rFCyqac58tP
DR/AAhgROwhGvtC/ExrrRLUYKQJgE4r+SEqCk17ddPAaIsuXoxuVtW3dwPjgRSvO
zN/agxfn2+9U/E25yxrC6oJj/lnws/NN096MOzmps8lAOJ67gMxeh+tT8T30kAKv
4H7sdxxpAgMBAAECggEACAP4CIBrBT6nhfZMKMN9S/RqOpMnmRn42EOFR2ZrGa7j
G+0qmfF3Dg4pp0jW3OA+25y/rjWaDuPAa52sCo0Ji2YQx9DWZMzXEqlVGjl1ruLf
6seD4h0E+yQ0uzCPZe435WvakDWIiN0JZPRbFbx2L5WJyZ/8NKcyh7/sGYqxzcY6
b75BQosAGOqOlbpaisRp2OTg1CnJk0tqBnFq9F3rv5KBdJdjNVlAjj/cOFyKG9y1
cxp+1Yr5qYDAHdlWqDq0J2UUS2FPke9gUFq95anquS/Payd8SzHNcRjQA7Eu2gk4
zJYAGFaAQfeyIsWXHMZ+ZO4oRqqTcu7nE8lGMYS4pQKBgQDoXQ4vXtBi741ZW3sk
gU0XbXArOMoPNsPh7It4NFb+aqWAfmCPf/1ZlHVjSOEbdNWGlC8S/vzzteVTzUAC
YY7/nwDRhbECK99ccRtUOQKxjDT/qgybcIGoaBsLG9ZGWbR8IMvYy0iijnk771Cu
COn6dtR/cUUEvlFhTqZYq87HfwKBgQDCJULtvUkW6+DsxvgzConLOz2MN/rGMe2G
H3vz0rMTrs528UJcqfZrE0ZOGRHuRRXixEY4zIOCCu2txI9FFVQOCwnT3fqVpG3c
cUTNorhFzTjKJHX4Tb6HUUGWU3my9YrbwS/PnzuI5Xk7x0Syk7UIvoSvvlwBFyB8
kK/jizTQFwKBgQCGCQehs6OpLl3u6aJDEIMTvIEzrXKBDCo6LGTXVfnIkGQflsbE
gCP4hHaiauvPFroFA32UC5qGSqqaiI8f0H7YXTPvqJrOkdgqTuRg1PIE0MfRopnb
IC7qogLXiZs0wZIm+BQeXkTr4Bt2wzla6rFtVRaG3SPe9Jmk8+VoyNJiqQKBgC/O
kR6Nv9O/HdHwZOncrHW5DrzahAwN+1lNo2408hfksb6kRh0fVSikxGkyzzGHHY6L
mmceJTv+iOyDPGxchig3G6JqROxYYx0nXzPr38iAcn2EYPBV5JbZsXbc81jYEetv
NODBax2YtDO+K/J1YNzYXUARdgJmuX8y+bzkaIrdAoGBAMyX6LsoWZeu5k6ZX6WE
vEqIYlMW//65apTwhHX1ur9fYRa9OrzQq5czmTWYWXb5GzXfQ3uGm7bfGt9LnnnP
F2Dz++4sV6VWZ43WJ9iG0EmYeQfmizAfpo5MkQ0ojYYct1nWBhn5eUcspeqt2Ctp
EwPJyV+WBfpvKqiVvMrPw1yy
-----END PRIVATE KEY-----
''';

/// Real sockets for the loopback servers of these tests (the test binding
/// answers every request with 400).
class _RealHttp extends HttpOverrides {}

/// Real sockets, and every certificate accepted: an app that trusts its
/// own image proxy's certificate.
class _TrustingHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..badCertificateCallback = (certificate, host, port) => true;
}

/// Real sockets through the app's proxy at [proxyPort] on the loopback
/// address, trusting every certificate: an app behind a corporate proxy
/// whose image hosts use a private CA.
class _ProxiedHttp extends HttpOverrides {
  _ProxiedHttp(this.proxyPort, {this.trusting = false});

  final int proxyPort;
  final bool trusting;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context)
      ..findProxy = (uri) => 'PROXY 127.0.0.1:$proxyPort';
    if (trusting) {
      client.badCertificateCallback = (certificate, host, port) => true;
    }
    return client;
  }
}

/// Real sockets through a client whose own connection factory sends every
/// connection to the loopback server at [port] (what an app's networking
/// stack may do), recording the URLs it connects for.
class _AppClientHttp extends HttpOverrides {
  _AppClientHttp(this.port);

  final int port;
  final connected = <Uri>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (uri, proxyHost, proxyPort) {
          connected.add(uri);
          return Socket.startConnect(InternetAddress.loopbackIPv4, port);
        };
}

/// A loopback `CONNECT` proxy that tunnels every request to the loopback
/// port [target], whatever host it names, recording the targets asked for.
class _TunnelProxy {
  _TunnelProxy._(this.socket, this.target);

  static Future<_TunnelProxy> start(int target) async {
    final proxy = _TunnelProxy._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      target,
    );
    proxy.socket.listen(proxy._accept);
    return proxy;
  }

  final ServerSocket socket;
  final int target;
  final requested = <String>[];
  final _sockets = <Socket>[];

  int get port => socket.port;

  void _accept(Socket client) {
    _sockets.add(client);
    final head = <int>[];
    Socket? upstream;
    client.listen(
      (data) async {
        if (upstream != null) {
          upstream!.add(data);
          return;
        }
        head.addAll(data);
        final text = String.fromCharCodes(head);
        final end = text.indexOf('\r\n\r\n');
        if (end < 0) return;
        requested.add(text.split(' ')[1]);
        final socket = upstream = await Socket.connect(
          InternetAddress.loopbackIPv4,
          target,
        );
        _sockets.add(socket);
        socket.listen(client.add, onDone: client.destroy);
        client.add('HTTP/1.1 200 Connection established\r\n\r\n'.codeUnits);
        final rest = head.sublist(end + 4);
        if (rest.isNotEmpty) socket.add(rest);
      },
      onDone: () => upstream?.destroy(),
      onError: (Object _) => upstream?.destroy(),
    );
  }

  Future<void> close() async {
    for (final socket in _sockets) {
      socket.destroy();
    }
    await socket.close();
  }
}

/// A loopback server answering with [handler]. Records every request.
class _Server {
  _Server._(this.server, this.handler);

  static Future<_Server> start(
    Future<void> Function(HttpRequest request, _Server server) handler, {
    SecurityContext? context,
  }) async {
    final server = context == null
        ? await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
        : await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
    final result = _Server._(server, handler);
    server.listen(result._handle);
    return result;
  }

  final HttpServer server;
  final Future<void> Function(HttpRequest request, _Server server) handler;
  final requests = <HttpRequest>[];
  final paths = <String>[];
  int open = 0;
  int peakOpen = 0;
  int finished = 0;

  int get port => server.port;

  Future<void> _handle(HttpRequest request) async {
    requests.add(request);
    paths.add(request.uri.path);
    open++;
    if (open > peakOpen) peakOpen = open;
    try {
      await handler(request, this);
    } catch (_) {
      // The client went away.
    } finally {
      open--;
      finished++;
    }
  }

  Future<void> close() => server.close(force: true);
}

/// A raw loopback HTTP server that answers each request with headers and
/// the start of a body, then keeps the connection open: [closed] records
/// the paths whose client went away.
class _HangingServer {
  _HangingServer._(this.socket);

  static Future<_HangingServer> start() async {
    final server = _HangingServer._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    server.socket.listen(server._accept);
    return server;
  }

  final ServerSocket socket;
  final started = <String>[];
  final closed = <String>[];
  final _clients = <Socket>[];

  int get port => socket.port;

  void _accept(Socket client) {
    _clients.add(client);
    final buffer = StringBuffer();
    String? path;
    client.listen(
      (data) {
        if (path != null) return;
        buffer.write(String.fromCharCodes(data));
        final text = buffer.toString();
        if (!text.contains('\r\n\r\n')) return;
        path = text.split(' ')[1];
        started.add(path!);
        client.add(
          'HTTP/1.1 200 OK\r\nContent-Type: image/png\r\n'
                  'Transfer-Encoding: chunked\r\n\r\n4\r\nabcd\r\n'
              .codeUnits,
        );
      },
      onDone: () {
        if (path != null) closed.add(path!);
      },
      onError: (Object _) {
        if (path != null) closed.add(path!);
      },
    );
  }

  Future<void> close() async {
    for (final client in _clients) {
      client.destroy();
    }
    await socket.close();
  }
}

/// A 1x1 PNG (synthetic).
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, //
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0xDA, 0x63, 0x64, 0x60, 0xF8, 0x5F, //
  0x0F, 0x00, 0x02, 0x87, 0x01, 0x80, 0xEB, 0x47, 0xBA, 0x92, 0x00, 0x00, //
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Future<void> _sendPng(HttpRequest request, [Map<String, String>? headers]) {
  request.response.headers.contentType = ContentType('image', 'png');
  headers?.forEach(request.response.headers.set);
  request.response.add(_png);
  return request.response.close();
}

/// The transport of a loopback test: private networks allowed.
HtmlImageTransport _loopback({
  int maxRedirects = 5,
  int maxConcurrentRequests = 6,
  Duration idleTimeout = const Duration(seconds: 5),
  Map<String, String> headers = const {},
  HtmlImageByteCache? byteCache,
}) => HtmlImageTransport.of(
  HtmlRemoteImagePolicy(
    mode: HtmlRemoteImageMode.allow,
    blockPrivateNetworks: false,
    maxRedirects: maxRedirects,
    maxConcurrentRequests: maxConcurrentRequests,
    idleTimeout: idleTimeout,
    headers: headers,
    byteCache: byteCache,
  ),
);

Future<HtmlEncodedImage> _fetch(
  Uri uri,
  HtmlImageTransport transport, {
  int maxBytes = 1 << 20,
}) => htmlFetchRemoteImage(uri, transport, maxBytes);

Matcher _fails(HtmlImageLoadFailure failure, [HtmlImageBlockReason? reason]) =>
    throwsA(
      isA<HtmlImageLoadException>()
          .having((e) => e.failure, 'failure', failure)
          .having(
            (e) => e.blockReason,
            'blockReason',
            reason ?? anyOf(isNull, isNotNull),
          ),
    );

class _MemoryByteCache extends HtmlImageByteCache {
  final entries = <Uri, Uint8List>{};
  final writes = <Uri, Duration?>{};

  @override
  Future<Uint8List?> read(Uri url) async => entries[url];

  @override
  Future<void> write(Uri url, Uint8List bytes, {Duration? maxAge}) async {
    entries[url] = bytes;
    writes[url] = maxAge;
  }
}

void main() {
  HttpOverrides? previous;
  setUp(() {
    previous = HttpOverrides.current;
    HttpOverrides.global = _RealHttp();
    debugResetHtmlImageNetwork();
  });
  tearDown(() {
    debugResetHtmlImageNetwork();
    debugHtmlImageLookup = InternetAddress.lookup;
    debugHtmlImageConnectAddress = null;
    HttpOverrides.global = previous;
  });

  test('one shared client and at most maxConcurrentRequests open', () async {
    final server = await _Server.start((request, _) async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await _sendPng(request);
    });
    addTearDown(server.close);
    final transport = _loopback(maxConcurrentRequests: 3);
    final results = await Future.wait([
      for (var i = 0; i < 20; i++)
        _fetch(Uri.parse('http://127.0.0.1:${server.port}/i$i.png'), transport),
    ]);
    expect(results, hasLength(20));
    expect(results.every((r) => r.bytes.length == _png.length), isTrue);
    expect(debugHtmlImageClientCount, 1);
    expect(server.peakOpen, lessThanOrEqualTo(3));
    expect(debugHtmlImagePeakActiveRequests, lessThanOrEqualTo(3));
    expect(server.paths.toSet(), hasLength(20));
  });

  test('concurrent fetches of one URL share a request', () async {
    final server = await _Server.start((request, _) async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await _sendPng(request);
    });
    addTearDown(server.close);
    final uri = Uri.parse('http://127.0.0.1:${server.port}/same.png');
    final transport = _loopback();
    await Future.wait([for (var i = 0; i < 5; i++) _fetch(uri, transport)]);
    expect(server.paths, ['/same.png']);
  });

  test('sends the user agent, Accept and custom headers only', () async {
    late HttpHeaders seen;
    final server = await _Server.start((request, _) async {
      seen = request.headers;
      await _sendPng(request);
    });
    addTearDown(server.close);
    await _fetch(
      Uri.parse('http://127.0.0.1:${server.port}/h.png'),
      _loopback(headers: {'X-Proxy-Token': 'abc'}),
    );
    expect(seen.value(HttpHeaders.userAgentHeader), 'Mozilla/5.0');
    expect(seen.value(HttpHeaders.acceptHeader), startsWith('image/webp'));
    expect(seen.value('x-proxy-token'), 'abc');
    expect(seen.value(HttpHeaders.refererHeader), isNull);
    expect(seen.value(HttpHeaders.cookieHeader), isNull);
    expect(seen.value(HttpHeaders.acceptLanguageHeader), isNull);
  });

  group('redirects', () {
    late _Server server;
    setUp(() async {
      server = await _Server.start((request, server) async {
        final path = request.uri.path;
        final hop = RegExp(r'^/r(\d+)$').firstMatch(path);
        if (hop != null) {
          final left = int.parse(hop.group(1)!);
          request.response
            ..statusCode = HttpStatus.found
            ..headers.set(
              HttpHeaders.locationHeader,
              left == 0 ? '/final.png' : '/r${left - 1}',
            );
          await request.response.close();
          return;
        }
        if (path == '/cross') {
          request.response
            ..statusCode = HttpStatus.movedPermanently
            ..headers.set(
              HttpHeaders.locationHeader,
              'http://localhost:${server.port}/landing.png',
            );
          await request.response.close();
          return;
        }
        await _sendPng(request);
      });
    });
    tearDown(() => server.close());

    test('a chain within the limit succeeds', () async {
      final result = await _fetch(
        Uri.parse('http://127.0.0.1:${server.port}/r2'),
        _loopback(maxRedirects: 3),
      );
      expect(result.bytes, _png);
      expect(result.uri?.path, '/final.png');
    });

    test('a chain past the limit fails', () async {
      await expectLater(
        _fetch(
          Uri.parse('http://127.0.0.1:${server.port}/r5'),
          _loopback(maxRedirects: 3),
        ),
        _fails(HtmlImageLoadFailure.redirectLimit),
      );
    });

    test('custom headers are dropped once a hop leaves the host', () async {
      await _fetch(
        Uri.parse('http://127.0.0.1:${server.port}/cross'),
        _loopback(headers: {'X-Proxy-Token': 'abc'}),
      );
      expect(server.requests, hasLength(2));
      expect(server.requests[0].headers.value('x-proxy-token'), 'abc');
      expect(server.requests[1].headers.value('x-proxy-token'), isNull);
    });
  });

  group('private networks', () {
    test('private names are refused at redirect before DNS', () async {
      final server = await _Server.start((request, _) async {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, 'http://printer.lan/x.png');
        await request.response.close();
      });
      addTearDown(server.close);
      debugHtmlImageLookup = (host) async => fail('unexpected lookup: $host');
      await expectLater(
        _fetch(
          Uri.parse('http://127.0.0.1:${server.port}/redirect'),
          HtmlImageTransport.of(
            HtmlRemoteImagePolicy.allowAll,
            exemptHost: '127.0.0.1',
          ),
        ),
        _fails(
          HtmlImageLoadFailure.blocked,
          HtmlImageBlockReason.privateNetwork,
        ),
      );
    });
    test('a DNS answer with a private address is refused', () async {
      final looked = <String>[];
      debugHtmlImageLookup = (host) async {
        looked.add(host);
        return [InternetAddress('10.0.0.5')];
      };
      await expectLater(
        _fetch(
          Uri.parse('http://images.example.com/a.png'),
          HtmlImageTransport.of(HtmlRemoteImagePolicy.allowAll),
        ),
        _fails(
          HtmlImageLoadFailure.blocked,
          HtmlImageBlockReason.privateNetwork,
        ),
      );
      expect(looked, ['images.example.com']);
    });

    test('decimal, octal and hex IPv4 hosts are refused', () async {
      debugHtmlImageLookup = (host) async =>
          fail('no lookup for a literal host: $host');
      for (final host in ['2130706433', '0177.0.0.1', '0x7f.0.0.1']) {
        await expectLater(
          _fetch(
            Uri.parse('http://$host/a.png'),
            HtmlImageTransport.of(HtmlRemoteImagePolicy.allowAll),
          ),
          _fails(
            HtmlImageLoadFailure.blocked,
            HtmlImageBlockReason.privateNetwork,
          ),
          reason: host,
        );
      }
    });

    test('a proxy endpoint is connected with the app\'s TLS settings, and '
        'its redirects are checked', () async {
      final serverContext = SecurityContext()
        ..useCertificateChainBytes(_certPem.codeUnits)
        ..usePrivateKeyBytes(_keyPem.codeUnits);
      final server = await _Server.start((request, server) async {
        switch (request.uri.queryParameters['url']) {
          case 'https://cdn.example.com/insecure.png':
            request.response
              ..statusCode = HttpStatus.found
              ..headers.set(
                HttpHeaders.locationHeader,
                'http://cdn.example.com/a.png',
              );
          case 'https://cdn.example.com/private.png':
            request.response
              ..statusCode = HttpStatus.found
              ..headers.set(
                HttpHeaders.locationHeader,
                'https://10.0.0.5/a.png',
              );
          default:
            await _sendPng(request);
            return;
        }
        await request.response.close();
      }, context: serverContext);
      addTearDown(server.close);
      // The app trusts its proxy's private certificate through
      // HttpOverrides, as hosts whose proxy uses a private CA do.
      HttpOverrides.global = _TrustingHttp();
      final looked = <String>[];
      debugHtmlImageLookup = (host) async {
        looked.add(host);
        return [InternetAddress('93.184.216.34')];
      };
      final resolver = DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy.allowAll.copyWith(
          urlRewriter: HtmlImageProxy(
            Uri.parse('https://127.0.0.1:${server.port}/img'),
          ),
        ),
      );
      HtmlRemoteImage remote(String src) =>
          (resolver.resolveRequest(HtmlImageRequest(src: src)).provider!
                      as HtmlBoundedImage)
                  .imageProvider
              as HtmlRemoteImage;

      final ok = await remote('https://cdn.example.com/a.png').loadEncoded();
      expect(ok.bytes, _png);
      // Only the proxy was contacted, never the image's host.
      expect(looked, isEmpty);
      expect(
        server.requests.single.uri.queryParameters['url'],
        'https://cdn.example.com/a.png',
      );

      await expectLater(
        remote('https://cdn.example.com/insecure.png').loadEncoded(),
        _fails(HtmlImageLoadFailure.blocked, HtmlImageBlockReason.insecure),
      );
      await expectLater(
        remote('https://cdn.example.com/private.png').loadEncoded(),
        _fails(
          HtmlImageLoadFailure.blocked,
          HtmlImageBlockReason.privateNetwork,
        ),
      );
      expect(looked, isEmpty);
    });
  });

  test(
    'pinned TLS can use policy roots and a policy certificate callback',
    () async {
      final context = SecurityContext()
        ..useCertificateChainBytes(_certPem.codeUnits)
        ..usePrivateKeyBytes(_keyPem.codeUnits);
      final server = await _Server.start(
        (request, _) => _sendPng(request),
        context: context,
      );
      addTearDown(server.close);
      final public = InternetAddress('93.184.216.34');
      debugHtmlImageLookup = (_) async => [public];
      debugHtmlImageConnectAddress = (vetted) {
        expect(vetted, public);
        return InternetAddress.loopbackIPv4;
      };
      final uri = Uri.parse('https://proxy.example.test:${server.port}/a.png');
      const base = HtmlRemoteImagePolicy.allowAll;
      await expectLater(
        _fetch(uri, HtmlImageTransport.of(base)),
        _fails(HtmlImageLoadFailure.connectionFailed),
      );
      final withRoot = HtmlImageTransport.of(
        base.copyWith(trustedCertificates: [_rootPem], trustSystemRoots: false),
      );
      expect((await _fetch(uri, withRoot)).bytes, _png);
      await expectLater(
        _fetch(uri.replace(host: 'other.example.test'), withRoot),
        _fails(HtmlImageLoadFailure.connectionFailed),
      );
      HtmlImageCertificate? received;
      final trusted = base.copyWith(
        onBadCertificate: (certificate, host, port) {
          expect(host, uri.host);
          expect(port, uri.port);
          received = certificate;
          return true;
        },
      );
      expect((await _fetch(uri, HtmlImageTransport.of(trusted))).bytes, _png);
      expect(received?.subject, contains(uri.host));
      expect(debugHtmlImageClientCount, 3);
    },
  );

  group('the app\'s networking', () {
    test('an HttpOverrides proxy carries vetted image requests', () async {
      // The proxy serves every image; the hosts are checked first.
      final proxy = await _Server.start((request, server) => _sendPng(request));
      addTearDown(proxy.close);
      HttpOverrides.global = _ProxiedHttp(proxy.port);
      final looked = <String>[];
      debugHtmlImageLookup = (host) async {
        looked.add(host);
        return switch (host) {
          // Behind the proxy, the host need not resolve here.
          'outside.example.com' => throw const SocketException('no address'),
          'intranet.example.com' => [InternetAddress('10.0.0.5')],
          _ => [InternetAddress('93.184.216.34')],
        };
      };
      final transport = HtmlImageTransport.of(HtmlRemoteImagePolicy.allowAll);
      for (final host in ['images.example.com', 'outside.example.com']) {
        final image = await _fetch(Uri.parse('http://$host/a.png'), transport);
        expect(image.bytes, _png, reason: host);
      }
      expect(proxy.requests.map((request) => request.uri.host), [
        'images.example.com',
        'outside.example.com',
      ]);
      // A host that resolves to the local network is still refused, and so
      // is a literal private host, without reaching the proxy.
      for (final url in [
        'http://intranet.example.com/a.png',
        'http://10.0.0.6/a.png',
      ]) {
        await expectLater(
          _fetch(Uri.parse(url), transport),
          _fails(
            HtmlImageLoadFailure.blocked,
            HtmlImageBlockReason.privateNetwork,
          ),
          reason: url,
        );
      }
      expect(proxy.requests, hasLength(2));
      expect(looked, contains('intranet.example.com'));
      // Requests queued for the one connection to the proxy are each
      // checked: the proxy's connection is not kept for the next host.
      final one = HtmlImageTransport.of(
        HtmlRemoteImagePolicy.allowAll.copyWith(maxConnectionsPerHost: 1),
      );
      final results = await Future.wait([
        for (final host in [
          'images.example.com',
          'intranet.example.com',
          'outside.example.com',
          'intranet.example.com',
        ])
          _fetch(Uri.parse('http://$host/b.png?$host'), one).then<Object>(
            (image) => image.bytes.length,
            onError: (Object error) => error,
          ),
      ]);
      expect(results[0], _png.length);
      expect(results[2], _png.length);
      for (final refused in [results[1], results[3]]) {
        expect(
          refused,
          isA<HtmlImageLoadException>().having(
            (e) => e.blockReason,
            'blockReason',
            HtmlImageBlockReason.privateNetwork,
          ),
        );
      }
      expect(
        proxy.requests.map((request) => request.uri.host),
        isNot(contains('intranet.example.com')),
      );
    });

    test(
      'https through an HttpOverrides proxy uses its TLS settings',
      () async {
        // The image host's certificate uses a private CA. Only
        // the app's badCertificateCallback accepts it.
        final serverContext = SecurityContext()
          ..useCertificateChainBytes(_certPem.codeUnits)
          ..usePrivateKeyBytes(_keyPem.codeUnits);
        final server = await _Server.start(
          (request, server) => _sendPng(request),
          context: serverContext,
        );
        addTearDown(server.close);
        final tunnel = await _TunnelProxy.start(server.port);
        addTearDown(tunnel.close);
        HttpOverrides.global = _ProxiedHttp(tunnel.port, trusting: true);
        debugHtmlImageLookup = (host) async =>
            throw const SocketException('no address');
        final image = await _fetch(
          Uri.parse('https://images.example.com/a.png'),
          HtmlImageTransport.of(HtmlRemoteImagePolicy.allowAll),
        );
        expect(image.bytes, _png);
        expect(tunnel.requested, ['images.example.com:443']);
        expect(server.paths, ['/a.png']);
      },
    );

    test('pinConnections: false connects through the app\'s client after the '
        'address check', () async {
      final server = await _Server.start(
        (request, server) => _sendPng(request),
      );
      addTearDown(server.close);
      final app = _AppClientHttp(server.port);
      HttpOverrides.global = app;
      final looked = <String>[];
      debugHtmlImageLookup = (host) async {
        looked.add(host);
        return [
          InternetAddress(
            host == 'intranet.example.com' ? '10.0.0.5' : '93.184.216.34',
          ),
        ];
      };
      final policy = HtmlRemoteImagePolicy.allowAll.copyWith(
        pinConnections: false,
      );
      expect(policy.pinConnections, isFalse);
      expect(HtmlRemoteImagePolicy.allowAll.pinConnections, isTrue);
      expect(policy, isNot(HtmlRemoteImagePolicy.allowAll));
      final transport = HtmlImageTransport.of(policy);
      final image = await _fetch(
        Uri.parse('http://images.example.com/a.png'),
        transport,
      );
      expect(image.bytes, _png);
      expect(app.connected.single.host, 'images.example.com');
      expect(looked, ['images.example.com']);
      await expectLater(
        _fetch(Uri.parse('http://intranet.example.com/a.png'), transport),
        _fails(
          HtmlImageLoadFailure.blocked,
          HtmlImageBlockReason.privateNetwork,
        ),
      );
      expect(app.connected, hasLength(1));
    });
  });

  group('connections', () {
    test('every resolved address is tried in turn', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((socket) => socket.destroy());
      // ::1 refuses (the server listens on IPv4 only); 127.0.0.1 accepts.
      final socket = await debugHtmlImageConnectAny([
        InternetAddress.loopbackIPv6,
        InternetAddress.loopbackIPv4,
      ], server.port);
      expect(socket.remoteAddress, InternetAddress.loopbackIPv4);
      socket.destroy();
    });

    test('a hanging first address does not hold the connection', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((socket) => socket.destroy());
      final watch = Stopwatch()..start();
      // A non-routable address never answers.
      final socket = await debugHtmlImageConnectAny([
        InternetAddress('10.255.255.1'),
        InternetAddress.loopbackIPv4,
      ], server.port).timeout(const Duration(seconds: 5));
      expect(socket.remoteAddress, InternetAddress.loopbackIPv4);
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 3000)).inMilliseconds),
      );
      socket.destroy();
    }, tags: [perfTag]);

    test('a slow host lookup counts against the connection timeout', () async {
      debugHtmlImageLookup = (host) async {
        await Future<void>.delayed(const Duration(seconds: 4));
        return [InternetAddress('93.184.216.34')];
      };
      final watch = Stopwatch()..start();
      await expectLater(
        _fetch(
          Uri.parse('https://images.example.com/a.png'),
          HtmlImageTransport.of(
            HtmlRemoteImagePolicy.allowAll.copyWith(
              connectionTimeout: const Duration(seconds: 1),
            ),
          ),
        ),
        _fails(HtmlImageLoadFailure.timedOut),
      );
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 3000)).inMilliseconds),
      );
    }, tags: [perfTag]);

    test('network failures are HtmlImageLoadExceptions', () async {
      debugHtmlImageLookup = (host) async =>
          throw SocketException('Failed host lookup: $host');
      await expectLater(
        _fetch(
          Uri.parse('https://nx.test/a.png'),
          HtmlImageTransport.of(HtmlRemoteImagePolicy.allowAll),
        ),
        _fails(HtmlImageLoadFailure.connectionFailed),
      );
      // A refused connection.
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      await expectLater(
        _fetch(Uri.parse('http://127.0.0.1:$port/a.png'), _loopback()),
        _fails(HtmlImageLoadFailure.connectionFailed),
      );
      // A TLS failure (a certificate issued by an untrusted private CA).
      final serverContext = SecurityContext()
        ..useCertificateChainBytes(_certPem.codeUnits)
        ..usePrivateKeyBytes(_keyPem.codeUnits);
      final server = await _Server.start(
        (request, server) => _sendPng(request),
        context: serverContext,
      );
      addTearDown(server.close);
      await expectLater(
        _fetch(
          Uri.parse('https://127.0.0.1:${server.port}/a.png'),
          _loopback(),
        ),
        _fails(HtmlImageLoadFailure.connectionFailed),
      );
    });

    test('a connect timeout is timedOut', () async {
      final watch = Stopwatch()..start();
      await expectLater(
        _fetch(
          Uri.parse('http://10.255.255.1/a.png'),
          HtmlImageTransport.of(
            const HtmlRemoteImagePolicy(
              mode: HtmlRemoteImageMode.allow,
              blockPrivateNetworks: false,
              connectionTimeout: Duration(seconds: 1),
            ),
          ),
        ),
        _fails(HtmlImageLoadFailure.timedOut),
      );
      expect(
        watch.elapsedMilliseconds,
        lessThan(perfBudget(const Duration(milliseconds: 4000)).inMilliseconds),
      );
    }, tags: [perfTag]);
  });

  group('limits', () {
    late _Server server;
    setUp(() async {
      server = await _Server.start((request, _) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/declared-large':
            response.contentLength = 4096;
            response.add(Uint8List(4096));
          case '/chunked-large':
            for (var i = 0; i < 8; i++) {
              response.add(Uint8List(1024));
              await response.flush();
            }
          case '/stall':
            response.add(_png.sublist(0, 8));
            await response.flush();
            await Future<void>.delayed(const Duration(seconds: 3));
          case '/steady':
            // Segments of a full packet each, so nothing waits to coalesce.
            for (var i = 0; i < 8; i++) {
              response.add(Uint8List(1500)..fillRange(0, 1500, i));
              await response.flush();
              await Future<void>.delayed(const Duration(milliseconds: 150));
            }
          case '/missing':
            response.statusCode = HttpStatus.notFound;
          case '/empty':
            break;
          default:
            response.add(_png);
        }
        await response.close();
      });
    });
    tearDown(() => server.close());

    Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

    test('a Content-Length above the cap aborts', () async {
      await expectLater(
        _fetch(at('/declared-large'), _loopback(), maxBytes: 1024),
        _fails(HtmlImageLoadFailure.tooLarge),
      );
    });

    test('a chunked body past the cap aborts', () async {
      await expectLater(
        _fetch(at('/chunked-large'), _loopback(), maxBytes: 2000),
        _fails(HtmlImageLoadFailure.tooLarge),
      );
    });

    test('a stalled body hits the idle timeout', () async {
      await expectLater(
        _fetch(
          at('/stall'),
          _loopback(idleTimeout: const Duration(milliseconds: 300)),
        ),
        _fails(HtmlImageLoadFailure.timedOut),
      );
    });

    test('a slow but steady body completes', () async {
      // About 1.2 s in total, longer than the idle timeout but never that
      // long without bytes.
      final result = await _fetch(
        at('/steady'),
        _loopback(idleTimeout: const Duration(milliseconds: 800)),
      );
      expect(result.bytes, hasLength(8 * 1500));
    });

    test('a status other than 200 fails', () async {
      await expectLater(
        _fetch(at('/missing'), _loopback()),
        throwsA(
          isA<HtmlImageLoadException>()
              .having(
                (e) => e.failure,
                'failure',
                HtmlImageLoadFailure.httpStatus,
              )
              .having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });

    test('an empty body fails', () async {
      await expectLater(
        _fetch(at('/empty'), _loopback()),
        _fails(HtmlImageLoadFailure.emptyBody),
      );
    });
  });

  group('byte cache', () {
    test('a hit makes no request; responses are written', () async {
      final server = await _Server.start((request, _) async {
        await _sendPng(
          request,
          request.uri.path == '/private.png'
              ? {HttpHeaders.cacheControlHeader: 'no-store'}
              : {HttpHeaders.cacheControlHeader: 'public, max-age=600'},
        );
      });
      addTearDown(server.close);
      final cache = _MemoryByteCache();
      final transport = _loopback(byteCache: cache);
      final cached = Uri.parse('http://127.0.0.1:${server.port}/cached.png');
      cache.entries[cached] = _png;
      expect((await _fetch(cached, transport)).bytes, _png);
      expect(server.requests, isEmpty);

      final fresh = Uri.parse('http://127.0.0.1:${server.port}/fresh.png');
      await _fetch(fresh, transport);
      expect(cache.writes[fresh], const Duration(seconds: 600));

      final private = Uri.parse('http://127.0.0.1:${server.port}/private.png');
      await _fetch(private, transport);
      expect(cache.entries.containsKey(private), isFalse);
    });
  });

  test('releasing a scope aborts its fetch and drops queued ones', () async {
    final server = await _HangingServer.start();
    addTearDown(server.close);
    final scope = Object();
    final transport = _loopback(maxConcurrentRequests: 1);
    final results = [
      for (final path in ['/1.png', '/2.png', '/3.png'])
        htmlFetchRemoteImage(
          Uri.parse('http://127.0.0.1:${server.port}$path'),
          transport,
          1 << 20,
          scope: scope,
        ),
    ];
    for (var i = 0; i < 200 && server.started.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    // Let the response headers and the first bytes arrive.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server.started, ['/1.png']);
    htmlReleaseImageScope(scope);
    for (final result in results) {
      await expectLater(result, throwsA(isA<HtmlImageFetchCancelled>()));
    }
    for (var i = 0; i < 200 && server.closed.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(server.closed, ['/1.png'], reason: 'the connection was closed');
    expect(server.started, ['/1.png'], reason: 'queued fetches never ran');
    expect(debugHtmlImageFetches, isEmpty);
  });

  test('a fetch another view still wants is not cancelled', () async {
    final server = await _HangingServer.start();
    addTearDown(server.close);
    final uri = Uri.parse('http://127.0.0.1:${server.port}/shared.png');
    final transport = _loopback();
    final first = Object();
    final second = Object();
    unawaited(
      htmlFetchRemoteImage(
        uri,
        transport,
        1 << 20,
        scope: first,
      ).then((_) {}, onError: (Object _) {}),
    );
    unawaited(
      htmlFetchRemoteImage(
        uri,
        transport,
        1 << 20,
        scope: second,
      ).then((_) {}, onError: (Object _) {}),
    );
    for (var i = 0; i < 200 && server.started.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    htmlReleaseImageScope(first);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(server.closed, isEmpty);
    expect(debugHtmlImageFetches.single.scopes, 1);
    htmlReleaseImageScope(second);
    for (var i = 0; i < 200 && server.closed.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(server.closed, ['/shared.png']);
  });

  testWidgets('disposing the view aborts its fetches and drops queued ones', (
    tester,
  ) async {
    late _HangingServer server;
    await tester.runAsync(() async {
      server = await _HangingServer.start();
    });
    addTearDown(() => tester.runAsync(server.close));
    final port = server.port;
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView(
          html:
              '<img src="http://127.0.0.1:$port/1.png" width="20" height="20">'
              '<img src="http://127.0.0.1:$port/2.png" width="20" height="20">'
              '<img src="http://127.0.0.1:$port/3.png" width="20" height="20">',
          config: const HtmlRenderConfig(
            imageResolver: DefaultHtmlImageResolver(
              remoteImages: HtmlRemoteImagePolicy(
                mode: HtmlRemoteImageMode.allow,
                blockPrivateNetworks: false,
                maxConcurrentRequests: 1,
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 100 && server.started.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(server.started, ['/1.png']);
    expect(debugHtmlImageFetches, hasLength(3));
    await tester.pumpWidget(const SizedBox());
    expect(debugHtmlImageFetches, isEmpty);
    for (var i = 0; i < 100 && server.closed.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    // The open request was aborted (the server saw its client go), and the
    // queued ones never connected.
    expect(server.closed, ['/1.png']);
    expect(server.started, ['/1.png']);
    // Nothing is left pending in the image cache: a later open starts again.
    expect(PaintingBinding.instance.imageCache.pendingImageCount, 0);
  });
}

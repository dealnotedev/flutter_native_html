import 'dart:io';

import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_test/flutter_test.dart';

import 'hosts.dart' as hosts;

/// Counts network activity and permits connections only to its own loopback server.
final class NetworkSentinel {
  NetworkSentinel._(this._server);

  final HttpServer _server;
  final _connections = <int>{};
  final requestedPaths = <String>{};
  final lookups = <String>[];
  final _http = _CountingHttp();
  late final _CountingIo _sockets;
  late final HttpOverrides? _previousHttp;
  late final IOOverrides? _previousIo;
  late final HtmlImageLookup _previousLookup;

  String get loopbackHost => '127.0.0.1:${_server.port}';
  int get httpClientsCreated => _http.clients;
  int get socketConnects => _sockets.connects;
  int get acceptedConnections => _connections.length;

  /// With [holdResponses], requests stay open until [stop] closes the server.
  static Future<NetworkSentinel> start(
    WidgetTester tester, {
    bool holdResponses = false,
  }) async {
    final server = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    final sentinel = NetworkSentinel._(server);
    sentinel._previousHttp = HttpOverrides.current;
    sentinel._previousIo = IOOverrides.current;
    sentinel._previousLookup = debugHtmlImageLookup;
    sentinel._sockets = _CountingIo(server.port);
    await tester.runAsync(() async {
      server.listen((request) async {
        final port = request.connectionInfo?.remotePort;
        if (port != null) sentinel._connections.add(port);
        sentinel.requestedPaths.add(request.uri.path);
        if (holdResponses) return;
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });
    });
    HttpOverrides.global = sentinel._http;
    IOOverrides.global = sentinel._sockets;
    debugHtmlImageLookup = (host) async {
      sentinel.lookups.add(host);
      return [InternetAddress.loopbackIPv4];
    };
    debugResetHtmlImageNetwork();
    return sentinel;
  }

  Future<void> settle(WidgetTester tester, {int frames = 20}) =>
      hosts.settle(tester, frames: frames);

  void expectNoNetwork({String? reason}) {
    expect(httpClientsCreated, 0, reason: reason);
    expect(socketConnects, 0, reason: reason);
    expect(lookups, isEmpty, reason: reason);
    expect(acceptedConnections, 0, reason: reason);
    expect(requestedPaths, isEmpty, reason: reason);
  }

  Future<void> stop(WidgetTester tester) async {
    debugResetHtmlImageNetwork();
    debugHtmlImageLookup = _previousLookup;
    HttpOverrides.global = _previousHttp;
    IOOverrides.global = _previousIo;
    await tester.runAsync(() => _server.close(force: true));
  }
}

class _CountingHttp extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    return client;
  }
}

final class _CountingIo extends IOOverrides {
  _CountingIo(this.port);
  final int port;
  int connects = 0;

  void _before(Object? host, int destination) {
    connects++;
    if ((host != '127.0.0.1' && host != InternetAddress.loopbackIPv4) ||
        destination != port) {
      throw const SocketException(
        'The test network sentinel rejected this connection',
      );
    }
  }

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    _before(host, port);
    return super.socketConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
      timeout: timeout,
    );
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) {
    _before(host, port);
    return super.socketStartConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
    );
  }
}

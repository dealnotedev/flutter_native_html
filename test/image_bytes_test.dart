import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/images/image_fetcher_io.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 1x1 PNG (synthetic test content).
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

/// The first bytes of a GIF (enough for sniffing).
final _gif = Uint8List.fromList(ascii.encode('GIF89a') + [1, 0, 1, 0, 0]);

HtmlImageInfo _image(String src, {Map<String, String> attributes = const {}}) =>
    HtmlImageInfo(src: src, attributes: attributes);

void main() {
  test('a data PNG gives its bytes, type and a name', () async {
    final bytes = await resolveHtmlImageBytes(
      _image('data:image/png;base64,${base64Encode(_png)}'),
    );
    expect(bytes!.bytes, _png);
    expect(bytes.mimeType, 'image/png');
    expect(bytes.fileName, 'image.png');
  });

  test('the declared type is corrected by the bytes', () async {
    final bytes = await resolveHtmlImageBytes(
      _image('data:image/jpeg;base64,${base64Encode(_gif)}'),
    );
    expect(bytes!.mimeType, 'image/gif');
    expect(bytes.fileName, 'image.gif');
  });

  test('an SVG data image reports image/svg+xml', () async {
    const svg =
        '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"></svg>';
    final bytes = await resolveHtmlImageBytes(
      _image('data:image/svg+xml,${Uri.encodeComponent(svg)}'),
    );
    expect(bytes!.mimeType, 'image/svg+xml');
    expect(bytes.fileName, 'image.svg');
    expect(utf8.decode(bytes.bytes), svg);
  });

  test('cid images come from the map or the loader', () async {
    final asked = <String>[];
    final resolver = DefaultHtmlImageResolver(
      inlineAttachments: {'logo@example.com': _png},
      attachmentLoader: (id) async {
        asked.add(id);
        return id == 'chart' ? _gif : null;
      },
    );
    final logo = await resolveHtmlImageBytes(
      _image('cid:logo@example.com'),
      resolver: resolver,
    );
    expect(logo!.bytes, _png);
    // The Content-ID without its unsafe characters and with the type's
    // extension.
    expect(logo.fileName, 'logoexample.png');
    final chart = await resolveHtmlImageBytes(
      _image('cid:chart'),
      resolver: resolver,
    );
    expect(chart!.mimeType, 'image/gif');
    expect(chart.fileName, 'chart.gif');
    expect(asked, ['chart']);
    expect(
      await resolveHtmlImageBytes(_image('cid:missing'), resolver: resolver),
      isNull,
    );
  });

  test('other providers return null; a MemoryImage gives its bytes', () async {
    expect(
      await resolveHtmlImageBytes(
        _image('cid:x'),
        resolver: _Fixed(MemoryImage(_png)),
      ),
      isA<HtmlImageBytes>().having((b) => b.bytes, 'bytes', _png),
    );
    expect(
      await resolveHtmlImageBytes(
        _image('cid:x'),
        resolver: _Fixed(const AssetImage('a.png')),
      ),
      isNull,
    );
  });

  group('remote images', () {
    HttpOverrides? previous;
    late HttpServer server;
    final requested = <String>[];
    setUp(() async {
      previous = HttpOverrides.current;
      HttpOverrides.global = _RealHttp();
      debugResetHtmlImageNetwork();
      requested.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        requested.add(request.uri.toString());
        request.response
          ..headers.contentType = ContentType('application', 'octet-stream')
          ..add(_png);
        await request.response.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      debugResetHtmlImageNetwork();
      HttpOverrides.global = previous;
    });

    test('a blocked image returns null and is never fetched', () async {
      final bytes = await resolveHtmlImageBytes(
        _image('http://127.0.0.1:${server.port}/a.png'),
      );
      expect(bytes, isNull);
      expect(requested, isEmpty);
    });

    test('an allowed image is fetched with the transport', () async {
      const resolver = DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy(
          mode: HtmlRemoteImageMode.allow,
          blockPrivateNetworks: false,
        ),
      );
      final bytes = await resolveHtmlImageBytes(
        _image('http://127.0.0.1:${server.port}/photos/sale-2026.png?w=600'),
        resolver: resolver,
      );
      expect(bytes!.bytes, _png);
      // The bytes say PNG, whatever the server said.
      expect(bytes.mimeType, 'image/png');
      expect(bytes.fileName, 'sale-2026.png');
      expect(requested, ['/photos/sale-2026.png?w=600']);
    });

    test('a relative source resolves against the document base', () async {
      const resolver = DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy(
          mode: HtmlRemoteImageMode.allow,
          blockPrivateNetworks: false,
        ),
      );
      final bytes = await resolveHtmlImageBytes(
        HtmlImageInfo(
          src: 'logo.png',
          width: 40,
          height: 20,
          documentBaseUri: Uri.parse('http://127.0.0.1:${server.port}/assets/'),
        ),
        resolver: resolver,
      );
      expect(bytes!.bytes, _png);
      expect(requested, ['/assets/logo.png']);
    });

    test('file names are sanitized', () async {
      const resolver = DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy(
          mode: HtmlRemoteImageMode.allow,
          blockPrivateNetworks: false,
        ),
      );
      Future<String?> name(String path) async => (await resolveHtmlImageBytes(
        _image('http://127.0.0.1:${server.port}$path'),
        resolver: resolver,
      ))?.fileName;

      expect(await name('/a/b/../../x.jpg'), 'x.png');
      expect(await name('/f%C3%BCr%20dich.png?token=1#top'), 'frdich.png');
      expect(await name('/..'), 'image.png');
      expect(await name('/'), 'image.png');
      final long = 'a' * 300;
      final named = await name('/$long.png');
      expect(named!.length, lessThanOrEqualTo(128));
      expect(named, endsWith('.png'));
    });
  });
}

class _Fixed extends HtmlImageResolver {
  _Fixed(this.provider);

  final ImageProvider provider;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      HtmlImageResolution.image(provider);
}

/// Real sockets for the loopback server.
class _RealHttp extends HttpOverrides {}

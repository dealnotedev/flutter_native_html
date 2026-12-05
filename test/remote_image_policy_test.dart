import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/html_image_providers.dart'
    show htmlImageSourceForLoading;
import 'package:flutter_native_html/src/config/remote_image_provider_io.dart';
import 'package:flutter_native_html/src/images/attachment_image.dart';
import 'package:flutter_native_html/src/widget/html_image_placeholder.dart';
import 'package:flutter_test/flutter_test.dart';

HtmlImageResolution _resolve(
  DefaultHtmlImageResolver resolver,
  String src, {
  double? width,
  double? height,
  Uri? documentBaseUri,
}) => resolver.resolveRequest(
  HtmlImageRequest(
    src: htmlImageSourceForLoading(src),
    tag: 'img',
    declaredWidth: width,
    declaredHeight: height,
    documentBaseUri: documentBaseUri,
  ),
);

/// The remote provider behind a resolution.
HtmlRemoteImage _remote(HtmlImageResolution resolution) =>
    (resolution.provider! as HtmlBoundedImage).imageProvider as HtmlRemoteImage;

HtmlImageBlockReason? _reason(
  HtmlRemoteImagePolicy policy,
  String src, {
  double? width,
  double? height,
}) {
  final result = _resolve(
    DefaultHtmlImageResolver(remoteImages: policy),
    src,
    width: width,
    height: height,
  );
  return result.hasImage ? null : result.blockReason;
}

const _allow = HtmlRemoteImagePolicy.allowAll;

void main() {
  test('the native resolver advertises the Dart HTTP transport', () {
    expect(
      HtmlRemoteImagePolicy.transport,
      HtmlRemoteImageTransport.nativeHttp,
    );
  });

  test(
    'single-label and private-suffix hosts are refused before resolution',
    () {
      const resolver = DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy.allowAll,
      );
      for (final host in [
        'intranet',
        'printer.lan',
        'nas.home',
        'x.corp',
        'box.localdomain',
        'wiki.intranet',
        'x.private',
      ]) {
        final result = _resolve(resolver, 'http://$host/x.png');
        expect(
          result.blockReason,
          HtmlImageBlockReason.privateNetwork,
          reason: host,
        );
      }
      expect(
        _resolve(resolver, 'https://images.example.test/x.png').hasImage,
        isTrue,
      );
    },
  );

  group('modes', () {
    test('the default resolver blocks every remote source', () {
      const resolver = DefaultHtmlImageResolver();
      for (final src in [
        'http://img.example.com/a.png',
        'https://img.example.com/a.png',
        '//img.example.com/a.png',
      ]) {
        final result = _resolve(resolver, src);
        expect(result.blockedRemote, isTrue, reason: src);
        expect(result.blockReason, HtmlImageBlockReason.remoteContent);
      }
      expect(resolver.effectiveRemoteImages, HtmlRemoteImagePolicy.block);
    });

    test('allowAll loads them', () {
      const resolver = DefaultHtmlImageResolver(remoteImages: _allow);
      for (final src in [
        'http://img.example.com/a.png',
        'https://img.example.com/a.png',
        '//img.example.com/a.png',
      ]) {
        expect(_resolve(resolver, src).hasImage, isTrue, reason: src);
      }
      // `//host` loads over https.
      expect(
        _remote(_resolve(resolver, '//img.example.com/a.png')).uri.scheme,
        'https',
      );
      // allowRemoteImages: true is the shorthand.
      expect(
        const DefaultHtmlImageResolver(
          allowRemoteImages: true,
        ).effectiveRemoteImages,
        _allow,
      );
    });

    test('allowListed by host', () {
      const policy = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: {'cdn.example.com', '*.shop.example', '.news.example'},
      );
      expect(_reason(policy, 'https://cdn.example.com/a.png'), isNull);
      expect(_reason(policy, 'https://img.cdn.example.com/a.png'), isNull);
      expect(_reason(policy, 'https://shop.example/a.png'), isNull);
      expect(_reason(policy, 'https://a.b.shop.example/a.png'), isNull);
      expect(_reason(policy, 'https://news.example/a.png'), isNull);
      expect(
        _reason(policy, 'https://other.example/a.png'),
        HtmlImageBlockReason.notAllowListed,
      );
      // A suffix that is not a label boundary does not match.
      expect(
        _reason(policy, 'https://evilcdn.example.com/a.png'),
        HtmlImageBlockReason.notAllowListed,
      );
      // Ports are ignored.
      expect(_reason(policy, 'https://cdn.example.com:8443/a.png'), isNull);
    });

    test('allowListed hosts compare in punycode', () {
      const unicode = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: {'bücher.example'},
      );
      expect(_reason(unicode, 'https://xn--bcher-kva.example/a.png'), isNull);
      expect(_reason(unicode, 'https://bücher.example/a.png'), isNull);
      const ascii = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: {'XN--BCHER-KVA.example.'},
      );
      expect(_reason(ascii, 'https://bücher.example/a.png'), isNull);
    });

    test('allowListed by sender', () {
      HtmlImageBlockReason? fromSender(String? sender, Set<String> trusted) =>
          _reason(
            HtmlRemoteImagePolicy(
              mode: HtmlRemoteImageMode.allowListed,
              trustedSenders: trusted,
              sender: sender,
            ),
            'https://img.example.net/a.png',
          );
      expect(fromSender('News@Example.com', {'news@example.com'}), isNull);
      expect(
        fromSender('other@example.com', {'news@example.com'}),
        HtmlImageBlockReason.notAllowListed,
      );
      expect(fromSender('a@example.com', {'@example.com'}), isNull);
      expect(fromSender('a@example.com', {'EXAMPLE.com'}), isNull);
      expect(fromSender('a@mail.example.com', {'example.com'}), isNull);
      expect(
        fromSender('a@notexample.com', {'example.com'}),
        HtmlImageBlockReason.notAllowListed,
      );
      expect(fromSender('a@bücher.example', {'xn--bcher-kva.example'}), isNull);
      expect(
        fromSender(null, {'example.com'}),
        HtmlImageBlockReason.notAllowListed,
      );
    });

    test('blockedHosts beats allow and allowListed', () {
      const allow = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allow,
        blockedHosts: {'ads.example.com'},
      );
      expect(
        _reason(allow, 'https://x.ads.example.com/a.png'),
        HtmlImageBlockReason.blockedHost,
      );
      expect(_reason(allow, 'https://example.com/a.png'), isNull);
      const listed = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: {'example.com'},
        trustedSenders: {'example.com'},
        sender: 'news@example.com',
        blockedHosts: {'ads.example.com'},
      );
      expect(
        _reason(listed, 'https://ads.example.com/a.png'),
        HtmlImageBlockReason.blockedHost,
      );
    });
  });

  group('safety rules', () {
    test('trackers are skipped in every mode, spacers are not', () {
      expect(
        _reason(_allow, 'https://t.example/p.gif', width: 1, height: 1),
        HtmlImageBlockReason.tracker,
      );
      expect(
        _reason(_allow, 'https://t.example/p.gif', width: 1, height: 20),
        isNull,
      );
      expect(
        _reason(
          HtmlRemoteImagePolicy.block,
          'https://t.example/p.gif',
          width: 1,
          height: 1,
        ),
        HtmlImageBlockReason.tracker,
      );
      expect(
        _reason(
          _allow.copyWith(skipTrackers: false),
          'https://t.example/p.gif',
          width: 1,
          height: 1,
        ),
        isNull,
      );
    });

    test('literal private hosts are blocked', () {
      for (final src in [
        'http://127.0.0.1/a.png',
        'http://[::1]/a.png',
        'http://10.0.0.5/a.png',
        'http://192.168.1.1/a.png',
        'http://169.254.169.254/latest/meta-data',
        'http://localhost/a.png',
        'http://printer.local/a.png',
        'http://router.home.arpa/a.png',
        'http://100.64.0.1/a.png',
        'http://172.16.0.1/a.png',
        'http://[fd00::1]/a.png',
        'http://[fe80::1]/a.png',
        'http://[::ffff:127.0.0.1]/a.png',
        'http://2130706433/a.png',
        'http://0177.0.0.1/a.png',
        'http://0x7f.1/a.png',
      ]) {
        expect(
          _reason(_allow, src),
          HtmlImageBlockReason.privateNetwork,
          reason: src,
        );
      }
      expect(_reason(_allow, 'http://93.184.216.34/a.png'), isNull);
      expect(
        _reason(
          _allow.copyWith(blockPrivateNetworks: false),
          'http://127.0.0.1/a.png',
        ),
        isNull,
      );
    });

    test('a bad port is blocked', () {
      expect(
        _reason(_allow, 'http://mail.example.com:25/a.png'),
        HtmlImageBlockReason.unsafePort,
      );
      expect(_reason(_allow, 'http://img.example.com:8080/a.png'), isNull);
    });

    test('httpsOnly upgrades http', () {
      final resolver = DefaultHtmlImageResolver(
        remoteImages: _allow.copyWith(httpsOnly: true),
      );
      final fetch = _remote(
        _resolve(resolver, 'http://img.example.com:80/a.png?x=1'),
      ).uri;
      expect(fetch.toString(), 'https://img.example.com/a.png?x=1');
    });
  });

  group('relative sources', () {
    test('resolve against the base URI, unavailable without one', () {
      expect(
        _resolve(
          const DefaultHtmlImageResolver(remoteImages: _allow),
          'a.png',
        ).hasImage,
        isFalse,
      );
      final resolver = DefaultHtmlImageResolver(
        remoteImages: _allow,
        baseUri: Uri.parse('https://news.example/issue/1/'),
      );
      expect(
        _remote(_resolve(resolver, 'img/a.png')).uri.toString(),
        'https://news.example/issue/1/img/a.png',
      );
      // Then they follow the policy.
      final blocked = _resolve(
        DefaultHtmlImageResolver(baseUri: Uri.parse('https://news.example/')),
        'a.png',
      );
      expect(blocked.blockReason, HtmlImageBlockReason.remoteContent);
    });

    test('the document base wins over the resolver base', () {
      final resolver = DefaultHtmlImageResolver(
        remoteImages: _allow,
        baseUri: Uri.parse('https://host.example/'),
      );
      expect(
        _remote(
          _resolve(
            resolver,
            'logo.png',
            documentBaseUri: Uri.parse('https://doc.example/mail/'),
          ),
        ).uri.toString(),
        'https://doc.example/mail/logo.png',
      );
    });
  });

  group('attachments', () {
    test('the loader is used only for ids missing from the map', () async {
      final asked = <String>[];
      Future<Uint8List?> loader(String id) async {
        asked.add(id);
        return id == 'big' ? Uint8List(64) : Uint8List.fromList([1, 2, 3]);
      }

      final resolver = DefaultHtmlImageResolver(
        inlineAttachments: {
          'known': Uint8List.fromList([9, 9]),
        },
        attachmentLoader: loader,
        maxInlineImageBytes: 16,
      );
      final known = _resolve(resolver, 'cid:known');
      expect(known.hasImage, isTrue);
      final lazy = _resolve(resolver, 'cid:lazy');
      expect(lazy.hasImage, isTrue);
      expect(asked, isEmpty, reason: 'nothing loads before the image does');

      HtmlAttachmentImage inner(HtmlImageResolution r) =>
          (r.provider! as HtmlBoundedImage).imageProvider
              as HtmlAttachmentImage;
      expect((await inner(known).loadEncoded()).bytes, [9, 9]);
      expect((await inner(lazy).loadEncoded()).bytes, [1, 2, 3]);
      expect(asked, ['lazy']);
      await expectLater(
        inner(_resolve(resolver, 'cid:big')).loadEncoded(),
        throwsA(anything),
      );
      expect(
        _resolve(const DefaultHtmlImageResolver(), 'cid:lazy').hasImage,
        isFalse,
      );
    });
  });

  group('URL rewriting', () {
    test('a proxy fetches the rewritten URL; the lists see the original', () {
      final policy = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: const {'cdn.example.com'},
        urlRewriter: HtmlImageProxy(
          Uri.parse('https://proxy.example.org/fetch?sig=1'),
          parameters: const {'w': '600'},
        ),
      );
      final resolver = DefaultHtmlImageResolver(remoteImages: policy);
      final remote = _remote(
        _resolve(resolver, 'https://cdn.example.com/a.png?q=1'),
      );
      expect(remote.uri.host, 'proxy.example.org');
      expect(remote.uri.queryParameters, {
        'sig': '1',
        'w': '600',
        'url': 'https://cdn.example.com/a.png?q=1',
      });
      expect(remote.original.toString(), 'https://cdn.example.com/a.png?q=1');
      // The allow list is evaluated on the original host.
      expect(
        _resolve(resolver, 'https://proxy.example.org/a.png').blockReason,
        HtmlImageBlockReason.notAllowListed,
      );
    });

    test('a rewriter that refuses blocks the image', () {
      final resolver = DefaultHtmlImageResolver(
        remoteImages: _allow.copyWith(urlRewriter: const _Refusing()),
      );
      expect(
        _resolve(resolver, 'https://cdn.example.com/a.png').blockReason,
        HtmlImageBlockReason.refused,
      );
    });
  });

  group('equality', () {
    test('policy value equality and copyWith', () {
      final a = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: {'a.example'},
        headers: {'X-Token': '1'},
        urlRewriter: HtmlImageProxy(Uri.parse('https://p.example/')),
      );
      final b = HtmlRemoteImagePolicy(
        mode: HtmlRemoteImageMode.allowListed,
        allowedHosts: Set.of({'a.example'}),
        headers: Map.of({'X-Token': '1'}),
        urlRewriter: HtmlImageProxy(Uri.parse('https://p.example/')),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == b.copyWith(httpsOnly: true), isFalse);
      expect(a.copyWith(clearUrlRewriter: true).urlRewriter, isNull);
      expect(a.copyWith(sender: 'x@a.example').copyWith(clearSender: true), a);
      expect(a.copyWith(), a);
    });

    test('resolver equality covers the new fields', () {
      Future<Uint8List?> loader(String id) async => null;
      final a = DefaultHtmlImageResolver(
        remoteImages: _allow,
        baseUri: Uri.parse('https://a.example/'),
        attachmentLoader: loader,
      );
      expect(
        a,
        DefaultHtmlImageResolver(
          remoteImages: _allow,
          baseUri: Uri.parse('https://a.example/'),
          attachmentLoader: loader,
        ),
      );
      expect(a == a.copyWith(clearBaseUri: true), isFalse);
      expect(a == a.copyWith(clearAttachmentLoader: true), isFalse);
      expect(a == a.copyWith(clearRemoteImages: true), isFalse);
      expect(a.copyWith().hashCode, a.hashCode);
    });

    test('allowingRemoteImages keeps every other rule', () {
      final resolver = DefaultHtmlImageResolver(
        remoteImages: HtmlRemoteImagePolicy(
          httpsOnly: true,
          blockedHosts: const {'ads.example'},
          urlRewriter: HtmlImageProxy(Uri.parse('https://p.example/')),
        ),
      );
      final allowed = resolver.allowingRemoteImages().effectiveRemoteImages;
      expect(allowed.mode, HtmlRemoteImageMode.allow);
      expect(allowed.httpsOnly, isTrue);
      expect(allowed.blockedHosts, {'ads.example'});
      expect(allowed.blockPrivateNetworks, isTrue);
      expect(allowed.urlRewriter, isNotNull);
    });

    test('allowingRemoteImages keeps a subclass and its overrides', () {
      const resolver = _AppResolver();
      final allowed = resolver.allowingRemoteImages();
      expect(allowed.effectiveRemoteImages.mode, HtmlRemoteImageMode.allow);
      expect(allowed.allowingRemoteImages(), same(allowed));
      expect(allowed, resolver.allowingRemoteImages());
      expect(allowed, isNot(resolver));
      // The override still answers.
      expect(
        allowed.resolveRequest(const HtmlImageRequest(src: 'cid:app-logo')),
        HtmlImageResolution.image(_AppResolver.logo),
      );
      expect(
        resolver.resolveRequest(const HtmlImageRequest(src: 'cid:app-logo')),
        HtmlImageResolution.image(_AppResolver.logo),
      );
      // Remote images load through it; the original still blocks them.
      const remote = HtmlImageRequest(
        src: 'https://img.example.com/a.png',
        declaredWidth: 40,
        declaredHeight: 20,
      );
      expect(resolver.resolveRequest(remote).blockedRemote, isTrue);
      expect(allowed.resolveRequest(remote).provider, isNotNull);
      // Trackers stay blocked.
      expect(
        allowed
            .resolveRequest(
              const HtmlImageRequest(
                src: 'https://img.example.com/p.gif',
                declaredWidth: 1,
                declaredHeight: 1,
              ),
            )
            .blockReason,
        HtmlImageBlockReason.tracker,
      );
      expect(resolver.effectiveRemoteImages.mode, HtmlRemoteImageMode.block);
    });
  });

  group('rendering', () {
    Future<void> pump(
      WidgetTester tester,
      String html,
      HtmlRenderConfig config,
    ) => tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 375,
              child: HtmlEmailView(html: html, config: config),
            ),
          ),
        ),
      ),
    );

    for (final mode in HtmlBlockedImagePlaceholder.values) {
      testWidgets('a skipped tracker keeps its declared box (${mode.name})', (
        tester,
      ) async {
        await pump(
          tester,
          '<img src="https://t.example/p.gif" width="2" height="2" '
          'style="display:block"><p style="margin:0">Below</p>',
          HtmlRenderConfig(
            blockedImagePlaceholder: mode,
            enableTextSelection: false,
          ),
        );
        expect(find.byType(HtmlImagePlaceholder), findsNothing);
        // Chrome: the loaded 2x2 block image pushes the text down 2 px.
        expect(tester.getTopLeft(find.text('Below')).dy, 2);
      });
    }

    testWidgets('a Gmail emoji shows its glyph when not allow-listed', (
      tester,
    ) async {
      await pump(
        tester,
        '<p>Thanks <img data-emoji="😀" alt="😀" '
        'src="https://fonts.gstatic.com/s/e/notoemoji/15.0/1f600/32.png" '
        'width="20" height="20"></p>',
        const HtmlRenderConfig(
          imageResolver: DefaultHtmlImageResolver(
            remoteImages: HtmlRemoteImagePolicy(
              mode: HtmlRemoteImageMode.allowListed,
              allowedHosts: {'cdn.example.com'},
            ),
          ),
          enableTextSelection: false,
        ),
      );
      expect(find.textContaining('😀', findRichText: true), findsOneWidget);
      expect(find.byType(HtmlImagePlaceholder), findsNothing);
    });
  });
}

class _Refusing extends HtmlImageUrlRewriter {
  const _Refusing();

  @override
  Uri? rewrite(Uri source, HtmlImageRequest request) => null;
}

/// A host resolver that serves its own `cid:app-*` images.
class _AppResolver extends DefaultHtmlImageResolver {
  const _AppResolver();

  static final logo = MemoryImage(Uint8List.fromList(const [1, 2, 3]));

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) {
    if (src.startsWith('cid:app-')) return HtmlImageResolution.image(logo);
    return super.resolve(src, attributes);
  }
}

@TestOn('browser')
@Tags(['web'])
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/config/remote_image_provider.dart';
import 'package:flutter_native_html/src/images/image_fetcher.dart';
import 'package:flutter_native_html/src/images/image_transport.dart';
import 'package:flutter_test/flutter_test.dart';

const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==';
final _source = Uri.parse('https://images.example.test/picture.png');

void main() {
  test('the web resolver advertises browser-managed transport', () {
    expect(HtmlRemoteImagePolicy.transport, HtmlRemoteImageTransport.browser);
  });

  test(
    'the web remote provider is a NetworkImage with the element fallback',
    () async {
      final image =
          remoteImageProvider(
                _source,
                original: _source,
                transport: const HtmlImageTransport(),
                maxBytes: 10,
              )
              as NetworkImage;
      expect(image.url, _source.toString());
      expect(image.webHtmlElementStrategy, WebHtmlElementStrategy.fallback);
      expect(isHtmlRemoteImage(image), isFalse);
      expect(await htmlRemoteEncodedBytes(image), isNull);
    },
  );

  test('remote bytes are not read on the web', () async {
    const transport = HtmlImageTransport();
    await expectLater(
      htmlFetchRemoteImage(_source, transport, 42),
      throwsUnsupportedError,
    );
    expect(htmlJoinRemoteImage(_source, transport, 42), isFalse);
    expect(debugResetHtmlImageNetwork, returnsNormally);
  });

  testWidgets('blocked remote images create no network image on the web', (
    tester,
  ) async {
    HtmlRenderReport? report;
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView(
          html: '''
<img src="https://images.example.test/photo.png" width="50" height="50">
<table background="https://images.example.test/legacy.png"><tr><td>Cell</td></tr></table>
<div style="background-image:url(https://images.example.test/css.png)">Text</div>
<ul style="list-style-image:url(https://images.example.test/marker.png)"><li>Item</li></ul>
''',
          config: HtmlRenderConfig(onRenderReport: (value) => report = value),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester
          .widgetList<Image>(find.byType(Image))
          .where((widget) => widget.image is NetworkImage),
      isEmpty,
    );
    expect(report?.images?.blockedImages, 1);
    expect(report?.images?.blockedBackgrounds, 3);
  });

  test('an allowed remote image is resolved against the document base', () {
    // Resolving a provider alone does not try to contact the reserved host.
    const resolver = DefaultHtmlImageResolver(
      remoteImages: HtmlRemoteImagePolicy.allowAll,
    );
    final documentBase = Uri.parse('https://mail.example.test/m/');
    final provider = resolver
        .resolveRequest(
          HtmlImageRequest(src: 'img/a.png', documentBaseUri: documentBase),
        )
        .provider;
    expect(
      provider,
      isA<HtmlBoundedImage>().having(
        (image) => image.imageProvider,
        'network provider',
        isA<NetworkImage>().having(
          (image) => image.url,
          'url',
          'https://mail.example.test/m/img/a.png',
        ),
      ),
    );
  });

  test('data: and cid: images decode through the package on the web', () async {
    final bytes = base64Decode(_pixel);
    final resolver = DefaultHtmlImageResolver(
      inlineAttachments: {'logo': bytes},
    );
    for (final src in ['data:image/png;base64,$_pixel', 'cid:logo']) {
      expect(
        resolver.resolve(src, const {}).provider,
        isNot(isA<NetworkImage>()),
      );
      final image = await resolveHtmlImageBytes(
        HtmlImageInfo(src: src),
        resolver: resolver,
      );
      expect(image?.mimeType, 'image/png');
      expect(image?.bytes, bytes);
    }
  });
}

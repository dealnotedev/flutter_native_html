import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter/painting.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'demo_mailbox.dart';

/// The exact URLs available offline for the bundled messages.
final demoImageUrls = Set<String>.unmodifiable([
  'https://img.demo.example/garden.png',
  'https://img.demo.example/seedlings.png',
  'https://img.demo.example/quoted.png',
  'https://img.demo.example/workshop-room.png',
  'https://img.demo.example/workshop-layout.png',
  for (var index = 0; index < 300; index++)
    'https://img.demo.example/digest-$index.png',
]);

const demoImageCache = DemoImageByteCache();

class DemoImageByteCache extends HtmlImageByteCache {
  const DemoImageByteCache();

  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  ).asUnmodifiableView();

  static Uint8List? bytesFor(Uri? url) =>
      url != null && demoImageUrls.contains(url.toString()) ? _png : null;

  @override
  Future<Uint8List?> read(Uri url) async => bytesFor(url);

  @override
  Future<void> write(Uri url, Uint8List bytes, {Duration? maxAge}) async {}
}

HtmlImageResolver demoImageResolver(
  DemoMailboxEntry entry,
  HtmlRemoteImagePolicy policy,
) => kIsWeb && entry.bundled
    ? _BrowserDemoResolver(entry, policy)
    : entry.mime.imageResolver(remoteImages: policy);

/// On web, the renderer cannot intercept the browser's image byte cache.
/// Replace only vetted, bundled URLs with the same local bytes.
class _BrowserDemoResolver extends DefaultHtmlImageResolver {
  _BrowserDemoResolver(this.entry, HtmlRemoteImagePolicy policy)
    : super(remoteImages: policy);

  final DemoMailboxEntry entry;

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final resolution = entry.mime
        .imageResolver(remoteImages: effectiveRemoteImages)
        .resolveRequest(request);
    final bytes = DemoImageByteCache.bytesFor(Uri.tryParse(request.src));
    return bytes == null || !resolution.hasImage
        ? resolution
        : HtmlImageResolution.image(MemoryImage(bytes));
  }

  @override
  Future<HtmlImageBytes?> loadBytes(HtmlImageRequest request) async {
    final bytes = DemoImageByteCache.bytesFor(Uri.tryParse(request.src));
    if (bytes != null && resolveRequest(request).hasImage) {
      return HtmlImageBytes(bytes: bytes, mimeType: 'image/png');
    }
    return entry.mime
        .imageResolver(remoteImages: effectiveRemoteImages)
        .loadBytes(request);
  }

  @override
  bool operator ==(Object other) =>
      other is _BrowserDemoResolver &&
      other.entry == entry &&
      other.remoteImages == remoteImages;

  @override
  int get hashCode => Object.hash(entry, remoteImages);
}

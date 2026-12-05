import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_native_html/flutter_native_html.dart';

/// The exact URLs available offline for the bundled messages.
final demoImageUrls = Set<String>.unmodifiable([
  'https://img.demo.example/garden.png',
  'https://img.demo.example/seedlings.png',
  'https://img.demo.example/quoted.png',
  for (var index = 0; index < 300; index++)
    'https://img.demo.example/digest-$index.png',
]);

const demoImageCache = DemoImageByteCache();

class DemoImageByteCache extends HtmlImageByteCache {
  const DemoImageByteCache();

  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  ).asUnmodifiableView();

  @override
  Future<Uint8List?> read(Uri url) async =>
      demoImageUrls.contains(url.toString()) ? _png : null;

  @override
  Future<void> write(Uri url, Uint8List bytes) async {}
}

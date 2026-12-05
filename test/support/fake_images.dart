import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test images shared by the image tests. Call [FakeImages.init] in
/// `setUpAll`.
abstract final class FakeImages {
  static ui.Image? _image;

  /// A 40x20 bitmap.
  static ui.Image get image => _image!;

  /// Creates the bitmap.
  static Future<void> init() async {
    _image ??= await createTestImage(width: 40, height: 20, cache: false);
  }

  /// Releases the test bitmap after callers unmount their image widgets.
  static void dispose() {
    _image?.dispose();
    _image = null;
  }
}

/// An image provider that counts its loads and decodes [FakeImages.image]
/// (optionally only once [gate] completes). Keyed by [name], so two
/// providers with the same name share the image cache entry.
class CountingImageProvider extends ImageProvider<CountingImageProvider> {
  CountingImageProvider(this.name, {this.gate});

  /// The key of the image.
  final String name;

  /// Completes when the image may finish loading; null loads at once.
  final Completer<void>? gate;

  /// How many times each image was loaded, by name.
  static final loads = <String, int>{};

  /// Total loads of all fake images.
  static int get totalLoads => loads.values.fold(0, (a, b) => a + b);

  /// Forgets the counts.
  static void reset() => loads.clear();

  @override
  Future<CountingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CountingImageProvider key,
    ImageDecoderCallback decode,
  ) {
    loads[name] = (loads[name] ?? 0) + 1;
    final info = ImageInfo(image: FakeImages.image.clone());
    final gate = this.gate;
    return OneFrameImageStreamCompleter(
      gate == null ? SynchronousFuture(info) : gate.future.then((_) => info),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CountingImageProvider && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'CountingImageProvider($name)';
}

/// An image provider that fails its first [failures] loads (per name) and
/// then decodes [FakeImages.image].
class FlakyImageProvider extends ImageProvider<FlakyImageProvider> {
  FlakyImageProvider(this.name, {this.failures = 1});

  /// The key of the image.
  final String name;

  /// How many loads fail before one succeeds.
  final int failures;

  /// The loads of each image, by name.
  static final attempts = <String, int>{};

  /// Forgets the counts.
  static void reset() => attempts.clear();

  @override
  Future<FlakyImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    FlakyImageProvider key,
    ImageDecoderCallback decode,
  ) {
    final attempt = attempts[name] = (attempts[name] ?? 0) + 1;
    if (attempt <= failures) {
      return OneFrameImageStreamCompleter(
        Future<ImageInfo>.error(StateError('fake failure $attempt of $name')),
      );
    }
    return OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: FakeImages.image.clone())),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FlakyImageProvider && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// A resolver for `https://` sources that blocks them (like the default
/// privacy policy) and whose [allowingRemoteImages] serves each one as a
/// [CountingImageProvider] named after its URL. Sources under `/flaky/`
/// (and `flaky:` CSS images) are [FlakyImageProvider]s, always allowed.
/// Images of at most 2px on their declared sides are trackers, blocked
/// with [HtmlImageBlockReason.tracker] even after consent.
class FakeRemoteResolver extends HtmlImageResolver {
  const FakeRemoteResolver({this.allowed = false, this.consent = true});

  /// Whether remote images load.
  final bool allowed;

  /// Whether [allowingRemoteImages] offers a consenting resolver.
  final bool consent;

  @override
  HtmlImageResolution resolve(String src, Map<String, String> attributes) =>
      resolveRequest(HtmlImageRequest(src: src, attributes: attributes));

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    final src = request.src;
    if (src.startsWith('flaky:') || src.contains('/flaky/')) {
      return HtmlImageResolution.image(FlakyImageProvider(src));
    }
    if (!src.startsWith('https://')) {
      return const HtmlImageResolution.unavailable();
    }
    if (request.looksLikeTracker) {
      return const HtmlImageResolution.blocked(HtmlImageBlockReason.tracker);
    }
    if (!allowed) return const HtmlImageResolution.blocked();
    return HtmlImageResolution.image(CountingImageProvider(src));
  }

  @override
  HtmlImageResolver? allowingRemoteImages() =>
      consent && !allowed ? const FakeRemoteResolver(allowed: true) : null;

  @override
  bool operator ==(Object other) =>
      other is FakeRemoteResolver &&
      other.allowed == allowed &&
      other.consent == consent;

  @override
  int get hashCode => Object.hash(allowed, consent);
}

import 'package:flutter/painting.dart';

import '../config/html_image_providers.dart';
import 'attachment_image.dart';

/// A process-wide memory of the intrinsic sizes of decoded images, so a
/// pending image takes its final box (its ratio and, unsized, its natural
/// width) before its bitmap reports one, for example when a message is
/// reopened after `imageCache.clear()`.
///
/// Keyed by the inner provider (not the decode size). A `data:` URI is keyed
/// by its length and hash, so its payload is not retained, and an attachment
/// by its Content-ID and length. At most [maxEntries] sizes are kept, in LRU
/// order.
class HtmlImageSizeMemory {
  HtmlImageSizeMemory._();

  /// The shared memory.
  static final HtmlImageSizeMemory instance = HtmlImageSizeMemory._();

  /// The most sizes kept.
  static const int maxEntries = 2048;

  final _sizes = <Object, Size>{};

  /// The key [provider] is remembered under, or null when it is not
  /// remembered (an in-memory image holding its bytes).
  static Object? keyOf(ImageProvider provider) {
    final inner = provider is HtmlBoundedImage
        ? provider.imageProvider
        : provider;
    if (inner is HtmlDataUriImage) {
      return ('data', inner.uri.length, inner.uri.hashCode);
    }
    if (inner is HtmlAttachmentImage) {
      return ('cid', inner.contentId, inner.bytes?.length);
    }
    if (inner is MemoryImage) return null;
    return inner;
  }

  /// The remembered intrinsic size of [provider] in pixels, or null.
  Size? sizeOf(ImageProvider provider) {
    final key = keyOf(provider);
    if (key == null) return null;
    final size = _sizes.remove(key);
    if (size != null) _sizes[key] = size;
    return size;
  }

  /// Remembers [size] (pixels) for [provider].
  void remember(ImageProvider provider, Size size) {
    if (size.isEmpty) return;
    final key = keyOf(provider);
    if (key == null) return;
    _sizes.remove(key);
    _sizes[key] = size;
    while (_sizes.length > maxEntries) {
      _sizes.remove(_sizes.keys.first);
    }
  }

  /// The number of remembered sizes (for tests).
  int get length => _sizes.length;

  /// Forgets every size (tests).
  void clear() => _sizes.clear();
}

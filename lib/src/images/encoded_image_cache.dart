import 'dart:async';

import 'package:flutter/foundation.dart';

/// Encoded image bytes with what is known about them.
@immutable
class HtmlEncodedImage {
  const HtmlEncodedImage(this.bytes, {this.contentType, this.uri});

  /// The encoded bytes (PNG, JPEG, GIF, WebP, SVG text…).
  final Uint8List bytes;

  /// The declared media type (a `data:` URI's or the HTTP `Content-Type`),
  /// lower case without parameters, or null.
  final String? contentType;

  /// The URL the bytes were fetched from, for remote images.
  final Uri? uri;
}

/// The process-wide in-memory cache of encoded image bytes of the package's
/// own providers (data URIs, attachments, remote images).
///
/// It lets an image read its intrinsic size from the header before its
/// pixels are decoded, decode again after a release without a new download,
/// and hand its bytes to `resolveHtmlImageBytes`. Entries are pinned while a
/// mounted view shows them; unpinned entries are kept in LRU order within
/// [maxUnpinnedBytes]. Concurrent loads of one key share one future.
class HtmlEncodedImageCache {
  HtmlEncodedImageCache._();

  /// The shared cache.
  static final HtmlEncodedImageCache instance = HtmlEncodedImageCache._();

  /// The bound on the bytes of unpinned entries.
  static const int maxUnpinnedBytes = 64 * 1024 * 1024;

  final _entries = <Object, HtmlEncodedImage>{};
  final _pending = <Object, Future<HtmlEncodedImage>>{};
  final _pins = <Object, int>{};
  int _unpinnedBytes = 0;

  /// The bytes of unpinned entries (for tests).
  @visibleForTesting
  int get debugUnpinnedBytes => _unpinnedBytes;

  /// The number of cached entries (for tests).
  @visibleForTesting
  int get debugLength => _entries.length;

  /// The cached bytes of [key], refreshed in LRU order, or null.
  HtmlEncodedImage? peek(Object key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    return entry;
  }

  /// The bytes of [key]: cached, joined with a load in flight, or loaded
  /// with [loader]. A failed load is not cached.
  Future<HtmlEncodedImage> load(
    Object key,
    Future<HtmlEncodedImage> Function() loader,
  ) {
    final cached = peek(key);
    if (cached != null) return SynchronousFuture(cached);
    final pending = _pending[key];
    if (pending != null) return pending;
    final future = loader().then(
      (image) {
        _pending.remove(key);
        _store(key, image);
        return image;
      },
      onError: (Object error, StackTrace stack) {
        _pending.remove(key);
        Error.throwWithStackTrace(error, stack);
      },
    );
    _pending[key] = future;
    return future;
  }

  /// Whether a load of [key] is in flight.
  bool isLoading(Object key) => _pending.containsKey(key);

  void _store(Object key, HtmlEncodedImage image) {
    final old = _entries.remove(key);
    if (old != null && !_pinned(key)) _unpinnedBytes -= old.bytes.length;
    _entries[key] = image;
    if (!_pinned(key)) {
      _unpinnedBytes += image.bytes.length;
      _trim();
    }
  }

  bool _pinned(Object key) => (_pins[key] ?? 0) > 0;

  /// Keeps [key]'s bytes while a mounted view uses them.
  void pin(Object key) {
    final count = _pins[key] ?? 0;
    _pins[key] = count + 1;
    if (count == 0) {
      final entry = _entries[key];
      if (entry != null) _unpinnedBytes -= entry.bytes.length;
    }
  }

  /// Releases one [pin] of [key].
  void unpin(Object key) {
    final count = _pins[key];
    if (count == null) return;
    if (count > 1) {
      _pins[key] = count - 1;
      return;
    }
    _pins.remove(key);
    final entry = _entries[key];
    if (entry != null) {
      _unpinnedBytes += entry.bytes.length;
      _trim();
    }
  }

  void _trim() {
    if (_unpinnedBytes <= maxUnpinnedBytes) return;
    for (final key in List.of(_entries.keys)) {
      if (_unpinnedBytes <= maxUnpinnedBytes) break;
      if (_pinned(key)) continue;
      _unpinnedBytes -= _entries.remove(key)!.bytes.length;
    }
  }

  /// Drops every unpinned entry (memory pressure).
  void dropUnpinned() {
    _entries.removeWhere((key, _) => !_pinned(key));
    _unpinnedBytes = 0;
  }

  /// Drops [key], pinned or not.
  void evict(Object key) {
    final entry = _entries.remove(key);
    if (entry != null && !_pinned(key)) _unpinnedBytes -= entry.bytes.length;
  }

  /// Forgets everything (tests).
  void clear() {
    _entries.clear();
    _pending.clear();
    _pins.clear();
    _unpinnedBytes = 0;
  }
}

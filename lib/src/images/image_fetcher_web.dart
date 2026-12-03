import 'package:flutter/foundation.dart';

import 'encoded_image_cache.dart';
import 'image_transport.dart';

/// Clears the transport's caches. The browser fetches remote images on the
/// web, so there is no client to close.
@visibleForTesting
void debugResetHtmlImageNetwork() => HtmlEncodedImageCache.instance.clear();

/// Remote bytes are not available on the web: the browser loads the image.
Future<HtmlEncodedImage> htmlFetchRemoteImage(
  Uri uri,
  HtmlImageTransport transport,
  int maxBytes, {
  Object? scope,
  bool join = false,
  void Function(int received, int? total)? onProgress,
}) => Future.error(UnsupportedError('Remote image bytes on the web'));

/// Nothing is in flight on the web.
bool htmlJoinRemoteImage(
  Uri uri,
  HtmlImageTransport transport,
  int maxBytes, {
  Object? scope,
  void Function(int received, int? total)? onProgress,
}) => false;

/// Nothing to release on the web.
void htmlReleaseImageScope(Object scope) {}

/// Nothing to prioritize on the web.
void htmlPrioritizeRemoteImage(
  Uri uri,
  HtmlImageTransport transport,
  int maxBytes,
) {}

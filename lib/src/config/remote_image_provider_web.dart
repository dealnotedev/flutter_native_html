import 'package:flutter/painting.dart';

import '../images/encoded_image_cache.dart';
import '../images/image_transport.dart';

/// The remote image [fetch] on the web: the browser loads it. With
/// [WebHtmlElementStrategy.fallback], an image whose CDN sends no CORS
/// headers is shown through an `<img>` element instead of failing. The
/// decode limits of `HtmlBoundedImage` do not apply to that element, and
/// the transport options of the policy (headers, user agent, redirect and
/// DNS checks, byte cap, concurrency, timeouts, byte cache) are the
/// browser's. The browser sends the app's origin as `Referer` unless the
/// host page sets `<meta name="referrer" content="no-referrer">`.
ImageProvider remoteImageProvider(
  Uri fetch, {
  required Uri original,
  required HtmlImageTransport transport,
  required int maxBytes,
}) => NetworkImage(
  fetch.toString(),
  webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
);

/// Whether [provider] is the package's own remote image (never on the web).
bool isHtmlRemoteImage(ImageProvider provider) => false;

/// Remote bytes are not readable on the web (the browser loads the image).
Future<HtmlEncodedImage?> htmlRemoteEncodedBytes(
  ImageProvider provider, {
  Object? scope,
  void Function(int received, int? total)? onProgress,
}) => Future.value();

/// The browser schedules remote images on the web.
void htmlPrioritizeRemote(ImageProvider provider) {}

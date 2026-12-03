import 'package:flutter/foundation.dart' show internal;
import 'package:html/dom.dart' as dom;

/// The fallback content of media elements a mail view cannot play or run,
/// shown the way a browser without the media (or with scripting disabled)
/// shows it. Internal to `HtmlSanitizer`: the media element itself, its
/// attributes (`src`, `autoplay`, `controls`…) and its `<source>` and
/// `<track>` children are dropped, so no media URL reaches the image
/// resolver or the network; the fallback is sanitized like any content.
@internal
abstract final class HtmlMediaFallback {
  /// Replaces a `<video>` with its fallback content (its child nodes except
  /// `<source>` and `<track>`) when that content holds an element: the
  /// kinetic-email pattern `<video><source><a href><img alt="Play"></a>
  /// </video>` that Gmail and Outlook show. Each moved element is passed to
  /// [visit]. Returns false, changing nothing, when the content is text or
  /// nothing (the caller then shows the poster image, or removes it).
  static bool unwrapVideo(
    dom.Element video,
    void Function(dom.Element element) visit,
  ) {
    final content = _contentOf(video);
    if (!content.any((node) => node is dom.Element)) return false;
    _replace(video, content, visit);
    return true;
  }

  /// Replaces an `<audio>` or a `<canvas>` with its child nodes (an
  /// `<audio>`'s without `<source>` and `<track>`), text included, as a
  /// browser with scripting disabled renders canvas fallback content (HTML
  /// §4.12.5); removes it when there are none. Each moved element is passed
  /// to [visit].
  static void unwrap(
    dom.Element media,
    void Function(dom.Element element) visit,
  ) => _replace(media, _contentOf(media), visit);

  /// [media]'s child nodes without `<source>` and `<track>`.
  static List<dom.Node> _contentOf(dom.Element media) => [
    for (final node in media.nodes)
      if (node is! dom.Element ||
          !_mediaChildren.contains((node.localName ?? '').toLowerCase()))
        node,
  ];

  static const _mediaChildren = {'source', 'track'};

  static void _replace(
    dom.Element media,
    List<dom.Node> content,
    void Function(dom.Element element) visit,
  ) {
    final parent = media.parentNode;
    if (parent == null) return;
    for (final node in content) {
      parent.insertBefore(node, media);
    }
    media.remove();
    for (final node in content) {
      if (node is dom.Element) visit(node);
    }
  }
}

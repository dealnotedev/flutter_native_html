import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../parsing/url_normalizer.dart';
import 'link_detector.dart';

/// Called with the link the user interacted with.
typedef HtmlLinkCallback = void Function(HtmlLinkInfo link);

/// Called when the mouse pointer starts hovering a link (with that link) and
/// when it leaves every link (with null).
typedef HtmlLinkHoverCallback = void Function(HtmlLinkInfo? link);

/// Everything the host needs to act on a link in the message: where it
/// points, what it looks like, and whether it might mislead the reader.
///
/// The widget never navigates on its own. It reports links through
/// [HtmlLinkCallbacks].
///
/// ```dart
/// HtmlRenderConfig(
///   links: HtmlLinkCallbacks(
///     onTap: (link) {
///       final uri = link.uri;
///       if (uri == null || link.isFragment) return;
///       if (link.isDeceptive) {
///         // Show the real host and ask before opening.
///       }
///       launchUrl(uri);
///     },
///   ),
/// )
/// ```
@immutable
class HtmlLinkInfo {
  /// Creates a link description. Prefer [HtmlLinkInfo.fromHref], which
  /// normalizes [rawHref] and computes [isDeceptive].
  const HtmlLinkInfo({
    required this.rawHref,
    required this.url,
    required this.uri,
    required this.text,
    this.isAutoDetected = false,
    this.isDeceptive = false,
    this.attributes = const {},
    this.globalRect,
  });

  /// Describes a link to [href] whose visible text is [text]. The href is
  /// normalized with [HtmlNormalizedUrl], and [isDeceptive] is computed from
  /// the text and the normalized target.
  factory HtmlLinkInfo.fromHref(
    String href, {
    required String text,
    bool isAutoDetected = false,
    Map<String, String> attributes = const {},
    Rect? globalRect,
  }) {
    final normalized = HtmlNormalizedUrl.parse(href);
    final visible = _collapse(stripInvisibleBreaks(text));
    return HtmlLinkInfo(
      rawHref: href,
      url: normalized.value,
      uri: normalized.uri,
      text: visible,
      isAutoDetected: isAutoDetected,
      isDeceptive: !isAutoDetected && _isDeceptive(visible, normalized.uri),
      attributes: Map.unmodifiable(attributes),
      globalRect: globalRect,
    );
  }

  /// The `href` exactly as authored (for an auto-detected link, the target
  /// the detector built from the text).
  final String rawHref;

  /// The href normalized the way a browser does before it navigates: outer
  /// spaces and control characters trimmed, tabs and line breaks removed,
  /// `//host` resolved to `https:`, the host converted to punycode. See
  /// [HtmlNormalizedUrl]. When [uri] is not null, `Uri.parse(url)` does not
  /// throw.
  final String url;

  /// [url] parsed, or null when it is not a valid URL even after
  /// normalization (a browser would not navigate either).
  final Uri? uri;

  /// The link's visible text, with whitespace collapsed. Empty for a link
  /// that only wraps images.
  final String text;

  /// Whether the renderer found this link in plain text (see
  /// `HtmlRenderConfig.autoLinkify`) rather than in an authored `<a href>`.
  final bool isAutoDetected;

  /// Whether the visible [text] looks like a web address, domain or email
  /// address on a different host than the one the link opens, such as the
  /// text `https://bank.example` on a link to `https://evil.example`.
  ///
  /// Hosts are compared in their ASCII (punycode) form, ignoring a leading
  /// `www.`; a link to a subdomain of the shown host (or the other way round)
  /// is not deceptive. For a `mailto:` link the address's domain is the
  /// host. Links without a host on either side (relative, `#fragment`,
  /// `tel:`) are never deceptive.
  final bool isDeceptive;

  /// The anchor's attributes. An auto-detected link reports `href` and
  /// `data-auto-link` (`url`, `email` or `phone`).
  final Map<String, String> attributes;

  /// The link's bounding box in global (screen) coordinates, when known.
  /// Use it to position a menu or preview next to the link. Null when the
  /// callback was not triggered by a pointer (for example by a screen
  /// reader).
  final Rect? globalRect;

  /// Whether the link points at a fragment of this message, such as `#top`.
  bool get isFragment => url.startsWith('#');

  /// Whether the link has no scheme (a relative path or a fragment). A
  /// message has no base URL, so such a link has no destination of its own.
  bool get isRelative => HtmlNormalizedUrl.parse(url).isRelative;

  /// A copy with [globalRect] replaced.
  HtmlLinkInfo withGlobalRect(Rect? globalRect) => HtmlLinkInfo(
    rawHref: rawHref,
    url: url,
    uri: uri,
    text: text,
    isAutoDetected: isAutoDetected,
    isDeceptive: isDeceptive,
    attributes: attributes,
    globalRect: globalRect,
  );

  @override
  bool operator ==(Object other) =>
      other is HtmlLinkInfo &&
      other.rawHref == rawHref &&
      other.url == url &&
      other.uri == uri &&
      other.text == text &&
      other.isAutoDetected == isAutoDetected &&
      other.isDeceptive == isDeceptive &&
      mapEquals(other.attributes, attributes) &&
      other.globalRect == globalRect;

  @override
  int get hashCode =>
      Object.hash(rawHref, url, text, isAutoDetected, isDeceptive, globalRect);

  @override
  String toString() =>
      'HtmlLinkInfo($url, text: "$text"'
      '${isAutoDetected ? ', auto-detected' : ''}'
      '${isDeceptive ? ', deceptive' : ''})';

  static final RegExp _whitespace = RegExp(r'\s+');

  static String _collapse(String text) =>
      text.replaceAll('￼', '').replaceAll(_whitespace, ' ').trim();

  static bool _isDeceptive(String text, Uri? target) {
    if (text.isEmpty || target == null) return false;
    final targetHost = _hostOf(target);
    if (targetHost == null) return false;
    final shown = detectSoleAddress(text);
    if (shown == null) return false;
    final shownHost = _hostOf(HtmlNormalizedUrl.parse(shown.url).uri);
    if (shownHost == null) return false;
    return !_sameSite(shownHost, targetHost);
  }

  /// The ASCII host a URL opens; for `mailto:` the first address's domain.
  static String? _hostOf(Uri? uri) {
    if (uri == null) return null;
    if (uri.scheme == 'mailto') {
      String address;
      try {
        address = Uri.decodeComponent(uri.path).split(',').first;
      } catch (_) {
        return null;
      }
      final at = address.lastIndexOf('@');
      if (at < 0 || at == address.length - 1) return null;
      return HtmlNormalizedUrl.hostToAscii(address.substring(at + 1).trim());
    }
    if (uri.host.isEmpty) return null;
    return HtmlNormalizedUrl.hostToAscii(uri.host);
  }

  static bool _sameSite(String shown, String target) {
    String bare(String host) {
      var h = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
      if (h.startsWith('www.')) h = h.substring(4);
      return h;
    }

    final a = bare(shown);
    final b = bare(target);
    if (a == b) return true;
    if (b.endsWith('.$a')) return true;
    return b.contains('.') && a.endsWith('.$b');
  }
}

/// The host's handlers for links in the message (see
/// `HtmlRenderConfig.links`). The widget never navigates by itself.
///
/// Every callback receives an [HtmlLinkInfo] with the normalized target,
/// the visible text, whether the link was detected in plain text, and
/// whether its text disguises a different host.
@immutable
class HtmlLinkCallbacks {
  /// Creates link handlers. Any of them may be null.
  const HtmlLinkCallbacks({
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.onHover,
  });

  /// A tap or click (also a screen reader's activation).
  final HtmlLinkCallback? onTap;

  /// A touch long press. When set, a long press on a link calls this instead
  /// of starting text selection (use it for a "copy link / open / share"
  /// sheet). Mouse presses never trigger it.
  final HtmlLinkCallback? onLongPress;

  /// A secondary (right) mouse click. When set, the click is not handled as
  /// a text selection context-menu request.
  final HtmlLinkCallback? onSecondaryTap;

  /// The mouse pointer entered a link (with it), or left the last hovered
  /// link (with null). Use it to show the target in a status bar.
  final HtmlLinkHoverCallback? onHover;

  /// Whether no handler is set.
  bool get isEmpty =>
      onTap == null &&
      onLongPress == null &&
      onSecondaryTap == null &&
      onHover == null;

  @override
  bool operator ==(Object other) =>
      other is HtmlLinkCallbacks &&
      other.onTap == onTap &&
      other.onLongPress == onLongPress &&
      other.onSecondaryTap == onSecondaryTap &&
      other.onHover == onHover;

  @override
  int get hashCode => Object.hash(onTap, onLongPress, onSecondaryTap, onHover);
}

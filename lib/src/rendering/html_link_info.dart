import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../parsing/url_normalizer.dart';
import 'html_link_targets.dart';
import 'link_detector.dart';

/// Called with the link the user interacted with.
typedef HtmlLinkCallback = void Function(HtmlLinkInfo link);

/// Called when the mouse pointer starts hovering a link (with that link) and
/// when it leaves every link (with null).
typedef HtmlLinkHoverCallback = void Function(HtmlLinkInfo? link);

/// Called when the user activates a link (see [HtmlLinkCallbacks.onActivate]).
/// Returns (or completes with) whether the host handled the activation; on
/// false the view runs the link's in-message default action.
typedef HtmlLinkActivateCallback = FutureOr<bool> Function(HtmlLinkInfo link);

/// Which area of a link reports taps, clicks, long presses and hovering
/// (see `HtmlRenderConfig.linkHitArea`).
enum HtmlLinkHitArea {
  /// The link's border box, as in a browser: its content, padding and
  /// border, and wherever its content (overflowing content included) is
  /// hit. A link's margins and the alignment space beside a centred link
  /// are not the link. The default.
  borderBox,

  /// [borderBox], and a table cell whose only content is one link (an
  /// email "button" cell) is that link across its whole padded box.
  ///
  /// This gives larger touch targets on mobile but is not browser
  /// behaviour: Chrome hits the cell, not the link, in the cell's padding.
  buttonCells,
}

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
    this.fragment,
    this.hasFragmentTarget = false,
  });

  /// Describes a link to [href] whose visible text is [text]. The href is
  /// normalized with [HtmlNormalizedUrl], and [isDeceptive] is computed from
  /// the text and the normalized target.
  ///
  /// [baseUri] is the document's base URL (an absolute `http` or `https`
  /// URL: the message's `<base href>` resolved against
  /// `HtmlRenderConfig.baseUri`). A relative [href] (not empty and not a
  /// fragment such as `#top`) is resolved against it, so [url] and [uri]
  /// are absolute while [rawHref] stays as authored. An auto-detected link
  /// is never resolved.
  ///
  /// [documentUri] is the message's own URL (`HtmlRenderConfig.baseUri`):
  /// an href that resolves to it plus a fragment points into the message,
  /// like `#fragment` ([fragment]). [hasFragmentTarget] tells whether the
  /// message has an element a fragment points at (an `id`, else an
  /// `<a name>`); it is asked with the fragment as authored, then decoded.
  factory HtmlLinkInfo.fromHref(
    String href, {
    required String text,
    bool isAutoDetected = false,
    Map<String, String> attributes = const {},
    Rect? globalRect,
    Uri? baseUri,
    Uri? documentUri,
    bool Function(String fragment)? hasFragmentTarget,
  }) {
    var normalized = HtmlNormalizedUrl.parse(href);
    if (baseUri != null && !isAutoDetected) {
      normalized = normalized.resolveAgainst(baseUri);
    }
    final visible = _collapse(stripInvisibleBreaks(text));
    final rawFragment = isAutoDetected
        ? null
        : _rawFragmentOf(normalized, documentUri);
    final fragment = rawFragment == null
        ? null
        : percentDecodeLenient(rawFragment);
    return HtmlLinkInfo(
      rawHref: href,
      url: normalized.value,
      uri: normalized.uri,
      text: visible,
      isAutoDetected: isAutoDetected,
      isDeceptive: !isAutoDetected && _isDeceptive(visible, normalized.uri),
      attributes: Map.unmodifiable(attributes),
      globalRect: globalRect,
      fragment: fragment,
      hasFragmentTarget:
          rawFragment != null &&
          (fragment!.isEmpty ||
              _isTop(fragment) ||
              (hasFragmentTarget != null &&
                  (hasFragmentTarget(rawFragment) ||
                      (fragment != rawFragment &&
                          hasFragmentTarget(fragment))))),
    );
  }

  /// The fragment, as authored, of a link into this message: `#…`, or the
  /// message's own URL ([documentUri]) with a fragment.
  static String? _rawFragmentOf(HtmlNormalizedUrl url, Uri? documentUri) {
    final value = url.value;
    if (value.startsWith('#')) return value.substring(1);
    final hash = value.indexOf('#');
    if (hash < 0 || documentUri == null || url.uri == null) return null;
    String key(Uri uri) {
      final bare = uri.removeFragment();
      return (bare.hasAuthority && bare.path.isEmpty
              ? bare.replace(path: '/')
              : bare)
          .toString();
    }

    if (key(url.uri!) != key(documentUri)) return null;
    return value.substring(hash + 1);
  }

  static bool _isTop(String fragment) =>
      fragment.length == 3 && fragment.toLowerCase() == 'top';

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

  /// The fragment of a link into this message, percent-decoded as UTF-8
  /// (kept as authored when that is not valid UTF-8): `sec` for `#sec`,
  /// `''` for `#`. Also set for a link to the message's own URL
  /// (`HtmlRenderConfig.baseUri`) with a fragment. Null for every other
  /// link.
  ///
  /// Fragment-only hrefs are never resolved against a `<base href>`: a
  /// browser would leave the message for `base#fragment`, while a mail view
  /// keeps a table of contents inside the message.
  final String? fragment;

  /// Whether [fragment] points at something in this message: an element
  /// whose `id` equals it, else an `<a name>` equal to it (HTML's "find a
  /// potential indicated element"), or the top of the message (an empty
  /// fragment, or `top` in any ASCII case).
  final bool hasFragmentTarget;

  /// Whether the link points at a fragment of this message, such as `#top`.
  bool get isFragment => url.startsWith('#');

  /// Whether the authored href ([rawHref]) has no scheme (a relative path
  /// or a fragment). Without a base URL such a link has no destination of
  /// its own; with one ([HtmlLinkInfo.fromHref]'s `baseUri`), [url] is the
  /// resolved, absolute target.
  bool get isRelative => HtmlNormalizedUrl.parse(rawHref).isRelative;

  /// The lower-case scheme of [uri] (`https`, `mailto`, `tel`…); null when
  /// the link is relative or not a valid URL.
  String? get scheme => _details.scheme;

  /// The recipients, subject, body and headers of a `mailto:` link
  /// (RFC 6068); null for other links. See [HtmlMailtoInfo] for the
  /// security rules.
  HtmlMailtoInfo? get mailto => _details.mailto;

  /// The number and extension of a `tel:` link (RFC 3966); null for other
  /// links. `sms:` and `callto:` links are not parsed; read [uri].
  HtmlTelInfo? get tel => _details.tel;

  static final Expando<_LinkDetails> _detailsCache = Expando();

  _LinkDetails get _details => _detailsCache[this] ??= _LinkDetails(uri);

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
    fragment: fragment,
    hasFragmentTarget: hasFragmentTarget,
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
      other.globalRect == globalRect &&
      other.fragment == fragment &&
      other.hasFragmentTarget == hasFragmentTarget;

  @override
  int get hashCode => Object.hash(
    rawHref,
    url,
    text,
    isAutoDetected,
    isDeceptive,
    globalRect,
    fragment,
    hasFragmentTarget,
  );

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

/// The parsed details of a link's target, computed on first use.
class _LinkDetails {
  _LinkDetails(Uri? uri)
    : scheme = uri == null || uri.scheme.isEmpty
          ? null
          : uri.scheme.toLowerCase() {
    final scheme = this.scheme;
    if (uri != null && scheme == 'mailto') {
      mailto = HtmlMailtoInfo.tryParse(uri);
    }
    if (uri != null && scheme == 'tel') tel = HtmlTelInfo.tryParse(uri);
  }

  final String? scheme;
  HtmlMailtoInfo? mailto;
  HtmlTelInfo? tel;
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
    this.onActivate,
  });

  /// A tap or click (also a screen reader's activation).
  ///
  /// Not called when [onActivate] is set. Without [onActivate], a link into
  /// the message ([HtmlLinkInfo.fragment] with
  /// [HtmlLinkInfo.hasFragmentTarget]) that the view can scroll to is
  /// scrolled to and not reported here.
  final HtmlLinkCallback? onTap;

  /// A tap, a click or a screen reader's activation, reporting whether the
  /// host handled it. When set, it is called instead of [onTap] (and of the
  /// deprecated `HtmlRenderConfig.onLinkTap`).
  ///
  /// Return (or complete with) true when the host handled the link. On
  /// false the view runs the link's in-message default action: a link into
  /// the message ([HtmlLinkInfo.fragment] with
  /// [HtmlLinkInfo.hasFragmentTarget]) scrolls there when the view can
  /// scroll; any other link does nothing, because the view never opens
  /// URLs. An exception (or a future that fails) is reported through
  /// `FlutterError.reportError` and `HtmlRenderConfig.onError` and counts as
  /// handled. A future that completes after the view is disposed does
  /// nothing.
  ///
  /// ```dart
  /// onActivate: (link) async {
  ///   if (link.fragment != null) return false; // let the view scroll
  ///   final uri = link.uri;
  ///   return uri != null && await launchUrl(uri);
  /// }
  /// ```
  final HtmlLinkActivateCallback? onActivate;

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
      onHover == null &&
      onActivate == null;

  @override
  bool operator ==(Object other) =>
      other is HtmlLinkCallbacks &&
      other.onTap == onTap &&
      other.onLongPress == onLongPress &&
      other.onSecondaryTap == onSecondaryTap &&
      other.onHover == onHover &&
      other.onActivate == onActivate;

  @override
  int get hashCode =>
      Object.hash(onTap, onLongPress, onSecondaryTap, onHover, onActivate);
}

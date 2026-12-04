import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_render_config.dart';
import '../parsing/html_email_parser.dart';
import '../parsing/url_normalizer.dart';
import 'html_link_info.dart';

/// The elements of a message that a fragment link (`#name`) can point at:
/// the first element with each `id`, and the first `<a name>` with each
/// name. Internal to the renderer.
///
/// Built on first use from [HtmlFragmentElements] (one DOM walk per root,
/// shared with the view's fragment registry).
@internal
class HtmlFragmentIndex {
  HtmlFragmentIndex._(this.root);

  /// The index of the message under [root] (usually its `<body>`).
  static HtmlFragmentIndex of(dom.Element root) =>
      _cache[root] ??= HtmlFragmentIndex._(root);

  static final Expando<HtmlFragmentIndex> _cache = Expando();

  /// The indexed subtree.
  final dom.Element root;

  /// The fragment elements under [root].
  HtmlFragmentElements get elements => HtmlFragmentElements.of(root);

  /// The element [fragment] (as given, not decoded again) points at: the
  /// first element whose `id` equals it, else the first `<a>` whose `name`
  /// equals it (HTML's "find a potential indicated element"); null when
  /// there is none. The top of the message (`''`, `top`) is not an element.
  dom.Element? targetFor(String fragment) {
    if (fragment.isEmpty) return null;
    final elements = this.elements;
    return elements.ids[fragment]?.first ?? elements.names[fragment]?.first;
  }

  /// Whether [fragment] points at the top of the message: an empty
  /// fragment, or `top` in any ASCII case.
  static bool isTop(String fragment) =>
      fragment.isEmpty ||
      (fragment.length == 3 && fragment.toLowerCase() == 'top');

  /// Whether [fragment] points at an element of the message or at its top
  /// (an empty fragment, or `top` in any ASCII case).
  bool hasTarget(String fragment) =>
      isTop(fragment) || targetFor(fragment) != null;
}

/// The elements of a message a fragment can name: every element with an
/// `id` and every `<a name>`, by name in document order. Cached per DOM
/// root (the DOM is immutable once parsed).
@internal
class HtmlFragmentElements {
  HtmlFragmentElements._(this.ids, this.names, this.all);

  /// The fragment elements under [root].
  static HtmlFragmentElements of(dom.Element root) =>
      _cache[root] ??= _scan(root);

  static final Expando<HtmlFragmentElements> _cache = Expando();

  static HtmlFragmentElements _scan(dom.Element root) {
    final ids = <String, List<dom.Element>>{};
    final names = <String, List<dom.Element>>{};
    final all = HashSet<dom.Element>.identity();
    final pending = <dom.Element>[root];
    while (pending.isNotEmpty) {
      final element = pending.removeLast();
      final id = element.attributes['id'];
      if (id != null && id.isNotEmpty) {
        (ids[id] ??= []).add(element);
        all.add(element);
      }
      if (element.localName == 'a') {
        final name = element.attributes['name'];
        if (name != null && name.isNotEmpty) {
          (names[name] ??= []).add(element);
          all.add(element);
        }
      }
      final children = element.children;
      for (var i = children.length - 1; i >= 0; i--) {
        pending.add(children[i]);
      }
    }
    return HtmlFragmentElements._(ids, names, all);
  }

  /// The elements with each `id`, in document order.
  final Map<String, List<dom.Element>> ids;

  /// The `<a>` elements with each `name`, in document order.
  final Map<String, List<dom.Element>> names;

  /// Every element with an `id` or an `<a name>`.
  final Set<dom.Element> all;

  /// Whether the message has no fragment elements.
  bool get isEmpty => all.isEmpty;
}

/// Scrolls the view to a fragment of the message. Internal: the view holds
/// one when it can scroll (installed by its controller), and the link
/// activation routing uses it for links into the message.
@internal
abstract interface class HtmlFragmentNavigator {
  /// Whether [fragment] (decoded, see [HtmlLinkInfo.fragment]) can be
  /// navigated to now.
  bool canNavigateTo(String fragment);

  /// Navigates to [fragment]; completes with whether it did.
  Future<bool> navigateTo(String fragment);

  /// A navigator used by views that have none of their own. For tests of
  /// the activation routing only.
  static HtmlFragmentNavigator? debugOverride;
}

/// What the links of one message are resolved against: the document's base
/// URL, the message's own URL and its fragment targets. Internal: the
/// builder hands it to every [HtmlLinkInfo] it creates, so links built by
/// the anchors, the button cells and custom handlers agree.
///
/// Immutable and free of builder state, so a link's description closure may
/// keep it.
@internal
@immutable
class HtmlLinkScope {
  /// Creates a scope.
  const HtmlLinkScope({this.baseUri, this.documentUri, this.fragments});

  /// The scope of [email] rendered with [config]: its document base URL
  /// ([documentBaseUri]), the message's own URL (`HtmlRenderConfig.baseUri`)
  /// and the fragment targets under [ParsedEmail.root]. The view and the
  /// message analysis both describe links in this scope.
  factory HtmlLinkScope.of(HtmlRenderConfig config, ParsedEmail email) =>
      HtmlLinkScope(
        baseUri: documentBaseUri(config, email),
        documentUri: config.baseUri,
        fragments: HtmlFragmentIndex.of(email.root),
      );

  /// A scope without a base URL or fragment targets.
  static const HtmlLinkScope none = HtmlLinkScope();

  /// The one document base URL of [email] rendered with [config]: the
  /// message's `<base href>` (`HtmlDocumentFacts.baseHref`, read before the
  /// sanitizer removes `<base>`) resolved against `HtmlRenderConfig.baseUri`
  /// (or alone when it is absolute), otherwise that URL itself. Only
  /// absolute `http` and `https` URLs the sanitizer allows on links count.
  ///
  /// Links resolve against it, and image requests carry it
  /// (`HtmlImageRequest.documentBaseUri`).
  static Uri? documentBaseUri(HtmlRenderConfig config, ParsedEmail email) {
    Uri? usable(Uri? uri) {
      if (uri == null || !uri.hasScheme) return null;
      final scheme = uri.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') return null;
      if (uri.host.isEmpty) return null;
      return config.sanitizer.allowsLinkUrl(uri.toString()) ? uri : null;
    }

    final own = config.baseUri;
    final href = email.facts.baseHref?.trim();
    if (href != null && href.isNotEmpty) {
      var url = HtmlNormalizedUrl.parse(href);
      if (url.isRelative && own != null && own.hasScheme) {
        url = url.resolveAgainst(own);
      }
      final resolved = url.isRelative ? null : usable(url.uri);
      if (resolved != null) return resolved;
    }
    return usable(own);
  }

  /// The document's base URL (absolute `http` or `https`).
  final Uri? baseUri;

  /// The message's own URL (`HtmlRenderConfig.baseUri`).
  final Uri? documentUri;

  /// The message's fragment targets.
  final HtmlFragmentIndex? fragments;

  /// The fragment-target predicate handed to [HtmlLinkInfo.fromHref].
  bool Function(String fragment)? get fragmentTarget {
    final fragments = this.fragments;
    return fragments?.hasTarget;
  }

  /// Describes an authored link to [href] in this scope.
  HtmlLinkInfo describe(
    String href, {
    required String text,
    Map<String, String> attributes = const {},
  }) => HtmlLinkInfo.fromHref(
    href,
    text: text,
    attributes: attributes,
    baseUri: baseUri,
    documentUri: documentUri,
    hasFragmentTarget: fragmentTarget,
  );
}

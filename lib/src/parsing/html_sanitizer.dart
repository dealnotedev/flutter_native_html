import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

/// Removes anything unsafe or unsupported from a parsed email DOM before it is
/// rendered.
///
/// Email bodies must not execute script or load active content, so this strips:
/// dangerous elements (`<script>`, `<iframe>`, form controls, plugins, …),
/// every `on*` event-handler attribute, and `javascript:`/`vbscript:` URLs.
/// Unsupported elements that carry readable fallback content keep it, as a
/// browser with scripting and plugins disabled shows it: the text and links of
/// a `<form>` (its controls are removed), a `<button>`'s label, `<noscript>`
/// content, the fallback children of `<object>`, and a `<video>`'s `poster`
/// as an image (under the image policy). `<details>` is kept for the renderer,
/// which shows only its `<summary>` unless it has the `open` attribute.
///
/// URL policy:
/// - image URLs (`<img src>`, the legacy `background` attribute and
///   `<video poster>`) keep `http`, `https`, `cid` and, with
///   [allowDataUriImages], `data:` — the same policy as CSS `url()`
///   backgrounds;
/// - link URLs (`href`, `action`, `cite`, `formaction`) keep the schemes in
///   [allowedLinkSchemes], or with [allowUnknownLinkSchemes] any scheme not in
///   [blockedLinkSchemes]. The widget never navigates on its own: the host
///   decides in `HtmlRenderConfig.onLinkTap`;
/// - relative URLs are kept; an unparseable scheme is removed.
///
/// **Render-safe, not serialize-safe.** The guarantee is that rendering the
/// sanitized DOM with this package runs no script and loads nothing except
/// through the attributes above, `style` `url()` values (which the image
/// resolver also gates) and `<img>`. Attributes the renderer ignores are left
/// in the DOM: `srcset`, `ping`, `xlink:href`, `style` `url(...)` trackers,
/// `<template>` content and unknown attributes survive. A host that
/// re-serializes `ParsedEmail.root` (`outerHtml`) for reply quoting, a WebView
/// fallback or storage must run its own allow-list sanitizer on that markup.
///
/// The default tag/attribute policy is exposed through constructor parameters
/// so callers can tighten or relax it and pass the sanitizer via
/// `HtmlRenderConfig.sanitizer`. Sanitizers compare by value, so an equal
/// policy built on every widget rebuild does not re-parse the message.
@immutable
class HtmlSanitizer {
  const HtmlSanitizer({
    this.forbiddenTags = defaultForbiddenTags,
    this.allowDataUriImages = true,
    this.allowedLinkSchemes = defaultAllowedLinkSchemes,
    this.allowUnknownLinkSchemes = false,
    this.blockedLinkSchemes = defaultBlockedLinkSchemes,
  });

  /// Tags removed entirely (element + subtree).
  final Set<String> forbiddenTags;

  /// Whether `data:` URLs are permitted on image URLs (`<img src>`, the
  /// `background` attribute, `<video poster>`). They are always blocked on
  /// links.
  final bool allowDataUriImages;

  /// Link schemes that are kept (lower case, without the colon).
  final Set<String> allowedLinkSchemes;

  /// Keeps link URLs with any scheme that is not in [blockedLinkSchemes],
  /// for hosts that route custom app links themselves.
  final bool allowUnknownLinkSchemes;

  /// Link schemes removed even with [allowUnknownLinkSchemes]. `javascript:`,
  /// `vbscript:` and `data:` links are removed regardless of any setting.
  final Set<String> blockedLinkSchemes;

  /// The default link schemes: web, mail, phone and messaging, calendar
  /// subscriptions, maps, and the common meeting and calling apps.
  static const Set<String> defaultAllowedLinkSchemes = {
    'http',
    'https',
    'mailto',
    'tel',
    'sms',
    'mms',
    'webcal',
    'geo',
    'maps',
    'sip',
    'sips',
    'callto',
    'facetime',
    'facetime-audio',
    'skype',
    'msteams',
    'zoommtg',
    'zoomus',
  };

  /// Schemes that reach local files, browser internals or operating-system
  /// handlers with a history of abuse. Used with [allowUnknownLinkSchemes].
  static const Set<String> defaultBlockedLinkSchemes = {
    'javascript',
    'vbscript',
    'data',
    'file',
    'blob',
    'filesystem',
    'about',
    'intent',
    'content',
    'jar',
    'view-source',
    'chrome',
    'chrome-extension',
    'ms-msdt',
    'search-ms',
    'ms-officecmd',
  };

  static const Set<String> defaultForbiddenTags = {
    'script',
    'iframe',
    'frame',
    'frameset',
    'embed',
    'applet',
    'param',
    'input',
    'select',
    'option',
    'optgroup',
    'textarea',
    'audio',
    'source',
    'track',
    'canvas',
    'svg',
    'math',
    'base',
    'meta',
    'link',
    'title',
    'style',
    'head',
    'map',
    'area',
  };

  static final RegExp _eventAttr = RegExp(r'^on', caseSensitive: false);
  static final RegExp _scheme = RegExp(
    r'^\s*([a-z][a-z0-9+.-]*)\s*:',
    caseSensitive: false,
  );
  static const Set<String> _urlAttributes = {
    'href',
    'src',
    'background',
    'action',
    'cite',
    'poster',
    'formaction',
  };

  /// Attributes whose URL loads an image.
  static const Set<String> _imageAttributes = {'background', 'poster'};

  /// `<video>` attributes carried over to the poster image.
  static const Set<String> _posterAttributes = {
    'width',
    'height',
    'style',
    'class',
    'id',
    'title',
    'dir',
    'lang',
  };

  /// What the sanitizer removes while [sanitizeWithLog] runs; null
  /// otherwise. Sanitizing is synchronous, so one slot per isolate is
  /// enough.
  static HtmlSanitizerLog? _log;

  /// Sanitizes [root] in place like [sanitize] (and [html], the root's
  /// parent, like [sanitizeRootAttributes]) and reports what was removed.
  /// A subclass that overrides [sanitize] is still called; what it removes
  /// on its own is not reported. Internal to the package.
  @internal
  HtmlSanitizerLog sanitizeWithLog(dom.Element root, {dom.Element? html}) {
    final log = HtmlSanitizerLog();
    final previous = _log;
    _log = log;
    try {
      sanitize(root);
      if (html != null) sanitizeRootAttributes(html);
    } finally {
      _log = previous;
    }
    return log;
  }

  /// Sanitizes [root] in place and returns it for chaining.
  dom.Element sanitize(dom.Element root) {
    sanitizeRootAttributes(root);
    _walk(root);
    return root;
  }

  /// Cleans an ancestor of the render root without walking its other children.
  void sanitizeRootAttributes(dom.Element root) =>
      _cleanAttributes(root, (root.localName ?? '').toLowerCase());

  void _walk(dom.Element element) {
    // Iterate over a copy because we mutate the children list.
    for (final child in List<dom.Node>.of(element.nodes)) {
      if (child is dom.Element) _visit(child);
    }
  }

  void _visit(dom.Element child) {
    final tag = (child.localName ?? '').toLowerCase();
    if (forbiddenTags.contains(tag)) {
      _log?.element(tag);
      child.remove();
      return;
    }
    switch (tag) {
      case 'video':
        _replaceVideo(child);
        return;
      case 'object':
        // Show the fallback content, as a browser without the plugin does.
        final parent = child.parent;
        if (parent == null) return;
        _log?.element(tag);
        final fallback = List<dom.Node>.of(child.nodes);
        for (final node in fallback) {
          parent.insertBefore(node, child);
        }
        child.remove();
        for (final node in fallback) {
          if (node is dom.Element) _visit(node);
        }
        return;
    }
    _cleanAttributes(child, tag);
    _walk(child);
  }

  /// Replaces a `<video>` with its poster image, or removes it.
  void _replaceVideo(dom.Element video) {
    _log?.element('video');
    final poster = video.attributes['poster'];
    if (poster == null ||
        poster.trim().isEmpty ||
        _isDangerousUrl('src', poster, 'img')) {
      video.remove();
      return;
    }
    final image = dom.Element.tag('img');
    image.attributes['src'] = poster;
    for (final MapEntry(:key, :value) in video.attributes.entries) {
      final name = key.toString().toLowerCase();
      if (_posterAttributes.contains(name)) image.attributes[name] = value;
    }
    final label = video.attributes['aria-label'] ?? video.attributes['title'];
    if (label != null) image.attributes['alt'] = label;
    video.replaceWith(image);
    _cleanAttributes(image, 'img');
  }

  void _cleanAttributes(dom.Element element, String tag) {
    final toRemove = <Object>[];
    element.attributes.forEach((key, value) {
      final name = key.toString().toLowerCase();
      if (_eventAttr.hasMatch(name)) {
        _log?.eventHandlers++;
        toRemove.add(key);
        return;
      }
      if (_urlAttributes.contains(name) && _isDangerousUrl(name, value, tag)) {
        _log?.urls++;
        toRemove.add(key);
      }
    });
    for (final key in toRemove) {
      element.attributes.remove(key);
    }
  }

  bool _isDangerousUrl(String attr, String value, String tag) {
    // Browsers strip ASCII whitespace and control chars from anywhere in a URL
    // before resolving it, so `java&#9;script:` (decoded to `java\tscript:`)
    // becomes `javascript:` and executes. Normalize the same way before scheme
    // detection so obfuscated schemes can't slip through as "relative URLs".
    final normalized = value.replaceAll(RegExp(r'[\x00-\x20]'), '');
    final scheme = _scheme.firstMatch(normalized)?.group(1)?.toLowerCase();
    if (scheme == null) {
      // No parseable scheme. A colon before the first path separator means the
      // value is an absolute URL with an unrecognizable (obfuscated) scheme —
      // reject it. Otherwise it's a genuine relative URL and is safe.
      final colon = normalized.indexOf(':');
      if (colon < 0) return false;
      final sep = normalized.indexOf(RegExp(r'[/?#]'));
      return sep < 0 || colon < sep;
    }
    final image =
        (tag == 'img' && attr == 'src') || _imageAttributes.contains(attr);
    if (image) {
      // The image policy, shared with CSS url() backgrounds.
      return switch (scheme) {
        'http' || 'https' || 'cid' => false,
        'data' => !allowDataUriImages,
        _ => true,
      };
    }
    if (scheme == 'javascript' || scheme == 'vbscript' || scheme == 'data') {
      return true;
    }
    if (allowedLinkSchemes.contains(scheme)) return false;
    return !allowUnknownLinkSchemes || blockedLinkSchemes.contains(scheme);
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlSanitizer &&
      other.runtimeType == runtimeType &&
      other.allowDataUriImages == allowDataUriImages &&
      other.allowUnknownLinkSchemes == allowUnknownLinkSchemes &&
      setEquals(other.forbiddenTags, forbiddenTags) &&
      setEquals(other.allowedLinkSchemes, allowedLinkSchemes) &&
      setEquals(other.blockedLinkSchemes, blockedLinkSchemes);

  @override
  int get hashCode => Object.hash(
    runtimeType,
    allowDataUriImages,
    allowUnknownLinkSchemes,
    Object.hashAllUnordered(forbiddenTags),
    Object.hashAllUnordered(allowedLinkSchemes),
    Object.hashAllUnordered(blockedLinkSchemes),
  );
}

/// What [HtmlSanitizer.sanitizeWithLog] removed. Internal to the package.
@internal
class HtmlSanitizerLog {
  /// Removed elements by lower-case tag (their subtrees are not counted).
  final Map<String, int> elements = {};

  /// Removed `on*` event-handler attributes.
  int eventHandlers = 0;

  /// Removed URL attributes.
  int urls = 0;

  /// Records a removed element [tag].
  void element(String tag) => elements[tag] = (elements[tag] ?? 0) + 1;
}

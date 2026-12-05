import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;

import '../css/css_tokenizer.dart';
import '../images/srcset.dart';
import '../images/svg_sanitizer.dart';
import 'media_fallback.dart';

/// Removes anything unsafe or unsupported from a parsed email DOM before it is
/// rendered.
///
/// Email bodies must not execute script or load active content, so this strips:
/// dangerous elements (`<script>`, `<iframe>`, form controls, plugins, …),
/// every `on*` event-handler attribute, and `javascript:`/`vbscript:` URLs.
/// Unsupported elements that carry readable fallback content keep it, as a
/// browser with scripting and plugins disabled shows it: the text and links of
/// a `<form>` (its controls are removed), a `<button>`'s label, `<noscript>`
/// content, the fallback children of `<object>`, the fallback content of
/// `<audio>` and `<canvas>`, and a `<video>`'s fallback elements or else its
/// `poster` as an image (under the image policy). `<details>` is kept for the
/// renderer, which shows only its `<summary>` unless it has the `open`
/// attribute.
///
/// Images:
/// - an inline `<svg>` becomes an `<img>` whose `data:image/svg+xml` source
///   holds the SVG sanitized for drawing (no script, no `foreignObject`, no
///   animation, no external reference; see `HtmlRenderConfig.svgBuilder`),
///   with the SVG's size, `style`, `class`, `id` and `dir`, an `alt` from
///   its `aria-label` or `<title>`, and an empty [inlineSvgAttribute]
///   marking it. Without `svgBuilder` the renderer keeps such an image's
///   declared box empty (no error, no broken-image tile). Without
///   [allowDataUriImages], or above [maxInlineSvgCharacters], the SVG is
///   removed;
/// - `<picture>` keeps its `<source>` children (a `<source>` elsewhere is
///   removed; a `<video>` or `<audio>` drops its sources when it is
///   replaced by its fallback content); `srcset` is cleaned
///   candidate by candidate with the image URL policy;
/// - image maps keep their `<map>` and `<area>` elements; an area's `href`
///   follows the link policy.
///
/// URL policy:
/// - image URLs (`<img src>`, `srcset` candidates, `<source src>`, the legacy
///   `background` attribute and `<video poster>`) keep `http`, `https`, `cid`
///   and, with [allowDataUriImages], `data:` — the same policy as CSS `url()`
///   backgrounds;
/// - link URLs (`href`, `action`, `cite`, `formaction`) keep the schemes in
///   [allowedLinkSchemes], or with [allowUnknownLinkSchemes] any scheme not in
///   [blockedLinkSchemes]. The widget never navigates on its own: the host
///   decides in `HtmlRenderConfig.onLinkTap`;
/// - relative URLs are kept; an unparseable scheme is removed.
///
/// **Render-safe by default, serialize-safe on request.** The default
/// guarantee is that rendering the sanitized DOM with this package runs no
/// script and loads nothing except through the attributes above, `style`
/// `url()` values (which the image resolver also gates) and `<img>`.
/// Attributes the renderer ignores are left in the DOM: `ping`,
/// `xlink:href`, `style` `url(...)` trackers, `<template>` content and
/// unknown attributes survive. A host that re-serializes `ParsedEmail.root`
/// (`outerHtml`) for reply quoting, a WebView fallback or storage should use
/// [HtmlSanitizer.forSerialization] ([serializeSafe]), which also keeps only
/// known attributes, drops `ping`, `xlink:href` and unknown URL-bearing
/// attributes, keeps external URLs only on anchor links, restricts images in
/// HTML and `style` to embedded sources,
/// replaces image functions that use `var()`, `env()` or `attr()` with
/// `none`, and removes `<template>`.
///
/// The default tag/attribute policy is exposed through constructor parameters
/// so callers can tighten or relax it and pass the sanitizer via
/// `HtmlRenderConfig.sanitizer`. Sanitizers compare by value, so an equal
/// policy built on every widget rebuild does not re-parse the message.
@immutable
class HtmlSanitizer {
  /// Creates a sanitizer.
  const HtmlSanitizer({
    this.forbiddenTags = defaultForbiddenTags,
    this.allowDataUriImages = true,
    this.allowedLinkSchemes = defaultAllowedLinkSchemes,
    this.allowUnknownLinkSchemes = false,
    this.blockedLinkSchemes = defaultBlockedLinkSchemes,
    this.maxInlineSvgCharacters = 256 * 1024,
    this.serializeSafe = false,
  }) : assert(maxInlineSvgCharacters >= 0);

  /// A sanitizer whose output is safe to serialize again (for a quoted
  /// reply, a WebView fallback or storage): see [serializeSafe].
  const HtmlSanitizer.forSerialization({
    Set<String> forbiddenTags = defaultForbiddenTags,
    bool allowDataUriImages = true,
    Set<String> allowedLinkSchemes = defaultAllowedLinkSchemes,
    bool allowUnknownLinkSchemes = false,
    Set<String> blockedLinkSchemes = defaultBlockedLinkSchemes,
    int maxInlineSvgCharacters = 256 * 1024,
  }) : this(
         forbiddenTags: forbiddenTags,
         allowDataUriImages: allowDataUriImages,
         allowedLinkSchemes: allowedLinkSchemes,
         allowUnknownLinkSchemes: allowUnknownLinkSchemes,
         blockedLinkSchemes: blockedLinkSchemes,
         maxInlineSvgCharacters: maxInlineSvgCharacters,
         serializeSafe: true,
       );

  /// Tags removed entirely (element + subtree).
  final Set<String> forbiddenTags;

  /// Whether `data:` URLs are permitted on image URLs (`<img src>`, `srcset`
  /// candidates, the `background` attribute, `<video poster>`), and inline
  /// `<svg>` is kept (as a `data:` image). They are always blocked on links.
  final bool allowDataUriImages;

  /// Link schemes that are kept (lower case, without the colon).
  final Set<String> allowedLinkSchemes;

  /// Keeps link URLs with any scheme that is not in [blockedLinkSchemes],
  /// for hosts that route custom app links themselves.
  final bool allowUnknownLinkSchemes;

  /// Link schemes removed even with [allowUnknownLinkSchemes]. `javascript:`,
  /// `vbscript:` and `data:` links are removed regardless of any setting.
  final Set<String> blockedLinkSchemes;

  /// The longest inline `<svg>` (its sanitized markup, in characters) that
  /// is kept as an image; a longer one is removed.
  final int maxInlineSvgCharacters;

  /// Whether the sanitized DOM is also safe to serialize again: only known
  /// attributes stay (`aria-*` and `data-*` included), `ping`, `xlink:href`
  /// and unknown URL-bearing attributes go, external URLs stay on anchor
  /// links only, and `<template>` is removed. HTML and CSS retain embedded
  /// `cid:` and `data:` images. Image
  /// functions with a source from `var()`, `env()` or `attr()` become
  /// `none`; custom properties containing foreign URL strings are removed.
  final bool serializeSafe;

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

  /// Elements removed with their whole subtree. Inline `<svg>` (converted
  /// to an image), `<picture>` sources and image maps are kept. `<video>`,
  /// `<audio>` and `<canvas>` are not removed either: they are replaced by
  /// their fallback content (a video without an element in it by its poster
  /// image); list them in [forbiddenTags] to drop them entirely.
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
    'track',
    'math',
    'base',
    'meta',
    'link',
    'title',
    'style',
    'head',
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

  /// Elements whose `<source>` children are kept.
  static const Set<String> _sourceParents = {'picture', 'video', 'audio'};

  /// Whether [url] passes this sanitizer's `<a href>` policy: a scheme in
  /// [allowedLinkSchemes], or with [allowUnknownLinkSchemes] any scheme not
  /// in [blockedLinkSchemes]. `javascript:`, `vbscript:` and `data:` are
  /// never allowed, also when obfuscated with spaces or control
  /// characters. A relative URL (no scheme) is allowed, as on `<a href>`.
  ///
  /// The renderer applies it to auto-detected links; use it for links the
  /// host builds from the message text itself.
  bool allowsLinkUrl(String url) => !_isDangerousUrl('href', url, 'a');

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
    if (forbiddenTags.contains(tag) || (serializeSafe && tag == 'template')) {
      _log?.element(tag);
      child.remove();
      return;
    }
    switch (tag) {
      case 'video':
        if (HtmlMediaFallback.unwrapVideo(child, _visit)) {
          _log?.element(tag);
          return;
        }
        _replaceVideo(child);
        return;
      case 'svg':
        _replaceSvg(child);
        return;
      case 'source':
        final parent = (child.parent?.localName ?? '').toLowerCase();
        if (!_sourceParents.contains(parent)) {
          _log?.element(tag);
          child.remove();
          return;
        }
      case 'audio' || 'canvas':
        _log?.element(tag);
        HtmlMediaFallback.unwrap(child, _visit);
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

  /// A relative SVG length the converted image keeps as a CSS length.
  static final RegExp _relativeSvgLength = RegExp(
    r'^\d*\.?\d+(%|em|rem|ex|ch|vw|vh|vmin|vmax)$',
    caseSensitive: false,
  );

  /// The attribute that marks the `<img>` an inline `<svg>` became.
  static const String inlineSvgAttribute = 'data-inline-svg';

  /// Replaces an inline `<svg>` with an `<img>` showing its sanitized
  /// markup, or removes it (see the class documentation).
  void _replaceSvg(dom.Element svg) {
    if (!allowDataUriImages) {
      _log?.element('svg');
      svg.remove();
      return;
    }
    final HtmlSanitizedSvg sanitized;
    try {
      sanitized = htmlSanitizeSvgElement(svg);
    } catch (_) {
      _log?.element('svg');
      svg.remove();
      return;
    }
    if (sanitized.markup.length > maxInlineSvgCharacters) {
      _log?.element('svg');
      svg.remove();
      return;
    }
    final image = dom.Element.tag('img');
    image.attributes['src'] =
        'data:image/svg+xml;charset=utf-8,'
        '${Uri.encodeComponent(sanitized.markup)}';
    final styles = <String>[];
    for (final side in const ['width', 'height']) {
      final value = svg.attributes[side]?.trim();
      if (value == null || value.isEmpty) continue;
      final absolute = htmlSvgLength(value);
      if (absolute != null) {
        image.attributes[side] = _number(absolute);
      } else if (_relativeSvgLength.hasMatch(value)) {
        // Percentages and font- or viewport-relative lengths resolve as
        // CSS lengths of the image, as the SVG's own would.
        styles.add('$side:${value.toLowerCase()}');
      }
    }
    final authoredStyle = svg.attributes['style'] ?? '';
    if (!svg.attributes.containsKey('width') &&
        !svg.attributes.containsKey('height') &&
        sanitized.aspectRatio != null &&
        !RegExp(
          r'(^|;)\s*width\s*:',
          caseSensitive: false,
        ).hasMatch(authoredStyle)) {
      // An outer SVG without a size is 100% wide, its height from its
      // viewBox, as browsers draw it.
      styles.add('width:100%');
    }
    for (final name in const ['class', 'id', 'dir']) {
      final value = svg.attributes[name];
      if (value != null) image.attributes[name] = value;
    }
    final style = [
      ...styles,
      if (svg.attributes['style']?.trim() case final authored?
          when authored.isNotEmpty)
        authored,
    ].join(';');
    if (style.isNotEmpty) image.attributes['style'] = style;
    final alt = _svgAlt(svg);
    if (alt != null) image.attributes['alt'] = alt;
    image.attributes[inlineSvgAttribute] = '';
    svg.replaceWith(image);
    _cleanAttributes(image, 'img');
  }

  /// The alt text of an inline SVG: its `aria-label`, else its `<title>`,
  /// else empty when it is marked decorative.
  static String? _svgAlt(dom.Element svg) {
    final label = svg.attributes['aria-label']?.trim();
    if (label != null && label.isNotEmpty) return label;
    for (final child in svg.children) {
      if (child.localName == 'title') {
        final title = child.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (title.isNotEmpty) return title;
      }
    }
    final role = svg.attributes['role']?.trim().toLowerCase();
    if (svg.attributes['aria-hidden']?.trim().toLowerCase() == 'true' ||
        role == 'presentation' ||
        role == 'none') {
      return '';
    }
    return null;
  }

  static String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(2);

  void _cleanAttributes(dom.Element element, String tag) {
    final toRemove = <Object>[];
    element.attributes.forEach((key, value) {
      final name = key.toString().toLowerCase();
      if (_eventAttr.hasMatch(name)) {
        _log?.eventHandlers++;
        toRemove.add(key);
        return;
      }
      if (serializeSafe && !_keepsForSerialization(name)) {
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
    if ((tag == 'img' || tag == 'source') &&
        element.attributes.containsKey('srcset')) {
      final cleaned = _cleanSrcset(element.attributes['srcset']!);
      if (cleaned.isEmpty) {
        element.attributes.remove('srcset');
      } else {
        element.attributes['srcset'] = cleaned;
      }
    } else if (element.attributes.containsKey('srcset')) {
      element.attributes.remove('srcset');
    }
    if (serializeSafe) {
      final style = element.attributes['style'];
      if (style != null) {
        final cleaned = _stripForeignStyleUrls(style);
        if (cleaned.trim().isEmpty) {
          element.attributes.remove('style');
        } else {
          element.attributes['style'] = cleaned;
        }
      }
    }
  }

  /// [srcset] without the candidates the image URL policy refuses.
  String _cleanSrcset(String srcset) => htmlParseSrcset(srcset)
      .where((candidate) => !_isDangerousUrl('src', candidate.url, 'img'))
      .map((candidate) => candidate.text)
      .join(', ');

  /// [style] without image references other than `cid:` and `data:`
  /// images: a `url()` or `src()` becomes `none`, and so does an
  /// `image-set()`, `-webkit-image-set()`, `image()` or `cross-fade()` that
  /// names a foreign URL. A declaration that hides a reference behind CSS
  /// escapes (`u\rl(`, `\75 rl(`) is removed.
  ///
  /// The style is read with the CSS tokenizer, as a browser reads it:
  /// escapes, comments and strings (a `;` inside a quoted URL) cannot hide
  /// a reference, and one left unclosed at the end of the attribute counts,
  /// since a browser closes it there.
  static String _stripForeignStyleUrls(String style) {
    final tokens = CssTokenList(style);
    final buffer = StringBuffer();
    var copied = 0;
    int? separator;
    var index = 0;
    while (index < tokens.length) {
      var end = index;
      while (end < tokens.length &&
          tokens[end].type != CssTokenType.semicolon) {
        end = tokens.skip(end);
      }
      final references = <(int, int)>[];
      final property = tokens.skipWhitespace(index, end);
      final drop =
          property < end &&
          switch (tokens[property]) {
            CssIdentToken(:final value) when value.startsWith('--') =>
              _containsForeignUrlString(tokens, property + 1, end),
            _ => false,
          };
      if (!drop) _foreignReferences(tokens, index, end, references);
      if (drop || references.isNotEmpty) {
        final start = tokens[index].start;
        final stop = end < tokens.length ? tokens[end].start : style.length;
        final hidden =
            drop ||
            references.any((reference) {
              final opener = tokens[reference.$1];
              return style.substring(opener.start, opener.end).contains(r'\');
            });
        if (hidden) {
          // The declaration goes, with the `;` before it, or after it
          // when it comes first.
          if (separator != null && separator >= copied) {
            buffer.write(style.substring(copied, separator));
            copied = stop;
          } else {
            buffer.write(style.substring(copied, start));
            copied = end < tokens.length ? tokens[end].end : stop;
          }
        } else {
          buffer.write(style.substring(copied, start));
          var from = start;
          for (final (first, last) in references) {
            buffer
              ..write(style.substring(from, tokens[first].start))
              ..write('none');
            from = last < tokens.length ? tokens[last].end : style.length;
          }
          buffer.write(style.substring(from, stop));
          copied = stop;
        }
      }
      separator = end < tokens.length ? tokens[end].start : null;
      index = end + 1;
    }
    if (copied == 0) return style;
    buffer.write(style.substring(copied));
    return buffer.toString();
  }

  static bool _containsForeignUrlString(CssTokenList tokens, int from, int to) {
    for (var i = from; i < to; i++) {
      if (tokens[i] case CssStringToken(:final value)) {
        final url = value.trim();
        if (!_harmlessImageUrl(url) &&
            (url.startsWith('//') || _urlScheme.hasMatch(url))) {
          return true;
        }
      }
    }
    return false;
  }

  static final _urlScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');

  /// Adds to [references] the foreign image references among the tokens
  /// `[from, to)`, each as the indices of its first and last token.
  static void _foreignReferences(
    CssTokenList tokens,
    int from,
    int to,
    List<(int, int)> references,
  ) {
    for (var i = from; i < to; i++) {
      final token = tokens[i];
      switch (token.type) {
        case CssTokenType.url:
          if (!_harmlessImageUrl((token as CssUrlToken).value)) {
            references.add((i, i));
          }
        case CssTokenType.badUrl:
          references.add((i, i));
        case CssTokenType.function:
          final close = tokens.closeOf(i);
          final name = cssAsciiLowerCase((token as CssFunctionToken).name);
          if (_imageFunctions.contains(name)) {
            if (_namesForeignUrl(tokens, i + 1, close)) {
              references.add((i, close));
            }
            i = close;
          }
        default:
          break;
      }
    }
  }

  /// Whether the arguments `[from, to)` of an image function name a URL
  /// other than a harmless one, or compute a value at substitution time.
  /// The arguments to `type()` name a MIME type, not a URL.
  static bool _namesForeignUrl(CssTokenList tokens, int from, int to) {
    for (var i = from; i < to && i < tokens.length; i++) {
      final token = tokens[i];
      switch (token) {
        case CssStringToken(:final value) || CssUrlToken(:final value):
          if (!_harmlessImageUrl(value)) return true;
        case CssFunctionToken(:final name):
          switch (cssAsciiLowerCase(name)) {
            case 'type':
              i = tokens.closeOf(i);
            case 'var' || 'env' || 'attr':
              return true;
          }
        case CssSimpleToken(type: CssTokenType.badUrl):
          return true;
        default:
          break;
      }
    }
    return false;
  }

  static bool _harmlessImageUrl(String url) {
    final value = url.trim().toLowerCase();
    return value.startsWith('cid:') || value.startsWith('data:image/');
  }

  /// The functions whose arguments name images: `url()` and `src()` take
  /// one, the others take several as strings or `url()`.
  static const _imageFunctions = {
    'url',
    'src',
    'image-set',
    '-webkit-image-set',
    'image',
    '-webkit-image',
    'cross-fade',
    '-webkit-cross-fade',
  };

  /// Attributes kept by a serialize-safe sanitizer: presentational and
  /// structural HTML attributes, `aria-*` and `data-*`. URL-bearing ones
  /// among them still follow the URL policy.
  static bool _keepsForSerialization(String name) =>
      _serializableAttributes.contains(name) ||
      name.startsWith('aria-') ||
      (name.startsWith('data-') && !name.contains(':'));

  static const Set<String> _serializableAttributes = {
    'abbr', 'align', 'alt', 'axis', 'background', 'bgcolor', 'border', //
    'cellpadding', 'cellspacing', 'char', 'charoff', 'cite', 'class', //
    'clear', 'color', 'cols', 'colspan', 'compact', 'coords', 'datetime', //
    'dir', 'face', 'frame', 'headers', 'height', 'hidden', 'href', //
    'hreflang', 'hspace', 'id', 'lang', 'media', 'name', 'noshade', //
    'nowrap', 'open', 'poster', 'rel', 'reversed', 'role', 'rows', //
    'rowspan', 'rules', 'scope', 'shape', 'size', 'sizes', 'span', 'src', //
    'srcset', 'start', 'style', 'summary', 'target', 'text', 'title', //
    'type', 'usemap', 'valign', 'value', 'vspace', 'width', 'link', //
    'vlink', 'alink', 'leftmargin', 'topmargin', 'marginwidth', //
    'marginheight', 'label', 'translate', 'xml:lang',
  };

  bool _isDangerousUrl(String attr, String value, String tag) {
    // Browsers strip ASCII whitespace and control chars from anywhere in a URL
    // before resolving it, so `java&#9;script:` (decoded to `java\tscript:`)
    // becomes `javascript:` and executes. Normalize the same way before scheme
    // detection so obfuscated schemes can't slip through as "relative URLs".
    final normalized = value.replaceAll(RegExp(r'[\x00-\x20]'), '');
    final scheme = _scheme.firstMatch(normalized)?.group(1)?.toLowerCase();
    final image =
        ((tag == 'img' || tag == 'source') && attr == 'src') ||
        _imageAttributes.contains(attr);
    if (serializeSafe && (tag != 'a' || attr != 'href')) {
      return !image ||
          (scheme != 'cid' &&
              !(allowDataUriImages &&
                  normalized.toLowerCase().startsWith('data:image/')));
    }
    if (scheme == null) {
      // No parseable scheme. A colon before the first path separator means the
      // value is an absolute URL with an unrecognizable (obfuscated) scheme —
      // reject it. Otherwise it's a genuine relative URL and is safe.
      final colon = normalized.indexOf(':');
      if (colon < 0) return false;
      final sep = normalized.indexOf(RegExp(r'[/?#]'));
      return sep < 0 || colon < sep;
    }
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
      other.maxInlineSvgCharacters == maxInlineSvgCharacters &&
      other.serializeSafe == serializeSafe &&
      setEquals(other.forbiddenTags, forbiddenTags) &&
      setEquals(other.allowedLinkSchemes, allowedLinkSchemes) &&
      setEquals(other.blockedLinkSchemes, blockedLinkSchemes);

  @override
  int get hashCode => Object.hash(
    runtimeType,
    allowDataUriImages,
    allowUnknownLinkSchemes,
    maxInlineSvgCharacters,
    serializeSafe,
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

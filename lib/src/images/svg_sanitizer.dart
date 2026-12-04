import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// SVG markup made safe to hand to the host, with its intrinsic size.
class HtmlSanitizedSvg {
  /// Describes sanitized SVG markup.
  const HtmlSanitizedSvg(this.markup, {this.size, this.aspectRatio});

  /// The sanitized SVG document (with its namespace declarations).
  final String markup;

  /// The root `<svg>`'s absolute `width` and `height` in px, when both are
  /// known.
  final Size? size;

  /// The `viewBox` ratio (width / height), else the ratio of [size].
  final double? aspectRatio;
}

const _svgNamespace = 'http://www.w3.org/2000/svg';
const _xlinkNamespace = 'http://www.w3.org/1999/xlink';

/// SVG elements kept (by local name, as the HTML parser spells them).
const Set<String> htmlAllowedSvgElements = {
  'svg', 'g', 'path', 'rect', 'circle', 'ellipse', 'line', 'polyline', //
  'polygon', 'text', 'tspan', 'defs', 'symbol', 'use', 'title', 'desc', //
  'linearGradient', 'radialGradient', 'stop', 'clipPath', 'mask', //
  'pattern', 'marker', 'image', 'style', 'filter', 'feBlend', //
  'feColorMatrix', 'feComponentTransfer', 'feComposite', //
  'feConvolveMatrix', 'feDiffuseLighting', 'feDisplacementMap', //
  'feDistantLight', 'feDropShadow', 'feFlood', 'feFuncA', 'feFuncB', //
  'feFuncG', 'feFuncR', 'feGaussianBlur', 'feMerge', 'feMergeNode', //
  'feMorphology', 'feOffset', 'fePointLight', 'feSpecularLighting', //
  'feSpotLight', 'feTile', 'feTurbulence',
};

/// Elements whose children stay when the element itself goes.
const _unwrapped = {'a'};

final _dataImage = RegExp(
  r'^data:image/(png|jpeg|jpg|gif|webp)[;,]',
  caseSensitive: false,
);
final _url = RegExp(r'''url\(\s*(['"]?)(.*?)\1\s*\)''', caseSensitive: false);
final _import = RegExp(r'@import[^;]*;?', caseSensitive: false);

/// Sanitizes the SVG document [source] (an `<svg>` root, optionally after
/// an XML declaration, comments or a doctype). Null when it has no `<svg>`.
HtmlSanitizedSvg? htmlSanitizeSvg(String source) {
  final fragment = html_parser.parseFragment(source);
  dom.Element? svg;
  for (final element in fragment.querySelectorAll('svg')) {
    if (element.namespaceUri == _svgNamespace) {
      svg = element;
      break;
    }
  }
  if (svg == null) return null;
  return htmlSanitizeSvgElement(svg);
}

/// Sanitizes a copy of the parsed `<svg>` element [svg].
///
/// Kept: the SVG drawing elements of [htmlAllowedSvgElements]. Removed:
/// `script`, `foreignObject`, the animation elements and any HTML; `<a>` is
/// unwrapped. Event handler attributes are removed; `href` and
/// `xlink:href` are kept only for `#fragment` references (and for `data:`
/// PNG, JPEG, GIF or WebP bitmaps on `<image>`); any `url()` that does not
/// point at `#id` is removed from attributes and style text, and so is
/// `@import`. Nothing left can make a network request.
HtmlSanitizedSvg htmlSanitizeSvgElement(dom.Element svg) {
  final root = svg.clone(true);
  _clean(root);
  var usesXlink = false;
  void scan(dom.Element element) {
    for (final key in element.attributes.keys) {
      if ('$key'.startsWith('xlink:')) usesXlink = true;
    }
    for (final child in element.children) {
      scan(child);
    }
  }

  scan(root);
  root.attributes.removeWhere((key, _) => '$key'.startsWith('xmlns'));
  root.attributes['xmlns'] = _svgNamespace;
  if (usesXlink) root.attributes['xmlns:xlink'] = _xlinkNamespace;
  final width = htmlSvgLength(root.attributes['width']);
  final height = htmlSvgLength(root.attributes['height']);
  final size = width != null && height != null && width > 0 && height > 0
      ? Size(width, height)
      : null;
  return HtmlSanitizedSvg(
    // The HTML serializer writes U+00A0 as `&nbsp;`, which XML does not
    // define: the numeric reference keeps the document well-formed XML.
    // (`&` itself is always written as `&amp;`, so no other text reads
    // `&nbsp;`.)
    root.outerHtml.replaceAll('&nbsp;', '&#160;'),
    size: size,
    aspectRatio:
        htmlSvgViewBoxRatio(root.attributes['viewBox']) ??
        (size == null ? null : size.width / size.height),
  );
}

void _clean(dom.Element element) {
  _cleanAttributes(element);
  if (element.localName == 'style') {
    element.text = htmlSanitizeSvgCss(element.text);
    return;
  }
  for (final node in List<dom.Node>.of(element.nodes)) {
    if (node is dom.Element) {
      final name = node.localName ?? '';
      final svg = node.namespaceUri == _svgNamespace;
      if (svg && _unwrapped.contains(name)) {
        final parent = node.parent!;
        final children = List<dom.Node>.of(node.nodes);
        for (final child in children) {
          parent.insertBefore(child, node);
        }
        node.remove();
        for (final child in children) {
          if (child is dom.Element) _cleanSubtree(child);
        }
        continue;
      }
      if (!svg || !htmlAllowedSvgElements.contains(name)) {
        node.remove();
        continue;
      }
      _clean(node);
    } else if (node is! dom.Text) {
      // Comments and processing instructions carry nothing to draw.
      node.remove();
    }
  }
}

/// Cleans [element] as a child already placed in a cleaned parent.
void _cleanSubtree(dom.Element element) {
  final name = element.localName ?? '';
  if (element.namespaceUri != _svgNamespace ||
      !htmlAllowedSvgElements.contains(name)) {
    if (_unwrapped.contains(name) && element.namespaceUri == _svgNamespace) {
      final parent = element.parent!;
      final children = List<dom.Node>.of(element.nodes);
      for (final child in children) {
        parent.insertBefore(child, element);
      }
      element.remove();
      for (final child in children) {
        if (child is dom.Element) _cleanSubtree(child);
      }
      return;
    }
    element.remove();
    return;
  }
  _clean(element);
}

void _cleanAttributes(dom.Element element) {
  final image = element.localName == 'image';
  element.attributes.removeWhere((key, value) {
    final name = '$key'.toLowerCase();
    if (name.startsWith('on')) return true;
    if (name == 'href' || name == 'xlink:href' || name.endsWith(':href')) {
      final target = value.trim();
      if (target.startsWith('#')) return false;
      return !(image && _dataImage.hasMatch(target));
    }
    if (name == 'xml:base' || name == 'src' || name == 'srcset') return true;
    if (name == 'style') return false;
    // A presentation attribute (fill, stroke, filter, mask...) may only
    // reference the document's own definitions.
    return _hasForeignUrl(value);
  });
  final style = element.attributes['style'];
  if (style != null) {
    final cleaned = htmlSanitizeSvgCss(style);
    if (cleaned.trim().isEmpty) {
      element.attributes.remove('style');
    } else {
      element.attributes['style'] = cleaned;
    }
  }
}

bool _hasForeignUrl(String value) {
  for (final match in _url.allMatches(value)) {
    if (!match.group(2)!.trim().startsWith('#')) return true;
  }
  // An unterminated url( is not trusted either.
  return value.toLowerCase().contains('url(') && _url.allMatches(value).isEmpty;
}

/// [css] without `@import` and with every `url()` that does not point at a
/// `#fragment` replaced by `none`.
String htmlSanitizeSvgCss(String css) => css
    .replaceAll(_import, '')
    .replaceAllMapped(
      _url,
      (match) => match.group(2)!.trim().startsWith('#') ? match[0]! : 'none',
    )
    // An unterminated `url(` that is not a fragment is not trusted either.
    .replaceAll(
      RegExp(r'''url\((?!\s*['"]?#)''', caseSensitive: false),
      'none(',
    );

/// An absolute SVG length in px (unitless, `px`, `pt`, `pc`, `in`, `cm`,
/// `mm`), or null for a relative or invalid one.
double? htmlSvgLength(String? value) {
  final match = RegExp(
    r'^\s*([+]?\d*\.?\d+(?:e[+-]?\d+)?)\s*(px|pt|pc|in|cm|mm)?\s*$',
    caseSensitive: false,
  ).firstMatch(value ?? '');
  if (match == null) return null;
  final number = double.tryParse(match.group(1)!);
  if (number == null || !number.isFinite) return null;
  final factor = switch (match.group(2)?.toLowerCase()) {
    null || 'px' => 1.0,
    'pt' => 4 / 3,
    'pc' => 16.0,
    'in' => 96.0,
    'cm' => 96 / 2.54,
    'mm' => 96 / 25.4,
    _ => 1.0,
  };
  return number * factor;
}

/// The width / height ratio of an SVG `viewBox`, or null.
double? htmlSvgViewBoxRatio(String? viewBox) {
  if (viewBox == null) return null;
  final parts = viewBox
      .trim()
      .split(RegExp(r'[\s,]+'))
      .map(double.tryParse)
      .toList();
  if (parts.length != 4 || parts.any((part) => part == null)) return null;
  final width = parts[2]!;
  final height = parts[3]!;
  if (!(width > 0) || !(height > 0)) return null;
  return width / height;
}

/// The size an SVG image is laid out at, as browsers size it: the declared
/// [width] and [height] win; then the SVG's own [svgSize]; then a known
/// side with the [ratio]; then the ratio contained in the default object
/// size of 300x150; then 300x150.
Size htmlSvgObjectSize({
  double? width,
  double? height,
  Size? svgSize,
  double? ratio,
}) {
  if (width != null && height != null) return Size(width, height);
  final aspect =
      ratio ?? (svgSize == null ? null : svgSize.width / svgSize.height);
  if (width != null) {
    return Size(
      width,
      aspect == null ? svgSize?.height ?? 150 : width / aspect,
    );
  }
  if (height != null) {
    return Size(
      aspect == null ? svgSize?.width ?? 300 : height * aspect,
      height,
    );
  }
  if (svgSize != null) return svgSize;
  if (aspect != null && aspect > 0) {
    // Contain the ratio in the 300x150 default object size.
    final w = math.min(300.0, 150 * aspect);
    return Size(w, w / aspect);
  }
  return const Size(300, 150);
}

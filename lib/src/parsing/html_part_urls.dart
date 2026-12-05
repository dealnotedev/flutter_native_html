import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../config/html_render_config.dart';
import '../css/css_tokenizer.dart';
import '../images/srcset.dart';
import 'html_nesting_limiter.dart';
import 'url_normalizer.dart';
import 'utf16.dart';

/// Resolves one HTML part's links and resources before it is joined to other
/// parts. [documentUri] is the MIME part's own HTTP or HTTPS location. An
/// authored `<base href>` can override it for relative URLs.
///
/// [localImageUrl] can replace a resolved image URL with a local resource URL.
/// It receives the effective base even when the URL could not be resolved.
/// This operation normalizes HTML line endings, applies the default nesting
/// limit and removes `<base>` tags. It preserves the rest of the source around
/// each URL and performs no I/O. Apply the renderer's usual sanitization to
/// the result.
String rewriteHtmlPartUrls(
  String htmlSource, {
  Uri? documentUri,
  String? Function(String url, Uri? baseUri)? localImageUrl,
}) => _rewritePartUrls(
  htmlSource,
  documentUri: documentUri,
  localImageUrl: localImageUrl,
  noscriptLevels: htmlNoscriptLevels,
);

String _rewritePartUrls(
  String htmlSource, {
  required Uri? documentUri,
  required String? Function(String url, Uri? baseUri)? localImageUrl,
  required int noscriptLevels,
  Uri? inheritedBase,
}) {
  // The tokenizer reports offsets after HTML line-ending preprocessing.
  // Make the edits against exactly that input, including when MIME uses CRLF.
  final source = limitHtmlNesting(
    htmlWellFormed(htmlSource.replaceAll(_lineEndings, '\n')),
    maxDepth: const HtmlRenderConfig().maxDomDepth - 1,
  ).html;
  final document = html.parse(source, generateSpans: true);
  final nodes = <dom.Node>[document];
  final elements = <dom.Element>[];
  dom.Element? firstBase;
  while (nodes.isNotEmpty) {
    final node = nodes.removeLast();
    if (node is dom.Element) {
      elements.add(node);
      if (node.localName == 'base' && node.attributes.containsKey('href')) {
        firstBase ??= node;
      }
    }
    final children = node.nodes;
    for (var i = children.length - 1; i >= 0; i--) {
      nodes.add(children[i]);
    }
  }
  final own = _httpUrl(documentUri);
  final fallbackBase = inheritedBase ?? own;
  final base =
      _httpUrl(_resolve(firstBase?.attributes['href'] ?? '', fallbackBase)) ??
      fallbackBase;
  final edits = <int, (int, String)>{};

  String imageUrl(String raw) {
    // Inline data can be large and already has its own URL.
    final trimmed = raw.trimLeft();
    if (trimmed.isEmpty ||
        (trimmed.length >= 5 &&
            trimmed.substring(0, 5).toLowerCase() == 'data:')) {
      return raw;
    }
    final absolute = _resolve(raw, base);
    final url = absolute?.toString() ?? raw;
    return localImageUrl?.call(url, base) ?? url;
  }

  String linkUrl(String raw) {
    final resolved = _resolve(raw, base);
    if (resolved == null) return raw;
    if (own != null &&
        resolved.hasFragment &&
        resolved.removeFragment() == own.removeFragment()) {
      return resolved.toString().substring(resolved.toString().indexOf('#'));
    }
    return resolved.toString();
  }

  for (final element in elements) {
    final span = element.sourceSpan;
    if (span == null) continue;
    final tag = element.localName;
    if (tag == 'base') {
      edits[span.start.offset] = (span.end.offset, '');
      continue;
    }
    if (tag == 'style' || (tag == 'noscript' && noscriptLevels > 0)) {
      final start = span.end.offset;
      final children = element.nodes;
      final stop =
          element.endSourceSpan?.start.offset ??
          (children.isEmpty ? null : children.last.sourceSpan?.end.offset);
      if (stop != null && stop >= start) {
        final content = source.substring(start, stop);
        final rewritten = tag == 'style'
            ? _rewriteCss(content, imageUrl)
            : _rewritePartUrls(
                content,
                documentUri: own,
                inheritedBase: base,
                localImageUrl: localImageUrl,
                noscriptLevels: noscriptLevels - 1,
              );
        if (rewritten != content) edits[start] = (stop, rewritten);
      }
    }
    for (final entry in element.attributes.entries) {
      final name = entry.key;
      if (name is! String) continue;
      final original = entry.value;
      final rewritten = switch (name) {
        'href' || 'cite' => linkUrl(original),
        'src' when const {'img', 'source'}.contains(tag) => imageUrl(original),
        'background' || 'poster' => imageUrl(original),
        'srcset' when const {'img', 'source'}.contains(tag) => _rewriteSrcset(
          original,
          imageUrl,
        ),
        'style' => _rewriteCss(original, imageUrl),
        _ => original,
      };
      if (rewritten == original) continue;
      if (element.attributeSpans?[name] case final attribute?) {
        edits[attribute.start.offset] = (
          attribute.end.offset,
          '$name="${const HtmlEscape(HtmlEscapeMode.attribute).convert(rewritten)}"',
        );
      }
    }
  }
  if (edits.isEmpty) return source;
  final output = StringBuffer();
  var offset = 0;
  for (final start in edits.keys.toList()..sort()) {
    final (end, value) = edits[start]!;
    if (start < offset) continue;
    output
      ..write(source.substring(offset, start))
      ..write(value);
    offset = end;
  }
  return (output..write(source.substring(offset))).toString();
}

final _lineEndings = RegExp(r'\r\n?');

Uri? _httpUrl(Uri? uri) =>
    uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'http' || uri.scheme == 'https')
    ? uri
    : null;

Uri? _resolve(String raw, Uri? base) {
  final url = HtmlNormalizedUrl.parse(raw);
  if (url.isEmpty || url.isFragment) return null;
  final resolved = base == null ? url : url.resolveAgainst(base);
  return _httpUrl(resolved.uri);
}

String _rewriteSrcset(String value, String Function(String) rewrite) {
  final List<HtmlSrcsetCandidate> candidates;
  try {
    candidates = htmlParseSrcset(value);
  } on FormatException {
    return value;
  }
  var changed = false;
  final rewritten = <String>[];
  for (final candidate in candidates) {
    if (candidate.density?.isFinite == false) continue;
    final next = rewrite(candidate.url);
    changed |= next != candidate.url;
    rewritten.add(
      HtmlSrcsetCandidate(
        next,
        width: candidate.width,
        density: candidate.density,
      ).text,
    );
  }
  return changed ? rewritten.join(', ') : value;
}

String _rewriteCss(String css, String Function(String) rewrite) {
  final tokens = CssTokenizer(css);
  StringBuffer? output;
  var from = 0;
  CssToken? nextSignificant() {
    var token = tokens.next();
    while (token?.isWhitespace ?? false) {
      token = tokens.next();
    }
    return token;
  }

  var token = tokens.next();
  while (token != null) {
    final start = token.start;
    var end = token.end;
    String? value;
    if (token is CssUrlToken) {
      value = token.value;
    } else if (token is CssFunctionToken && token.name.toLowerCase() == 'url') {
      final string = nextSignificant();
      if (string is! CssStringToken) {
        token = string;
        continue;
      }
      final close = nextSignificant();
      if (close?.type != CssTokenType.rightParen) {
        token = close;
        continue;
      }
      value = string.value;
      end = close!.end;
    }
    if (value != null && value.isNotEmpty) {
      final resolved = rewrite(value);
      if (resolved != value) {
        (output ??= StringBuffer())
          ..write(css.substring(from, start))
          ..write('url("${_escapeCssUrl(resolved)}")');
        from = end;
      }
    }
    token = tokens.next();
  }
  if (output == null) return css;
  return (output..write(css.substring(from))).toString();
}

String _escapeCssUrl(String url) => url.replaceAllMapped(
  RegExp(r'[<"\\\x00-\x1f]'),
  (match) => '\\${match[0]!.codeUnitAt(0).toRadixString(16)} ',
);

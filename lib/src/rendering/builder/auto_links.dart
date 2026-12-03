import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_color.dart';
import '../../css/html_style.dart';
import '../../parsing/url_normalizer.dart';
import '../handlers/break_handler.dart';
import '../link_detector.dart';
import '../link_gestures.dart';
import '../text_wrapping.dart';
import 'build_session.dart';

/// Links in plain text (Gmail-style auto-linkification): detection, the
/// style of a detected link and the recognizers of links drawn as text.
class AutoLinks {
  AutoLinks(this.session);

  final BuildSession session;

  final _anchorDeclarations = <dom.Element?, Map<String, String>>{};

  /// Creates (and keeps for disposal) the recognizer of a link drawn as text.
  HtmlLinkRecognizer linkRecognizer(HtmlLinkTarget link) {
    final recognizer = HtmlLinkRecognizer(link);
    session.recognizers.add(recognizer);
    return recognizer;
  }

  /// Links in a run of plain text, with their normalized targets. Detected
  /// links that overlap, fall outside the text or use a scheme the sanitizer
  /// does not allow on links are dropped.
  List<(HtmlDetectedLink, String)> detectLinks(
    String text,
    dom.Element? parent,
  ) {
    final config = session.config;
    var detector = config.linkDetector ?? const DefaultHtmlLinkDetector();
    if (session.facts.insideCode(parent)) {
      // `config.py`, `example.com` in code samples are names, not links.
      detector = _withoutBareDomains(detector);
    }
    final List<HtmlDetectedLink> found;
    try {
      found = detector.detect(text, locale: session.locale).toList();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'flutter_native_html',
          context: ErrorDescription('while detecting links in text'),
        ),
      );
      final onError = config.onError;
      if (onError != null) {
        try {
          onError(error, stack);
        } catch (callbackError, callbackStack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: callbackError,
              stack: callbackStack,
              library: 'flutter_native_html',
              context: ErrorDescription('in HtmlRenderConfig.onError'),
            ),
          );
        }
      }
      return const [];
    }
    final sanitizer = config.sanitizer;
    final links = <(HtmlDetectedLink, String)>[];
    var last = 0;
    for (final link in found) {
      if (link.start < last || link.end > text.length) continue;
      final url = HtmlNormalizedUrl.parse(link.url);
      final scheme = url.uri?.scheme.toLowerCase();
      // The sanitizer's `<a href>` policy, which never allows script or
      // data URLs; a detected link must have a scheme.
      if (scheme == null ||
          scheme.isEmpty ||
          !sanitizer.allowsLinkUrl(url.value)) {
        continue;
      }
      links.add((link, url.value));
      last = link.end;
    }
    return links;
  }

  /// [detector] without bare-domain detection: its
  /// [DefaultHtmlLinkDetector]s (also inside a composite) skip bare domains.
  static HtmlLinkDetector _withoutBareDomains(HtmlLinkDetector detector) {
    if (detector is DefaultHtmlLinkDetector) {
      if (!detector.bareDomains) return detector;
      return DefaultHtmlLinkDetector(
        bareDomains: false,
        emails: detector.emails,
        phones: detector.phones,
        idn: detector.idn,
        maxTokenLength: detector.maxTokenLength,
      );
    }
    if (detector is HtmlCompositeLinkDetector) {
      return HtmlCompositeLinkDetector([
        for (final inner in detector.detectors) _withoutBareDomains(inner),
      ]);
    }
    return detector;
  }

  /// Joins text separated only by `<wbr>` into one text node (with U+200B
  /// where each `<wbr>` was), so an address broken with `<wbr>` is detected
  /// whole. The output renders exactly like the separate nodes.
  Iterable<dom.Node> joinWordBreaks(
    Iterable<dom.Node> nodes,
    HtmlStyle inherited,
  ) {
    if (!session.config.autoLinkify || !nodes.any(_isWordBreak)) return nodes;
    final joined = <dom.Node>[];
    final run = <dom.Node>[];
    void flush() {
      final texts = run.whereType<dom.Text>();
      if (run.length < 2 ||
          texts.isEmpty ||
          !run.any(_isWordBreak) ||
          session.facts.insideAnchor(run.first.parent)) {
        joined.addAll(run);
      } else {
        final buffer = StringBuffer();
        for (final node in run) {
          if (node is dom.Text) {
            buffer.write(node.text);
          } else if (session.resolver
                  .resolve(node as dom.Element, inherited)
                  .display !=
              CssDisplay.none) {
            buffer.write(softBreak);
          }
        }
        joined.add(dom.Text(buffer.toString())..parentNode = run.first.parent);
      }
      run.clear();
    }

    for (final node in nodes) {
      if (node is dom.Text || _isWordBreak(node)) {
        run.add(node);
      } else {
        flush();
        joined.add(node);
      }
    }
    flush();
    return joined;
  }

  bool _isWordBreak(dom.Node node) =>
      node is dom.Element &&
      (node.localName ?? '').toLowerCase() == 'wbr' &&
      node.nodes.isEmpty &&
      session.registry.handlerFor(node) is BreakHandler;

  /// The style an auto-detected email/URL should render with.
  ///
  /// Like a mail client, an auto-link defaults to a Gmail-style blue underline.
  /// The email's own author CSS for `a` overrides that: an `a {color:…}` recolours
  /// it, and a link reset (`text-decoration:none` / `color:inherit`) makes it
  /// blend back into the surrounding text. Two host/sender signals win first: a
  /// configured `HtmlRenderConfig.autoLinkColor`, then `pointer-events:none`
  /// (a hide-the-link trick) which we expose as a link.
  TextStyle autoLinkStyle(
    TextStyle base,
    HtmlStyle inherited,
    dom.Element? parent,
  ) {
    final resolver = session.resolver;
    final defaultBlue = resolver.defaultLinkColorFor(
      parent,
      autoDetected: true,
    );

    final cfg = session.config.autoLinkColor;
    if (cfg != null) {
      return _withLinkLine(
        base,
        resolver.readableColor(cfg, parent),
        TextDecoration.underline,
      );
    }
    if (inherited.pointerEventsNone ?? false) {
      return _withLinkLine(
        base,
        resolver.readableColor(defaultBlue, parent),
        TextDecoration.underline,
      );
    }

    final decls = _anchorAuthorDeclarations(parent);
    final colorValue = decls['color'];
    final hasColor = colorValue != null;
    final authorColor =
        (hasColor && colorValue.trim().toLowerCase() != 'inherit')
        ? CssColor.tryParse(colorValue)
        : null;
    final authorDecoration = _authorDecoration(
      decls['text-decoration'] ?? decls['text-decoration-line'],
    );

    // Start from the Gmail default, then let the author's <a> CSS override it.
    Color? color = defaultBlue;
    var decoration = TextDecoration.underline;
    if (authorColor != null) {
      color = authorColor; // a {color:#…}
    } else if (hasColor) {
      color = null; // a {color:inherit} -> blend into the text
    }
    if (authorDecoration != null) {
      decoration = authorDecoration;
      // A reset (text-decoration:none) with no explicit colour also drops the
      // link colour, matching email "reset" stylesheets.
      if (authorDecoration == TextDecoration.none && !hasColor) color = null;
    }

    final resolved = color == null
        ? base.color
        : resolver.readableColor(color, parent);
    return _withLinkLine(base, resolved, decoration);
  }

  /// [base] in the link [color] with the link's own [decoration] added to
  /// the lines its ancestors propagate to it: a descendant never removes an
  /// ancestor's line (`<s>` around a URL keeps its line-through, and
  /// `a{text-decoration:none}` keeps a `<u>` around an address).
  static TextStyle _withLinkLine(
    TextStyle base,
    Color? color,
    TextDecoration decoration,
  ) {
    final inherited = base.decoration;
    final hasInherited = inherited != null && inherited != TextDecoration.none;
    final combined = !hasInherited
        ? decoration
        : decoration == TextDecoration.none
        ? inherited
        : TextDecoration.combine([inherited, decoration]);
    return base.copyWith(
      color: color,
      decoration: combined,
      // Flutter draws every line of a run in one colour: the link's when it
      // adds a line, else the ancestor's.
      decorationColor: decoration == TextDecoration.none && hasInherited
          ? base.decorationColor
          : color,
    );
  }

  /// Author-stylesheet declarations that apply to an `<a>` at [parent]'s
  /// position (UA/inline styling excluded). Resolved via a throwaway `<a>` so
  /// descendant selectors (`#wrap a`, `.body a`) still match the real ancestry.
  Map<String, String> _anchorAuthorDeclarations(dom.Element? parent) =>
      _anchorDeclarations.putIfAbsent(parent, () {
        final anchor = dom.Element.tag('a');
        if (parent != null) anchor.parentNode = parent;
        return session.resolver.resolvedSheetDeclarationsFor(anchor);
      });

  static TextDecoration? _authorDecoration(String? value) {
    if (value == null) return null;
    final v = value.toLowerCase();
    if (v.contains('underline')) return TextDecoration.underline;
    if (v.contains('line-through')) return TextDecoration.lineThrough;
    if (v.contains('none')) return TextDecoration.none;
    return null; // inherit/overline/etc. — leave the inherited decoration
  }
}

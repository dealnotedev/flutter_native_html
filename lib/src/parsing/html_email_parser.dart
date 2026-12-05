import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../config/html_render_config.dart';
import '../css/css_parser.dart';
import '../css/css_stylesheet.dart';
import 'html_content_limit.dart';
import 'html_document_facts.dart';
import 'html_nesting_limiter.dart';
import 'html_sanitizer.dart';
import 'utf16.dart';

export 'html_content_limit.dart';
export 'html_document_facts.dart'
    show HtmlDocumentFacts, HtmlUnsupportedFeature, HtmlUnsupportedFeatureKind;

/// The outcome of parsing an email body: the sanitized DOM root to render plus
/// the author stylesheet collected from all `<style>` blocks.
class ParsedEmail {
  ParsedEmail({
    required this.root,
    required this.stylesheet,
    this.colorScheme,
    this.lineHeightQuirk = false,
    this.allowDataUriImages = true,
    this.limits = ParsedEmailLimits.none,
    this.facts = HtmlDocumentFacts.none,
  });

  /// Facts [HtmlEmailParser] collected before sanitization: title, base
  /// URL, language, Outlook and Word markers, what the sanitizer removed and
  /// the CSS features the renderer ignores. [HtmlDocumentFacts.none] for a
  /// document built without them.
  final HtmlDocumentFacts facts;

  /// The author's doctype puts the document in quirks or limited-quirks mode
  /// (e.g. XHTML 1.0 Transitional, the classic email doctype), as a browser
  /// or Apple Mail renders it. Then a block's own font (its "strut") only
  /// sizes lines that hold the block's direct text: a line made only of
  /// `<span>`s or images takes their height alone. A document without a
  /// doctype stays in standards mode, as webmail shows it.
  final bool lineHeightQuirk;

  /// The element whose children should be rendered (usually `<body>`).
  /// Treat this DOM as immutable while sharing or displaying the document.
  /// The view caches preparation; mutations require a new ParsedEmail instance.
  final dom.Element root;
  final CssStylesheet stylesheet;
  final bool allowDataUriImages;

  /// The head's color-scheme hint, including the legacy supported-color-schemes
  /// spelling. It is data for rendering policy, never active HTML.
  final String? colorScheme;

  /// Content limits the parser enforced by simplifying this message rather
  /// than rejecting it (for example nesting flattened at
  /// [HtmlEmailParser.maxDomDepth]).
  final ParsedEmailLimits limits;

  /// Whether the message's CSS (a stylesheet rule or a `style` attribute)
  /// may use a unit relative to the viewport height (`vh`, `vmin`, `vmax`,
  /// `vb` and their `s`/`l`/`d` variants). The view then lays the message
  /// out against the height it is shown in and again when that changes. A
  /// cheap superset: any value containing such a unit name counts.
  late final bool usesViewportHeightUnits = () {
    for (final rule in stylesheet.rules) {
      for (final value in rule.declarations.values.values) {
        if (_viewportHeightUnit.hasMatch(value)) return true;
      }
    }
    final pending = <dom.Element>[root];
    while (pending.isNotEmpty) {
      final element = pending.removeLast();
      final style = element.attributes['style'];
      if (style != null && _viewportHeightUnit.hasMatch(style)) return true;
      pending.addAll(element.children);
    }
    return false;
  }();

  static final RegExp _viewportHeightUnit = RegExp(
    r'v(?:h|min|max|b)',
    caseSensitive: false,
  );
}

/// Turns a raw HTML email string into a [ParsedEmail].
///
/// Pipeline: bound nesting in a linear pre-scan → lenient HTML5 parse →
/// expand `<noscript>` fallback content → enforce node and depth limits →
/// collect `<style>` CSS → sanitize the DOM → hand back the body for the tree
/// builder. `<style>` text is gathered *before* sanitization (which strips the
/// elements) so author CSS survives.
///
/// Every rejected limit throws a [HtmlContentLimitException] naming the
/// [HtmlContentLimit], the observed amount and the allowed maximum.
class HtmlEmailParser {
  HtmlEmailParser({
    HtmlSanitizer? sanitizer,
    this.maxHtmlCharacters = 2 * 1024 * 1024,
    this.maxDomNodes = 50000,
    this.maxDomDepth = 512,
    this.maxCssCharacters = 512 * 1024,
    this.maxCssRules = 10000,
    this.maxDataUriCharacters = defaultMaxDataUriCharacters,
  }) : assert(maxHtmlCharacters > 0),
       assert(maxDomNodes > 0),
       assert(maxDomDepth > 0),
       assert(maxCssCharacters > 0),
       assert(maxCssRules > 0),
       assert(maxDataUriCharacters >= 0),
       sanitizer = sanitizer ?? const HtmlSanitizer();

  /// A parser with the sanitizer and the parse limits of [config], exactly
  /// as `HtmlEmailView` parses a message: [HtmlRenderConfig.sanitizer],
  /// [HtmlRenderConfig.maxHtmlCharacters],
  /// [HtmlRenderConfig.maxDataUriCharacters], [HtmlRenderConfig.maxDomNodes],
  /// [HtmlRenderConfig.maxDomDepth], [HtmlRenderConfig.maxCssCharacters] and
  /// [HtmlRenderConfig.maxCssRules].
  ///
  /// Parse once and share the result between the analysis and the view:
  ///
  /// ```dart
  /// final doc = HtmlEmailParser.fromConfig(config).parse(html);
  /// final analysis = analyzeParsedEmail(doc, config: config);
  /// HtmlEmailView.document(document: doc, config: config);
  /// ```
  factory HtmlEmailParser.fromConfig(HtmlRenderConfig config) =>
      HtmlEmailParser(
        sanitizer: config.sanitizer,
        maxHtmlCharacters: config.maxHtmlCharacters,
        maxDomNodes: config.maxDomNodes,
        maxDomDepth: config.maxDomDepth,
        maxCssCharacters: config.maxCssCharacters,
        maxCssRules: config.maxCssRules,
        maxDataUriCharacters: config.maxDataUriCharacters,
      );

  /// The default for [maxDataUriCharacters]: 8 MiB of inline image data.
  static const int defaultMaxDataUriCharacters = 8 * 1024 * 1024;

  final HtmlSanitizer sanitizer;

  /// Maximum characters of HTML source, not counting the `data:` URL
  /// payloads that fit in [maxDataUriCharacters].
  final int maxHtmlCharacters;

  /// Maximum nodes in the parsed document, counting elements whose nesting
  /// was flattened at [maxDomDepth].
  final int maxDomNodes;

  /// Maximum element nesting depth, counted from the document (`<html>` is
  /// 1, `<body>` 2). The sanitizer and tree builder both recurse one stack
  /// frame per level, and the HTML5 parser slows down quadratically with
  /// depth, so an attacker could otherwise keep the node *count* under
  /// [maxDomNodes] while nesting thousands deep. Like Blink's parser (which
  /// stops nesting at 512 open elements), deeper elements are flattened
  /// rather than rejected: a linear pre-scan removes start tags that would
  /// open past this depth, keeping their text and images, and any nodes the
  /// HTML5 parser still places deeper are inserted as siblings at the limit.
  /// So a legacy email with hundreds of unclosed `<font>` tags still renders.
  /// See [ParsedEmail.limits].
  final int maxDomDepth;
  final int maxCssCharacters;
  final int maxCssRules;

  /// A separate allowance for `data:` URLs in `src`, `href`, `background`
  /// and `poster` attribute values (inline images), which would otherwise
  /// count against [maxHtmlCharacters]. Payload beyond this allowance counts
  /// as ordinary HTML characters.
  final int maxDataUriCharacters;

  /// How many nested `<noscript>` levels are parsed as fallback content.
  /// Deeper ones are dropped: each level would re-parse its content again.
  static const int _maxNoscriptLevels = 4;

  ParsedEmail parse(String htmlSource) {
    final length = htmlSource.length;
    if (length > maxHtmlCharacters + maxDataUriCharacters) {
      throw HtmlContentLimitException(
        HtmlContentLimit.htmlCharacters,
        observed: length - maxDataUriCharacters,
        allowed: maxHtmlCharacters,
      );
    }
    final scan = limitHtmlNesting(
      htmlWellFormed(htmlSource),
      maxDepth: maxDomDepth - 1,
    );
    if (length > maxHtmlCharacters) {
      final dataAllowance = scan.dataUriCharacters < maxDataUriCharacters
          ? scan.dataUriCharacters
          : maxDataUriCharacters;
      final counted = length - dataAllowance;
      if (counted > maxHtmlCharacters) {
        throw HtmlContentLimitException(
          HtmlContentLimit.htmlCharacters,
          observed: counted,
          allowed: maxHtmlCharacters,
        );
      }
    }
    var flattened = scan.flattenedTags;
    final parser = html_parser.HtmlParser(scan.html, generateSpans: false);
    final document = parser.parse();
    // The HTML parser applies the spec's doctype table; a missing doctype
    // also reads as quirks there, which webmail (and fragments) never get.
    final lineHeightQuirk =
        document.nodes.any((node) => node is dom.DocumentType) &&
        parser.compatMode != 'no quirks';
    if (!sanitizer.forbiddenTags.contains('noscript')) {
      flattened += _expandNoscript(document);
    }
    // Flattened elements still count: flattening must not make an oversized
    // document acceptable.
    var nodes = flattened;
    void checkNodes() {
      if (nodes > maxDomNodes) {
        throw HtmlContentLimitException(
          HtmlContentLimit.domNodes,
          observed: nodes,
          allowed: maxDomNodes,
        );
      }
    }

    checkNodes();
    // Facts the sanitizer would remove (title, base, meta, comments) are
    // collected in this walk, which visits nodes in document order.
    final facts = HtmlDocumentFactsCollector();
    final pending = <(dom.Node, int)>[(document, 0)];
    while (pending.isNotEmpty) {
      final (node, depth) = pending.removeLast();
      nodes++;
      checkNodes();
      facts.visit(node);
      if (depth >= maxDomDepth && node.nodes.isNotEmpty) {
        // The hoisted nodes become childless siblings already behind the
        // walk, so count them here.
        final hoisted = _hoistDescendants(node, facts.visit);
        nodes += hoisted.nodes;
        flattened += hoisted.elements;
        checkNodes();
      }
      for (var i = node.nodes.length - 1; i >= 0; i--) {
        pending.add((node.nodes[i], depth + 1));
      }
    }

    final diagnostics = CssParseDiagnostics();
    final stylesheet = _collectStylesheet(document, diagnostics);

    final body =
        document.body ??
        document.documentElement ??
        document.createElement('body');
    final html = body.parent;
    final log = sanitizer.sanitizeWithLog(body, html: html);

    String? colorScheme;
    for (final meta
        in document.head?.querySelectorAll('meta') ?? <dom.Element>[]) {
      final name = meta.attributes['name']?.toLowerCase();
      if (name == 'color-scheme' || name == 'supported-color-schemes') {
        colorScheme = meta.attributes['content'];
        if (name == 'color-scheme') break;
      }
    }
    return ParsedEmail(
      root: body,
      stylesheet: stylesheet,
      colorScheme: colorScheme,
      lineHeightQuirk: lineHeightQuirk,
      allowDataUriImages: sanitizer.allowDataUriImages,
      limits: flattened == 0
          ? ParsedEmailLimits.none
          : ParsedEmailLimits(flattenedTags: flattened),
      facts: facts.build(
        document,
        nodeCount: nodes,
        removedElements: log.elements,
        removedEventHandlers: log.eventHandlers,
        removedUrls: log.urls,
        features: {
          for (final MapEntry(:key, :value)
              in diagnostics.unknownProperties.entries)
            (HtmlUnsupportedFeatureKind.cssProperty, key): value,
          for (final MapEntry(:key, :value)
              in diagnostics.rejectedValues.entries)
            (HtmlUnsupportedFeatureKind.cssValue, key): value,
          for (final MapEntry(:key, :value) in diagnostics.atRules.entries)
            (HtmlUnsupportedFeatureKind.atRule, key): value,
        },
      ),
    );
  }

  /// Parses the content of each `<noscript>` as HTML, as a mail view with
  /// scripting disabled renders it. `package:html` tokenizes `<noscript>`
  /// like a scripting browser, so its content arrives as one raw text node.
  /// In the head, `<link>`, `<meta>` and `<style>` stay there and the rest
  /// starts the body, as the scripting-disabled head parser breaks out.
  /// Returns the number of flattened start tags.
  int _expandNoscript(dom.Document document) {
    var flattened = 0;
    List<dom.Node> parse(dom.Element noscript) {
      final source = noscript.nodes.whereType<dom.Text>().map((t) => t.text);
      final scan = limitHtmlNesting(source.join(), maxDepth: maxDomDepth - 1);
      flattened += scan.flattenedTags;
      noscript.nodes.clear();
      return html_parser
          .parseFragment(scan.html, container: 'div')
          .nodes
          .toList();
    }

    final body = document.body;
    if (body == null) return 0;
    final head = document.head;
    if (head != null) {
      final breakout = <dom.Node>[];
      for (final noscript
          in head.children
              .where((child) => child.localName == 'noscript')
              .toList()) {
        final nodes = parse(noscript);
        var keep = 0;
        while (keep < nodes.length && _staysInHead(nodes[keep])) {
          keep++;
        }
        noscript.nodes.addAll(nodes.take(keep));
        breakout.addAll(nodes.skip(keep));
      }
      for (final node in breakout.reversed) {
        body.nodes.insert(0, node);
      }
    }
    final pending = <(dom.Node, int)>[(body, 0)];
    while (pending.isNotEmpty) {
      final (node, level) = pending.removeLast();
      if (node is dom.Element && node.localName == 'noscript') {
        if (level >= _maxNoscriptLevels) {
          node.remove();
          continue;
        }
        node.nodes.addAll(parse(node));
        for (final child in node.nodes) {
          pending.add((child, level + 1));
        }
        continue;
      }
      for (final child in node.nodes) {
        pending.add((child, level));
      }
    }
    return flattened;
  }

  static bool _staysInHead(dom.Node node) => switch (node) {
    dom.Comment() => true,
    dom.Text(:final text) => text.trim().isEmpty,
    dom.Element(:final localName) =>
      localName == 'link' || localName == 'meta' || localName == 'style',
    _ => false,
  };

  /// Moves every descendant of [node] (in document order, each emptied of its
  /// own children) to follow [node] as siblings, as Blink inserts elements
  /// opened past its depth limit. Iterative, so depth costs no stack.
  static ({int nodes, int elements}) _hoistDescendants(
    dom.Node node, [
    void Function(dom.Node node)? visit,
  ]) {
    final parent = node.parent;
    if (parent == null) return (nodes: 0, elements: 0);
    final flat = <dom.Node>[];
    final stack = <dom.Node>[...node.nodes.reversed];
    for (final child in node.nodes.toList()) {
      child.remove();
    }
    var elements = 0;
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      final children = current.nodes.toList();
      for (final child in children) {
        child.remove();
      }
      if (current is dom.Element) elements++;
      visit?.call(current);
      flat.add(current);
      stack.addAll(children.reversed);
    }
    var index = parent.nodes.indexOf(node);
    for (final moved in flat) {
      parent.nodes.insert(++index, moved);
    }
    return (nodes: flat.length, elements: elements);
  }

  CssStylesheet _collectStylesheet(
    dom.Document document, [
    CssParseDiagnostics? diagnostics,
  ]) {
    final styleNodes = document.querySelectorAll('style');
    if (styleNodes.isEmpty) return CssStylesheet.empty;
    final blocks = <(String, String?)>[];
    var characters = 0;
    for (final node in styleNodes) {
      final text = node.text;
      final media = node.attributes['media'];
      characters += text.length + (media?.length ?? 0) + 1;
      if (characters > maxCssCharacters) {
        throw HtmlContentLimitException(
          HtmlContentLimit.cssCharacters,
          observed: characters,
          allowed: maxCssCharacters,
        );
      }
      blocks.add((text, media));
    }
    final stylesheet = CssParser.parseStyleBlocks(
      blocks,
      maxRules: maxCssRules,
      diagnostics: diagnostics,
    );
    if (stylesheet.rules.length > maxCssRules) {
      throw HtmlContentLimitException(
        HtmlContentLimit.cssRules,
        observed: stylesheet.rules.length,
        allowed: maxCssRules,
      );
    }
    return stylesheet;
  }
}

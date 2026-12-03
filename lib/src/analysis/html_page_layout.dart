import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_render_config.dart';
import '../css/css_selector.dart';
import '../css/css_stylesheet.dart';
import '../css/css_length.dart';
import '../css/html_style.dart';
import '../css/css_user_styles.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';
import '../rendering/element_registry.dart';
import '../parsing/html_table_attributes.dart';
import '../rendering/layout/css_table/table_kind.dart';
import 'email_color_policy.dart';

/// Whether an email appears to have content formatting but no page layout.
///
/// A conservative heuristic for hosts deciding whether to add their own outer
/// padding. `true` means nonempty content with no detected page-level spacing,
/// decoration, sizing or layout. `false` also includes empty documents and
/// custom handlers, whose layout cannot be inferred. It does not measure gutters
/// or guarantee that adding padding is appropriate for every possible email.
///
/// Uses the renderer's CSS cascade, HTML presentation attributes, `!important`
/// and media queries at [availableWidth]. Layout signals on the root and block
/// containers must cover at least half of the visible content (by non-whitespace
/// text length; non-tracking images count as 64 characters). Nested containers
/// are not double-counted. This keeps a local avatar row, button, signature or
/// footer from defining the whole page.
/// Headings, lists, quotations and semantic data tables are content formatting,
/// not page containers. A table alone is not evidence of a page layout.
///
/// This analyzes the sanitized document without mutation, widget construction
/// or resource loading. Only the renderer's supported CSS is considered. Use
/// [HtmlEmailParser.parse] for bounded parsing; reuse the same [ParsedEmail]
/// for rendering, and recompute when the document, width or config changes.
/// The host owns padding policy; this function does not change rendering.
/// Pass the host's brightness for auto mode; config overrides take precedence.
/// [textDirection] defaults to [HtmlRenderConfig.documentDirection] (LTR when
/// unset), the same base direction [HtmlEmailView] renders with.
bool hasNoHtmlPageLayout(
  ParsedEmail document, {
  required double availableWidth,
  HtmlRenderConfig config = const HtmlRenderConfig(),
  TextDirection? textDirection,
  Brightness brightness = Brightness.light,
}) {
  if (!availableWidth.isFinite || availableWidth <= 0) {
    throw ArgumentError.value(
      availableWidth,
      'availableWidth',
      'Must be finite and positive',
    );
  }
  final rootStyle = HtmlStyle(
    fontSize: config.baseFontSize,
    textDirection: textDirection ?? config.effectiveDocumentDirection,
    color: config.defaultColor,
  );
  final media = CssMediaEnvironment.resolve(
    width: availableWidth,
    overrides: config.mediaFeatures,
  );
  try {
    final resolver = StyleResolver(
      stylesheet: document.stylesheet,
      rootStyle: rootStyle,
      availableWidth: availableWidth,
      // The colour policy has a selector budget of its own, so a dark host
      // never exhausts the budget this analysis needs.
      brightness: resolveEmailColorPolicy(
        document,
        width: availableWidth,
        config: config,
        brightness: brightness,
        media: media,
      ).brightness,
      matchContext: CssMatchContext(maxVisits: config.maxCssMatchVisits),
      media: media,
      userStyles: CssUserStyles.of(config),
    );
    final parent = resolver.documentParentStyle(document.root);
    if (parent.display == CssDisplay.none) return false;
    final analyzer = _PageLayoutAnalyzer(config, resolver);
    final content = analyzer.visit(document.root, parent, isRoot: true);
    return content.weight > 0 &&
        !analyzer.hasCustomContent &&
        content.layoutWeight * 2 < content.weight;
  } on CssMatchLimitException {
    return false;
  }
}

class _PageLayoutAnalyzer {
  _PageLayoutAnalyzer(this.config, this.resolver);

  final HtmlRenderConfig config;
  final StyleResolver resolver;
  late final ElementRegistry _registry = ElementRegistry.forHandlers(
    config.handlers,
  );
  bool hasCustomContent = false;

  static final _whitespace = RegExp(r'\s+');
  static const _localTags = {
    'a',
    'button',
    'blockquote',
    'pre',
    'code',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'ul',
    'ol',
    'li',
    'dl',
    'dt',
    'dd',
  };

  ({int weight, int layoutWeight}) visit(
    dom.Element element,
    HtmlStyle inherited, {
    bool isRoot = false,
    bool local = false,
  }) {
    final style = resolver.resolve(element, inherited.inheritedOnly());
    if (style.display == CssDisplay.none ||
        style.visibilityHidden == true ||
        style.opacity == 0 ||
        (style.overflowHidden == true && style.maxHeight?.value == 0)) {
      return (weight: 0, layoutWeight: 0);
    }
    if (_registry.handlesForAnalysis(element)) hasCustomContent = true;
    final tag = element.localName;
    if (tag == 'img') {
      final width = style.width;
      final height = style.height;
      if (_tiny(width, style) && _tiny(height, style)) {
        return (weight: 0, layoutWeight: 0);
      }
      // Small, explicitly sized inline icons and avatars are not page layout.
      // An unknown or large image might be a banner; be conservative when it
      // forms the main content, without fetching its intrinsic dimensions.
      return (
        weight: 64,
        layoutWeight: _small(width, style) && _small(height, style) ? 0 : 64,
      );
    }

    // A data table's rows and cells are content; its own box (a width, a
    // background, cellpadding) can still be page design.
    final dataTable =
        tag == 'table' &&
        isHtmlDataTable(element, containsTable: _containsTable);
    final localBox = local || _localTags.contains(tag);
    final contentOnly = localBox || dataTable;
    var weight = 0;
    var layoutWeight = 0;
    for (final child in element.nodes) {
      if (child is dom.Text) {
        weight += child.data.replaceAll(_whitespace, '').length;
      } else if (child is dom.Element) {
        final content = visit(child, style, local: contentOnly);
        weight += content.weight;
        layoutWeight += content.layoutWeight;
      }
    }

    final block = switch (style.display) {
      CssDisplay.block ||
      CssDisplay.inlineBlock ||
      CssDisplay.flex ||
      CssDisplay.table ||
      CssDisplay.tableCell => true,
      _ => false,
    };
    if (weight > 0 &&
        !localBox &&
        (isRoot || block) &&
        _hasPageStyle(element, style, dataTable: dataTable)) {
      layoutWeight = weight;
    }
    return (weight: weight, layoutWeight: layoutWeight);
  }

  bool _hasPageStyle(
    dom.Element element,
    HtmlStyle style, {
    bool dataTable = false,
  }) {
    final margin = style.margin;
    final padding = style.padding;
    if (_nonzero(margin?.left) ||
        _nonzero(margin?.right) ||
        (element.localName != 'p' &&
            (_nonzero(margin?.top) || _nonzero(margin?.bottom))) ||
        _nonzero(padding?.left) ||
        _nonzero(padding?.right) ||
        _nonzero(padding?.top) ||
        _nonzero(padding?.bottom)) {
      return true;
    }
    // Default paragraph/heading vertical margins are not page design.
    if ((style.backgroundColor?.a ?? 0) > 0 ||
        style.backgroundImage != null ||
        _hasBorder(style.borders) ||
        _sized(style.width) ||
        _sized(style.minWidth) ||
        _sized(style.maxWidth) ||
        _sized(style.height) ||
        _sized(style.minHeight) ||
        _sized(style.maxHeight) ||
        style.float != null ||
        style.display == CssDisplay.flex) {
      return true;
    }
    if (element.localName == 'table') {
      // Presentation tables and nested non-data tables are email scaffolding.
      // Unstyled data tables (even multi-column ones) remain ordinary content.
      if (dataTable) {
        return (element.attributes.containsKey('cellpadding') &&
                parseHtmlCellPadding(element.attributes['cellpadding']) > 0) ||
            element.attributes['align']?.toLowerCase() == 'center';
      }
      return element.attributes['role']?.toLowerCase() == 'presentation' ||
          element.attributes['role']?.toLowerCase() == 'none' ||
          element.querySelector('table') != null ||
          (element.attributes.containsKey('cellpadding') &&
              parseHtmlCellPadding(element.attributes['cellpadding']) > 0) ||
          _positiveAttribute(element, 'cellspacing') ||
          element.attributes['align']?.toLowerCase() == 'center';
    }
    return false;
  }

  bool _tiny(CssLength? length, HtmlStyle style) {
    final value = _pixels(length, style);
    return value != null && value <= 1;
  }

  bool _small(CssLength? length, HtmlStyle style) {
    final value = _pixels(length, style);
    return value != null && value <= 64;
  }

  double? _pixels(CssLength? length, HtmlStyle style) =>
      length?.unit == CssLengthUnit.percent
      ? null
      : length?.resolve(
          fontSize: style.resolvedFontSize,
          rootFontSize: config.baseFontSize,
        );

  static bool _nonzero(CssLength? length) =>
      length != null && (length.isAuto || length.value != 0);

  static bool _sized(CssLength? length) => length != null && !length.isAuto;

  static bool _hasBorder(CssBorders? borders) => [
    borders?.left,
    borders?.top,
    borders?.right,
    borders?.bottom,
  ].any((border) => border != null && border.width > 0);

  static bool _positiveAttribute(dom.Element element, String name) =>
      (double.tryParse(element.attributes[name] ?? '') ?? 0) > 0;

  final _hasTable = <dom.Element, bool>{};

  /// Whether [element]'s subtree holds a table, memoized bottom-up so every
  /// element is inspected once however deeply tables nest.
  bool _containsTable(dom.Element element) {
    final known = _hasTable[element];
    if (known != null) return known;
    final stack = <(dom.Element, bool)>[(element, false)];
    while (stack.isNotEmpty) {
      final (node, expanded) = stack.removeLast();
      if (_hasTable.containsKey(node)) continue;
      if (!expanded) {
        stack.add((node, true));
        for (final child in node.children) {
          if (!_hasTable.containsKey(child)) stack.add((child, false));
        }
        continue;
      }
      _hasTable[node] = node.children.any(
        (child) => child.localName == 'table' || _hasTable[child]!,
      );
    }
    return _hasTable[element]!;
  }
}

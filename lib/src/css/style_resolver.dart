import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import 'css_declaration_mapper.dart';
import 'css_length.dart';
import 'css_parser.dart';
import 'css_selector.dart';
import 'css_stylesheet.dart';
import 'css_variables.dart';
import 'bidi_direction.dart';
import 'email_color_transform.dart';
import 'html_style.dart';
import 'legacy_html_values.dart';
import 'text_decoration_values.dart';
import 'user_agent_styles.dart';

enum _BitmapBackdrop { visible, behindOpacityGroup }

/// Runs the CSS cascade for a single element.
///
/// Order (lowest priority first): inherited parent text properties → user-agent
/// defaults for the tag (`user_agent_styles.dart`) → presentational HTML
/// attributes (`align`, `bgcolor`, `<font>` …, each only on the elements the
/// HTML Rendering section maps it for) → author stylesheet rules (by
/// specificity) → inline `style=""`.
class StyleResolver {
  StyleResolver({
    required this.stylesheet,
    required this.rootStyle,
    this.availableWidth = double.infinity,
    this.brightness = Brightness.light,
    this.canvasColor = const Color(0xffffffff),
    this.colorTransform,
    this.linkColor,
    CssMatchContext? matchContext,
    CssMediaEnvironment? media,
  }) : rootFontSize = rootStyle.resolvedFontSize,
       _matches = matchContext ?? CssMatchContext(),
       mediaEnvironment =
           (media ?? CssMediaEnvironment.fallback(availableWidth)).copyWith(
             width: availableWidth,
             colorScheme: brightness,
           );

  /// The smallest positive computed font size, in logical px.
  static const double minFontSize = 1;

  /// The largest computed font size, in logical px.
  static const double maxFontSize = 2000;

  final CssStylesheet stylesheet;
  final HtmlStyle rootStyle;
  final double rootFontSize;
  final Brightness brightness;
  final Color canvasColor;
  final EmailColorTransform? colorTransform;
  final CssMatchContext _matches;

  /// The user-agent colour of links (`a[href]`, `area[href]`), the host's
  /// `HtmlRenderConfig.linkColor`. Null selects a blue that stays readable
  /// on the link's background ([defaultLinkColorFor]). A `<body link>`
  /// colour and any author `color` win over it, as in a browser.
  final Color? linkColor;

  /// The environment `@media` rules are evaluated in: [availableWidth],
  /// [brightness] and the host's other media features.
  final CssMediaEnvironment mediaEnvironment;

  bool hasDarkStylesFor(dom.Element element) => stylesheet.hasDarkStylesFor(
    element,
    availableWidth,
    matchContext: _matches,
    environment: mediaEnvironment,
  );

  HtmlStyle documentParentStyle(dom.Element body) {
    final inherited = rootStyle.inheritedOnly();
    final html = body.parent;
    return html == null ? inherited : resolve(html, inherited);
  }

  /// The width (logical px) the email is being laid out at. Used to evaluate
  /// width media queries so responsive emails adapt. Appearance is evaluated
  /// independently using [brightness].
  final double availableWidth;

  /// Author-stylesheet declarations for [element] at the current
  /// [availableWidth] (media queries resolved). Exposed for the auto-link
  /// styling, which treats a detected URL as a synthetic `<a>`.
  CssDecls sheetDeclarationsFor(dom.Element element) => _sheetCache.putIfAbsent(
    element,
    () => stylesheet.isEmpty
        ? CssDecls.empty
        : stylesheet.declarationsIn(
            element,
            mediaEnvironment,
            matchContext: _matches,
          ),
  );

  final _sheetCache = <dom.Element, CssDecls>{};
  final _inlineCache = <dom.Element, CssDecls>{};
  final _declarationCache = <dom.Element, CssDecls>{};
  final _variables = <dom.Element, CssVariables>{};
  final _backgrounds = <dom.Element, Color>{};
  final _imageBackgrounds = <dom.Element, _BitmapBackdrop>{};
  final _sourceStyles = <dom.Element, HtmlStyle>{};
  late final _sourceResolver = StyleResolver(
    stylesheet: stylesheet,
    rootStyle: rootStyle.merge(const HtmlStyle(color: Color(0xff000000))),
    availableWidth: availableWidth,
    brightness: brightness,
    linkColor: linkColor,
    matchContext: _matches,
    media: mediaEnvironment,
  );

  HtmlStyle _sourceStyleFor(dom.Element element) =>
      _sourceStyles.putIfAbsent(element, () {
        final inherited = element.parent == null
            ? _sourceResolver.rootStyle
            : _sourceStyleFor(element.parent!);
        return _sourceResolver.resolve(element, inherited.inheritedOnly());
      });

  CssDecls _inlineFor(dom.Element element) => _inlineCache.putIfAbsent(
    element,
    () => CssParser.parseInlineDeclarations(element.attributes['style'] ?? ''),
  );

  CssDecls _cascade(dom.Element element) =>
      _declarationCache.putIfAbsent(element, () {
        final sheet = sheetDeclarationsFor(element);
        final inline = _inlineFor(element);
        final values = <String, String>{};
        final pending = <String, String>{};
        for (final important in [false, true]) {
          for (final source in [sheet, inline]) {
            for (final entry in source.values.entries) {
              if (source.important.contains(entry.key) != important) continue;
              values.remove(entry.key);
              values[entry.key] = entry.value;
              if (source.pendingShorthands[entry.key] case final shorthand?) {
                pending[entry.key] = shorthand;
              } else {
                pending.remove(entry.key);
              }
            }
          }
        }
        return CssDecls(values, const {}, pending);
      });

  CssVariables _variablesFor(dom.Element element) => _variables.putIfAbsent(
    element,
    () => CssVariables(
      Map.fromEntries(
        _cascade(element).values.entries.where((e) => e.key.startsWith('--')),
      ),
      element.parent == null ? null : _variablesFor(element.parent!),
      _matches.substitutionBudget,
    ),
  );

  /// Substitution is done after the cascade, against computed inherited tokens.
  Map<String, String> computedDeclarationsFor(dom.Element element) =>
      _substitute(_cascade(element), _variablesFor(element));

  Map<String, String> resolvedSheetDeclarationsFor(dom.Element element) =>
      _substitute(sheetDeclarationsFor(element), _variablesFor(element));

  Map<String, String> _substitute(
    CssDecls declarations,
    CssVariables variables,
  ) {
    final values = <String, String>{};
    for (final MapEntry(key: property, value: raw)
        in declarations.values.entries) {
      if (property.startsWith('--')) continue;
      final value = variables.resolve(raw);
      if (value == null) continue;
      final shorthand = declarations.pendingShorthands[property];
      if (shorthand == null && identical(value, raw)) {
        // Nothing was substituted (resolve returns a value without `var(`
        // itself), and the parser accepted the declaration already.
        values[property] = value;
        continue;
      }
      // Elements sharing a custom-property scope receive the same substituted
      // value, so a universal `var()` rule is expanded and validated once per
      // document instead of once per element.
      final computed = _substitutedValues.putIfAbsent(
        (property, shorthand, value),
        () {
          final longhand = shorthand == null
              ? value
              : _expandedShorthands.putIfAbsent(
                  (shorthand, value),
                  () => CssDeclarationMapper.expandShorthand(shorthand, value),
                )?[property];
          return longhand != null &&
                  CssDeclarationMapper.accepts(property, longhand)
              ? longhand
              : null;
        },
      );
      if (computed != null) values[property] = computed;
    }
    return values;
  }

  final _substitutedValues = <(String, String?, String), String?>{};
  final _expandedShorthands = <(String, String), Map<String, String>?>{};

  String? colorSchemeFor(dom.Element element) {
    final own = computedDeclarationsFor(element)['color-scheme'];
    if (own != null && own != 'inherit' && own != 'unset') return own;
    return element.parent == null ? null : colorSchemeFor(element.parent!);
  }

  Color readableColor(Color color, dom.Element? element) =>
      _imageBackgrounds.containsKey(element)
      ? color
      : colorTransform?.foreground(
              color,
              _backgrounds[element] ?? canvasColor,
            ) ??
            color;

  Color defaultLinkColorFor(
    dom.Element? element, {
    bool autoDetected = false,
  }) => (_backgrounds[element] ?? canvasColor).computeLuminance() < 0.18
      ? const Color(0xff8ab4f8)
      : autoDetected
      ? const Color(0xff1155cc)
      : const Color(0xff1a0dab);

  /// The quotation marks the user agent generates around [element]'s
  /// content (`q::before` / `q::after`), or null for elements without
  /// generated content and for a `<q>` whose author `quotes` is `none`.
  /// [childInherited] is the style the element's children inherit.
  (String, String)? quotesFor(dom.Element element, HtmlStyle childInherited) {
    final tag = (element.localName ?? '').toLowerCase();
    if (tag != 'q') return null;
    if (computedDeclarationsFor(element)['quotes']?.trim().toLowerCase() ==
        'none') {
      return null;
    }
    return UserAgentStyles.quotesFor(element, tag, childInherited.locale);
  }

  /// Per-instance memo of resolved styles. A [StyleResolver] is created fresh
  /// per build at a fixed [availableWidth], so an element always resolves to the
  /// same style given the same [inherited]. The table handler resolves the same
  /// cells repeatedly (column-width detectors re-walk each cell's subtree), so
  /// caching removes a large amount of redundant cascade work. Guarded by
  /// identity of [inherited] so a different inherited context never hits.
  final Map<dom.Element, ({HtmlStyle inherited, HtmlStyle result})> _cache = {};

  /// The computed font size of [element]'s parent (the root font size for
  /// the root).
  double parentFontSizeOf(dom.Element element) =>
      (_resolveParentStyle(element) ?? rootStyle).resolvedFontSize;

  HtmlStyle? _resolveParentStyle(dom.Element element) {
    final parent = element.parent;
    if (parent == null) return null;
    return _cache[parent]?.result ??
        resolve(
          parent,
          (_resolveParentStyle(parent) ?? rootStyle).inheritedOnly(),
        );
  }

  /// Computes the full style for [element] given its parent's [inherited]
  /// (inherited-only) style.
  HtmlStyle resolve(dom.Element element, HtmlStyle inherited) {
    // The public rendering root is body, but :root/html still supplies inherited
    // typography and tokens. Never mutate or reparent the prepared document.
    if (element.localName == 'body' && element.parent?.localName == 'html') {
      inherited = documentParentStyle(element).inheritedOnly();
    }
    final cached = _cache[element];
    if (cached != null && identical(cached.inherited, inherited)) {
      return cached.result;
    }
    final tag = (element.localName ?? '').toLowerCase();
    final parentFontSize = inherited.fontSize ?? rootFontSize;

    final sheet = sheetDeclarationsFor(element);
    final inline = _inlineFor(element);
    final ua = UserAgentStyles.of(
      element,
      tag,
      parentFontSize: parentFontSize,
      inherited: inherited,
    );
    final parentCellAlignment = _parentCellAlignment(element, tag);
    final presentational = _presentationalStyle(
      element,
      tag,
      parentFontSize,
      useCellAlign:
          !sheet.values.containsKey('text-align') &&
          !inline.values.containsKey('text-align'),
    );

    // Cascade: normal layers in source priority, then `!important` layers on top
    // (author-important then inline-important) so a responsive `!important`
    // override beats an inline desktop value.
    //
    // A parent cell's `align` acts like an inherited text-align — below the
    // element's own UA default — so an element that sets its own alignment
    // (e.g. `<center>`, whose UA is text-align:center) keeps it inside a
    // `<td align="left">` instead of being overridden by the cell.
    //
    // The `dir` and `lang` attributes act at the user-agent level
    // (`[dir=rtl] { direction: rtl }`), so author CSS overrides them.
    final base = inherited
        .merge(parentCellAlignment)
        .merge(_languageAndDirection(element, tag))
        .merge(ua)
        .merge(presentational);
    final declarations = computedDeclarationsFor(element);
    // Compute related values together: line-height and letter-spacing depend
    // on the final font-size even when they originate in different layers.
    var result = base.merge(
      CssDeclarationMapper.map(
        declarations,
        parentFontSize: parentFontSize,
        rootFontSize: rootFontSize,
        resolveParentStyle: () => _resolveParentStyle(element),
        elementFontSize: base.resolvedFontSize,
        inheritedFontFamilies: inherited.fontFamilies,
        inheritedColor: inherited.color,
        inheritedFontWeight: inherited.fontWeight,
        elementColor: base.color,
        baseBorders: base.borders,
      ),
    );
    // Keep font sizes where text layout works: Flutter cannot lay out a
    // paragraph with a placeholder below ~0.4px (nested <sup>, compounding
    // percentages) and huge sizes only waste layout. Zero stays zero: it
    // collapses lines on purpose.
    final fontSize = result.fontSize;
    if (fontSize != null &&
        fontSize > 0 &&
        (fontSize < minFontSize || fontSize > maxFontSize)) {
      result = result.merge(
        HtmlStyle(fontSize: fontSize.clamp(minFontSize, maxFontSize)),
      );
    }
    result = _textAfterCascade(element, result, inherited, declarations);
    // Table padding has no used value in the collapsing border model. A
    // table element styled as a block still has ordinary box padding.
    if (result.borderCollapse == true &&
        result.padding != null &&
        (result.display == CssDisplay.table ||
            declarations['display']?.toLowerCase() == 'inline-table')) {
      result = result.merge(const HtmlStyle(resets: {'padding'}));
    }
    // An opaque background of its own covers the bitmap behind it: a white
    // content panel inside a patterned `<td background>` (Constant Contact)
    // adapts like any other surface instead of staying light in dark mode.
    final inheritedBitmap = _imageBackgrounds[element.parent];
    final translucent = (result.opacity ?? 1) < 1;
    final bitmap = switch ((inheritedBitmap, translucent)) {
      (_BitmapBackdrop.behindOpacityGroup, _) ||
      (_BitmapBackdrop.visible, true) => _BitmapBackdrop.behindOpacityGroup,
      _ when result.backgroundImage != null => _BitmapBackdrop.visible,
      (_BitmapBackdrop.visible, false) when result.backgroundColor?.a != 1 =>
        _BitmapBackdrop.visible,
      _ => null,
    };
    if (bitmap == null) {
      _imageBackgrounds.remove(element);
    } else {
      _imageBackgrounds[element] = bitmap;
    }
    final hasImage = bitmap != null;
    if (colorTransform != null && hasImage) {
      // Bitmap contrast is unknown. Preserve source colors across its backdrop.
      final source = _sourceStyleFor(element);
      result = result.merge(
        HtmlStyle(
          color: source.color,
          backgroundColor:
              source.backgroundColor ??
              (result.backgroundImage == null
                  ? null
                  : _sourceResolver._backgrounds[element]),
          textDecorationColor: source.textDecorationColor,
          borders: source.borders,
        ),
      );
    }
    if (colorTransform != null && !hasImage) {
      final surface = result.backgroundColor;
      if (surface != null) {
        result = result.merge(
          HtmlStyle(backgroundColor: colorTransform!.surface(surface)),
        );
      }
    }
    final background = Color.alphaBlend(
      result.backgroundColor ?? const Color(0x00000000),
      _backgrounds[element.parent] ?? canvasColor,
    );
    _backgrounds[element] = background;
    // The user-agent `:link` colour: below every author colour (a
    // `color:inherit` included) and the `<body link>` hint, above the
    // inherited colour. Text inside the link inherits it like any colour,
    // so a `<font color>` or an author colour inside the link wins.
    if (UserAgentStyles.isLink(element, tag) &&
        !declarations.containsKey('color')) {
      result = result.merge(
        HtmlStyle(
          color:
              _bodyLinkColor(element) ??
              linkColor ??
              defaultLinkColorFor(element),
        ),
      );
    }
    if (colorTransform != null && !hasImage) {
      result = colorTransform!.apply(result, background);
    }
    _cache[element] = (inherited: inherited, result: result);
    return result;
  }

  /// The `dir` and `lang` attributes of [element]: its direction (`dir=auto`
  /// and `<bdi>` resolved from the first strong character of the text) and
  /// its language (`lang=""` declares it unknown).
  HtmlStyle _languageAndDirection(dom.Element element, String tag) {
    final lang = BidiDirection.langAttribute(element);
    final direction = BidiDirection.of(element, tag);
    if (lang == null && direction == null) return HtmlStyle.empty;
    final locale = lang == null ? null : BidiDirection.localeOf(lang);
    return HtmlStyle(
      textDirection: direction,
      locale: locale,
      resets: lang != null && locale == null ? const {'lang'} : const {},
    );
  }

  /// Applies the computed values the declaration mapper leaves to the
  /// cascade: the element's own text decoration (the shorthand and its
  /// longhands, in cascade order), `unicode-bidi`, the logical `text-align`
  /// values (`start`, `end`, `match-parent`) resolved against the element's
  /// direction, the `-webkit-` alignments, and the end of decoration
  /// propagation at inline-blocks, floats and absolutely positioned boxes.
  HtmlStyle _textAfterCascade(
    dom.Element element,
    HtmlStyle style,
    HtmlStyle inherited,
    Map<String, String> declarations,
  ) {
    var result = style;
    final decoration = DeclaredTextDecoration.from(
      declarations,
      fontSize: result.resolvedFontSize,
      rootFontSize: rootFontSize,
    );
    if (decoration != null) {
      // A declared `currentcolor` or `auto` replaces a user-agent value
      // (`abbr[title]` is dotted until `text-decoration: underline`).
      result = result.merge(
        HtmlStyle(
          resets: {
            if (decoration.colorDeclared && decoration.color == null)
              'text-decoration-color',
            if (decoration.thicknessDeclared && decoration.thickness == null)
              'text-decoration-thickness',
            if (decoration.offsetDeclared && decoration.underlineOffset == null)
              'text-underline-offset',
            if (decoration.styleDeclared && decoration.style == null)
              'text-decoration-style',
          },
          textDecoration: decoration.line,
          textDecorationStyle: decoration.style,
          textDecorationColor: decoration.color,
          textDecorationThickness: decoration.thickness,
          textUnderlineOffset: decoration.underlineOffset,
        ),
      );
    }
    final bidi = _unicodeBidi(declarations['unicode-bidi']);
    if (bidi != null) result = result.merge(HtmlStyle(unicodeBidi: bidi));

    final direction = result.textDirection ?? TextDirection.ltr;
    TextAlign physical(TextAlign logical) =>
        (logical == TextAlign.start) == (direction == TextDirection.ltr)
        ? TextAlign.left
        : TextAlign.right;
    final declaredAlign = declarations['text-align']?.trim().toLowerCase();
    switch (declaredAlign) {
      case 'match-parent':
        // The parent's alignment, with start/end resolved in the parent.
        result = result.merge(
          HtmlStyle(
            textAlign: inherited.textAlign ?? _startOf(inherited),
            logicalTextAlign: null,
          ),
        );
      case '-webkit-left' || '-webkit-right' || '-webkit-center':
        // Also aligns block children, like the HTML `align` attribute.
        result = result.merge(
          HtmlStyle(
            textAlign: switch (declaredAlign) {
              '-webkit-left' => TextAlign.left,
              '-webkit-right' => TextAlign.right,
              _ => TextAlign.center,
            },
            legacyTextAlign: true,
          ),
        );
      default:
        final align = result.textAlign;
        final logical = align == TextAlign.start || align == TextAlign.end
            ? align!
            : result.logicalTextAlign;
        if (logical != null) {
          result = result.merge(
            HtmlStyle(textAlign: physical(logical), logicalTextAlign: logical),
          );
        }
    }

    // Decorations of ancestors do not reach the content of an atomic inline
    // or an out-of-flow box (CSS Text Decoration 3 §2.1).
    final position = declarations['position']?.trim().toLowerCase();
    if (result.propagatedDecorations != null &&
        (result.display == CssDisplay.inlineBlock ||
            result.float != null ||
            position == 'absolute' ||
            position == 'fixed')) {
      result = result.merge(const HtmlStyle(resets: {'text-decoration'}));
    }
    return result;
  }

  /// The physical side `start` means in a box with [style]'s direction.
  static TextAlign _startOf(HtmlStyle style) =>
      style.textDirection == TextDirection.rtl
      ? TextAlign.right
      : TextAlign.left;

  static CssUnicodeBidi? _unicodeBidi(String? value) =>
      switch (value?.trim().toLowerCase()) {
        'normal' => CssUnicodeBidi.normal,
        'embed' => CssUnicodeBidi.embed,
        'isolate' => CssUnicodeBidi.isolate,
        'bidi-override' => CssUnicodeBidi.bidiOverride,
        'isolate-override' => CssUnicodeBidi.isolateOverride,
        'plaintext' => CssUnicodeBidi.plaintext,
        _ => null,
      };

  /// The `<body link>` colour: a presentational hint for the colour of
  /// `:link` elements (the author origin, below every author rule). The
  /// `vlink` and `alink` colours apply to visited and active links, which a
  /// message never has.
  Color? _bodyLinkColor(dom.Element element) {
    if (_bodyLink case final known?) return known.$1;
    dom.Element? body;
    for (dom.Element? e = element; e != null; e = e.parent) {
      if ((e.localName ?? '').toLowerCase() == 'body') {
        body = e;
        break;
      }
    }
    final color = LegacyHtmlValues.color(body?.attributes['link']);
    _bodyLink = (color,);
    return color;
  }

  (Color?,)? _bodyLink;

  /// A td/th `align` presentation hint applies to an immediate block child's
  /// box placement and text (e.g. `<td align=center><h3>...</h3>`). Keep box
  /// placement separate so the child's CSS text-align can override its text
  /// without moving its box. Keep tables out: TableHandler places them, and
  /// inheriting this value would incorrectly center a nested data table's cells.
  HtmlStyle _parentCellAlignment(dom.Element element, String tag) {
    if (tag == 'table') return HtmlStyle.empty;
    final parent = element.parent;
    final parentTag = (parent?.localName ?? '').toLowerCase();
    if (parentTag != 'td' && parentTag != 'th') return HtmlStyle.empty;
    // Author CSS on the cell already participates in normal inheritance.
    // Reapplying its lower-priority HTML hint to the child would override it.
    if (sheetDeclarationsFor(parent!).values.containsKey('text-align') ||
        (_inlineCache[parent] ??
                CssParser.parseInlineDeclarations(
                  parent.attributes['style'] ?? '',
                ))
            .values
            .containsKey('text-align')) {
      return HtmlStyle.empty;
    }
    final align = (parent.attributes['align'] ?? '').toLowerCase();
    final value = switch (align) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      'center' => TextAlign.center,
      'middle' => TextAlign.center,
      'justify' => TextAlign.justify,
      _ => null,
    };
    return value == null
        ? HtmlStyle.empty
        : HtmlStyle(textAlign: value, blockAlign: value, legacyTextAlign: true);
  }

  // --- Presentational HTML attributes ---

  /// Elements whose `bgcolor` maps to `background-color`.
  static const _bgcolorTags = {
    'body',
    'table',
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'td',
    'th',
    'col',
    'colgroup',
    'marquee',
  };

  /// Table elements whose `width`/`height` the table layout reads.
  static const _tableSizedTags = {
    'table',
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'td',
    'th',
    'col',
    'colgroup',
  };

  /// Replaced elements whose `width`/`height` map to the dimension
  /// properties.
  static const _replacedSizedTags = {
    'img',
    'video',
    'canvas',
    'iframe',
    'embed',
    'object',
    'marquee',
  };

  /// Elements whose `align` floats them or aligns them vertically instead
  /// of setting `text-align`.
  static const _replacedAlignTags = {
    'img',
    'object',
    'embed',
    'iframe',
    'input',
    'applet',
  };

  /// The presentational hints of [element]'s attributes (HTML Rendering
  /// §15.3), each on the elements that support it. Attributes of other
  /// elements are ignored, as in a browser (`<div bgcolor>`, `<p width>`).
  HtmlStyle _presentationalStyle(
    dom.Element element,
    String tag,
    double parentFontSize, {
    required bool useCellAlign,
  }) {
    final attrs = element.attributes;
    if (attrs.isEmpty) return HtmlStyle.empty;
    Color? backgroundColor;
    String? backgroundImage;
    Color? color;
    List<String>? fontFamilies;
    double? fontSize;
    TextAlign? textAlign;
    TextAlign? cellTextAlign;
    String? verticalAlign;
    String? float;
    CssLength? width;
    CssLength? height;
    CssEdges? margin;
    CssBorders? borders;

    // `align` on most elements maps to text-align; but on <table> it positions
    // the table box itself (handled separately) and must NOT become a text-align
    // that would inherit into and centre the cells' text. On replaced
    // elements it floats or aligns vertically; on <hr> it sets the margins.
    final align = tag == 'table' || tag == 'hr' ? null : attrs['align'];
    if (align != null && _replacedAlignTags.contains(tag)) {
      // Chrome's mapping (HTMLElement::ApplyAlignmentAttributeToStyle).
      switch (align.trim().toLowerCase()) {
        case 'left':
          float = 'left';
          verticalAlign = 'top';
        case 'right':
          float = 'right';
          verticalAlign = 'top';
        case 'top':
          verticalAlign = 'top';
        case 'texttop':
          verticalAlign = 'text-top';
        // `middle` is `-webkit-baseline-middle` (the box's middle on the
        // baseline); the closest alignment rendered is `middle`.
        case 'middle' || 'center' || 'absmiddle' || 'abscenter':
          verticalAlign = 'middle';
        case 'absbottom':
          verticalAlign = 'bottom';
        case 'bottom' || 'baseline':
          verticalAlign = 'baseline';
      }
    } else if (align != null) {
      final value = switch (align.toLowerCase()) {
        'left' => TextAlign.left,
        'right' => TextAlign.right,
        'center' => TextAlign.center,
        'middle' => TextAlign.center,
        'justify' => TextAlign.justify,
        _ => null,
      };
      if ((tag == 'td' || tag == 'th') && useCellAlign) {
        cellTextAlign = value;
      } else {
        textAlign = value;
      }
    }

    final valign = attrs['valign'];
    if (valign != null &&
        const {
          'td',
          'th',
          'tr',
          'thead',
          'tbody',
          'tfoot',
          'col',
          'colgroup',
        }.contains(tag)) {
      verticalAlign = valign.toLowerCase();
    }

    if (_bgcolorTags.contains(tag)) {
      backgroundColor = LegacyHtmlValues.color(attrs['bgcolor']);
    }
    if (tag == 'body' || tag == 'table' || tag == 'td' || tag == 'th') {
      backgroundImage = attrs['background'];
    }
    if (tag == 'body') color = LegacyHtmlValues.color(attrs['text']);

    if (tag == 'font') {
      color = LegacyHtmlValues.color(attrs['color']);
      final face = attrs['face'];
      if (face != null) {
        final families = face
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (families.isNotEmpty) fontFamilies = families;
      }
      final keyword = LegacyHtmlValues.fontSizeKeyword(attrs['size']);
      if (keyword != null) {
        fontSize = LegacyHtmlValues.fontSizeKeywordPx(keyword);
      }
    }

    if (_tableSizedTags.contains(tag)) {
      final widthAttr = attrs['width'];
      if (widthAttr != null) width = _dimensionAttr(widthAttr);
      final heightAttr = attrs['height'];
      if (heightAttr != null) height = _dimensionAttr(heightAttr);
    } else if (_replacedSizedTags.contains(tag)) {
      width = LegacyHtmlValues.dimension(attrs['width']);
      height = LegacyHtmlValues.dimension(attrs['height']);
    }

    if (tag == 'img') {
      // `hspace`/`vspace` map to the horizontal and vertical margins.
      final h = LegacyHtmlValues.dimension(attrs['hspace']);
      final v = LegacyHtmlValues.dimension(attrs['vspace']);
      if (h != null || v != null) {
        margin = CssEdges(top: v, right: h, bottom: v, left: h);
      }
    }

    final borderAttr = attrs['border'];
    if (borderAttr != null && (tag == 'table' || tag == 'img')) {
      final w = double.tryParse(borderAttr);
      if (w != null && w > 0) {
        final side = CssBorderSide(width: w, color: const Color(0xFF808080));
        borders = CssBorders(top: side, right: side, bottom: side, left: side);
      }
    }

    if (tag == 'hr') {
      final hr = _ruleHints(attrs);
      margin = hr.margin;
      width = hr.width;
      height = hr.height;
      borders = hr.borders;
      backgroundColor = hr.background;
    }

    // `cellspacing` is a presentational hint for border-spacing, so any author
    // `border-spacing` (a stylesheet `table{border-spacing:0}` included)
    // overrides it. Negative hints clamp to 0 (Flutter insets assert on them).
    double? spacing;
    if (tag == 'table') {
      final raw = _leadingNumber.firstMatch(attrs['cellspacing'] ?? '');
      final value = raw == null ? null : double.tryParse(raw.group(1)!);
      if (value != null && value.isFinite) spacing = value < 0 ? 0 : value;
    }

    return HtmlStyle(
      borderSpacingH: spacing,
      borderSpacingV: spacing,
      backgroundColor: backgroundColor,
      backgroundImage: backgroundImage,
      color: color,
      fontFamilies: fontFamilies,
      fontSize: fontSize,
      textAlign: textAlign,
      legacyTextAlign: textAlign != null ? true : null,
      cellTextAlign: cellTextAlign,
      verticalAlign: verticalAlign,
      float: float,
      width: width,
      height: height,
      margin: margin,
      borders: borders,
    );
  }

  /// The `<hr>` hints (HTML Rendering §15.3.11): `align` sets the auto
  /// margins, `width` the width (`0` is 1px, as in Chrome); `color` and
  /// `noshade` make the rule solid (a colour or gray), and `size` then
  /// sets the border widths to half of it; without them `size` sets the
  /// height between the two 1px borders (`size=1` drops the bottom one).
  static ({
    CssEdges? margin,
    CssLength? width,
    CssLength? height,
    CssBorders? borders,
    Color? background,
  })
  _ruleHints(Map<Object, String> attrs) {
    CssEdges? margin;
    switch (attrs['align']?.trim().toLowerCase()) {
      case 'left':
        margin = const CssEdges(left: CssLength.zero, right: CssLength.auto);
      case 'right':
        margin = const CssEdges(left: CssLength.auto, right: CssLength.zero);
      case 'center':
        margin = const CssEdges(left: CssLength.auto, right: CssLength.auto);
    }
    final widthAttr = attrs['width'];
    final width = widthAttr?.trim() == '0'
        ? const CssLength(1, CssLengthUnit.px)
        : LegacyHtmlValues.dimension(widthAttr);
    final colorAttr = attrs['color'];
    final color = LegacyHtmlValues.color(colorAttr);
    final solid = colorAttr != null || attrs.containsKey('noshade');
    final size = LegacyHtmlValues.nonNegativeInteger(attrs['size']);
    CssBorders? borders;
    CssLength? height;
    Color? background;
    if (solid) {
      // Chrome paints a coloured rule's content area too, so a sized rule
      // is one solid bar; `noshade` alone is dark gray.
      final paint = color ?? const Color(0xff808080);
      final edge = size == null ? 1.0 : size / 2;
      final side = CssBorderSide(width: edge, color: paint);
      borders = CssBorders(top: side, right: side, bottom: side, left: side);
      background = paint;
    } else if (size == 1) {
      borders = const CssBorders(
        bottom: CssBorderSide(width: 0, color: Color(0xff808080)),
      );
    } else if (size != null && size > 1) {
      height = CssLength(size - 2.0, CssLengthUnit.px);
    }
    return (
      margin: margin,
      width: width,
      height: height,
      borders: borders,
      background: background,
    );
  }

  static final RegExp _leadingNumber = RegExp(r'^\s*(-?\d+(?:\.\d+)?)');

  static CssLength? _dimensionAttr(String raw) {
    // HTML width/height attributes are bare pixels (`width="600"`) or percent,
    // but real emails also use `24px`/`auto`. CssLength.tryParse covers all of
    // these (a bare number resolves to px).
    final value = CssLength.tryParse(raw);
    return value == null ||
            !value.value.isFinite ||
            value.value < 0 ||
            value.value > 1000000
        ? null
        : value;
  }
}

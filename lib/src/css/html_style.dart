import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'css_background_values.dart';
import 'css_flex_values.dart';
import 'css_length.dart';

/// CSS `display` values relevant to the rendering pipeline.
///
/// The tree builder dispatches on this to decide whether an element flows
/// inline (merged into a [RichText] run) or becomes its own block widget.
enum CssDisplay {
  inline,
  block,
  inlineBlock,
  flex,
  listItem,
  table,
  tableRowGroup,
  tableRow,
  tableCell,
  none,

  /// `display: contents`: the element generates no box; its children are
  /// laid out as if they were children of its parent, inheriting from it.
  contents,
}

/// CSS `tab-size`: a number of space advances ([spaces]) or a [length].
@immutable
class CssTabSize {
  /// Tab stops every [spaces] advances of a space character.
  const CssTabSize.spaces(double this.spaces) : length = null;

  /// Tab stops every [length].
  const CssTabSize.length(CssLength this.length) : spaces = null;

  /// The number of space advances, or null for a [length].
  final double? spaces;

  /// The distance between tab stops, or null for a number of [spaces].
  final CssLength? length;

  @override
  bool operator ==(Object other) =>
      other is CssTabSize && other.spaces == spaces && other.length == length;

  @override
  int get hashCode => Object.hash(spaces, length);

  @override
  String toString() => spaces != null ? 'CssTabSize($spaces)' : '$length';
}

/// A computed CSS `text-indent`: the indentation of the first line of a
/// block's text.
@immutable
class CssTextIndent {
  /// Indents by [length] (negative for a hanging first line); [hanging]
  /// indents every line but the first instead, and [eachLine] also the
  /// first line after each forced line break.
  const CssTextIndent(
    this.length, {
    this.hanging = false,
    this.eachLine = false,
  });

  /// No indentation.
  static const CssTextIndent zero = CssTextIndent(CssLength.zero);

  /// The indentation: px (font-relative units already resolved), or a
  /// percentage of the block's content width.
  final CssLength length;

  /// The `hanging` keyword.
  final bool hanging;

  /// The `each-line` keyword.
  final bool eachLine;

  /// Whether this indents nothing.
  bool get isZero => length.value == 0 && !length.isCalc;

  @override
  bool operator ==(Object other) =>
      other is CssTextIndent &&
      other.length == length &&
      other.hanging == hanging &&
      other.eachLine == eachLine;

  @override
  int get hashCode => Object.hash(length, hanging, eachLine);

  @override
  String toString() =>
      'CssTextIndent($length${hanging ? ' hanging' : ''}'
      '${eachLine ? ' each-line' : ''})';
}

/// CSS `text-transform` values.
enum CssTextTransform {
  /// `none`.
  none,

  /// `uppercase`: Unicode upper case, with special casing (German `ß` is
  /// `SS`; Turkish and Azeri `i` is `İ`).
  uppercase,

  /// `lowercase`: Unicode lower case, with special casing (Greek final
  /// sigma; Turkish and Azeri `I` is `ı`).
  lowercase,

  /// `capitalize`: the first letter of each word in upper case.
  capitalize,

  /// `full-width`: ASCII characters as their full-width forms (U+FF01 to
  /// U+FF5E, and U+3000 for the space).
  fullWidth,
}

enum CssWhiteSpace { normal, nowrap, pre, preWrap, preLine }

enum CssWordBreak { normal, breakAll, breakWord, keepAll }

enum CssOverflowWrap { normal, anywhere, breakWord }

enum CssBoxSizing { contentBox, borderBox }

/// CSS `list-style-position`: where a list item's marker sits.
enum CssListStylePosition {
  /// Outside the item's content, at its inline start (the initial value).
  outside,

  /// As the first inline box of the item's first line.
  inside,
}

enum CssBackgroundRepeat { repeat, repeatX, repeatY, noRepeat }

/// CSS `border-style` values. Every CSS style is a distinct value; `hidden`
/// draws nothing like `none`.
enum CssBorderStyle {
  none,
  solid,
  dashed,
  dotted,
  doubleLine,

  /// `hidden`: no border, like [none] (it differs only in how collapsed
  /// table borders resolve conflicts).
  hidden,

  /// `groove`: the outer half shaded like [inset], the inner half like
  /// [outset].
  groove,

  /// `ridge`: the outer half shaded like [outset], the inner half like
  /// [inset].
  ridge,

  /// `inset`: the top and left sides darker, the bottom and right lighter
  /// (Chrome's shading of the border colour).
  inset,

  /// `outset`: the top and left sides lighter, the bottom and right darker.
  outset;

  /// Whether a side of this style is one band of colour: [solid] and the
  /// 3D styles, whose band is shaded per side. A plain [Border] can
  /// describe these sides (unshaded); dashed, dotted and double ones need
  /// the CSS border painter.
  bool get paintsSolid =>
      this == solid ||
      this == groove ||
      this == ridge ||
      this == inset ||
      this == outset;

  /// Whether a side of this style draws nothing ([none] or [hidden]).
  bool get isNone => this == none || this == hidden;
}

/// CSS `font-variant-caps` values ([HtmlStyle.fontVariantCaps]), drawn
/// with the font's OpenType features; small capitals a font lacks are
/// synthesized as smaller capitals.
enum CssFontVariantCaps {
  normal,
  smallCaps,
  allSmallCaps,
  petiteCaps,
  allPetiteCaps,
  unicase,
  titlingCaps,
}

/// The figure style of `font-variant-numeric`.
enum CssNumericFigure { lining, oldstyle }

/// The figure spacing of `font-variant-numeric`.
enum CssNumericSpacing { proportional, tabular }

/// The fraction style of `font-variant-numeric`.
enum CssNumericFraction { diagonal, stacked }

/// A computed `font-variant-numeric` value ([HtmlStyle.fontVariantNumeric]),
/// drawn with the font's OpenType features (`lnum`, `onum`, `pnum`, `tnum`,
/// `frac`, `afrc`, `ordn`, `zero`).
@immutable
class CssFontVariantNumeric {
  /// Creates a value; every part defaults to `normal`.
  const CssFontVariantNumeric({
    this.figure,
    this.spacing,
    this.fraction,
    this.ordinal = false,
    this.slashedZero = false,
  });

  /// `font-variant-numeric: normal`.
  static const CssFontVariantNumeric normal = CssFontVariantNumeric();

  /// `lining-nums` or `oldstyle-nums`; null for normal.
  final CssNumericFigure? figure;

  /// `proportional-nums` or `tabular-nums`; null for normal.
  final CssNumericSpacing? spacing;

  /// `diagonal-fractions` or `stacked-fractions`; null for normal.
  final CssNumericFraction? fraction;

  /// `ordinal`.
  final bool ordinal;

  /// `slashed-zero`.
  final bool slashedZero;

  /// Whether this is `normal`.
  bool get isNormal =>
      figure == null &&
      spacing == null &&
      fraction == null &&
      !ordinal &&
      !slashedZero;

  @override
  bool operator ==(Object other) =>
      other is CssFontVariantNumeric &&
      other.figure == figure &&
      other.spacing == spacing &&
      other.fraction == fraction &&
      other.ordinal == ordinal &&
      other.slashedZero == slashedZero;

  @override
  int get hashCode =>
      Object.hash(figure, spacing, fraction, ordinal, slashedZero);

  @override
  String toString() {
    if (isNormal) return 'CssFontVariantNumeric.normal';
    final parts = [
      if (figure != null) figure!.name,
      if (spacing != null) spacing!.name,
      if (fraction != null) fraction!.name,
      if (ordinal) 'ordinal',
      if (slashedZero) 'slashedZero',
    ];
    return 'CssFontVariantNumeric(${parts.join(', ')})';
  }
}

/// CSS `unicode-bidi` values.
///
/// The computed value is recorded on [HtmlStyle.unicodeBidi]. Flutter's
/// paragraph engine lays out each paragraph with the Unicode bidirectional
/// algorithm; the embedding levels these values open are not applied yet.
enum CssUnicodeBidi {
  /// `normal`: no embedding level of its own.
  normal,

  /// `embed`: opens an embedding level in the element's `direction`.
  embed,

  /// `isolate`: lays the content out as a separate paragraph would be
  /// (`<bdi>`, and elements with a `dir` attribute).
  isolate,

  /// `bidi-override`: orders the content strictly in the element's
  /// `direction`, ignoring the characters' own directionality (`<bdo>`).
  bidiOverride,

  /// `isolate-override`: [isolate] and [bidiOverride] together.
  isolateOverride,

  /// `plaintext`: each paragraph takes the direction of its first strong
  /// character.
  plaintext,
}

/// One text decoration that a decorating box draws over its text and the
/// text of its in-flow descendants (CSS Text Decoration 3 §2.1).
///
/// `text-decoration` is not inherited: it is propagated. A box with
/// `text-decoration-line: underline` draws one underline, in its own
/// decoration colour and style, across all of its inline content, nested
/// elements included. A descendant may add a line of its own but cannot
/// remove the ancestor's (`text-decoration: none` on a child of `<u>` keeps
/// the underline). Propagation stops at inline-blocks, floats and absolutely
/// positioned boxes, whose content starts afresh.
///
/// [HtmlStyle.propagatedDecorations] lists the decorations a text run
/// receives from its ancestors, outermost first.
@immutable
class HtmlTextDecoration {
  /// A decoration drawing [line] in [color] with [style].
  const HtmlTextDecoration({
    required this.line,
    this.color,
    this.style = TextDecorationStyle.solid,
    this.thickness,
    this.underlineOffset,
  });

  /// The lines drawn (underline, overline, line-through, or a combination).
  final TextDecoration line;

  /// The colour of the lines: the decorating box's `text-decoration-color`,
  /// which defaults to its own `color`. Null draws them in the text colour.
  final Color? color;

  /// The stroke style (`text-decoration-style`).
  final TextDecorationStyle style;

  /// The stroke thickness in logical px (`text-decoration-thickness`), or
  /// null for the font's own thickness (`auto` / `from-font`).
  final double? thickness;

  /// `text-underline-offset` in logical px, or null for `auto`.
  ///
  /// Recorded for custom handlers. Flutter's text engine places the
  /// underline from the font's metrics and offers no offset, so the
  /// built-in rendering does not move the line.
  final double? underlineOffset;

  @override
  bool operator ==(Object other) =>
      other is HtmlTextDecoration &&
      other.line == line &&
      other.color == color &&
      other.style == style &&
      other.thickness == thickness &&
      other.underlineOffset == underlineOffset;

  @override
  int get hashCode =>
      Object.hash(line, color, style, thickness, underlineOffset);

  @override
  String toString() =>
      'HtmlTextDecoration($line, color: $color, style: $style'
      '${thickness == null ? '' : ', thickness: $thickness'})';
}

/// A simplified, side-aware box edge (margin/padding) expressed in CSS lengths
/// so it can be resolved against the current font size and container width.
@immutable
class CssEdges {
  const CssEdges({this.top, this.right, this.bottom, this.left});

  final CssLength? top;
  final CssLength? right;
  final CssLength? bottom;
  final CssLength? left;

  CssEdges merge(CssEdges? other) {
    if (other == null) return this;
    return CssEdges(
      top: other.top ?? top,
      right: other.right ?? right,
      bottom: other.bottom ?? bottom,
      left: other.left ?? left,
    );
  }

  EdgeInsets resolve({
    required double fontSize,
    required double rootFontSize,
    double? percentBase,
  }) {
    double r(CssLength? l) =>
        l?.resolve(
          fontSize: fontSize,
          rootFontSize: rootFontSize,
          percentBase: percentBase,
          fallback: 0,
        ) ??
        0;
    return EdgeInsets.only(
      top: r(top),
      right: r(right),
      bottom: r(bottom),
      left: r(left),
    );
  }

  bool get isEmpty =>
      top == null && right == null && bottom == null && left == null;
}

/// A simplified border model — a single uniform side description per edge is
/// enough for email layout (full per-side styling can be added later).
@immutable
class CssBorderSide {
  const CssBorderSide({
    required this.width,
    required this.color,
    this.style = CssBorderStyle.solid,
    this.hairline = false,
  });
  final double width;
  final Color color;
  final CssBorderStyle style;
  final bool hairline;
}

@immutable
class CssBorders {
  const CssBorders({this.top, this.right, this.bottom, this.left});
  final CssBorderSide? top;
  final CssBorderSide? right;
  final CssBorderSide? bottom;
  final CssBorderSide? left;

  CssBorders merge(CssBorders? other) {
    if (other == null) return this;
    return CssBorders(
      top: other.top ?? top,
      right: other.right ?? right,
      bottom: other.bottom ?? bottom,
      left: other.left ?? left,
    );
  }

  Border? toBorder() {
    if (top == null && right == null && bottom == null && left == null) {
      return null;
    }
    // A zero-width side draws nothing (CSS `border:0` / `border-style:none`).
    // It still exists in the model so it can override a cascaded border, but
    // Flutter renders `BorderSide(width:0)` as a 1px hairline, so map it to
    // none here. A positive-width transparent border is invisible, but still
    // participates in layout as decoration padding.
    BorderSide side(CssBorderSide? s) {
      if (s == null) return BorderSide.none;
      // Flutter's BorderSide only supports solid strokes. Patterned sides are
      // painted by CssBorderDecoration in the rendering layer; the 3D styles
      // are painted solid until they get their own shading.
      if (!s.style.paintsSolid) return BorderSide.none;
      if (s.hairline) return BorderSide(width: 0, color: s.color);
      if (s.width <= 0) return BorderSide.none;
      return BorderSide(width: s.width, color: s.color);
    }

    return Border(
      top: side(top),
      right: side(right),
      bottom: side(bottom),
      left: side(left),
    );
  }
}

/// The fully-typed, resolved style of an element. Built by the
/// `StyleResolver` cascade; consumed by element handlers.
///
/// Every field is nullable so that [merge] implements CSS cascading
/// (a later, more specific source overrides an earlier one only where it
/// actually sets a value) and [inheritedOnly] can drop non-inherited
/// properties when descending into children.
@immutable
class HtmlStyle {
  const HtmlStyle({
    this.resets = const {},
    this.color,
    this.backgroundColor,
    this.backgroundImage,
    this.backgroundPositionX,
    this.backgroundPositionY,
    this.backgroundSize,
    this.backgroundPosition,
    this.backgroundRepeat,
    this.backgroundLayers,
    this.boxShadows,
    this.outline,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.fontFamilies,
    this.fallbackFontFamily,
    this.appFontFamilyFallback,
    this.registeredFontFamilies,
    this.fontVariantCaps,
    this.fontVariantNumeric,
    this.fontStretch,
    this.textDecoration,
    this.textDecorationColor,
    this.textDecorationStyle,
    this.textDecorationThickness,
    this.textUnderlineOffset,
    this.propagatedDecorations,
    this.locale,
    this.lineHeight,
    this.lineHeightPx,
    this.letterSpacing,
    this.wordSpacing,
    this.textShadows,
    this.textIndent,
    this.textAlign,
    this.logicalTextAlign,
    this.legacyTextAlign,
    this.blockAlign,
    this.cellTextAlign,
    this.textTransform,
    this.whiteSpace,
    this.tabSize,
    this.wordBreak,
    this.overflowWrap,
    this.visibilityHidden,
    this.pointerEventsNone,
    this.textDirection,
    this.unicodeBidi,
    @Deprecated(
      'Links no longer force their colour onto descendants: <font color> '
      'and author colours inside a link win, as in a browser. The field is '
      'ignored.',
    )
    this.anchorColor,
    this.display,
    this.alignItems,
    this.justifyContent,
    this.flexDirection,
    this.flexWrap,
    this.flexBasis,
    this.flexGrow,
    this.flexShrink,
    this.flexbox,
    this.margin,
    this.padding,
    this.borders,
    this.borderRadius,
    this.borderRadiusPercent,
    this.borderRadiusGeometry,
    this.width,
    this.minWidth,
    this.maxWidth,
    this.height,
    this.minHeight,
    this.maxHeight,
    this.opacity,
    this.overflowHidden,
    this.textOverflow,
    this.objectFit,
    this.verticalAlign,
    this.listStyleType,
    this.listStylePosition,
    this.listStyleImage,
    this.float,
    this.tableLayoutFixed,
    this.borderSpacingH,
    this.borderSpacingV,
    this.borderCollapse,
    this.boxSizing,
  });

  // --- Inherited (text) properties ---
  /// Explicit CSS resets. Null fields alone mean "not specified" in merge().
  final Set<String> resets;
  final Color? color;
  final double? fontSize; // resolved to logical px during cascade
  final FontWeight? fontWeight;
  final FontStyle? fontStyle;
  final List<String>? fontFamilies;
  final String? fallbackFontFamily;

  /// The app's own fallback families (`HtmlRenderConfig
  /// .fontFamilyFallback`), tried after the CSS families and
  /// [fallbackFontFamily]. Inherited.
  final List<String>? appFontFamilyFallback;

  /// Per-message aliases of CSS font family names, keyed by lowercase name.
  @internal
  final Map<String, List<String>>? registeredFontFamilies;

  /// The computed `font-variant-caps` (also set by `font-variant` and the
  /// `font` shorthand), inherited. See [fontFeatures].
  final CssFontVariantCaps? fontVariantCaps;

  /// The computed `font-variant-numeric` (also set by `font-variant`),
  /// inherited. See [fontFeatures].
  final CssFontVariantNumeric? fontVariantNumeric;

  /// The computed `font-stretch` as a percentage (100 is `normal`). Parsed
  /// and inherited; not yet rendered.
  final double? fontStretch;

  /// This element's own `text-decoration-line` (not inherited).
  ///
  /// [TextDecoration.none] when the element sets `none`; null when unset.
  /// The decorations its text receives from ancestors are
  /// [propagatedDecorations]; [inheritedOnly] appends this element's own
  /// decoration to the list its children receive.
  final TextDecoration? textDecoration;

  /// This element's own `text-decoration-color`; null for `currentcolor`
  /// (the element's [color]).
  final Color? textDecorationColor;

  /// This element's own `text-decoration-style`; null for `solid`.
  final TextDecorationStyle? textDecorationStyle;

  /// This element's own `text-decoration-thickness` in logical px; null for
  /// `auto` / `from-font`.
  final double? textDecorationThickness;

  /// This element's own `text-underline-offset` in logical px; null for
  /// `auto`. See [HtmlTextDecoration.underlineOffset].
  final double? textUnderlineOffset;

  /// The decorations propagated to this element's text by its decorating
  /// ancestors, outermost first (see [HtmlTextDecoration]). Null when no
  /// ancestor decorates its content.
  final List<HtmlTextDecoration>? propagatedDecorations;

  /// The language of the element's text, from the nearest `lang` (or
  /// `xml:lang`) attribute (inherited). Selects locale-specific glyphs,
  /// such as the Japanese or the Chinese form of a Han character, through
  /// [TextStyle.locale]. Null when the language is unknown.
  final Locale? locale;

  final double? lineHeight; // multiplier (CSS unitless / percent line-height)
  final double? lineHeightPx; // absolute line-height in px (inherited as-is)
  final double? letterSpacing;

  /// The computed `word-spacing` in logical px (inherited): extra space
  /// after each space; 0 for `normal`.
  final double? wordSpacing;

  /// The computed `text-shadow` (inherited), first shadow on top; empty
  /// for `none`.
  final List<Shadow>? textShadows;

  /// The computed `text-indent` (inherited).
  final CssTextIndent? textIndent;

  /// The used `text-align`. The logical values `start` and `end` are
  /// resolved against this element's [textDirection] into
  /// [TextAlign.left] or [TextAlign.right]; the keyword itself is kept in
  /// [logicalTextAlign], so a descendant with another direction resolves
  /// it against its own.
  final TextAlign? textAlign;

  /// The logical `text-align` keyword ([TextAlign.start] or
  /// [TextAlign.end]) behind [textAlign] (inherited), or null when the
  /// alignment is physical or unset.
  final TextAlign? logicalTextAlign;

  /// HTML alignment hints inherit through blocks, but reset at a table.
  /// Authored CSS text-align continues to inherit into table cells.
  final bool? legacyTextAlign;

  final CssTextTransform? textTransform;
  final CssWhiteSpace? whiteSpace;

  /// CSS `tab-size` (inherited): how far apart the tab stops of
  /// preserved tabs are; null for the initial 8 spaces.
  final CssTabSize? tabSize;

  final CssWordBreak? wordBreak;
  final CssOverflowWrap? overflowWrap;
  final bool? visibilityHidden;
  // pointer-events: none. A sender sets this to suppress link auto-detection;
  // we treat it as a signal to expose the bare email/URL as a real link.
  final bool? pointerEventsNone;
  // `direction: rtl|ltr` (inherited). Used to lay out a row of columns
  // right-to-left, the email trick for "image on the right" with image-first
  // source order.
  final TextDirection? textDirection;

  /// The computed `unicode-bidi` (not inherited): [CssUnicodeBidi.isolate]
  /// for `<bdi>` and elements with a `dir` attribute,
  /// [CssUnicodeBidi.bidiOverride] for `<bdo>`, or the author's value.
  final CssUnicodeBidi? unicodeBidi;

  /// Formerly the enclosing link's colour, forced onto every descendant.
  /// Ignored: colours inside a link follow the cascade, as in a browser.
  @Deprecated(
    'Links no longer force their colour onto descendants: <font color> and '
    'author colours inside a link win, as in a browser. The field is '
    'ignored.',
  )
  final Color? anchorColor;

  // --- Non-inherited (box) properties ---
  /// Box placement from the immediate parent cell's HTML `align` hint.
  /// Independent of this element's text-align and deliberately not inherited.
  final TextAlign? blockAlign;
  final Color? backgroundColor;
  // A resolved background URL or CSS linear-gradient(...).
  final String? backgroundImage;
  // Fixed offsets from the aligned position, in logical px.
  final double? backgroundPositionX;
  final double? backgroundPositionY;
  // 'cover', 'contain', '100%' (scale to box width), or a fixed width like '16px'.
  // Null = draw at the image's natural size (CSS sprite behaviour).
  final String? backgroundSize;
  // Aligns the image within the box before applying any fixed offsets.
  final Alignment? backgroundPosition;
  final CssBackgroundRepeat? backgroundRepeat;

  /// The background layer lists (`background-image`, `-position`, `-size`,
  /// `-repeat`, `-origin` and `-clip`), each null when not set. The legacy
  /// single-layer fields above ([backgroundImage], [backgroundSize], ...)
  /// describe the first layer; when [CssBackgroundLayers.images] is null
  /// the painter falls back to [backgroundImage].
  final CssBackgroundLayers? backgroundLayers;

  /// The computed `box-shadow` list, first shadow on top; empty for `none`,
  /// null when not set.
  final List<CssBoxShadow>? boxShadows;

  /// The computed outline, or null when no `outline-*` property is set.
  final CssOutline? outline;
  // Legacy `align` on td/th. It affects this cell's own content but is kept
  // separate from CSS text-align so it does not leak into nested table cells.
  final TextAlign? cellTextAlign;
  final CssDisplay? display;
  final CrossAxisAlignment? alignItems;
  final MainAxisAlignment? justifyContent;
  final Axis? flexDirection;
  final bool? flexWrap;
  final CssLength? flexBasis;
  final double? flexGrow;
  final double? flexShrink;

  /// The other computed flexbox properties: the full `flex-direction`,
  /// `flex-wrap`, `justify-content` and `align-items` values (the fields
  /// above keep a lossy view of them), `align-self`, `align-content`,
  /// `order`, the gaps, the legacy `-webkit-box` properties and whether the
  /// element's `display` makes it a flex container ([isFlexContainer]).
  /// Null when none is set.
  final CssFlexbox? flexbox;
  final CssEdges? margin;
  final CssEdges? padding;
  final CssBorders? borders;
  final double? borderRadius; // uniform, resolved px
  final double? borderRadiusPercent; // uniform, percent (e.g. 50 -> circle)
  // Per-corner radius (e.g. a card rounded on the top corners only). When set,
  // it takes precedence over [borderRadius] in rendering.
  final BorderRadius? borderRadiusGeometry;
  final CssLength? width;
  final CssLength? minWidth;
  final CssLength? maxWidth;
  final CssLength? height;
  final CssLength? minHeight;
  final CssLength? maxHeight;
  final double? opacity;
  final bool? overflowHidden;
  final String? textOverflow;
  final BoxFit? objectFit;
  final String? verticalAlign;

  /// The computed `list-style-type` (inherited): a counter style name in
  /// lower case (`disc`, `decimal`, `lower-roman`, `none`, ...), or a
  /// string marker in double quotes (`"→ "`).
  final String? listStyleType;

  /// The computed `list-style-position` (inherited).
  final CssListStylePosition? listStylePosition;

  /// The computed `list-style-image` (inherited): the URL of the image a
  /// list item's marker shows instead of its `list-style-type`, or `none`.
  final String? listStyleImage;
  final String? float; // 'left' | 'right' (non-inherited)
  final bool? tableLayoutFixed; // table-layout: fixed
  // A table's `border-spacing` (or its `cellspacing` hint) in px. Kept
  // non-inherited: the UA sheet resets both properties on every table, so a
  // table only ever sees values declared on itself.
  final double? borderSpacingH;
  final double? borderSpacingV;
  final bool? borderCollapse; // border-collapse: collapse
  final CssBoxSizing? boxSizing;

  bool get preservesWhitespace =>
      whiteSpace == CssWhiteSpace.pre || whiteSpace == CssWhiteSpace.preWrap;
  bool get preservesNewlines =>
      preservesWhitespace || whiteSpace == CssWhiteSpace.preLine;
  bool get preventsWrapping =>
      whiteSpace == CssWhiteSpace.nowrap || whiteSpace == CssWhiteSpace.pre;

  TextAlign? get effectiveTextAlign => cellTextAlign ?? textAlign;

  /// Whether the element lays its children out as flex items:
  /// `display: flex` or `inline-flex` (an [CssDisplay.inlineBlock] whose
  /// [flexbox] container is [CssFlexContainer.flex]), or the legacy
  /// `-webkit-box` and `-webkit-inline-box`.
  bool get isFlexContainer => switch (display) {
    CssDisplay.flex => true,
    CssDisplay.inlineBlock =>
      (flexbox?.container ?? CssFlexContainer.none) != CssFlexContainer.none,
    _ => false,
  };

  static const HtmlStyle empty = HtmlStyle();

  /// This style for the content of an inline box that is not a block
  /// container (`<sub>`, `<sup>`, a shifted or boxed span): `text-indent`
  /// applies to block containers only, so the inherited indent is dropped.
  HtmlStyle get withoutTextIndent => textIndent == null || textIndent!.isZero
      ? this
      : merge(const HtmlStyle(textIndent: CssTextIndent.zero));

  static final _inheritedStyles = Expando<HtmlStyle>();

  /// Returns a cached copy carrying only inherited CSS properties. Box
  /// properties are dropped so they don't leak down the tree.
  ///
  /// This element's own text decoration ([textDecoration] with its colour,
  /// style and thickness) is not inherited: it is appended to the
  /// [propagatedDecorations] the children receive ([decorationsForText]).
  HtmlStyle inheritedOnly() => _inheritedStyles[this] ??= _inheritedCopy();

  /// The inherited-only copy, marked as its own [inheritedOnly] result (so
  /// it is recognised by [inheritedValueKey], and `inheritedOnly()` of it is
  /// itself). Keep [_InheritedKey] in sync with the fields copied here.
  HtmlStyle _inheritedCopy() {
    final copy = _inheritedFields();
    _inheritedStyles[copy] = copy;
    return copy;
  }

  HtmlStyle _inheritedFields() => HtmlStyle(
    resets: {
      if (resets.contains('line-height')) 'line-height',
      if (resets.contains('letter-spacing')) 'letter-spacing',
      if (resets.contains('lang')) 'lang',
    },
    color: color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    fontStyle: fontStyle,
    fontFamilies: fontFamilies,
    fallbackFontFamily: fallbackFontFamily,
    appFontFamilyFallback: appFontFamilyFallback,
    registeredFontFamilies: registeredFontFamilies,
    fontVariantCaps: fontVariantCaps,
    fontVariantNumeric: fontVariantNumeric,
    fontStretch: fontStretch,
    propagatedDecorations: decorationsForText,
    locale: locale,
    lineHeight: lineHeight,
    lineHeightPx: lineHeightPx,
    letterSpacing: letterSpacing,
    wordSpacing: wordSpacing,
    textShadows: textShadows,
    textIndent: textIndent,
    textAlign: textAlign,
    logicalTextAlign: logicalTextAlign,
    legacyTextAlign: legacyTextAlign,
    textTransform: textTransform,
    whiteSpace: whiteSpace,
    tabSize: tabSize,
    wordBreak: wordBreak,
    overflowWrap: overflowWrap,
    visibilityHidden: visibilityHidden,
    pointerEventsNone: pointerEventsNone,
    textDirection: textDirection,
    listStyleType: listStyleType,
    listStylePosition: listStylePosition,
    listStyleImage: listStyleImage,
  );

  static final _inheritedOnlyKeys = Expando<_InheritedKey>();

  /// A key that compares the inherited properties by value, for a style
  /// returned by [inheritedOnly]; null for any other style. Two such
  /// styles with equal keys hand down the same values, so a resolved style
  /// computed under one is valid under the other. Internal to the package.
  @internal
  Object? get inheritedValueKey {
    final known = _inheritedOnlyKeys[this];
    if (known != null) return known;
    // Only styles made by inheritedOnly() carry nothing else; they are the
    // values of _inheritedStyles, which records them as their own.
    if (!identical(_inheritedStyles[this], this)) return null;
    return _inheritedOnlyKeys[this] = _InheritedKey(this);
  }

  /// This element's own decoration as an [HtmlTextDecoration] (its colour
  /// defaulting to [color]), or null when it draws none.
  HtmlTextDecoration? get ownDecoration {
    final line = textDecoration;
    if (line == null || line == TextDecoration.none) return null;
    return HtmlTextDecoration(
      line: line,
      color: textDecorationColor ?? color,
      style: textDecorationStyle ?? TextDecorationStyle.solid,
      thickness: textDecorationThickness,
      underlineOffset: textUnderlineOffset,
    );
  }

  /// The decorations drawn on this element's text and on the text of its
  /// in-flow descendants: [propagatedDecorations] followed by
  /// [ownDecoration], outermost first. Null when there are none.
  List<HtmlTextDecoration>? get decorationsForText {
    final own = ownDecoration;
    final propagated = propagatedDecorations;
    if (own == null) {
      return propagated == null || propagated.isEmpty ? null : propagated;
    }
    if (propagated == null || propagated.isEmpty) return [own];
    // `<u><u>` draws one underline: repeating the same decoration adds
    // nothing but work.
    if (propagated.last == own) return propagated;
    return List.unmodifiable([...propagated, own]);
  }

  /// Cascades [other] over this style: any property [other] sets wins, the rest
  /// fall through to this.
  HtmlStyle merge(HtmlStyle? other) {
    if (other == null) return this;
    final mergedResets = {...resets, ...other.resets};
    void specified(String property, bool present) {
      if (present && !other.resets.contains(property)) {
        mergedResets.remove(property);
      }
    }

    specified('background-image', other.backgroundImage != null);
    specified('background-color', other.backgroundColor != null);
    specified('padding', other.padding != null);
    specified('float', other.float != null);
    specified(
      'line-height',
      other.lineHeight != null || other.lineHeightPx != null,
    );
    specified('letter-spacing', other.letterSpacing != null);
    specified('lang', other.locale != null);
    specified('text-decoration', other.propagatedDecorations != null);
    specified('text-decoration-color', other.textDecorationColor != null);
    specified('text-decoration-style', other.textDecorationStyle != null);
    specified(
      'text-decoration-thickness',
      other.textDecorationThickness != null,
    );
    specified('text-underline-offset', other.textUnderlineOffset != null);
    return HtmlStyle(
      resets: mergedResets,
      color: other.color ?? color,
      backgroundColor: other.resets.contains('background-color')
          ? null
          : other.backgroundColor ?? backgroundColor,
      backgroundImage: other.resets.contains('background-image')
          ? null
          : other.backgroundImage ?? backgroundImage,
      backgroundPositionX: other.backgroundPositionX ?? backgroundPositionX,
      backgroundPositionY: other.backgroundPositionY ?? backgroundPositionY,
      backgroundSize: other.backgroundSize ?? backgroundSize,
      backgroundPosition: other.backgroundPosition ?? backgroundPosition,
      backgroundRepeat: other.backgroundRepeat ?? backgroundRepeat,
      backgroundLayers: _mergeBackgroundLayers(other),
      boxShadows: other.boxShadows ?? boxShadows,
      outline: other.outline ?? outline,
      fontSize: other.fontSize ?? fontSize,
      fontWeight: other.fontWeight ?? fontWeight,
      fontStyle: other.fontStyle ?? fontStyle,
      fontFamilies: other.fontFamilies ?? fontFamilies,
      fallbackFontFamily: other.fallbackFontFamily ?? fallbackFontFamily,
      appFontFamilyFallback:
          other.appFontFamilyFallback ?? appFontFamilyFallback,
      registeredFontFamilies:
          other.registeredFontFamilies ?? registeredFontFamilies,
      fontVariantCaps: other.fontVariantCaps ?? fontVariantCaps,
      fontVariantNumeric: other.fontVariantNumeric ?? fontVariantNumeric,
      fontStretch: other.fontStretch ?? fontStretch,
      textDecoration: other.textDecoration ?? textDecoration,
      textDecorationColor: other.resets.contains('text-decoration-color')
          ? null
          : other.textDecorationColor ?? textDecorationColor,
      textDecorationStyle: other.resets.contains('text-decoration-style')
          ? null
          : other.textDecorationStyle ?? textDecorationStyle,
      textDecorationThickness:
          other.resets.contains('text-decoration-thickness')
          ? null
          : other.textDecorationThickness ?? textDecorationThickness,
      textUnderlineOffset: other.resets.contains('text-underline-offset')
          ? null
          : other.textUnderlineOffset ?? textUnderlineOffset,
      propagatedDecorations: other.resets.contains('text-decoration')
          ? null
          : other.propagatedDecorations ?? propagatedDecorations,
      locale: other.resets.contains('lang') ? null : other.locale ?? locale,
      lineHeight:
          other.resets.contains('line-height') || other.lineHeightPx != null
          ? null
          : other.lineHeight ?? lineHeight,
      lineHeightPx:
          other.resets.contains('line-height') || other.lineHeight != null
          ? null
          : other.lineHeightPx ?? lineHeightPx,
      letterSpacing: other.resets.contains('letter-spacing')
          ? null
          : other.letterSpacing ?? letterSpacing,
      wordSpacing: other.wordSpacing ?? wordSpacing,
      textShadows: other.textShadows ?? textShadows,
      textIndent: other.textIndent ?? textIndent,
      textAlign: other.textAlign ?? textAlign,
      logicalTextAlign: other.textAlign != null
          ? other.logicalTextAlign
          : other.logicalTextAlign ?? logicalTextAlign,
      legacyTextAlign: other.textAlign != null
          ? other.legacyTextAlign ?? false
          : other.legacyTextAlign ?? legacyTextAlign,
      blockAlign: other.blockAlign ?? blockAlign,
      cellTextAlign: other.cellTextAlign ?? cellTextAlign,
      textTransform: other.textTransform ?? textTransform,
      whiteSpace: other.whiteSpace ?? whiteSpace,
      tabSize: other.tabSize ?? tabSize,
      wordBreak: other.wordBreak ?? wordBreak,
      overflowWrap: other.overflowWrap ?? overflowWrap,
      visibilityHidden: other.visibilityHidden ?? visibilityHidden,
      pointerEventsNone: other.pointerEventsNone ?? pointerEventsNone,
      textDirection: other.textDirection ?? textDirection,
      unicodeBidi: other.unicodeBidi ?? unicodeBidi,
      display: other.display ?? display,
      alignItems: other.alignItems ?? alignItems,
      justifyContent: other.justifyContent ?? justifyContent,
      flexDirection: other.flexDirection ?? flexDirection,
      flexWrap: other.flexWrap ?? flexWrap,
      flexBasis: other.flexBasis ?? flexBasis,
      flexGrow: other.flexGrow ?? flexGrow,
      flexShrink: other.flexShrink ?? flexShrink,
      flexbox: flexbox?.merge(other.flexbox) ?? other.flexbox,
      margin: margin?.merge(other.margin) ?? other.margin,
      padding: other.resets.contains('padding')
          ? null
          : padding?.merge(other.padding) ?? other.padding,
      borders: borders?.merge(other.borders) ?? other.borders,
      borderRadius: other.borderRadius ?? borderRadius,
      borderRadiusPercent: other.borderRadiusPercent ?? borderRadiusPercent,
      borderRadiusGeometry: other.borderRadiusGeometry ?? borderRadiusGeometry,
      width: other.width ?? width,
      minWidth: other.minWidth ?? minWidth,
      maxWidth: other.maxWidth ?? maxWidth,
      height: other.height ?? height,
      minHeight: other.minHeight ?? minHeight,
      maxHeight: other.maxHeight ?? maxHeight,
      opacity: other.opacity ?? opacity,
      overflowHidden: other.overflowHidden ?? overflowHidden,
      textOverflow: other.textOverflow ?? textOverflow,
      objectFit: other.objectFit ?? objectFit,
      verticalAlign: other.verticalAlign ?? verticalAlign,
      listStyleType: other.listStyleType ?? listStyleType,
      listStylePosition: other.listStylePosition ?? listStylePosition,
      listStyleImage: other.listStyleImage ?? listStyleImage,
      float: other.resets.contains('float') ? null : other.float ?? float,
      tableLayoutFixed: other.tableLayoutFixed ?? tableLayoutFixed,
      borderSpacingH: other.borderSpacingH ?? borderSpacingH,
      borderSpacingV: other.borderSpacingV ?? borderSpacingV,
      borderCollapse: other.borderCollapse ?? borderCollapse,
      boxSizing: other.boxSizing ?? boxSizing,
    );
  }

  /// [backgroundLayers] cascaded with [other]'s. A legacy-only image in
  /// [other] ([backgroundImage] without layer images) or a
  /// `background-image` reset replaces the layer images too.
  CssBackgroundLayers? _mergeBackgroundLayers(HtmlStyle other) {
    var layers = backgroundLayers;
    if (layers?.images != null &&
        (other.resets.contains('background-image') ||
            (other.backgroundImage != null &&
                other.backgroundLayers?.images == null))) {
      layers = layers!.withImages(null);
    }
    final merged =
        layers?.merge(other.backgroundLayers) ?? other.backgroundLayers;
    return merged == null || merged.isEmpty ? null : merged;
  }

  /// Projects the text-affecting properties into a Flutter [TextStyle].
  ///
  /// The decorations are [decorationsForText]. A [TextStyle] has one
  /// decoration colour, style and thickness, so when the decorating boxes
  /// disagree the lines take those of the innermost one (Chrome draws each
  /// box's lines in its own colour).
  TextStyle toTextStyle() {
    final families = _resolvedFontFamilies();
    final decorations = decorationsForText;
    final innermost = decorations?.last;
    final thickness = innermost?.thickness;
    final hidden = visibilityHidden == true;
    return TextStyle(
      // CSS inheritance has already been resolved in HtmlStyle. Inheriting a
      // second time from Flutter would reintroduce theme height/letter spacing
      // after CSS explicitly reset them to normal.
      inherit: false,
      color: visibilityHidden == true ? const Color(0x00000000) : color,
      backgroundColor: visibilityHidden == true
          ? const Color(0x00000000)
          : backgroundColor,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      fontFamily: families?.isNotEmpty == true ? families!.first : null,
      fontFamilyFallback: (families != null && families.length > 1)
          ? families.sublist(1)
          : families == null && appFontFamilyFallback?.isNotEmpty == true
          ? appFontFamilyFallback
          : null,
      decoration: decorations == null
          ? TextDecoration.none
          : decorations.length == 1
          ? innermost!.line
          : TextDecoration.combine([
              for (final decoration in decorations) decoration.line,
            ]),
      decorationColor: hidden
          ? const Color(0x00000000)
          : innermost?.color ?? (innermost == null ? null : color),
      decorationStyle: innermost?.style,
      // Flutter scales the font's own stroke; Skia falls back to a stroke
      // of fontSize / 14 for fonts without underline metrics.
      decorationThickness: thickness == null || resolvedFontSize <= 0
          ? null
          : thickness / (resolvedFontSize / 14),
      locale: locale,
      // An absolute px line-height resolves against THIS element's font size
      // (so an inherited fixed line-height isn't scaled by a child's larger
      // font); otherwise use the unitless/percent multiplier.
      height: flutterLineHeight(
        lineHeightPx != null && resolvedFontSize > 0
            ? lineHeightPx! / resolvedFontSize
            : lineHeight,
      ),
      letterSpacing: letterSpacing,
      wordSpacing: wordSpacing,
      shadows: hidden || textShadows == null || textShadows!.isEmpty
          ? null
          : textShadows,
      fontFeatures: fontFeatures,
    );
  }

  /// The OpenType features of [fontVariantCaps] and [fontVariantNumeric],
  /// or null when both are `normal`.
  List<FontFeature>? get fontFeatures {
    final caps = fontVariantCaps;
    final numeric = fontVariantNumeric;
    if ((caps == null || caps == CssFontVariantCaps.normal) &&
        (numeric == null || numeric.isNormal)) {
      return null;
    }
    return [
      ...switch (caps) {
        CssFontVariantCaps.smallCaps => const [FontFeature.enable('smcp')],
        CssFontVariantCaps.allSmallCaps => const [
          FontFeature.enable('smcp'),
          FontFeature.enable('c2sc'),
        ],
        CssFontVariantCaps.petiteCaps => const [FontFeature.enable('pcap')],
        CssFontVariantCaps.allPetiteCaps => const [
          FontFeature.enable('pcap'),
          FontFeature.enable('c2pc'),
        ],
        CssFontVariantCaps.unicase => const [FontFeature.enable('unic')],
        CssFontVariantCaps.titlingCaps => const [FontFeature.enable('titl')],
        CssFontVariantCaps.normal || null => const <FontFeature>[],
      },
      if (numeric != null) ...[
        if (numeric.figure == CssNumericFigure.lining)
          const FontFeature.enable('lnum'),
        if (numeric.figure == CssNumericFigure.oldstyle)
          const FontFeature.enable('onum'),
        if (numeric.spacing == CssNumericSpacing.proportional)
          const FontFeature.enable('pnum'),
        if (numeric.spacing == CssNumericSpacing.tabular)
          const FontFeature.enable('tnum'),
        if (numeric.fraction == CssNumericFraction.diagonal)
          const FontFeature.enable('frac'),
        if (numeric.fraction == CssNumericFraction.stacked)
          const FontFeature.enable('afrc'),
        if (numeric.ordinal) const FontFeature.enable('ordn'),
        if (numeric.slashedZero) const FontFeature.enable('zero'),
      ],
    ];
  }

  double get resolvedFontSize => fontSize ?? 14.0;

  List<String>? _resolvedFontFamilies() {
    final families = fontFamilies;
    if (families == null) return null;
    // Family names are opaque: "sans-serif-Bold" is not a generic family,
    // and a fallback containing "Bold" cannot override CSS font-weight.
    // Resolve CSS generics and browser aliases before adding emoji fonts.
    // Otherwise CoreText can pick emoji glyphs for spaces and digits on iOS.
    final platform = defaultTargetPlatform;
    final apple =
        platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    String systemFont() => switch (platform) {
      TargetPlatform.iOS || TargetPlatform.macOS =>
        resolvedFontSize < 20
            ? 'CupertinoSystemText'
            : 'CupertinoSystemDisplay',
      TargetPlatform.windows => 'Segoe UI',
      TargetPlatform.linux => 'DejaVu Sans',
      TargetPlatform.android || TargetPlatform.fuchsia => 'Roboto',
    };
    String generic(String family) => switch ((platform, family)) {
      (_, 'system-ui' || '-apple-system' || 'blinkmacsystemfont') =>
        systemFont(),
      (_, 'serif') when apple => 'Times New Roman',
      (_, 'sans-serif') when apple => 'Helvetica',
      (_, 'monospace') when apple => 'Courier',
      (TargetPlatform.windows, 'serif') => 'Times New Roman',
      (TargetPlatform.windows, 'sans-serif') => 'Arial',
      (TargetPlatform.windows, 'monospace') => 'Courier New',
      (TargetPlatform.linux, 'serif') => 'DejaVu Serif',
      (TargetPlatform.linux, 'sans-serif') => 'DejaVu Sans',
      (TargetPlatform.linux, 'monospace') => 'DejaVu Sans Mono',
      _ => family,
    };
    const systemAliases = {'system-ui', '-apple-system', 'blinkmacsystemfont'};
    const generics = {
      'serif',
      'sans-serif',
      'monospace',
      'cursive',
      'fantasy',
      ...systemAliases,
    };
    final familiesWithFallback = [
      ...families,
      if (!families.any((family) => generics.contains(family.toLowerCase())))
        fallbackFontFamily ?? 'serif',
    ];
    final appFallback = appFontFamilyFallback ?? const <String>[];
    return <String>{
      for (final family in familiesWithFallback) ...[
        ...?registeredFontFamilies?[family.toLowerCase()],
        generics.contains(family.toLowerCase())
            ? generic(family.toLowerCase())
            : family,
        // Keep a concrete text fallback even when a system-font proxy is not
        // available in the embedder. Emoji must never supply Latin spacing.
        if (apple && systemAliases.contains(family.toLowerCase())) 'Helvetica',
        // Helvetica is commonly the only family on email headings. Platforms
        // without it need a metrically similar sans face before the default
        // text and emoji fallbacks, while an installed custom font still wins.
        if (!apple && family.toLowerCase() == 'helvetica')
          generic('sans-serif'),
      ],
      // The app's bundled fonts (emoji, CJK, brand) before the platform's
      // colour emoji names.
      ...appFallback,
      // Keep color glyph fallback available after an explicit CSS family list.
      // Test embedders and desktop font collections need these concrete names.
      'Apple Color Emoji',
      'Segoe UI Emoji',
      'Noto Color Emoji',
    }.toList();
  }
}

/// The inherited properties of an [HtmlStyle.inheritedOnly] style, compared
/// by value (lists element by element).
@immutable
final class _InheritedKey {
  _InheritedKey(HtmlStyle s)
    : _values = [
        (s.resets.toList()..sort()).join(','),
        s.color,
        s.fontSize,
        s.fontWeight,
        s.fontStyle,
        s.fallbackFontFamily,
        s.appFontFamilyFallback?.join(','),
        s.registeredFontFamilies,
        s.fontVariantCaps,
        s.fontVariantNumeric,
        s.fontStretch,
        s.locale,
        s.lineHeight,
        s.lineHeightPx,
        s.letterSpacing,
        s.wordSpacing,
        s.textShadows?.join('|'),
        s.textIndent,
        s.textAlign,
        s.logicalTextAlign,
        s.legacyTextAlign,
        s.textTransform,
        s.whiteSpace,
        s.tabSize,
        s.wordBreak,
        s.overflowWrap,
        s.visibilityHidden,
        s.pointerEventsNone,
        s.textDirection,
        s.listStyleType,
        s.listStylePosition,
        s.listStyleImage,
      ],
      _families = s.fontFamilies,
      _decorations = s.propagatedDecorations;

  final List<Object?> _values;
  final List<String>? _families;
  final List<HtmlTextDecoration>? _decorations;

  @override
  late final int hashCode = Object.hash(
    Object.hashAll(_values),
    _families == null ? null : Object.hashAll(_families),
    _decorations == null ? null : Object.hashAll(_decorations),
  );

  @override
  bool operator ==(Object other) =>
      other is _InheritedKey &&
      other.hashCode == hashCode &&
      listEquals(other._values, _values) &&
      listEquals(other._families, _families) &&
      listEquals(other._decorations, _decorations);
}

/// [height], a CSS line-height multiplier, as a Flutter `TextStyle.height`.
///
/// The text engine treats a height of exactly 0 as unset (the font's own
/// line height), but CSS `line-height: 0` makes zero-height line boxes
/// whose glyphs overflow them; a tiny positive multiplier does that.
double? flutterLineHeight(double? height) =>
    height == null || height > 0 ? height : (height == 0 ? 1e-3 : null);

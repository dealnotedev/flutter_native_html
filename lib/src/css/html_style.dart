import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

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
}

/// CSS `text-transform` values.
enum CssTextTransform { none, uppercase, lowercase, capitalize }

enum CssWhiteSpace { normal, nowrap, pre, preWrap, preLine }

enum CssWordBreak { normal, breakAll, breakWord, keepAll }

enum CssOverflowWrap { normal, anywhere, breakWord }

enum CssBoxSizing { contentBox, borderBox }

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

  /// `groove`, painted as a solid line until 3D shading is implemented.
  groove,

  /// `ridge`, painted as a solid line until 3D shading is implemented.
  ridge,

  /// `inset`, painted as a solid line until 3D shading is implemented.
  inset,

  /// `outset`, painted as a solid line until 3D shading is implemented.
  outset;

  /// Whether a side of this style is painted as one solid line: [solid]
  /// and, for now, the 3D styles.
  bool get paintsSolid =>
      this == solid ||
      this == groove ||
      this == ridge ||
      this == inset ||
      this == outset;

  /// Whether a side of this style draws nothing ([none] or [hidden]).
  bool get isNone => this == none || this == hidden;
}

/// CSS `font-variant-caps` values. Parsed into [HtmlStyle.fontVariantCaps];
/// not yet rendered.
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

/// A computed `font-variant-numeric` value. Parsed into
/// [HtmlStyle.fontVariantNumeric]; not yet rendered.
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
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.fontFamilies,
    this.fallbackFontFamily,
    this.fontVariantCaps,
    this.fontVariantNumeric,
    this.fontStretch,
    this.textDecoration,
    this.textDecorationColor,
    this.lineHeight,
    this.lineHeightPx,
    this.letterSpacing,
    this.textAlign,
    this.legacyTextAlign,
    this.blockAlign,
    this.cellTextAlign,
    this.textTransform,
    this.whiteSpace,
    this.wordBreak,
    this.overflowWrap,
    this.visibilityHidden,
    this.pointerEventsNone,
    this.textDirection,
    this.anchorColor,
    this.display,
    this.alignItems,
    this.justifyContent,
    this.flexDirection,
    this.flexWrap,
    this.flexBasis,
    this.flexGrow,
    this.flexShrink,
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

  /// The computed `font-variant-caps` (also set by `font-variant` and the
  /// `font` shorthand). Parsed and inherited; not yet rendered.
  final CssFontVariantCaps? fontVariantCaps;

  /// The computed `font-variant-numeric` (also set by `font-variant`).
  /// Parsed and inherited; not yet rendered.
  final CssFontVariantNumeric? fontVariantNumeric;

  /// The computed `font-stretch` as a percentage (100 is `normal`). Parsed
  /// and inherited; not yet rendered.
  final double? fontStretch;
  final TextDecoration? textDecoration;
  final Color? textDecorationColor;
  final double? lineHeight; // multiplier (CSS unitless / percent line-height)
  final double? lineHeightPx; // absolute line-height in px (inherited as-is)
  final double? letterSpacing;
  final TextAlign? textAlign;

  /// HTML alignment hints inherit through blocks, but reset at a table.
  /// Authored CSS text-align continues to inherit into table cells.
  final bool? legacyTextAlign;

  final CssTextTransform? textTransform;
  final CssWhiteSpace? whiteSpace;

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
  // The enclosing `<a>`'s colour, propagated to descendants so a block inside a
  // link (e.g. a `<p>` with `p{color:#666}`) still shows the link colour, as
  // email clients render it. Overrides author element rules, not inline colour.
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
  final String? listStyleType;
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

  static const HtmlStyle empty = HtmlStyle();

  static final _inheritedStyles = Expando<HtmlStyle>();

  /// Returns a cached copy carrying only inherited CSS properties. Box
  /// properties are dropped so they don't leak down the tree.
  HtmlStyle inheritedOnly() => _inheritedStyles[this] ??= HtmlStyle(
    resets: {
      if (resets.contains('line-height')) 'line-height',
      if (resets.contains('letter-spacing')) 'letter-spacing',
    },
    color: color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    fontStyle: fontStyle,
    fontFamilies: fontFamilies,
    fallbackFontFamily: fallbackFontFamily,
    fontVariantCaps: fontVariantCaps,
    fontVariantNumeric: fontVariantNumeric,
    fontStretch: fontStretch,
    textDecoration: textDecoration,
    textDecorationColor: textDecorationColor,
    lineHeight: lineHeight,
    lineHeightPx: lineHeightPx,
    letterSpacing: letterSpacing,
    textAlign: textAlign,
    legacyTextAlign: legacyTextAlign,
    textTransform: textTransform,
    whiteSpace: whiteSpace,
    wordBreak: wordBreak,
    overflowWrap: overflowWrap,
    visibilityHidden: visibilityHidden,
    pointerEventsNone: pointerEventsNone,
    textDirection: textDirection,
    anchorColor: anchorColor,
    listStyleType: listStyleType,
  );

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
      fontSize: other.fontSize ?? fontSize,
      fontWeight: other.fontWeight ?? fontWeight,
      fontStyle: other.fontStyle ?? fontStyle,
      fontFamilies: other.fontFamilies ?? fontFamilies,
      fallbackFontFamily: other.fallbackFontFamily ?? fallbackFontFamily,
      fontVariantCaps: other.fontVariantCaps ?? fontVariantCaps,
      fontVariantNumeric: other.fontVariantNumeric ?? fontVariantNumeric,
      fontStretch: other.fontStretch ?? fontStretch,
      textDecoration: other.textDecoration ?? textDecoration,
      textDecorationColor: other.textDecorationColor ?? textDecorationColor,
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
      textAlign: other.textAlign ?? textAlign,
      legacyTextAlign: other.textAlign != null
          ? other.legacyTextAlign ?? false
          : other.legacyTextAlign ?? legacyTextAlign,
      blockAlign: other.blockAlign ?? blockAlign,
      cellTextAlign: other.cellTextAlign ?? cellTextAlign,
      textTransform: other.textTransform ?? textTransform,
      whiteSpace: other.whiteSpace ?? whiteSpace,
      wordBreak: other.wordBreak ?? wordBreak,
      overflowWrap: other.overflowWrap ?? overflowWrap,
      visibilityHidden: other.visibilityHidden ?? visibilityHidden,
      pointerEventsNone: other.pointerEventsNone ?? pointerEventsNone,
      textDirection: other.textDirection ?? textDirection,
      anchorColor: other.anchorColor ?? anchorColor,
      display: other.display ?? display,
      alignItems: other.alignItems ?? alignItems,
      justifyContent: other.justifyContent ?? justifyContent,
      flexDirection: other.flexDirection ?? flexDirection,
      flexWrap: other.flexWrap ?? flexWrap,
      flexBasis: other.flexBasis ?? flexBasis,
      flexGrow: other.flexGrow ?? flexGrow,
      flexShrink: other.flexShrink ?? flexShrink,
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
      float: other.resets.contains('float') ? null : other.float ?? float,
      tableLayoutFixed: other.tableLayoutFixed ?? tableLayoutFixed,
      borderSpacingH: other.borderSpacingH ?? borderSpacingH,
      borderSpacingV: other.borderSpacingV ?? borderSpacingV,
      borderCollapse: other.borderCollapse ?? borderCollapse,
      boxSizing: other.boxSizing ?? boxSizing,
    );
  }

  /// Projects the text-affecting properties into a Flutter [TextStyle].
  TextStyle toTextStyle() {
    final families = _resolvedFontFamilies();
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
          : null,
      decoration: textDecoration,
      decorationColor: visibilityHidden == true
          ? const Color(0x00000000)
          : textDecorationColor ?? (textDecoration == null ? null : color),
      // An absolute px line-height resolves against THIS element's font size
      // (so an inherited fixed line-height isn't scaled by a child's larger
      // font); otherwise use the unitless/percent multiplier.
      height: lineHeightPx != null && resolvedFontSize > 0
          ? lineHeightPx! / resolvedFontSize
          : lineHeight,
      letterSpacing: letterSpacing,
    );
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
    return <String>{
      for (final family in familiesWithFallback) ...[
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
      // Keep color glyph fallback available after an explicit CSS family list.
      // Test embedders and desktop font collections need these concrete names.
      'Apple Color Emoji',
      'Segoe UI Emoji',
      'Noto Color Emoji',
    }.toList();
  }
}

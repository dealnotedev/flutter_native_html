import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'css_background_parser.dart';
import 'css_background_values.dart';
import 'css_color.dart';
import 'css_declaration_expander.dart';
import 'css_flex_values.dart';
import 'css_length.dart';
import 'css_math.dart';
import 'css_property_registry.dart';
import 'css_tokenizer.dart';
import 'css_values.dart';
import 'html_style.dart';

/// Translates cascaded CSS declarations (`property -> value`, longhands as
/// the parser expanded them) into a typed [HtmlStyle] holding computed
/// values. Properties the renderer does not model are ignored.
///
/// Font-relative and viewport lengths are computed here: the font size
/// against [map]'s `parentFontSize`, `rem` against the root element's font
/// size, viewport units against the viewport, and `line-height`,
/// `letter-spacing` and border widths against the element's own final font
/// size. Box lengths (margin, padding, sizes) keep `em` and percentages,
/// which handlers resolve against the element's font size and containing
/// block; a math function keeps only its percentage part.
///
/// The CSS-wide keywords work for every property: `inherit` copies the
/// parent's computed value, `initial` uses the registry's initial value,
/// `unset` is one of the two depending on whether the property inherits,
/// and `revert`/`revert-layer` leave the user-agent and presentational
/// value in place.
class CssDeclarationMapper {
  const CssDeclarationMapper._();

  /// Maps [decls] to a style. [parentFontSize] sizes `em` font sizes and
  /// percentages; [rootFontSize] is the root element's font size (for
  /// `rem`); [mediumFontSize] is the size of the `medium` keyword (the
  /// renderer's default text size), which the other absolute keywords
  /// scale. [resolveParentStyle] gives the parent's computed style for
  /// `inherit`. [colorScheme] chooses light or dark system colours; it is
  /// called only when a system colour is used.
  /// `list-style-type`: a counter style name, lower case, or a string
  /// marker kept in double quotes so that it never reads as a name
  /// (`'disc'` is a marker that reads "disc", not a bullet).
  static String? _listStyleType(String value) {
    final component = CssValues.single(value);
    if (component is CssStringToken) return '"${component.value}"';
    return CssValues.listStyleType(value);
  }

  /// `list-style-image`: `none` or the URL of a `url()` image.
  static String? _listStyleImage(String value) {
    if (CssValues.keyword(value) == 'none') return 'none';
    final component = CssValues.single(value);
    return component == null ? null : CssValues.url(component);
  }

  /// A `flex-grow`/`flex-shrink` factor, clamped like a math function: any
  /// non-negative number is valid, and a huge factor still means "all of
  /// it" without overflowing the sums of scaled factors flex layout forms.
  static double? _flexFactor(String value) {
    final factor = CssValues.numberOf(value, min: 0);
    return factor == null
        ? null
        : math.min(factor, CssMathExpression.maxMagnitude);
  }

  static HtmlStyle map(
    Map<String, String> decls, {
    required double parentFontSize,
    required double rootFontSize,
    required HtmlStyle? Function() resolveParentStyle,
    double? elementFontSize,
    List<String>? inheritedFontFamilies,
    Color? inheritedColor,
    FontWeight? inheritedFontWeight,
    Color? elementColor,
    CssBorders? baseBorders,
    double mediumFontSize = 16,
    double? viewportWidth,
    double? viewportHeight,
    Brightness Function()? colorScheme,
  }) {
    if (decls.isEmpty) return HtmlStyle.empty;
    // Direct callers may pass shorthands; parsed declarations never do.
    if (decls.keys.any(_isShorthand)) decls = _expandShorthands(decls);

    late final parentStyle = resolveParentStyle();
    late final scheme = colorScheme?.call() ?? Brightness.light;
    Color? parseColor(String value, Color? current) {
      final color = CssColor.tryParse(value, currentColor: current);
      if (color == null || !_mentionsSystemColor(value)) return color;
      return CssColor.tryParse(
        value,
        currentColor: current,
        colorScheme: scheme,
      );
    }

    Color? color;
    Color? backgroundColor;
    String? backgroundColorRaw;
    String? gradientSurfaceRaw;
    String? backgroundPositionXRaw;
    String? backgroundPositionYRaw;
    String? backgroundImage;
    String? backgroundPositionValue;
    ({Alignment alignment, Offset offset})? inheritedBackgroundPosition;
    String? backgroundSizeRaw;
    String? backgroundSize;
    CssBackgroundRepeat? backgroundRepeat;
    // Background layer lists: the CSS text (computed once the final font
    // size and colour are known), or the parent's list for `inherit`.
    String? backgroundImagesRaw;
    String? backgroundRepeatsRaw;
    String? backgroundOriginsRaw;
    String? backgroundClipsRaw;
    List<CssImage?>? layerImages;
    List<CssBackgroundPosition>? layerPositions;
    List<CssBackgroundSize>? layerSizes;
    List<CssBackgroundRepeatStyle>? layerRepeats;
    List<CssBackgroundBox>? layerOrigins;
    List<CssBackgroundBox>? layerClips;
    String? boxShadowRaw;
    List<CssBoxShadow>? boxShadows;
    var outlineSet = false;
    CssBorderStyle? outlineStyle;
    CssLength? outlineWidth;
    double? outlineWidthPx;
    String? outlineColorRaw;
    Color? outlineColorValue;
    CssLength? outlineOffset;
    double? outlineOffsetPx;
    double? fontSize;
    String? fontSizeRaw;
    FontWeight? fontWeight;
    String? fontWeightRaw;
    FontStyle? fontStyle;
    List<String>? fontFamilies;
    CssFontVariantCaps? fontVariantCaps;
    CssFontVariantNumeric? fontVariantNumeric;
    double? fontStretch;
    TextDecoration? textDecoration;
    Color? textDecorationColor;
    String? textDecorationColorRaw;
    double? lineHeight;
    double? lineHeightPx;
    CssLength? lineHeightLength;
    double? letterSpacing;
    CssLength? letterSpacingLength;
    double? wordSpacing;
    CssLength? wordSpacingLength;
    List<Shadow>? textShadows;
    String? textShadowRaw;
    CssTextIndent? textIndent;
    String? textIndentRaw;
    TextAlign? textAlign;
    CssTextTransform? textTransform;
    CssDisplay? display;
    CrossAxisAlignment? alignItems;
    MainAxisAlignment? justifyContent;
    Axis? flexDirection;
    bool? flexWrap;
    CssLength? flexBasis;
    double? flexGrow;
    double? flexShrink;
    var flexbox = const CssFlexbox();
    CssEdges? margin;
    CssEdges? padding;
    final corners = <String, (CssLength, CssLength)>{};
    CssLength? width;
    CssLength? minWidth;
    CssLength? maxWidth;
    CssLength? height;
    CssLength? minHeight;
    CssLength? maxHeight;
    double? opacity;
    bool? overflowHidden;
    String? textOverflow;
    BoxFit? objectFit;
    String? verticalAlign;
    TextDirection? textDirection;
    CssWhiteSpace? whiteSpace;
    CssTabSize? tabSize;
    CssWordBreak? wordBreak;
    CssOverflowWrap? overflowWrap;
    bool? visibilityHidden;
    bool? pointerEventsNone;
    String? listStyleType;
    CssListStylePosition? listStylePosition;
    String? listStyleImage;
    String? float;
    bool? tableLayoutFixed;
    double? borderSpacingH;
    double? borderSpacingV;
    bool? borderCollapse;
    CssBoxSizing? boxSizing;
    final resets = <String>{};
    // Per side: the width (a length, or px when inherited), style and colour
    // (CSS text, or a colour when inherited).
    final borderParts = <String, _BorderPart>{};

    CssLength? box(String value, {bool negative = true}) {
      final component = CssValues.single(value);
      if (component == null) return null;
      final length = negative
          ? CssLength.fromComponent(component)
          : CssValues.length(component, negative: false) ??
                (CssValues.ident(component) == 'auto' ? CssLength.auto : null);
      if (length == null) return null;
      if (!length.isCalc && length.value.abs() > 1000000) return null;
      return length;
    }

    CssLength? sizing(String value, {bool none = false}) {
      final keyword = CssValues.keyword(value);
      // An intrinsic sizing keyword is `auto` (`none`) here, over a
      // presentational `width`; the layout sizes the box from it.
      if (keyword == 'auto' ||
          (none && keyword == 'none') ||
          CssValues.sizingKeyword(value) != null) {
        return CssLength.auto;
      }
      return box(value, negative: false);
    }

    CssEdges edge(String side, CssLength? length) => switch (side) {
      'top' => CssEdges(top: length),
      'right' => CssEdges(right: length),
      'bottom' => CssEdges(bottom: length),
      _ => CssEdges(left: length),
    };

    // Inherits the parent's computed value of [property].
    void inherit(String property) {
      final parent = parentStyle;
      // A length inherits as computed: `em` is the parent's, not this
      // element's.
      CssLength? computedLength(CssLength? length) => switch (length) {
        CssLength(unit: CssLengthUnit.em, :final value) => CssLength(
          value * (parent?.resolvedFontSize ?? parentFontSize),
          CssLengthUnit.px,
        ),
        _ => length,
      };
      CssEdges? parentEdges(CssEdges? edges, String side) {
        final length = switch (side) {
          'top' => edges?.top,
          'right' => edges?.right,
          'bottom' => edges?.bottom,
          _ => edges?.left,
        };
        return edge(side, computedLength(length) ?? CssLength.zero);
      }

      if (CssFlexValues.inherit(flexbox, property, parent?.flexbox)
          case final inherited?) {
        flexbox = inherited;
      }
      CssBorderSide? parentSide(String side) => switch (side) {
        'top' => parent?.borders?.top,
        'right' => parent?.borders?.right,
        'bottom' => parent?.borders?.bottom,
        _ => parent?.borders?.left,
      };
      final borderMatch = _borderLonghand.firstMatch(property);
      if (borderMatch != null) {
        final side = borderMatch.group(1)!;
        final source = parentSide(side);
        final part = borderParts[side] ??= _BorderPart();
        switch (borderMatch.group(2)) {
          case 'width':
            part.widthPx = source?.width ?? 0;
          case 'style':
            part.style = source?.style ?? CssBorderStyle.none;
          case 'color':
            part.colorValue = source?.color ?? inheritedColor;
        }
        return;
      }
      final cornerMatch = _cornerLonghand.firstMatch(property);
      if (cornerMatch != null) {
        final radius = _parentCorner(parent, cornerMatch.group(1)!);
        if (radius != null) corners[cornerMatch.group(1)!] = radius;
        return;
      }
      switch (property) {
        case 'color':
          color = inheritedColor ?? parent?.color ?? const Color(0xff000000);
        case 'background-color':
          if (parent?.backgroundColor case final inherited?) {
            backgroundColor = inherited;
            backgroundColorRaw = null;
            resets.remove('background-color');
          } else {
            resets.add('background-color');
          }
        case 'background-image':
          layerImages = parent?.backgroundLayers?.images;
          backgroundImagesRaw = null;
          if (parent?.backgroundImage case final inherited?) {
            backgroundImage = inherited;
            resets.remove('background-image');
          } else {
            resets.add('background-image');
          }
        case 'background-origin':
          layerOrigins =
              parent?.backgroundLayers?.origins ??
              const [CssBackgroundBox.paddingBox];
          backgroundOriginsRaw = null;
        case 'background-clip':
          layerClips =
              parent?.backgroundLayers?.clips ??
              const [CssBackgroundBox.borderBox];
          backgroundClipsRaw = null;
        case 'box-shadow':
          boxShadows = parent?.boxShadows ?? const [];
          boxShadowRaw = null;
        case 'outline-style':
          outlineSet = true;
          outlineStyle = parent?.outline?.style ?? CssBorderStyle.none;
        case 'outline-width':
          outlineSet = true;
          outlineWidth = null;
          outlineWidthPx = parent?.outline?.width ?? 3;
        case 'outline-color':
          outlineSet = true;
          outlineColorRaw = null;
          outlineColorValue = parent?.outline?.color;
        case 'outline-offset':
          outlineSet = true;
          outlineOffset = null;
          outlineOffsetPx = parent?.outline?.offset ?? 0;
        case 'background-position':
          layerPositions = parent?.backgroundLayers?.positions;
          final alignment = parent?.backgroundPosition;
          if (alignment != null) {
            inheritedBackgroundPosition = (
              alignment: alignment,
              offset: Offset(
                parent?.backgroundPositionX ?? 0,
                parent?.backgroundPositionY ?? 0,
              ),
            );
          }
        case 'background-size':
          backgroundSize = parent?.backgroundSize;
          layerSizes = parent?.backgroundLayers?.sizes;
        case 'background-repeat':
          backgroundRepeat =
              parent?.backgroundRepeat ?? CssBackgroundRepeat.repeat;
          layerRepeats = parent?.backgroundLayers?.repeats;
          backgroundRepeatsRaw = null;
        case 'font-size':
          fontSize = parentFontSize;
        case 'font-weight':
          fontWeight = inheritedFontWeight ?? FontWeight.normal;
        case 'font-style':
          fontStyle = parent?.fontStyle ?? FontStyle.normal;
        case 'font-family':
          fontFamilies = inheritedFontFamilies ?? const [];
        case 'font-variant-caps':
          fontVariantCaps =
              parent?.fontVariantCaps ?? CssFontVariantCaps.normal;
        case 'font-variant-numeric':
          fontVariantNumeric =
              parent?.fontVariantNumeric ?? CssFontVariantNumeric.normal;
        case 'font-stretch':
          fontStretch = parent?.fontStretch ?? 100;
        case 'line-height':
          lineHeightLength = null;
          lineHeight = parent?.lineHeight;
          lineHeightPx = parent?.lineHeightPx;
          if (lineHeight == null && lineHeightPx == null) {
            resets.add('line-height');
          } else {
            resets.remove('line-height');
          }
        case 'letter-spacing':
          letterSpacingLength = null;
          letterSpacing = parent?.letterSpacing;
          if (letterSpacing == null) {
            resets.add('letter-spacing');
          } else {
            resets.remove('letter-spacing');
          }
        case 'word-spacing':
          wordSpacingLength = null;
          wordSpacing = parent?.wordSpacing ?? 0;
        case 'text-shadow':
          textShadowRaw = null;
          textShadows = parent?.textShadows ?? const [];
        case 'text-indent':
          textIndentRaw = null;
          textIndent = parent?.textIndent ?? CssTextIndent.zero;
        case 'text-align':
          textAlign = parent?.textAlign ?? TextAlign.left;
        case 'text-transform':
          textTransform = parent?.textTransform ?? CssTextTransform.none;
        case 'text-decoration-line':
          textDecoration = parent?.textDecoration ?? TextDecoration.none;
        case 'text-decoration-color':
          textDecorationColor = parent?.textDecorationColor;
          textDecorationColorRaw = null;
        case 'text-overflow':
          textOverflow = parent?.textOverflow ?? 'clip';
        case 'white-space':
          whiteSpace = parent?.whiteSpace ?? CssWhiteSpace.normal;
        case 'tab-size':
          tabSize = parent?.tabSize ?? const CssTabSize.spaces(8);
        case 'word-break':
          wordBreak = parent?.wordBreak ?? CssWordBreak.normal;
        case 'overflow-wrap':
          overflowWrap = parent?.overflowWrap ?? CssOverflowWrap.normal;
        case 'direction':
          textDirection = parent?.textDirection ?? TextDirection.ltr;
        case 'vertical-align':
          verticalAlign = parent?.verticalAlign ?? 'baseline';
        case 'visibility':
          visibilityHidden = parent?.visibilityHidden ?? false;
        case 'pointer-events':
          pointerEventsNone = parent?.pointerEventsNone ?? false;
        case 'list-style-type':
          listStyleType = parent?.listStyleType ?? 'disc';
        case 'list-style-position':
          listStylePosition =
              parent?.listStylePosition ?? CssListStylePosition.outside;
        case 'list-style-image':
          listStyleImage = parent?.listStyleImage ?? 'none';
        case 'display':
          display = parent?.display ?? CssDisplay.inline;
        case 'box-sizing':
          boxSizing = parent?.boxSizing ?? CssBoxSizing.contentBox;
        case 'width':
          width = computedLength(parent?.width) ?? CssLength.auto;
        case 'height':
          height = computedLength(parent?.height) ?? CssLength.auto;
        case 'min-width':
          minWidth = computedLength(parent?.minWidth) ?? CssLength.auto;
        case 'min-height':
          minHeight = computedLength(parent?.minHeight) ?? CssLength.auto;
        case 'max-width':
          maxWidth = computedLength(parent?.maxWidth) ?? CssLength.auto;
        case 'max-height':
          maxHeight = computedLength(parent?.maxHeight) ?? CssLength.auto;
        case 'flex-basis':
          flexBasis = computedLength(parent?.flexBasis) ?? CssLength.auto;
        case 'flex-grow':
          flexGrow = parent?.flexGrow ?? 0;
        case 'flex-shrink':
          flexShrink = parent?.flexShrink ?? 1;
        case 'flex-direction':
          flexDirection = parent?.flexDirection ?? Axis.horizontal;
        case 'flex-wrap':
          flexWrap = parent?.flexWrap ?? false;
        case 'align-items':
          alignItems = parent?.alignItems ?? CrossAxisAlignment.stretch;
        case 'justify-content':
          justifyContent = parent?.justifyContent ?? MainAxisAlignment.start;
        case 'margin-top' || 'margin-right' || 'margin-bottom' || 'margin-left':
          margin = (margin ?? const CssEdges()).merge(
            parentEdges(parent?.margin, property.substring(7)),
          );
        case 'padding-top' ||
            'padding-right' ||
            'padding-bottom' ||
            'padding-left':
          padding = (padding ?? const CssEdges()).merge(
            parentEdges(parent?.padding, property.substring(8)),
          );
        case 'opacity':
          opacity = parent?.opacity ?? 1;
        case 'overflow-x' || 'overflow-y':
          overflowHidden = parent?.overflowHidden ?? false;
        case 'object-fit':
          objectFit = parent?.objectFit ?? BoxFit.fill;
        case 'float':
          if (parent?.float case final inherited?) {
            float = inherited;
          } else {
            resets.add('float');
          }
        case 'table-layout':
          tableLayoutFixed = parent?.tableLayoutFixed ?? false;
        case 'border-collapse':
          borderCollapse = parent?.borderCollapse ?? false;
        case 'border-spacing':
          borderSpacingH = parent?.borderSpacingH ?? 0;
          borderSpacingV = parent?.borderSpacingV ?? 0;
      }
    }

    void apply(String prop, String value) {
      final border = _borderLonghand.firstMatch(prop);
      if (border != null) {
        final part = borderParts[border.group(1)!] ??= _BorderPart();
        switch (border.group(2)) {
          case 'width':
            part.width = CssValues.borderWidthOf(value);
            part.widthPx = null;
          case 'style':
            part.style = CssValues.borderStyle(value);
          case 'color':
            part.colorText = value;
            part.colorValue = null;
        }
        return;
      }
      final corner = _cornerLonghand.firstMatch(prop);
      if (corner != null) {
        final radius = CssValues.cornerRadius(value);
        if (radius != null) corners[corner.group(1)!] = radius;
        return;
      }
      // The flexbox values (and the flex container kind of `display`); the
      // legacy fields of the older properties are set below as well.
      if (CssFlexValues.apply(flexbox, prop, value) case final flex?) {
        flexbox = flex;
      }
      switch (prop) {
        case 'color':
          color = parseColor(value, inheritedColor) ?? color;
        case 'background-color':
          backgroundColorRaw = value;
          resets.remove('background-color');
        case CssDeclarationExpander.gradientSurfaceProperty:
          gradientSurfaceRaw = value;
        case 'background-image':
          backgroundImagesRaw = value;
          layerImages = null;
          // The legacy single image is the first layer that has one: its
          // URL, or the gradient's CSS text.
          String? first;
          for (final group in CssValues.commaGroups(value)) {
            if (group.length != 1 || CssValues.ident(group.single) == 'none') {
              continue;
            }
            final word = group.single;
            first =
                CssValues.url(word) ?? value.substring(word.start, word.end);
            break;
          }
          if (first != null) {
            backgroundImage = first;
            resets.remove('background-image');
          } else {
            backgroundImage = null;
            resets.add('background-image');
          }
        case 'background-position':
          backgroundPositionValue = value;
          inheritedBackgroundPosition = null;
          layerPositions = null;
        case 'background-position-x':
          backgroundPositionXRaw = value.isEmpty ? null : value;
        case 'background-position-y':
          backgroundPositionYRaw = value.isEmpty ? null : value;
        case 'background-size':
          backgroundSizeRaw = value;
          layerSizes = null;
        case 'background-repeat':
          backgroundRepeatsRaw = value;
          layerRepeats = null;
        case 'background-origin':
          backgroundOriginsRaw = value;
          layerOrigins = null;
        case 'background-clip':
          backgroundClipsRaw = value;
          layerClips = null;
        case 'box-shadow':
          boxShadowRaw = value;
          boxShadows = null;
        case 'outline-style':
          outlineSet = true;
          outlineStyle =
              CssBackgroundParser.outlineStyle(value) ?? outlineStyle;
        case 'outline-width':
          outlineSet = true;
          outlineWidth = CssValues.borderWidthOf(value) ?? outlineWidth;
          outlineWidthPx = null;
        case 'outline-color':
          outlineSet = true;
          outlineColorRaw = value;
          outlineColorValue = null;
        case 'outline-offset':
          outlineSet = true;
          outlineOffset =
              CssValues.lengthOf(value, percentages: false) ?? outlineOffset;
          outlineOffsetPx = null;
        case 'font-size':
          fontSizeRaw = value;
        case 'font-weight':
          fontWeightRaw = value;
        case 'font-style':
          fontStyle = CssValues.fontStyle(value) ?? fontStyle;
        case 'font-family':
          fontFamilies = CssValues.fontFamilies(value) ?? fontFamilies;
        case 'font-variant-caps':
          fontVariantCaps = CssValues.fontVariantCaps(value);
        case 'font-variant-numeric':
          fontVariantNumeric = CssValues.fontVariantNumeric(value);
        case 'font-stretch':
          fontStretch = CssValues.fontStretch(value);
        case 'text-decoration-line':
          textDecoration = _textDecoration(value) ?? textDecoration;
        case 'text-decoration-color':
          textDecorationColorRaw = value;
        case 'line-height':
          lineHeight = null;
          lineHeightPx = null;
          lineHeightLength = null;
          final component = CssValues.single(value);
          if (component == null) break;
          if (CssValues.ident(component) == 'normal') {
            resets.add('line-height');
            break;
          }
          resets.remove('line-height');
          final multiplier = CssValues.number(component, min: 0);
          if (multiplier != null) {
            // CSS: a multiplier, inherited as such. Clamped like a math
            // function, so the line height it gives stays finite.
            lineHeight = math.min(multiplier, CssMathExpression.maxMagnitude);
          } else {
            // A length or percentage computes against THIS element's own
            // font size (an `<h1>` with `font-size:40px;line-height:1.1em`
            // is 44px), and children inherit the px value.
            lineHeightLength = CssValues.length(component, negative: false);
          }
        case 'letter-spacing':
          // Resolve after the loop against THIS element's own font-size (an
          // `em` letter-spacing is relative to the element's font-size, like
          // line-height — a 32px heading's `0.1em` is 3.2px).
          if (CssValues.keyword(value) == 'normal') {
            resets.add('letter-spacing');
            letterSpacingLength = null;
            letterSpacing = null;
          } else {
            resets.remove('letter-spacing');
            // A percentage is of the font size (CSS Text 4, Chrome).
            letterSpacingLength = CssValues.lengthOf(value);
          }
        case 'word-spacing':
          // Resolved after the loop against this element's font size.
          if (CssValues.keyword(value) == 'normal') {
            wordSpacingLength = null;
            wordSpacing = 0;
          } else {
            final length = CssValues.lengthOf(value);
            if (length != null) wordSpacingLength = length;
          }
        case 'text-shadow':
          // Checked by the registry too; an invalid value is dropped here
          // as well, so an earlier valid declaration applies.
          if (CssBackgroundParser.textShadows(value) != null) {
            textShadowRaw = value;
          }
        case 'text-indent':
          if (_textIndent(value, _anyLength) != null) textIndentRaw = value;
        case 'text-align':
          textAlign = CssValues.textAlign(value) ?? textAlign;
        case 'text-transform':
          textTransform = CssValues.textTransform(value) ?? textTransform;
        case 'display':
          display = CssValues.display(value) ?? display;
        case 'flex-direction':
          flexDirection = switch (CssValues.keyword(value)) {
            'row' || 'row-reverse' => Axis.horizontal,
            'column' || 'column-reverse' => Axis.vertical,
            _ => flexDirection,
          };
        case 'flex-wrap':
          flexWrap = switch (CssValues.keyword(value)) {
            'wrap' || 'wrap-reverse' => true,
            'nowrap' => false,
            _ => flexWrap,
          };
        case 'flex-grow':
          flexGrow = _flexFactor(value) ?? flexGrow;
        case 'flex-shrink':
          flexShrink = _flexFactor(value) ?? flexShrink;
        case 'flex-basis':
          flexBasis = CssValues.keyword(value) == 'content'
              ? CssLength.content
              : sizing(value);
        case 'align-items':
          alignItems = CssValues.alignItems(value) ?? alignItems;
        case 'justify-content':
          justifyContent = CssValues.justifyContent(value) ?? justifyContent;
        case 'visibility':
          visibilityHidden = switch (CssValues.keyword(value)) {
            'hidden' || 'collapse' => true,
            'visible' => false,
            _ => visibilityHidden,
          };
        case 'white-space':
          whiteSpace = CssValues.whiteSpace(value) ?? whiteSpace;
        case 'tab-size' || '-moz-tab-size' || '-o-tab-size':
          tabSize = CssValues.tabSize(value) ?? tabSize;
        case 'word-break':
          wordBreak = CssValues.wordBreak(value);
        case 'overflow-wrap':
          overflowWrap = CssValues.overflowWrap(value);
        case 'pointer-events':
          pointerEventsNone = CssValues.keyword(value) == 'none';
        case 'list-style-type':
          listStyleType = _listStyleType(value) ?? listStyleType;
        case 'list-style-position':
          listStylePosition = switch (CssValues.keyword(value)) {
            'inside' => CssListStylePosition.inside,
            'outside' => CssListStylePosition.outside,
            _ => listStylePosition,
          };
        case 'list-style-image':
          listStyleImage = _listStyleImage(value) ?? listStyleImage;
        case 'float':
          switch (CssValues.keyword(value)) {
            case 'left' || 'inline-start':
              float = 'left';
            case 'right' || 'inline-end':
              float = 'right';
            case 'none':
              float = null;
              resets.add('float');
          }
        case 'table-layout':
          tableLayoutFixed = switch (CssValues.keyword(value)) {
            'fixed' => true,
            'auto' => false,
            _ => tableLayoutFixed,
          };
        case 'border-spacing':
          // One length (both axes) or two (horizontal, vertical).
          final words = CssValues.words(value);
          if (words.isEmpty || words.length > 2) break;
          double? px(CssComponentValue word) {
            final length = CssValues.length(
              word,
              percentages: false,
              negative: false,
            );
            final resolved = length?.resolve(
              fontSize: elementFontSize ?? parentFontSize,
              rootFontSize: rootFontSize,
              viewportWidth: viewportWidth,
              viewportHeight: viewportHeight,
            );
            return resolved != null && resolved.isFinite && resolved >= 0
                ? math.min(resolved, CssMathExpression.maxMagnitude)
                : null;
          }
          final h = px(words.first);
          final v = words.length == 2 ? px(words.last) : h;
          if (h == null || v == null) break;
          borderSpacingH = h;
          borderSpacingV = v;
        case 'border-collapse':
          borderCollapse = switch (CssValues.keyword(value)) {
            'collapse' => true,
            'separate' => false,
            _ => borderCollapse,
          };
        case 'vertical-align':
          verticalAlign = CssValues.verticalAlign(value) ?? verticalAlign;
        case 'text-overflow':
          final overflow = CssValues.keyword(value);
          if (overflow == 'ellipsis' || overflow == 'clip') {
            textOverflow = overflow;
          }
        case 'direction':
          textDirection = switch (CssValues.keyword(value)) {
            'rtl' => TextDirection.rtl,
            'ltr' => TextDirection.ltr,
            _ => textDirection,
          };
        case 'width':
          width = sizing(value);
        case 'height':
          height = sizing(value);
        case 'min-width':
          minWidth = sizing(value);
        case 'max-width':
          maxWidth = sizing(value, none: true);
        case 'min-height':
          minHeight = sizing(value);
        case 'max-height':
          maxHeight = sizing(value, none: true);
        case 'opacity':
          final component = CssValues.single(value);
          final parsed = component == null
              ? null
              : CssValues.numberOrPercent(component);
          if (parsed != null) opacity = parsed.clamp(0.0, 1.0);
        case 'overflow-x' || 'overflow-y':
          overflowHidden = switch (CssValues.keyword(value)) {
            'hidden' || 'clip' || 'scroll' || 'auto' => true,
            'visible' => false,
            _ => overflowHidden,
          };
        case 'object-fit':
          objectFit = CssValues.objectFit(value) ?? objectFit;
        case 'margin-top' || 'margin-right' || 'margin-bottom' || 'margin-left':
          final length = box(value);
          if (length != null) {
            margin = (margin ?? const CssEdges()).merge(
              edge(prop.substring(7), length),
            );
          }
        case 'padding-top' ||
            'padding-right' ||
            'padding-bottom' ||
            'padding-left':
          final length = box(value, negative: false);
          if (length != null && !length.isAuto) {
            padding = (padding ?? const CssEdges()).merge(
              edge(prop.substring(8), length),
            );
          }
        case 'box-sizing':
          boxSizing = CssValues.boxSizing(value) ?? boxSizing;
      }
    }

    decls.forEach((prop, raw) {
      switch (CssValues.wideKeyword(raw)) {
        case null:
          apply(prop, raw);
        case 'revert' || 'revert-layer':
          // Back to the user-agent value: the base this style merges over.
          break;
        case final keyword:
          final inherits =
              keyword == 'inherit' ||
              (keyword == 'unset' &&
                  (CssPropertyRegistry.isInherited(prop) ||
                      _inheritedText.contains(prop)));
          if (inherits) {
            inherit(prop);
          } else {
            _applyInitial(
              prop,
              apply,
              resets,
              (value) {
                backgroundColorRaw = value;
              },
              () {
                fontFamilies = const ['serif'];
              },
            );
          }
      }
    });

    // --- Values that depend on the final font size ---

    if (fontSizeRaw != null) {
      fontSize =
          CssValues.fontSize(
            fontSizeRaw!,
            parent: parentFontSize,
            root: rootFontSize,
            medium: mediumFontSize,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
          ) ??
          fontSize;
    }
    if (fontWeightRaw != null) {
      fontWeight =
          CssValues.fontWeight(
            fontWeightRaw!,
            parent: inheritedFontWeight ?? FontWeight.normal,
          ) ??
          fontWeight;
    }
    final ownFontSize = fontSize ?? elementFontSize ?? parentFontSize;
    double? resolveOwn(CssLength? length, {double? percentBase}) {
      final px = length?.resolve(
        fontSize: ownFontSize,
        rootFontSize: rootFontSize,
        percentBase: percentBase,
        viewportWidth: viewportWidth,
        viewportHeight: viewportHeight,
      );
      // Layout never needs more than the math-function range.
      return px != null && px.isFinite
          ? px.clamp(
              -CssMathExpression.maxMagnitude,
              CssMathExpression.maxMagnitude,
            )
          : null;
    }

    if (lineHeightLength != null) {
      final px = resolveOwn(lineHeightLength, percentBase: ownFontSize);
      if (px != null) lineHeightPx = px < 0 ? 0 : px;
    }
    if (letterSpacingLength != null) {
      letterSpacing =
          resolveOwn(letterSpacingLength, percentBase: ownFontSize) ??
          letterSpacing;
    }
    if (wordSpacingLength != null) {
      // A percentage is of the font size (CSS Text 4, as Chrome resolves
      // it).
      wordSpacing =
          resolveOwn(wordSpacingLength, percentBase: ownFontSize) ??
          wordSpacing;
    }
    if (textIndentRaw case final raw?) {
      textIndent = _textIndent(raw, resolveOwn) ?? textIndent;
    }

    // Computed lengths: `rem` and viewport units become px; a math function
    // keeps only what needs the containing block.
    CssLength? computed(CssLength? length) {
      if (length == null) return null;
      final result = length.computed(
        fontSize: length.isCalc ? ownFontSize : null,
        rootFontSize: rootFontSize,
        viewportWidth: viewportWidth,
        viewportHeight: viewportHeight,
      );
      return result;
    }

    CssLength? nonNegative(CssLength? length) {
      final result = computed(length);
      // A math result below zero is clamped to the property's range.
      if (result != null &&
          result.unit == CssLengthUnit.px &&
          length!.isCalc &&
          result.value < 0) {
        return CssLength.zero;
      }
      return result;
    }

    CssEdges? computedEdges(CssEdges? edges, {required bool negative}) {
      if (edges == null) return null;
      CssLength? side(CssLength? l) => negative ? computed(l) : nonNegative(l);
      return CssEdges(
        top: side(edges.top),
        right: side(edges.right),
        bottom: side(edges.bottom),
        left: side(edges.left),
      );
    }

    // Colours that may use currentColor: the element's final colour.
    final currentColor = color ?? elementColor ?? inheritedColor;
    if (backgroundColorRaw != null) {
      final parsed = parseColor(backgroundColorRaw!, currentColor);
      if (parsed != null) {
        backgroundColor = parsed;
      }
    }
    if (textDecorationColorRaw != null) {
      textDecorationColor =
          parseColor(textDecorationColorRaw!, currentColor) ??
          textDecorationColor;
    }

    // All sources have already cascaded per side and per border property.
    // Resolve widths only after the element's final font-size is known.
    CssBorders? borders;
    for (final MapEntry(key: side, value: parts) in borderParts.entries) {
      final previous = switch (side) {
        'top' => baseBorders?.top,
        'right' => baseBorders?.right,
        'bottom' => baseBorders?.bottom,
        _ => baseBorders?.left,
      };
      final borderStyle = parts.style ?? previous?.style ?? CssBorderStyle.none;
      final widthPx = parts.widthPx ?? resolveOwn(parts.width);
      final borderColor =
          parts.colorValue ??
          (parts.colorText == null
              ? null
              : parseColor(parts.colorText!, currentColor));
      final sideStyle = CssBorderSide(
        width: borderStyle.isNone
            ? 0
            : (widthPx ?? previous?.width ?? 3).clamp(0.0, double.infinity),
        color:
            borderColor ??
            previous?.color ??
            color ??
            elementColor ??
            const Color(0xFF000000),
        style: borderStyle,
      );
      borders = (borders ?? const CssBorders()).merge(switch (side) {
        'top' => CssBorders(top: sideStyle),
        'right' => CssBorders(right: sideStyle),
        'bottom' => CssBorders(bottom: sideStyle),
        _ => CssBorders(left: sideStyle),
      });
    }

    // Border radii: one uniform px or percentage radius when every corner
    // is the same circle, per-corner (possibly elliptical) radii otherwise.
    double? borderRadius;
    double? borderRadiusPercent;
    BorderRadius? borderRadiusGeometry;
    if (corners.isNotEmpty) {
      const zero = (CssLength.zero, CssLength.zero);
      final all = [
        for (final name in _cornerNames)
          _computedCorner(corners[name] ?? zero, computed),
      ];
      final first = all.first;
      final uniform =
          all.every((corner) => corner == first) && first.$1 == first.$2;
      final px = first.$1.isCalc || first.$1.hasPercentage
          ? null
          : resolveOwn(first.$1);
      // Absolute corners need no box size: a plain BorderRadius.
      Radius? absolute((CssLength, CssLength) corner) {
        if (corner.$1.isCalc || corner.$1.hasPercentage) return null;
        if (corner.$2.isCalc || corner.$2.hasPercentage) return null;
        final x = resolveOwn(corner.$1);
        final y = resolveOwn(corner.$2);
        if (x == null || y == null) return null;
        return Radius.elliptical(x < 0 ? 0 : x, y < 0 ? 0 : y);
      }

      final absolutes = [for (final corner in all) absolute(corner)];
      if (uniform && first.$1.unit == CssLengthUnit.percent) {
        borderRadiusPercent = first.$1.value;
      } else if (uniform && px != null) {
        borderRadius = px < 0 ? 0 : px;
      } else if (!absolutes.contains(null)) {
        borderRadiusGeometry = BorderRadius.only(
          topLeft: absolutes[0]!,
          topRight: absolutes[1]!,
          bottomRight: absolutes[2]!,
          bottomLeft: absolutes[3]!,
        );
      } else {
        borderRadiusGeometry = CssCornerRadii(
          topLeftRadii: all[0],
          topRightRadii: all[1],
          bottomRightRadii: all[2],
          bottomLeftRadii: all[3],
          fontSize: ownFontSize,
        );
      }
    }

    // Background layers, shadows and outline: lengths against the final
    // font size, `currentColor` against the final colour.
    bool mentionsSystemColor(String? value) =>
        value != null && _mentionsSystemColor(value);
    final paintContext = CssBackgroundContext(
      fontSize: ownFontSize,
      rootFontSize: rootFontSize,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      currentColor: currentColor ?? const Color(0xff000000),
      colorScheme:
          mentionsSystemColor(backgroundImagesRaw) ||
              mentionsSystemColor(boxShadowRaw) ||
              mentionsSystemColor(textShadowRaw)
          ? scheme
          : Brightness.light,
    );
    if (backgroundImagesRaw case final value?) {
      layerImages = CssBackgroundParser.imageList(value, paintContext);
    }
    ({Alignment alignment, Offset offset})? backgroundPosition =
        inheritedBackgroundPosition;
    if (backgroundPositionValue case final value?) {
      layerPositions = CssBackgroundParser.positionList(value, paintContext);
      final first = layerPositions?.first;
      backgroundPosition = first == null
          ? null
          : (alignment: first.alignment, offset: first.offset);
    }
    // `background-position-x` and `-y` replace one axis of each layer's
    // position.
    if (backgroundPositionXRaw != null || backgroundPositionYRaw != null) {
      final xs = backgroundPositionXRaw == null
          ? null
          : CssBackgroundParser.positionAxisList(
              backgroundPositionXRaw!,
              Axis.horizontal,
              paintContext,
            );
      final ys = backgroundPositionYRaw == null
          ? null
          : CssBackgroundParser.positionAxisList(
              backgroundPositionYRaw!,
              Axis.vertical,
              paintContext,
            );
      final base = layerPositions ?? const [CssBackgroundPosition.topLeft];
      final count = math.max(
        base.length,
        math.max(xs?.length ?? 0, ys?.length ?? 0),
      );
      layerPositions = [
        for (var i = 0; i < count; i++)
          () {
            final position = base[i % base.length];
            final x = xs?[i % xs.length];
            final y = ys?[i % ys.length];
            return CssBackgroundPosition(
              Alignment(
                x?.alignment.x ?? position.alignment.x,
                y?.alignment.y ?? position.alignment.y,
              ),
              Offset(
                x?.offset.dx ?? position.offset.dx,
                y?.offset.dy ?? position.offset.dy,
              ),
            );
          }(),
      ];
      final first = layerPositions!.first;
      backgroundPosition = (alignment: first.alignment, offset: first.offset);
    }
    if (backgroundSizeRaw case final value?) {
      layerSizes = CssBackgroundParser.sizeList(value, paintContext);
      final first = CssValues.commaGroups(value).first;
      backgroundSize = first.isEmpty
          ? null
          : CssValues.backgroundSize(
              value.substring(first.first.start, first.last.end),
              fontSize: ownFontSize,
              rootFontSize: rootFontSize,
            );
    }
    if (backgroundRepeatsRaw case final value?) {
      layerRepeats = CssBackgroundParser.repeatList(value);
      backgroundRepeat = layerRepeats?.first.legacy;
    }
    if (backgroundOriginsRaw case final value?) {
      layerOrigins = CssBackgroundParser.boxList(value, clip: false);
    }
    if (backgroundClipsRaw case final value?) {
      layerClips = CssBackgroundParser.boxList(value, clip: true);
    }
    // The colour the `background` shorthand took from a gradient that
    // covered the box, when later longhands keep the gradient from
    // repeating over all of it: Chrome paints no colour there.
    if (gradientSurfaceRaw != null &&
        gradientSurfaceRaw != 'none' &&
        backgroundColorRaw == gradientSurfaceRaw &&
        layerRepeats != null &&
        (layerRepeats!.first.x != CssRepeat.repeat ||
            layerRepeats!.first.y != CssRepeat.repeat)) {
      backgroundColor = null;
      resets.add('background-color');
    }
    final backgroundLayers = CssBackgroundLayers(
      images: layerImages,
      positions: layerPositions,
      sizes: layerSizes,
      repeats: layerRepeats,
      origins: layerOrigins,
      clips: layerClips,
    );
    if (boxShadowRaw case final value?) {
      boxShadows = CssBackgroundParser.boxShadows(value, paintContext);
    }
    if (textShadowRaw case final raw?) {
      textShadows =
          _flutterShadows(CssBackgroundParser.textShadows(raw, paintContext)) ??
          textShadows;
    }
    CssOutline? outline;
    if (outlineSet) {
      final style = outlineStyle ?? CssBorderStyle.none;
      final width = outlineWidthPx ?? resolveOwn(outlineWidth) ?? 3;
      outline = CssOutline(
        style: style,
        width: style.isNone || width < 0 ? 0 : width,
        color:
            outlineColorValue ??
            (outlineColorRaw == null
                ? null
                : parseColor(outlineColorRaw!, currentColor)) ??
            currentColor ??
            const Color(0xff000000),
        offset: outlineOffsetPx ?? resolveOwn(outlineOffset) ?? 0,
      );
    }

    return HtmlStyle(
      resets: resets,
      color: color,
      backgroundColor: backgroundColor,
      backgroundImage: backgroundImage,
      backgroundPositionX: backgroundPosition?.offset.dx,
      backgroundPositionY: backgroundPosition?.offset.dy,
      backgroundSize: backgroundSize,
      backgroundPosition: backgroundPosition?.alignment,
      backgroundRepeat: backgroundRepeat,
      backgroundLayers: backgroundLayers.isEmpty ? null : backgroundLayers,
      boxShadows: boxShadows,
      outline: outline,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      fontFamilies: fontFamilies,
      fontVariantCaps: fontVariantCaps,
      fontVariantNumeric: fontVariantNumeric,
      fontStretch: fontStretch,
      textDecoration: textDecoration,
      textDecorationColor: textDecorationColor,
      lineHeight: lineHeight,
      lineHeightPx: lineHeightPx,
      letterSpacing: letterSpacing,
      wordSpacing: wordSpacing,
      textShadows: textShadows,
      textIndent: textIndent,
      textAlign: textAlign,
      textTransform: textTransform,
      display: display,
      alignItems: alignItems,
      justifyContent: justifyContent,
      flexDirection: flexDirection,
      flexWrap: flexWrap,
      flexBasis: nonNegative(flexBasis),
      flexGrow: flexGrow,
      flexShrink: flexShrink,
      flexbox: flexbox.isEmpty ? null : flexbox,
      margin: computedEdges(margin, negative: true),
      padding: computedEdges(padding, negative: false),
      borders: borders,
      borderRadius: borderRadius,
      borderRadiusPercent: borderRadiusPercent,
      borderRadiusGeometry: borderRadiusGeometry,
      width: nonNegative(width),
      minWidth: nonNegative(minWidth),
      maxWidth: nonNegative(maxWidth),
      height: nonNegative(height),
      minHeight: nonNegative(minHeight),
      maxHeight: nonNegative(maxHeight),
      opacity: opacity,
      overflowHidden: overflowHidden,
      textOverflow: textOverflow,
      objectFit: objectFit,
      verticalAlign: verticalAlign,
      textDirection: textDirection,
      whiteSpace: whiteSpace,
      tabSize: tabSize,
      wordBreak: wordBreak,
      overflowWrap: overflowWrap,
      visibilityHidden: visibilityHidden,
      pointerEventsNone: pointerEventsNone,
      listStyleType: listStyleType,
      listStylePosition: listStylePosition,
      listStyleImage: listStyleImage,
      float: float,
      tableLayoutFixed: tableLayoutFixed,
      borderSpacingH: borderSpacingH,
      borderSpacingV: borderSpacingV,
      borderCollapse: borderCollapse,
      boxSizing: boxSizing,
    );
  }

  /// Applies the initial value of [prop] through [apply]. A few initial
  /// values are resets rather than values: `background-color` drops any
  /// lower-priority colour (an HTML `bgcolor`), and `font-family`, whose
  /// initial value the user agent chooses, is `serif` like a browser's
  /// default font.
  static void _applyInitial(
    String prop,
    void Function(String, String) apply,
    Set<String> resets,
    void Function(String?) setBackgroundColor,
    void Function() setInitialFontFamily,
  ) {
    switch (prop) {
      case 'background-color':
        setBackgroundColor(null);
        resets.add('background-color');
        return;
      case 'font-family':
        setInitialFontFamily();
        return;
      case 'word-spacing':
        apply(prop, 'normal');
        return;
      case 'text-shadow':
        apply(prop, 'none');
        return;
      case 'text-indent':
        apply(prop, '0');
        return;
      // Unset axis longhands leave `background-position` alone.
      case 'background-position-x' || 'background-position-y':
        apply(prop, '');
        return;
    }
    final initial = CssPropertyRegistry.lookup(prop)?.initial;
    if (initial != null) apply(prop, initial);
  }

  static bool _isShorthand(String property) =>
      property == 'all' ||
      (CssPropertyRegistry.lookup(property)?.isShorthand ?? false);

  static Map<String, String> _expandShorthands(Map<String, String> decls) {
    final expanded = <String, String>{};
    decls.forEach((property, value) {
      final longhands = _isShorthand(property)
          ? CssDeclarationExpander.expand(property, value)
          : {property: value};
      longhands?.forEach((longhand, longhandValue) {
        expanded.remove(longhand);
        expanded[longhand] = longhandValue;
      });
    });
    return expanded;
  }

  /// Whether a colour value names a system colour, whose value depends on
  /// the colour scheme.
  static bool _mentionsSystemColor(String value) {
    var start = -1;
    for (var i = 0; i <= value.length; i++) {
      final c = i < value.length ? value.codeUnitAt(i) | 0x20 : 0;
      final letter = c >= 0x61 && c <= 0x7a;
      if (letter && start < 0) start = i;
      if (!letter && start >= 0) {
        final word = cssAsciiLowerCase(value.substring(start, i));
        if (CssColor.isSystemColor(word)) return true;
        start = -1;
      }
    }
    return false;
  }

  static const _cornerNames = [
    'top-left',
    'top-right',
    'bottom-right',
    'bottom-left',
  ];

  static (CssLength, CssLength) _computedCorner(
    (CssLength, CssLength) corner,
    CssLength? Function(CssLength?) computed,
  ) {
    CssLength fix(CssLength length) {
      final result = computed(length)!;
      if (length.isCalc &&
          result.unit == CssLengthUnit.px &&
          result.value < 0) {
        return CssLength.zero;
      }
      // Uniform comparison: a zero is a zero whatever its unit.
      if (result.unit != CssLengthUnit.calc &&
          result.unit != CssLengthUnit.auto &&
          result.value == 0) {
        return CssLength.zero;
      }
      return result;
    }

    return (fix(corner.$1), fix(corner.$2));
  }

  /// The parent's radius at [corner], as lengths, or null.
  static (CssLength, CssLength)? _parentCorner(
    HtmlStyle? parent,
    String corner,
  ) {
    if (parent == null) return null;
    final geometry = parent.borderRadiusGeometry;
    if (geometry is CssCornerRadii) {
      return switch (corner) {
        'top-left' => geometry.topLeftRadii,
        'top-right' => geometry.topRightRadii,
        'bottom-right' => geometry.bottomRightRadii,
        _ => geometry.bottomLeftRadii,
      };
    }
    if (geometry != null) {
      final radius = switch (corner) {
        'top-left' => geometry.topLeft,
        'top-right' => geometry.topRight,
        'bottom-right' => geometry.bottomRight,
        _ => geometry.bottomLeft,
      };
      return (
        CssLength(radius.x, CssLengthUnit.px),
        CssLength(radius.y, CssLengthUnit.px),
      );
    }
    if (parent.borderRadiusPercent case final percent?) {
      final length = CssLength(percent, CssLengthUnit.percent);
      return (length, length);
    }
    if (parent.borderRadius case final px?) {
      final length = CssLength(px, CssLengthUnit.px);
      return (length, length);
    }
    return null;
  }

  /// A length resolver for syntax checks: every length is 0px.
  static double? _anyLength(CssLength? length, {double? percentBase}) => 0;

  /// Inherited text properties the property registry does not list.
  static const _inheritedText = {'word-spacing', 'text-shadow', 'text-indent'};

  /// `text-indent`: a length or percentage, optionally with `hanging` and
  /// `each-line`. Font-relative lengths become px through [resolve];
  /// percentages stay, for the block's width.
  static CssTextIndent? _textIndent(
    String value,
    double? Function(CssLength? length, {double? percentBase}) resolve,
  ) {
    CssLength? length;
    var hanging = false;
    var eachLine = false;
    for (final word in CssValues.words(value)) {
      switch (CssValues.ident(word)) {
        case 'hanging':
          if (hanging) return null;
          hanging = true;
          continue;
        case 'each-line':
          if (eachLine) return null;
          eachLine = true;
          continue;
      }
      if (length != null) return null;
      length = CssValues.length(word);
      if (length == null) return null;
    }
    if (length == null) return null;
    if (length.unit != CssLengthUnit.percent && !length.hasPercentage) {
      final px = resolve(length);
      if (px == null) return null;
      length = CssLength(px, CssLengthUnit.px);
    }
    return CssTextIndent(length, hanging: hanging, eachLine: eachLine);
  }

  /// The `text-shadow` [shadows] as Flutter draws them.
  static List<Shadow>? _flutterShadows(List<CssBoxShadow>? shadows) =>
      shadows == null
      ? null
      : [
          for (final shadow in shadows)
            Shadow(
              color: shadow.color,
              offset: shadow.offset,
              // CSS blurs with a standard deviation of half the radius;
              // Flutter derives the deviation from its radius as
              // 0.57735 * r + 0.5.
              blurRadius: shadow.blur <= 1
                  ? 0
                  : (shadow.blur / 2 - 0.5) / 0.57735,
            ),
        ];

  static TextDecoration? _textDecoration(String value) {
    final decorations = <TextDecoration>[];
    for (final word in CssValues.words(value)) {
      switch (CssValues.ident(word)) {
        case 'underline':
          decorations.add(TextDecoration.underline);
        case 'line-through':
          decorations.add(TextDecoration.lineThrough);
        case 'overline':
          decorations.add(TextDecoration.overline);
        case 'none':
          return TextDecoration.none;
      }
    }
    return decorations.isEmpty ? null : TextDecoration.combine(decorations);
  }

  static final _borderLonghand = RegExp(
    r'^border-(top|right|bottom|left)-(width|style|color)$',
  );

  static final _cornerLonghand = RegExp(
    r'^border-(top-left|top-right|bottom-right|bottom-left)-radius$',
  );
}

/// One border side's cascaded parts.
final class _BorderPart {
  /// The specified width, resolved against the final font size.
  CssLength? width;

  /// An inherited width in px.
  double? widthPx;

  CssBorderStyle? style;

  /// The specified colour, resolved after `color`.
  String? colorText;

  /// An inherited colour.
  Color? colorValue;
}

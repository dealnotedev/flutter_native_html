import 'package:flutter/widgets.dart';

import 'css_color.dart';
import 'css_declaration_expander.dart';
import 'css_length.dart';
import 'css_scanner.dart';
import 'html_style.dart';

/// Translates a parsed CSS declaration map (`property -> value`) into a typed
/// [HtmlStyle]. Only properties relevant to the email subset are mapped;
/// unknown properties are ignored.
///
/// Font size and other `em`-relative lengths that affect inheritance are
/// resolved against [parentFontSize] here; box lengths (margin/padding/size)
/// are kept as [CssLength] in the style and resolved later by handlers against
/// the element's own font size and the container width.
class CssDeclarationMapper {
  /// Rejects unsupported literal values before they can displace fallbacks.
  /// Variable references are validated after substitution.
  static bool accepts(String property, String value) {
    if (property.startsWith('--') || value.contains('var(')) return true;
    final keyword = value.trim().toLowerCase();
    return switch (property) {
      'color' =>
        const {
              'inherit',
              'unset',
              'initial',
              'currentcolor',
            }.contains(keyword) ||
            CssColor.tryParse(value) != null,
      'background-color' =>
        keyword == 'initial' || CssColor.tryParse(value) != null,
      'text-decoration-color' => CssColor.tryParse(value) != null,
      'background-image' =>
        keyword == 'none' ||
            _urlFrom(value) != null ||
            _gradientFrom(value) != null,
      'display' => _display(value) != null,
      'flex-direction' => keyword == 'row' || keyword == 'column',
      'flex-wrap' => keyword == 'nowrap' || keyword == 'wrap',
      'flex-grow' || 'flex-shrink' =>
        _flexWideKeywords.contains(keyword) || _flexFactor(keyword) != null,
      'flex-basis' =>
        _flexWideKeywords.contains(keyword) || _flexBasis(keyword) != null,
      'font-size' => _fontSize(value, 16, 16) != null,
      'font-weight' => _fontWeight(value, parent: FontWeight.normal) != null,
      'font-style' => _fontStyle(value) != null,
      'font-family' =>
        const {'inherit', 'unset', 'initial'}.contains(keyword) ||
            _fontFamilies(value) != null,
      'text-align' => _textAlign(value) != null,
      'text-transform' => _textTransform(value) != null,
      'white-space' => _whiteSpace(value) != null,
      'direction' => keyword == 'ltr' || keyword == 'rtl',
      'visibility' => const {'visible', 'hidden', 'collapse'}.contains(keyword),
      'width' ||
      'height' ||
      'min-width' ||
      'max-width' ||
      'min-height' ||
      'max-height' =>
        keyword == 'inherit' ||
            CssLength.tryParse(value) != null ||
            (keyword == 'none' && property.startsWith('max-')),
      'background-repeat' => _backgroundRepeat(value) != null,
      'background-position' => _parseBgPosition(value, 16, 16) != null,
      'background-size' => keyword == 'auto' || _backgroundSize(value) != null,
      _ => true,
    };
  }

  static const shorthandLonghands = {
    'flex': ['flex-grow', 'flex-shrink', 'flex-basis'],
    'background': [
      'background-image',
      'background-color',
      'background-position',
      'background-repeat',
      'background-size',
    ],
    'font': [
      'font-style',
      'font-weight',
      'font-size',
      'font-family',
      'line-height',
    ],
  };

  static Map<String, String>? expandShorthand(String property, String value) {
    if (property == 'flex') return _expandFlex(value);
    if (property == 'font') {
      final font = _fontShorthand(value, 16, 16, FontWeight.normal);
      if (font.fontSize == null || font.fontFamilies == null) return null;
      return {
        'font-style': font.fontStyle == FontStyle.italic ? 'italic' : 'normal',
        'font-weight': font.weightToken ?? 'normal',
        'font-size': font.sizeToken!,
        'font-family': font.familyValue!,
        'line-height': font.lineHeight ?? 'normal',
      };
    }
    if (property != 'background') return null;
    final parts = _splitCssTokens(_spaceBackgroundSlash(value));
    final position = <String>[];
    String? image, color, repeat, size;
    var afterSlash = false;
    for (final part in parts) {
      if (part == '/') {
        afterSlash = true;
      } else if (afterSlash && size == null && _backgroundSize(part) != null) {
        size = part;
      } else if (_urlFrom(part) != null || _gradientFrom(part) != null) {
        image = part;
      } else if (CssColor.tryParse(part) != null) {
        color = part;
      } else if (_backgroundRepeat(part) != null) {
        repeat = part;
      } else if (!afterSlash &&
          (_isPositionKeyword(part.toLowerCase()) ||
              CssLength.tryParse(part)?.isAuto == false)) {
        position.add(part);
      }
    }
    if (image == null &&
        color == null &&
        repeat == null &&
        position.isEmpty &&
        value.trim().toLowerCase() != 'none') {
      return null;
    }
    final gradientColor = image == null ? null : _firstGradientColor(image);
    // Convert Flutter's AARRGGBB to CSS RRGGBBAA.
    final argb = gradientColor?.toARGB32();
    final rgba = argb == null
        ? null
        : ((argb << 8) & 0xffffffff) | (argb >> 24);
    return {
      'background-image': image ?? 'none',
      'background-color':
          color ??
          (rgba == null
              ? 'initial'
              : '#${rgba.toRadixString(16).padLeft(8, '0')}'),
      'background-position': position.isEmpty ? '0% 0%' : position.join(' '),
      'background-repeat': repeat ?? 'repeat',
      'background-size': size ?? 'auto',
    };
  }

  static const _flexWideKeywords = {'initial', 'inherit', 'unset'};

  static Map<String, String>? _expandFlex(String value) {
    final keyword = value.trim().toLowerCase();
    (String, String, String) factors;
    switch (keyword) {
      case 'inherit':
        factors = ('inherit', 'inherit', 'inherit');
      case 'initial':
      case 'unset':
        factors = ('0', '1', 'auto');
      case 'none':
        factors = ('0', '0', 'auto');
      case 'auto':
        factors = ('1', '1', 'auto');
      default:
        final tokens = _splitCssTokens(keyword);
        if (tokens.isEmpty || tokens.length > 3) return null;
        var basis = '0%';
        final basisIndex = tokens.indexWhere(
          (token) => _flexFactor(token) == null,
        );
        // The basis can go before or after the two consecutive factors.
        if (basisIndex >= 0) {
          if (basisIndex != 0 && basisIndex != tokens.length - 1) return null;
          basis = tokens.removeAt(basisIndex);
        } else if (tokens.length == 3) {
          // A third unitless token can only be a zero length.
          basis = tokens.removeLast();
        }
        if (_flexBasis(basis) == null ||
            tokens.any((token) => _flexFactor(token) == null)) {
          return null;
        }
        factors = (
          tokens.isEmpty ? '1' : tokens[0],
          tokens.length < 2 ? '1' : tokens[1],
          basis,
        );
    }
    return {
      'flex-grow': factors.$1,
      'flex-shrink': factors.$2,
      'flex-basis': factors.$3,
    };
  }

  static double? _flexFactor(String value) {
    final number = _nonNegativeFinite(double.tryParse(value));
    return number == null || number > 1000000 ? null : number;
  }

  static CssLength? _flexBasis(String value) {
    final unitless = double.tryParse(value);
    if (unitless != null) return unitless == 0 ? CssLength.zero : null;
    return _nonNegativeLength(value);
  }

  static String _spaceBackgroundSlash(String value) {
    if (!value.contains('/')) return value;
    final result = StringBuffer();
    var depth = 0;
    var start = 0;
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c == 0x28) depth++;
      if (c == 0x29 && depth > 0) depth--;
      if (c == 0x2f && depth == 0) {
        result
          ..write(value.substring(start, i))
          ..write(' / ');
        start = i + 1;
      }
    }
    result.write(value.substring(start));
    return result.toString();
  }

  /// One or more whitespace characters, for splitting space-separated values.
  static final RegExp _whitespaceRun = RegExp(r'\s+');

  /// A quote at either end of a font family name.
  static final RegExp _outerQuotes = RegExp(r'''^["']|["']$''');

  const CssDeclarationMapper._();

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
  }) {
    if (decls.isEmpty) return HtmlStyle.empty;

    late final parentStyle = resolveParentStyle();
    CssLength? sizingLength(String property, String value) {
      if (value.trim().toLowerCase() != 'inherit') {
        return _nonNegativeLength(value);
      }
      final length = switch (property) {
        'width' => parentStyle?.width,
        'height' => parentStyle?.height,
        'min-width' => parentStyle?.minWidth,
        'max-width' => parentStyle?.maxWidth,
        'min-height' => parentStyle?.minHeight,
        'max-height' => parentStyle?.maxHeight,
        'flex-basis' => parentStyle?.flexBasis,
        _ => null,
      };
      if (length case CssLength(unit: CssLengthUnit.em, value: final ems)) {
        // Inherit the computed length; the child may use a different font size.
        return CssLength(ems * parentStyle!.resolvedFontSize, CssLengthUnit.px);
      }
      // The initial width/height must override an HTML presentational hint.
      return length ??
          (const {'width', 'height', 'flex-basis'}.contains(property)
              ? CssLength.auto
              : null);
    }

    Color? color;
    Color? backgroundColor;
    String? backgroundImage;
    String? backgroundPositionValue;
    String? backgroundSize;
    CssBackgroundRepeat? backgroundRepeat;
    double? fontSize;
    FontWeight? fontWeight;
    FontStyle? fontStyle;
    List<String>? fontFamilies;
    TextDecoration? textDecoration;
    Color? textDecorationColor;
    double? lineHeight;
    double? lineHeightPx;
    String? lineHeightLengthRaw;
    double? letterSpacing;
    String? letterSpacingRaw;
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
    CssEdges? margin;
    CssEdges? padding;
    CssBorders? borders;
    double? borderRadius;
    double? borderRadiusPercent;
    // Per-corner radii (px), e.g. a card rounded only on the top corners.
    double? brTopLeft, brTopRight, brBottomRight, brBottomLeft;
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
    CssWordBreak? wordBreak;
    CssOverflowWrap? overflowWrap;
    bool? visibilityHidden;
    bool? pointerEventsNone;
    String? listStyleType;
    String? float;
    bool? tableLayoutFixed;
    double? borderSpacingH;
    double? borderSpacingV;
    bool? borderCollapse;
    CssBoxSizing? boxSizing;
    final resets = <String>{};

    // Declarations apply in order; a later value replaces an earlier reset.
    void setLineHeight(String value) {
      final lh = value.trim().toLowerCase();
      lineHeight = null;
      lineHeightLengthRaw = null;
      if (lh == 'normal') {
        resets.add('line-height');
        return;
      }
      resets.remove('line-height');
      final unitless = double.tryParse(lh);
      if (unitless != null && unitless.isFinite && unitless >= 0) {
        lineHeight = unitless; // CSS: multiplier
      } else if (lh.endsWith('%')) {
        final p = double.tryParse(lh.replaceAll('%', ''));
        // A percentage line-height computes to a length on THIS element
        // (percentage × own font-size) and children inherit that px value —
        // unlike a unitless number, which inherits as a ratio. Resolve it as
        // the equivalent em length rather than a multiplier.
        if (p != null && p.isFinite && p >= 0) {
          lineHeightLengthRaw = '${p / 100}em';
        }
      } else {
        // A length (px/em/rem): resolve after the loop, against this
        // element's OWN font-size (an `em` line-height is relative to the
        // element's font-size, not the parent's — e.g. an `<h1>` with
        // `font-size:40px;line-height:1.1em` is 44px, not 1.1×parent).
        lineHeightLengthRaw = lh;
      }
    }

    final borderParts = <String, Map<String, String>>{};

    double? len(String v, {double? percentBase}) =>
        CssLength.tryParse(v)?.resolve(
          fontSize: parentFontSize,
          rootFontSize: rootFontSize,
          percentBase: percentBase,
        );

    final expanded = <String, String>{};
    for (final entry in decls.entries) {
      for (final longhand in CssDeclarationExpander.expand(
        entry.key,
        entry.value,
      ).entries) {
        expanded.remove(longhand.key);
        expanded[longhand.key] = longhand.value;
      }
    }
    expanded.forEach((prop, value) {
      final border = _borderLonghand.firstMatch(prop);
      if (border != null) {
        (borderParts[border.group(1)!] ??= {})[border.group(2)!] = value;
        return;
      }
      switch (prop) {
        case 'color':
          color = switch (value.trim().toLowerCase()) {
            'inherit' ||
            'unset' ||
            'currentcolor' => inheritedColor ?? const Color(0xff000000),
            'initial' => const Color(0xff000000),
            _ => CssColor.tryParse(value) ?? color,
          };
          break;
        case 'background-color':
          if (value.trim().toLowerCase() == 'initial') {
            backgroundColor = null;
            resets.add('background-color');
          } else if (CssColor.tryParse(value) case final parsed?) {
            backgroundColor = parsed;
            resets.remove('background-color');
          }
          break;
        case 'background':
          backgroundColor = _colorFromShorthand(value) ?? backgroundColor;
          // A shorthand resets the image even when it supplies only a color.
          backgroundImage = _urlFrom(value) ?? _gradientFrom(value);
          if (backgroundImage == null) {
            resets.add('background-image');
          } else {
            resets.remove('background-image');
          }
          final shorthand = expandShorthand('background', value);
          backgroundPositionValue = shorthand?['background-position'];
          backgroundRepeat = _backgroundRepeat(value) ?? backgroundRepeat;
          backgroundSize = _backgroundSize(shorthand?['background-size'] ?? '');
          break;
        case 'background-image':
          // Empty is an explicit reset, distinct from an unspecified property
          // when cascading over a legacy HTML background attribute.
          if (value.trim().toLowerCase() == 'none') {
            backgroundImage = null;
            resets.add('background-image');
          } else {
            final url = _urlFrom(value) ?? _gradientFrom(value);
            if (url != null) {
              backgroundImage = url;
              resets.remove('background-image');
            }
          }
          break;
        case 'background-position':
          backgroundPositionValue = value;
          break;
        case 'background-size':
          backgroundSize = _backgroundSize(value);
          break;
        case 'background-repeat':
          backgroundRepeat = _backgroundRepeat(value) ?? backgroundRepeat;
          break;
        case 'font-size':
          fontSize = _fontSize(value, parentFontSize, rootFontSize) ?? fontSize;
          break;
        case 'font-weight':
          fontWeight =
              _fontWeight(
                value,
                parent: inheritedFontWeight ?? FontWeight.normal,
              ) ??
              fontWeight;
          break;
        case 'font-style':
          fontStyle = _fontStyle(value) ?? fontStyle;
          break;
        case 'font-family':
          fontFamilies = switch (value.trim().toLowerCase()) {
            'inherit' || 'unset' => inheritedFontFamilies ?? const [],
            'initial' => const ['serif'],
            _ => _fontFamilies(value) ?? fontFamilies,
          };
          break;
        case 'font':
          final parsed = _fontShorthand(
            value,
            parentFontSize,
            rootFontSize,
            inheritedFontWeight ?? FontWeight.normal,
          );
          fontStyle = parsed.fontStyle ?? fontStyle;
          fontWeight = parsed.fontWeight ?? fontWeight;
          fontSize = parsed.fontSize ?? fontSize;
          fontFamilies = parsed.fontFamilies ?? fontFamilies;
          // The shorthand also sets line-height: `font:20px/1.5 serif` to 1.5,
          // and a plain `font:20px serif` back to `normal`.
          if (parsed.fontSize != null) {
            setLineHeight(parsed.lineHeight ?? 'normal');
          }
          // A complete shorthand resets the omitted style and weight too:
          // `<h1 style="font:38px Palatino, serif">` is not bold.
          if (parsed.fontSize != null && parsed.fontFamilies != null) {
            fontStyle = parsed.fontStyle ?? FontStyle.normal;
            fontWeight = parsed.fontWeight ?? FontWeight.normal;
          }
          break;
        case 'text-decoration':
        case 'text-decoration-line':
          textDecoration = _textDecoration(value) ?? textDecoration;
          break;
        case 'text-decoration-color':
          textDecorationColor = CssColor.tryParse(value) ?? textDecorationColor;
          break;
        case 'line-height':
          setLineHeight(value);
          break;
        case 'letter-spacing':
          // Resolve after the loop against THIS element's own font-size (an `em`
          // letter-spacing is relative to the element's font-size, like
          // line-height — a 32px heading's `0.1em` is 3.2px, not 0.1×parent).
          if (value.trim().toLowerCase() == 'normal') {
            resets.add('letter-spacing');
          } else {
            letterSpacingRaw = value;
          }
          break;
        case 'text-align':
          textAlign = _textAlign(value) ?? textAlign;
          break;
        case 'text-transform':
          textTransform = _textTransform(value) ?? textTransform;
          break;
        case 'display':
          display = _display(value) ?? display;
          break;
        case 'flex-direction':
          flexDirection = switch (value.trim().toLowerCase()) {
            'row' => Axis.horizontal,
            'column' => Axis.vertical,
            _ => flexDirection,
          };
          break;
        case 'flex-wrap':
          flexWrap = switch (value.trim().toLowerCase()) {
            'wrap' => true,
            'nowrap' => false,
            _ => flexWrap,
          };
          break;
        case 'flex-grow':
          flexGrow = switch (value.trim().toLowerCase()) {
            'inherit' => parentStyle?.flexGrow ?? 0,
            'initial' || 'unset' => 0,
            final token => _flexFactor(token),
          };
          break;
        case 'flex-shrink':
          flexShrink = switch (value.trim().toLowerCase()) {
            'inherit' => parentStyle?.flexShrink ?? 1,
            'initial' || 'unset' => 1,
            final token => _flexFactor(token),
          };
          break;
        case 'flex-basis':
          final token = value.trim().toLowerCase();
          flexBasis = switch (token) {
            'inherit' => sizingLength(prop, token),
            'initial' || 'unset' => CssLength.auto,
            _ => _flexBasis(token),
          };
          break;
        case 'align-items':
          alignItems = switch (value.trim().toLowerCase()) {
            'center' => CrossAxisAlignment.center,
            'start' || 'flex-start' => CrossAxisAlignment.start,
            'end' || 'flex-end' => CrossAxisAlignment.end,
            'stretch' => CrossAxisAlignment.stretch,
            'baseline' => CrossAxisAlignment.baseline,
            _ => alignItems,
          };
          break;
        case 'justify-content':
          justifyContent = switch (value.trim().toLowerCase()) {
            'center' => MainAxisAlignment.center,
            'start' || 'flex-start' => MainAxisAlignment.start,
            'end' || 'flex-end' => MainAxisAlignment.end,
            'space-between' => MainAxisAlignment.spaceBetween,
            'space-around' => MainAxisAlignment.spaceAround,
            'space-evenly' => MainAxisAlignment.spaceEvenly,
            _ => justifyContent,
          };
          break;
        case 'visibility':
          final visibility = value.trim().toLowerCase();
          if (visibility == 'hidden' || visibility == 'collapse') {
            visibilityHidden = true;
          } else if (visibility == 'visible') {
            visibilityHidden = false;
          }
          break;
        case 'white-space':
          whiteSpace = _whiteSpace(value) ?? whiteSpace;
          break;
        case 'word-break':
          wordBreak = switch (value.trim().toLowerCase()) {
            'break-all' => CssWordBreak.breakAll,
            'break-word' => CssWordBreak.breakWord,
            'keep-all' => CssWordBreak.keepAll,
            'normal' || 'initial' => CssWordBreak.normal,
            _ => null,
          };
          break;
        case 'overflow-wrap':
          overflowWrap = switch (value.trim().toLowerCase()) {
            'anywhere' => CssOverflowWrap.anywhere,
            'break-word' => CssOverflowWrap.breakWord,
            'normal' || 'initial' => CssOverflowWrap.normal,
            _ => null,
          };
          break;
        case 'pointer-events':
          final v = value.trim().toLowerCase();
          if (v == 'none') {
            pointerEventsNone = true;
          } else if (v == 'auto') {
            pointerEventsNone = false;
          }
          break;
        case 'list-style-type':
          listStyleType = value.trim().toLowerCase();
          break;
        case 'list-style':
          listStyleType = _listStyleType(value) ?? listStyleType;
          break;
        case 'float':
          final f = value.trim().toLowerCase();
          if (f == 'left' || f == 'right') float = f;
          if (f == 'none') resets.add('float');
          break;
        case 'table-layout':
          final tl = value.trim().toLowerCase();
          if (tl == 'fixed') {
            tableLayoutFixed = true;
          } else if (tl == 'auto') {
            tableLayoutFixed = false;
          }
          break;
        case 'border-spacing':
          // One length (both axes) or two (horizontal, vertical); a negative
          // or unparsable value drops the whole declaration.
          final parts = value.trim().split(_whitespaceRun);
          if (parts.isEmpty || parts.length > 2) break;
          final h = len(parts[0]);
          final v = parts.length == 2 ? len(parts[1]) : h;
          if (h == null || v == null || !h.isFinite || !v.isFinite) break;
          if (h < 0 || v < 0) break;
          borderSpacingH = h;
          borderSpacingV = v;
          break;
        case 'border-collapse':
          final bc = value.trim().toLowerCase();
          if (bc == 'collapse') {
            borderCollapse = true;
          } else if (bc == 'separate') {
            borderCollapse = false;
          }
          break;
        case 'vertical-align':
          verticalAlign = value.trim().toLowerCase();
          break;
        case 'text-overflow':
          final overflow = value.trim().toLowerCase();
          if (overflow == 'ellipsis' || overflow == 'clip') {
            textOverflow = overflow;
          }
          break;
        case 'direction':
          final dir = value.trim().toLowerCase();
          if (dir == 'rtl') {
            textDirection = TextDirection.rtl;
          } else if (dir == 'ltr') {
            textDirection = TextDirection.ltr;
          }
          break;
        case 'width':
          width = sizingLength(prop, value);
          break;
        case 'height':
          height = sizingLength(prop, value);
          break;
        case 'min-width':
          minWidth = sizingLength(prop, value);
          break;
        case 'max-width':
          maxWidth = sizingLength(prop, value);
          break;
        case 'min-height':
          minHeight = sizingLength(prop, value);
          break;
        case 'max-height':
          maxHeight = sizingLength(prop, value);
          break;
        case 'opacity':
          final parsed = double.tryParse(value.trim());
          if (parsed != null && parsed.isFinite) {
            opacity = parsed.clamp(0.0, 1.0);
          }
          break;
        case 'overflow':
        case 'overflow-x':
        case 'overflow-y':
          final overflow = value.trim().toLowerCase();
          if (overflow == 'hidden' || overflow == 'clip') {
            overflowHidden = true;
          } else if (overflow == 'visible') {
            overflowHidden = false;
          }
          break;
        case 'object-fit':
          objectFit = switch (value.trim().toLowerCase()) {
            'cover' => BoxFit.cover,
            'contain' => BoxFit.contain,
            'fill' => BoxFit.fill,
            'none' => BoxFit.none,
            'scale-down' => BoxFit.scaleDown,
            _ => objectFit,
          };
          break;
        case 'margin':
          margin = (margin ?? const CssEdges()).merge(_edges(value));
          break;
        case 'margin-top':
          margin = (margin ?? const CssEdges()).merge(
            CssEdges(top: CssLength.tryParse(value)),
          );
          break;
        case 'margin-right':
          margin = (margin ?? const CssEdges()).merge(
            CssEdges(right: CssLength.tryParse(value)),
          );
          break;
        case 'margin-bottom':
          margin = (margin ?? const CssEdges()).merge(
            CssEdges(bottom: CssLength.tryParse(value)),
          );
          break;
        case 'margin-left':
          margin = (margin ?? const CssEdges()).merge(
            CssEdges(left: CssLength.tryParse(value)),
          );
          break;
        case 'padding':
          padding = (padding ?? const CssEdges()).merge(_edges(value));
          break;
        case 'padding-top':
          padding = (padding ?? const CssEdges()).merge(
            CssEdges(top: CssLength.tryParse(value)),
          );
          break;
        case 'padding-right':
          padding = (padding ?? const CssEdges()).merge(
            CssEdges(right: CssLength.tryParse(value)),
          );
          break;
        case 'padding-bottom':
          padding = (padding ?? const CssEdges()).merge(
            CssEdges(bottom: CssLength.tryParse(value)),
          );
          break;
        case 'padding-left':
          padding = (padding ?? const CssEdges()).merge(
            CssEdges(left: CssLength.tryParse(value)),
          );
          break;
        case 'border-radius':
          final first = value.trim().split(_whitespaceRun).first;
          if (first.endsWith('%')) {
            final parsed = double.tryParse(first.replaceAll('%', ''));
            if (parsed != null && parsed.isFinite && parsed >= 0) {
              borderRadiusPercent = parsed;
            }
          } else {
            final parsed = len(first);
            if (parsed != null && parsed >= 0) borderRadius = parsed;
          }
          break;
        case 'border-top-left-radius':
          brTopLeft =
              len(value.trim().split(_whitespaceRun).first) ?? brTopLeft;
          break;
        case 'border-top-right-radius':
          brTopRight =
              len(value.trim().split(_whitespaceRun).first) ?? brTopRight;
          break;
        case 'border-bottom-right-radius':
          brBottomRight =
              len(value.trim().split(_whitespaceRun).first) ?? brBottomRight;
          break;
        case 'border-bottom-left-radius':
          brBottomLeft =
              len(value.trim().split(_whitespaceRun).first) ?? brBottomLeft;
          break;
        case 'box-sizing':
          boxSizing = switch (value.trim().toLowerCase()) {
            'border-box' => CssBoxSizing.borderBox,
            'content-box' => CssBoxSizing.contentBox,
            _ => boxSizing,
          };
          break;
      }
    });

    // A length line-height resolves against this element's own font-size (if it
    // set one in this block), falling back to the inherited size otherwise.
    if (lineHeightLengthRaw != null) {
      lineHeightPx =
          CssLength.tryParse(lineHeightLengthRaw)?.resolve(
            fontSize: fontSize ?? elementFontSize ?? parentFontSize,
            rootFontSize: rootFontSize,
          ) ??
          lineHeightPx;
    }

    if (letterSpacingRaw != null) {
      letterSpacing =
          CssLength.tryParse(letterSpacingRaw)?.resolve(
            fontSize: fontSize ?? elementFontSize ?? parentFontSize,
            rootFontSize: rootFontSize,
          ) ??
          letterSpacing;
    }

    // All sources have already cascaded per side and per border property.
    // Resolve widths only after the element's final font-size is known.
    for (final entry in borderParts.entries) {
      final previous = switch (entry.key) {
        'top' => baseBorders?.top,
        'right' => baseBorders?.right,
        'bottom' => baseBorders?.bottom,
        _ => baseBorders?.left,
      };
      final parts = entry.value;
      final borderStyle =
          _borderStyle(parts['style']?.toLowerCase()) ??
          previous?.style ??
          CssBorderStyle.none;
      final width = parts['width'] == null
          ? null
          : _borderWidth(
              parts['width']!,
              fontSize: fontSize ?? elementFontSize ?? parentFontSize,
              rootFontSize: rootFontSize,
            );
      final borderColor = parts['color']?.toLowerCase() == 'currentcolor'
          ? color ?? elementColor
          : CssColor.tryParse(parts['color']);
      final side = CssBorderSide(
        width: borderStyle == CssBorderStyle.none
            ? 0
            : (width ?? previous?.width ?? 3).clamp(0.0, double.infinity),
        color:
            borderColor ??
            previous?.color ??
            color ??
            elementColor ??
            const Color(0xFF000000),
        style: borderStyle,
      );
      borders = (borders ?? const CssBorders()).merge(switch (entry.key) {
        'top' => CssBorders(top: side),
        'right' => CssBorders(right: side),
        'bottom' => CssBorders(bottom: side),
        _ => CssBorders(left: side),
      });
    }

    // Assemble a per-corner radius when any corner was set individually. Unset
    // corners fall back to the uniform `border-radius` (or 0).
    brTopLeft = _nonNegativeFinite(brTopLeft);
    brTopRight = _nonNegativeFinite(brTopRight);
    brBottomRight = _nonNegativeFinite(brBottomRight);
    brBottomLeft = _nonNegativeFinite(brBottomLeft);
    BorderRadius? borderRadiusGeometry;
    if (brTopLeft != null ||
        brTopRight != null ||
        brBottomRight != null ||
        brBottomLeft != null) {
      final base = borderRadius ?? 0;
      borderRadiusGeometry = BorderRadius.only(
        topLeft: Radius.circular(brTopLeft ?? base),
        topRight: Radius.circular(brTopRight ?? base),
        bottomRight: Radius.circular(brBottomRight ?? base),
        bottomLeft: Radius.circular(brBottomLeft ?? base),
      );
    }

    final backgroundPosition = switch (backgroundPositionValue) {
      final value? => _parseBgPosition(
        value,
        fontSize ?? elementFontSize ?? parentFontSize,
        rootFontSize,
      ),
      _ => null,
    };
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
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      fontFamilies: fontFamilies,
      textDecoration: textDecoration,
      textDecorationColor: textDecorationColor,
      lineHeight: lineHeight,
      lineHeightPx: lineHeightPx,
      letterSpacing: letterSpacing,
      textAlign: textAlign,
      textTransform: textTransform,
      display: display,
      alignItems: alignItems,
      justifyContent: justifyContent,
      flexDirection: flexDirection,
      flexWrap: flexWrap,
      flexBasis: flexBasis,
      flexGrow: flexGrow,
      flexShrink: flexShrink,
      margin: margin,
      padding: padding,
      borders: borders,
      borderRadius: borderRadius,
      borderRadiusPercent: borderRadiusPercent,
      borderRadiusGeometry: borderRadiusGeometry,
      width: width,
      minWidth: minWidth,
      maxWidth: maxWidth,
      height: height,
      minHeight: minHeight,
      maxHeight: maxHeight,
      opacity: opacity,
      overflowHidden: overflowHidden,
      textOverflow: textOverflow,
      objectFit: objectFit,
      verticalAlign: verticalAlign,
      textDirection: textDirection,
      whiteSpace: whiteSpace,
      wordBreak: wordBreak,
      overflowWrap: overflowWrap,
      visibilityHidden: visibilityHidden,
      pointerEventsNone: pointerEventsNone,
      listStyleType: listStyleType,
      float: float,
      tableLayoutFixed: tableLayoutFixed,
      borderSpacingH: borderSpacingH,
      borderSpacingV: borderSpacingV,
      borderCollapse: borderCollapse,
      boxSizing: boxSizing,
    );
  }

  // --- Property value helpers ---

  static double? _fontSize(String value, double parent, double root) {
    final keyword = {
      'xx-small': 9.0,
      'x-small': 10.0,
      'small': 13.0,
      'medium': 16.0,
      'large': 18.0,
      'x-large': 24.0,
      'xx-large': 32.0,
    }[value.trim().toLowerCase()];
    if (keyword != null) return keyword;
    if (value.trim().toLowerCase() == 'smaller') return parent * 0.833;
    if (value.trim().toLowerCase() == 'larger') return parent * 1.2;
    final resolved = CssLength.tryParse(
      value,
    )?.resolve(fontSize: parent, rootFontSize: root, percentBase: parent);
    return resolved != null && resolved.isFinite && resolved >= 0
        ? resolved
        : null;
  }

  static FontWeight? _fontWeight(
    String value, {
    FontWeight parent = FontWeight.normal,
  }) {
    switch (value.trim().toLowerCase()) {
      case 'bold':
        return FontWeight.bold;
      case 'bolder':
        return parent.value <= FontWeight.w300.value
            ? FontWeight.w400
            : parent.value <= FontWeight.w500.value
            ? FontWeight.w700
            : FontWeight.w900;
      case 'lighter':
        return parent.value <= FontWeight.w500.value
            ? FontWeight.w100
            : parent.value <= FontWeight.w700.value
            ? FontWeight.w400
            : FontWeight.w700;
      case 'inherit':
      case 'unset':
        return parent;
      case 'normal':
      case 'initial':
        return FontWeight.normal;
    }
    final numeric = int.tryParse(value.trim());
    if (numeric == null) return null;
    return FontWeight.values[(numeric ~/ 100 - 1).clamp(0, 8)];
  }

  static FontStyle? _fontStyle(String value) {
    final v = value.trim().toLowerCase();
    if (v == 'italic' || v == 'oblique') return FontStyle.italic;
    if (v == 'normal') return FontStyle.normal;
    return null;
  }

  static List<String>? _fontFamilies(String value) {
    final list = value
        .split(',')
        .map((e) => e.trim().replaceAll(_outerQuotes, ''))
        .where((e) => e.isNotEmpty)
        .toList();
    return list.isEmpty ? null : list;
  }

  static TextDecoration? _textDecoration(String value) {
    final tokens = value.trim().toLowerCase().split(_whitespaceRun);
    final decorations = <TextDecoration>[];
    for (final t in tokens) {
      switch (t) {
        case 'underline':
          decorations.add(TextDecoration.underline);
          break;
        case 'line-through':
          decorations.add(TextDecoration.lineThrough);
          break;
        case 'overline':
          decorations.add(TextDecoration.overline);
          break;
        case 'none':
          return TextDecoration.none;
      }
    }
    return decorations.isEmpty ? null : TextDecoration.combine(decorations);
  }

  /// `start` and `end` stay logical: the style resolver resolves them
  /// against the element's direction (and `match-parent` against the
  /// parent's; the `-webkit-` values also align block children there).
  static TextAlign? _textAlign(String value) {
    switch (value.trim().toLowerCase()) {
      case 'left':
      case '-webkit-left':
        return TextAlign.left;
      case 'right':
      case '-webkit-right':
        return TextAlign.right;
      case 'start':
      case 'match-parent':
        return TextAlign.start;
      case 'end':
        return TextAlign.end;
      case 'center':
      case '-webkit-center':
        return TextAlign.center;
      case 'justify':
        return TextAlign.justify;
    }
    return null;
  }

  static CssTextTransform? _textTransform(String value) {
    switch (value.trim().toLowerCase()) {
      case 'none':
        return CssTextTransform.none;
      case 'uppercase':
        return CssTextTransform.uppercase;
      case 'lowercase':
        return CssTextTransform.lowercase;
      case 'capitalize':
        return CssTextTransform.capitalize;
    }
    return null;
  }

  static CssDisplay? _display(String value) {
    switch (value.trim().toLowerCase()) {
      case 'none':
        return CssDisplay.none;
      case 'inline':
        return CssDisplay.inline;
      case 'inline-block':
        return CssDisplay.inlineBlock;
      case 'block':
        return CssDisplay.block;
      case 'flex':
        return CssDisplay.flex;
      case 'list-item':
        return CssDisplay.listItem;
      case 'table':
        return CssDisplay.table;
      case 'inline-table':
        // An inline-level table flows in line with siblings (treated like
        // inline-block: content-sized, horizontal flow).
        return CssDisplay.inlineBlock;
      case 'table-row':
        return CssDisplay.tableRow;
      case 'table-row-group':
      case 'table-header-group':
      case 'table-footer-group':
        return CssDisplay.tableRowGroup;
      case 'table-cell':
        return CssDisplay.tableCell;
    }
    return null;
  }

  static CssWhiteSpace? _whiteSpace(String value) {
    switch (value.trim().toLowerCase()) {
      case 'pre':
        return CssWhiteSpace.pre;
      case 'pre-wrap':
        return CssWhiteSpace.preWrap;
      case 'pre-line':
        return CssWhiteSpace.preLine;
      case 'normal':
        return CssWhiteSpace.normal;
      case 'nowrap':
        return CssWhiteSpace.nowrap;
    }
    return null;
  }

  static String? _listStyleType(String value) {
    for (final token in value.trim().toLowerCase().split(_whitespaceRun)) {
      switch (token) {
        case 'none':
        case 'disc':
        case 'circle':
        case 'square':
        case 'decimal':
        case 'decimal-leading-zero':
        case 'lower-alpha':
        case 'upper-alpha':
        case 'lower-roman':
        case 'upper-roman':
          return token;
      }
    }
    return null;
  }

  static CssLength? _nonNegativeLength(String value) {
    final length = CssLength.tryParse(value);
    if (length == null ||
        !length.value.isFinite ||
        length.value < 0 ||
        length.value > 1000000) {
      return null;
    }
    return length;
  }

  static double? _nonNegativeFinite(double? value) =>
      value != null && value.isFinite && value >= 0 ? value : null;

  static CssEdges _edges(String value) {
    final tokens = value.trim().split(_whitespaceRun);
    CssLength? at(int i) =>
        i < tokens.length ? CssLength.tryParse(tokens[i]) : null;
    switch (tokens.length) {
      case 1:
        final all = at(0);
        return CssEdges(top: all, right: all, bottom: all, left: all);
      case 2:
        final v = at(0), h = at(1);
        return CssEdges(top: v, bottom: v, right: h, left: h);
      case 3:
        return CssEdges(top: at(0), right: at(1), left: at(1), bottom: at(2));
      default:
        return CssEdges(top: at(0), right: at(1), bottom: at(2), left: at(3));
    }
  }

  static List<String> _splitCssTokens(String value) {
    final tokens = <String>[];
    var parenDepth = 0;
    var start = 0;
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c == 0x28) parenDepth++;
      if (c == 0x29 && parenDepth > 0) parenDepth--;
      // Whitespace inside parentheses stays in the token; whitespace at the
      // top level separates tokens and is dropped.
      if (parenDepth == 0 && isRegExpSpace(c)) {
        if (i > start) tokens.add(value.substring(start, i));
        start = i + 1;
      }
    }
    if (value.length > start) tokens.add(value.substring(start));
    return tokens;
  }

  static final _borderLonghand = RegExp(
    r'^border-(top|right|bottom|left)-(width|style|color)$',
  );

  static double? _borderWidth(
    String token, {
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    switch (token.toLowerCase()) {
      case 'thin':
        return 1.0;
      case 'medium':
        return 3.0;
      case 'thick':
        return 5.0;
    }
    return CssLength.tryParse(
      token,
    )?.resolve(fontSize: fontSize, rootFontSize: rootFontSize);
  }

  static CssBorderStyle? _borderStyle(String? value) => switch (value) {
    'none' || 'hidden' => CssBorderStyle.none,
    'solid' => CssBorderStyle.solid,
    'dashed' => CssBorderStyle.dashed,
    'dotted' => CssBorderStyle.dotted,
    'double' => CssBorderStyle.doubleLine,
    _ => null,
  };

  static Color? _colorFromShorthand(String value) {
    // Don't treat tokens inside url(...) as colors.
    final withoutUrl = replaceCssUrls(value).trim();
    for (final token in _splitCssTokens(withoutUrl)) {
      final c = CssColor.tryParse(token);
      if (c != null) return c;
    }
    // Email templates commonly declare a solid `background` followed by a
    // gradient using the same property. The CSS declaration map keeps the
    // latter value, so renderers without gradient painting still need a
    // sensible solid fallback. Use the first explicit gradient stop, which
    // matches the start edge and avoids dropping the background altogether.
    final gradientColor = _firstGradientColor(withoutUrl);
    if (gradientColor != null) return gradientColor;
    return CssColor.tryParse(withoutUrl);
  }

  static Color? _firstGradientColor(String value) {
    final lower = value.toLowerCase();
    if (!lower.contains('gradient(')) return null;

    final colorToken = firstColorToken(value);
    return colorToken == null ? null : CssColor.tryParse(colorToken);
  }

  /// Extracts the URL from a `url(...)` token (in `background[-image]`).
  ///
  /// Uses a linear scanner: the former `url\(\s*([^)]+?)\s*\)` expression
  /// backtracked cubically on `url(` followed by a long whitespace run.
  static String? _urlFrom(String value) => cssUrlArgument(value);

  static String? _gradientFrom(String value) {
    final image = value.trim();
    return image.toLowerCase().startsWith('linear-gradient(') &&
            image.endsWith(')')
        ? image
        : null;
  }

  /// CSS positions align against the available space after sizing the image.
  /// A third or fourth token can add an inward offset from a named edge.
  static ({Alignment alignment, Offset offset})? _parseBgPosition(
    String value,
    double fontSize,
    double rootFontSize,
  ) {
    final tokens = value.trim().toLowerCase().split(_whitespaceRun);
    if (tokens.length > 4) return null;
    if (tokens.length == 1) tokens.add('center');

    final split = tokens.length > 2 && !_isPositionKeyword(tokens[1]) ? 2 : 1;
    var x = tokens.sublist(0, split);
    var y = tokens.sublist(split);
    if (x.first == 'top' ||
        x.first == 'bottom' ||
        y.first == 'left' ||
        y.first == 'right') {
      if (!_isPositionKeyword(x.first) || !_isPositionKeyword(y.first)) {
        return null;
      }
      (x, y) = (y, x);
    }

    ({double anchor, double shift})? axis(List<String> values, Axis axis) {
      final edge = switch ((axis, values.first)) {
        (_, 'center') => 0.0,
        (Axis.horizontal, 'left') || (Axis.vertical, 'top') => -1.0,
        (Axis.horizontal, 'right') || (Axis.vertical, 'bottom') => 1.0,
        _ => null,
      };
      if (values.length == 1 && edge != null) {
        return (anchor: edge, shift: 0);
      }
      if (values.length > 2 ||
          (values.length == 2 && (edge == null || edge == 0))) {
        return null;
      }
      final length = CssLength.tryParse(values.last);
      if (length == null || length.isAuto) return null;
      final anchor = edge ?? -1.0;
      final sign = anchor == 1 ? -1.0 : 1.0;
      if (length.unit == CssLengthUnit.percent) {
        return (anchor: anchor + sign * length.value / 50, shift: 0);
      }
      final pixels = length.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
      );
      return pixels != null && pixels.isFinite
          ? (anchor: anchor, shift: sign * pixels)
          : null;
    }

    final horizontal = axis(x, Axis.horizontal);
    final vertical = axis(y, Axis.vertical);
    if (horizontal == null || vertical == null) return null;
    return (
      alignment: Alignment(horizontal.anchor, vertical.anchor),
      offset: Offset(horizontal.shift, vertical.shift),
    );
  }

  static bool _isPositionKeyword(String token) =>
      const {'left', 'right', 'top', 'bottom', 'center'}.contains(token);

  /// Normalises `background-size` to a value we can render: `cover`, `contain`,
  /// `100%` (scale to the box width), or a px width like `16px` (a sized sprite,
  /// e.g. an image bullet). Other values fall back to natural-size (null).
  static String? _backgroundSize(String value) {
    final v = value.trim().toLowerCase();
    if (v == 'cover' || v == 'contain') return v;
    // `100%` or `100% 100%` / `100% auto`: treat as full-width scale.
    if (v.startsWith('100%')) return '100%';
    final first = v.split(_whitespaceRun).first;
    if (first.endsWith('px') &&
        double.tryParse(first.substring(0, first.length - 2)) != null) {
      return first; // e.g. "16px"
    }
    return null;
  }

  static CssBackgroundRepeat? _backgroundRepeat(String value) {
    final tokens = replaceCssUrls(
      value,
    ).trim().toLowerCase().split(_whitespaceRun).where((t) => t.isNotEmpty);
    for (final token in tokens) {
      switch (token) {
        case 'repeat':
          return CssBackgroundRepeat.repeat;
        case 'repeat-x':
          return CssBackgroundRepeat.repeatX;
        case 'repeat-y':
          return CssBackgroundRepeat.repeatY;
        case 'no-repeat':
          return CssBackgroundRepeat.noRepeat;
      }
    }
    return null;
  }

  static _FontShorthand _fontShorthand(
    String value,
    double parent,
    double root,
    FontWeight inheritedFontWeight,
  ) {
    FontStyle? style;
    FontWeight? weight;
    double? size;
    String? lineHeight;
    String? sizeToken;
    String? weightToken;
    // `14px/20px` and `14px / 20px` both carry the line-height.
    final tokens = joinSlashes(value.trim()).split(_whitespaceRun);
    final remainder = <String>[];
    for (final t in tokens) {
      final s = _fontStyle(t);
      if (s != null) {
        style = s;
        continue;
      }
      final w = _fontWeight(t, parent: inheritedFontWeight);
      if (w != null && (t == 'bold' || int.tryParse(t) != null)) {
        weight = w;
        weightToken = t;
        continue;
      }
      final parts = t.split('/');
      final fs = _fontSize(parts.first, parent, root);
      if (fs != null && size == null) {
        size = fs;
        sizeToken = parts.first;
        if (parts.length > 1 && parts[1].isNotEmpty) lineHeight = parts[1];
        continue;
      }
      remainder.add(t);
    }
    final familyValue = remainder.isEmpty ? null : remainder.join(' ');
    final families = familyValue == null ? null : _fontFamilies(familyValue);
    final safeSize = size != null && size.isFinite && size >= 0 ? size : null;
    return _FontShorthand(
      style,
      weight,
      safeSize,
      families,
      lineHeight,
      sizeToken: sizeToken,
      weightToken: weightToken,
      familyValue: familyValue,
    );
  }
}

class _FontShorthand {
  _FontShorthand(
    this.fontStyle,
    this.fontWeight,
    this.fontSize,
    this.fontFamilies,
    this.lineHeight, {
    this.sizeToken,
    this.weightToken,
    this.familyValue,
  });
  final FontStyle? fontStyle;
  final FontWeight? fontWeight;
  final double? fontSize;
  final List<String>? fontFamilies;

  /// The raw `/line-height` part, if any.
  final String? lineHeight;
  final String? sizeToken;
  final String? weightToken;
  final String? familyValue;
}

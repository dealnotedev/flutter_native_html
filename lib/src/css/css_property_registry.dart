/// The CSS properties the renderer understands, with their inheritance,
/// initial values and value grammars.
///
/// Internal to the package. The declaration parser drops a declaration
/// whose value does not match its property's grammar
/// ([CssPropertyRegistry.isValidValue]), so an earlier valid declaration of
/// the same property still applies; `@supports` declaration tests use the
/// same check. The cascade uses the inheritance flags and initial values
/// for the CSS-wide keywords.
library;

import 'package:flutter/widgets.dart';

import 'css_background_parser.dart';
import 'css_declaration_expander.dart';
import 'css_flex_values.dart';
import 'css_length.dart';
import 'css_tokenizer.dart';
import 'css_values.dart';

/// What the renderer knows about one CSS property.
@immutable
final class CssPropertyInfo {
  /// Describes the property [name].
  const CssPropertyInfo(
    this.name, {
    required this.inherited,
    this.initial,
    this.longhands = const [],
  });

  /// The property name, lower case.
  final String name;

  /// Whether the property is inherited by default (CSS "Inherited: yes").
  final bool inherited;

  /// The CSS initial value, or null for a shorthand (whose initial value is
  /// that of each longhand) or when the specification leaves it to the user
  /// agent (`font-family`).
  final String? initial;

  /// The supported longhands a shorthand sets, in specification order;
  /// empty for a longhand.
  final List<String> longhands;

  /// Whether this property is a shorthand.
  bool get isShorthand => longhands.isNotEmpty;

  @override
  String toString() => 'CssPropertyInfo($name)';
}

/// The registry of supported CSS properties.
abstract final class CssPropertyRegistry {
  /// The property [name] (ASCII case-insensitive), or null when the renderer
  /// does not support it. Custom properties (`--name`) are not listed.
  static CssPropertyInfo? lookup(String name) =>
      _byName[name] ?? _byName[name.toLowerCase()];

  /// Whether declarations of [name] are understood: a listed property, an
  /// alias such as `word-wrap`, or any custom property (`--name`).
  static bool isSupported(String name) =>
      _isCustomProperty(name) ||
      lookup(name) != null ||
      _aliases.containsKey(name.toLowerCase());

  /// Whether [name] is inherited by default. Custom properties are; unknown
  /// properties are reported as not inherited.
  static bool isInherited(String name) {
    if (_isCustomProperty(name)) return true;
    final info = lookup(name) ?? lookup(_aliases[name.toLowerCase()] ?? '');
    return info?.inherited ?? false;
  }

  /// Whether `name: value` is a declaration the renderer accepts: a
  /// supported property ([isSupported]) whose value matches the property's
  /// grammar, a CSS-wide keyword, or a value with `var()` (checked again
  /// after substitution). A custom property accepts any value that is not
  /// blank, and `all` only the CSS-wide keywords.
  ///
  /// Values that are valid CSS but that the renderer cannot render are
  /// rejected too (`display: grid`, `width: -webkit-fill-available`), so
  /// that the fallback declared before them applies.
  static bool isValidValue(String property, String value) {
    if (value.trim().isEmpty) return false;
    final name = cssAsciiLowerCase(property);
    if (_isCustomProperty(name)) return true;
    final target = _aliases[name] ?? name;
    if (lookup(target) == null && target != 'all') return false;
    if (CssValues.wideKeyword(value) != null) return true;
    if (target == 'all') return false;
    if (CssValues.hasVar(value)) return true;
    return CssDeclarationExpander.expand(target, value) != null;
  }

  /// Whether [value] (not a CSS-wide keyword) matches the grammar of the
  /// longhand [name] (lower case). False for shorthands and unknown names.
  static bool isValidLonghand(String name, String value) {
    final grammar = _grammars[name];
    return grammar != null && grammar(value);
  }

  /// Every supported longhand that the `all` shorthand sets: all of them
  /// except `direction`.
  static final List<String> allLonghands = List.unmodifiable([
    for (final info in _all)
      if (!info.isShorthand && info.name != 'direction') info.name,
  ]);

  /// Every listed property, longhands and shorthands, in a stable order.
  static List<CssPropertyInfo> get all => _all;

  static bool _isCustomProperty(String name) =>
      name.length > 2 && name.startsWith('--');

  /// Legacy names that are parsed as another property.
  static const Map<String, String> _aliases = {'word-wrap': 'overflow-wrap'};

  static final Map<String, CssPropertyInfo> _byName = {
    for (final info in _all) info.name: info,
  };

  static final List<CssPropertyInfo> _all = List.unmodifiable(<CssPropertyInfo>[
    // Colour and background.
    CssPropertyInfo('color', inherited: true, initial: 'canvastext'),
    CssPropertyInfo('color-scheme', inherited: true, initial: 'normal'),
    CssPropertyInfo('opacity', inherited: false, initial: '1'),
    CssPropertyInfo(
      'background-color',
      inherited: false,
      initial: 'transparent',
    ),
    CssPropertyInfo('background-image', inherited: false, initial: 'none'),
    CssPropertyInfo('background-position', inherited: false, initial: '0% 0%'),
    // Internal: the colour the `background` shorthand took from a gradient
    // covering the box (CssDeclarationExpander.gradientSurfaceProperty).
    CssPropertyInfo(
      CssDeclarationExpander.gradientSurfaceProperty,
      inherited: false,
      initial: 'none',
    ),
    CssPropertyInfo('background-position-x', inherited: false, initial: '0%'),
    CssPropertyInfo('background-position-y', inherited: false, initial: '0%'),
    CssPropertyInfo('background-size', inherited: false, initial: 'auto'),
    CssPropertyInfo('background-repeat', inherited: false, initial: 'repeat'),
    CssPropertyInfo(
      'background-origin',
      inherited: false,
      initial: 'padding-box',
    ),
    CssPropertyInfo('background-clip', inherited: false, initial: 'border-box'),
    CssPropertyInfo(
      'background',
      inherited: false,
      longhands: [
        'background-image',
        'background-position',
        'background-position-x',
        'background-position-y',
        'background-size',
        'background-repeat',
        'background-origin',
        'background-clip',
        'background-color',
        CssDeclarationExpander.gradientSurfaceProperty,
      ],
    ),
    // Box shadow and outline.
    CssPropertyInfo('box-shadow', inherited: false, initial: 'none'),
    // Chrome still accepts the prefixed name as an alias.
    CssPropertyInfo(
      '-webkit-box-shadow',
      inherited: false,
      longhands: ['box-shadow'],
    ),
    CssPropertyInfo('outline-color', inherited: false, initial: 'currentcolor'),
    CssPropertyInfo('outline-style', inherited: false, initial: 'none'),
    CssPropertyInfo('outline-width', inherited: false, initial: 'medium'),
    CssPropertyInfo(
      'outline',
      inherited: false,
      longhands: ['outline-color', 'outline-style', 'outline-width'],
    ),
    CssPropertyInfo('outline-offset', inherited: false, initial: '0'),
    // Fonts and text.
    CssPropertyInfo('font-style', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-weight', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-size', inherited: true, initial: 'medium'),
    CssPropertyInfo('line-height', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-family', inherited: true),
    CssPropertyInfo('font-variant-caps', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-variant-numeric', inherited: true, initial: 'normal'),
    CssPropertyInfo(
      'font-variant',
      inherited: true,
      longhands: ['font-variant-caps', 'font-variant-numeric'],
    ),
    CssPropertyInfo('font-stretch', inherited: true, initial: 'normal'),
    CssPropertyInfo(
      'font',
      inherited: true,
      longhands: [
        'font-style',
        'font-variant-caps',
        'font-variant-numeric',
        'font-weight',
        'font-stretch',
        'font-size',
        'line-height',
        'font-family',
      ],
    ),
    CssPropertyInfo('letter-spacing', inherited: true, initial: 'normal'),
    CssPropertyInfo('text-shadow', inherited: true, initial: 'none'),
    CssPropertyInfo('text-align', inherited: true, initial: 'start'),
    CssPropertyInfo('text-transform', inherited: true, initial: 'none'),
    CssPropertyInfo('text-decoration-line', inherited: false, initial: 'none'),
    CssPropertyInfo(
      'text-decoration-color',
      inherited: false,
      initial: 'currentcolor',
    ),
    CssPropertyInfo(
      'text-decoration-style',
      inherited: false,
      initial: 'solid',
    ),
    CssPropertyInfo(
      'text-decoration-thickness',
      inherited: false,
      initial: 'auto',
    ),
    CssPropertyInfo(
      'text-decoration',
      inherited: false,
      longhands: [
        'text-decoration-line',
        'text-decoration-style',
        'text-decoration-color',
        'text-decoration-thickness',
      ],
    ),
    CssPropertyInfo('text-overflow', inherited: false, initial: 'clip'),
    CssPropertyInfo('white-space', inherited: true, initial: 'normal'),
    CssPropertyInfo('tab-size', inherited: true, initial: '8'),
    CssPropertyInfo('word-break', inherited: true, initial: 'normal'),
    CssPropertyInfo('overflow-wrap', inherited: true, initial: 'normal'),
    CssPropertyInfo('direction', inherited: true, initial: 'ltr'),
    CssPropertyInfo('vertical-align', inherited: false, initial: 'baseline'),
    CssPropertyInfo('visibility', inherited: true, initial: 'visible'),
    CssPropertyInfo('pointer-events', inherited: true, initial: 'auto'),
    // Lists.
    CssPropertyInfo('list-style-type', inherited: true, initial: 'disc'),
    CssPropertyInfo('list-style-position', inherited: true, initial: 'outside'),
    CssPropertyInfo('list-style-image', inherited: true, initial: 'none'),
    CssPropertyInfo(
      'list-style',
      inherited: true,
      longhands: ['list-style-type', 'list-style-position', 'list-style-image'],
    ),
    // Box model.
    CssPropertyInfo('display', inherited: false, initial: 'inline'),
    CssPropertyInfo('transform', inherited: false, initial: 'none'),
    CssPropertyInfo('box-sizing', inherited: false, initial: 'content-box'),
    CssPropertyInfo('container-type', inherited: false, initial: 'normal'),
    CssPropertyInfo('container-name', inherited: false, initial: 'none'),
    CssPropertyInfo('width', inherited: false, initial: 'auto'),
    CssPropertyInfo('height', inherited: false, initial: 'auto'),
    CssPropertyInfo('min-width', inherited: false, initial: 'auto'),
    CssPropertyInfo('min-height', inherited: false, initial: 'auto'),
    CssPropertyInfo('max-width', inherited: false, initial: 'none'),
    CssPropertyInfo('max-height', inherited: false, initial: 'none'),
    CssPropertyInfo('aspect-ratio', inherited: false, initial: 'auto'),
    CssPropertyInfo('margin-top', inherited: false, initial: '0'),
    CssPropertyInfo('margin-right', inherited: false, initial: '0'),
    CssPropertyInfo('margin-bottom', inherited: false, initial: '0'),
    CssPropertyInfo('margin-left', inherited: false, initial: '0'),
    CssPropertyInfo(
      'margin',
      inherited: false,
      longhands: ['margin-top', 'margin-right', 'margin-bottom', 'margin-left'],
    ),
    CssPropertyInfo('padding-top', inherited: false, initial: '0'),
    CssPropertyInfo('padding-right', inherited: false, initial: '0'),
    CssPropertyInfo('padding-bottom', inherited: false, initial: '0'),
    CssPropertyInfo('padding-left', inherited: false, initial: '0'),
    CssPropertyInfo(
      'padding',
      inherited: false,
      longhands: [
        'padding-top',
        'padding-right',
        'padding-bottom',
        'padding-left',
      ],
    ),
    // Borders.
    for (final side in ['top', 'right', 'bottom', 'left']) ...[
      CssPropertyInfo(
        'border-$side-width',
        inherited: false,
        initial: 'medium',
      ),
      CssPropertyInfo('border-$side-style', inherited: false, initial: 'none'),
      CssPropertyInfo(
        'border-$side-color',
        inherited: false,
        initial: 'currentcolor',
      ),
      CssPropertyInfo(
        'border-$side',
        inherited: false,
        longhands: [
          'border-$side-width',
          'border-$side-style',
          'border-$side-color',
        ],
      ),
    ],
    for (final part in ['width', 'style', 'color'])
      CssPropertyInfo(
        'border-$part',
        inherited: false,
        longhands: [
          'border-top-$part',
          'border-right-$part',
          'border-bottom-$part',
          'border-left-$part',
        ],
      ),
    CssPropertyInfo(
      'border',
      inherited: false,
      longhands: [
        for (final side in ['top', 'right', 'bottom', 'left'])
          for (final part in ['width', 'style', 'color']) 'border-$side-$part',
      ],
    ),
    for (final corner in [
      'top-left',
      'top-right',
      'bottom-right',
      'bottom-left',
    ])
      CssPropertyInfo('border-$corner-radius', inherited: false, initial: '0'),
    CssPropertyInfo(
      'border-radius',
      inherited: false,
      longhands: [
        'border-top-left-radius',
        'border-top-right-radius',
        'border-bottom-right-radius',
        'border-bottom-left-radius',
      ],
    ),
    // Tables.
    CssPropertyInfo('border-collapse', inherited: true, initial: 'separate'),
    CssPropertyInfo('border-spacing', inherited: true, initial: '0'),
    CssPropertyInfo('table-layout', inherited: false, initial: 'auto'),
    // Flow and overflow.
    CssPropertyInfo('float', inherited: false, initial: 'none'),
    CssPropertyInfo('clear', inherited: false, initial: 'none'),
    CssPropertyInfo('overflow-x', inherited: false, initial: 'visible'),
    CssPropertyInfo('overflow-y', inherited: false, initial: 'visible'),
    CssPropertyInfo(
      'overflow',
      inherited: false,
      longhands: ['overflow-x', 'overflow-y'],
    ),
    CssPropertyInfo('object-fit', inherited: false, initial: 'fill'),
    // Flexbox.
    CssPropertyInfo('flex-direction', inherited: false, initial: 'row'),
    CssPropertyInfo('flex-wrap', inherited: false, initial: 'nowrap'),
    CssPropertyInfo('flex-grow', inherited: false, initial: '0'),
    CssPropertyInfo('flex-shrink', inherited: false, initial: '1'),
    CssPropertyInfo('flex-basis', inherited: false, initial: 'auto'),
    CssPropertyInfo(
      'flex',
      inherited: false,
      longhands: ['flex-grow', 'flex-shrink', 'flex-basis'],
    ),
    CssPropertyInfo(
      'flex-flow',
      inherited: false,
      longhands: ['flex-direction', 'flex-wrap'],
    ),
    CssPropertyInfo('align-items', inherited: false, initial: 'normal'),
    CssPropertyInfo('align-self', inherited: false, initial: 'auto'),
    CssPropertyInfo('align-content', inherited: false, initial: 'normal'),
    CssPropertyInfo('justify-content', inherited: false, initial: 'normal'),
    CssPropertyInfo(
      'place-content',
      inherited: false,
      longhands: ['align-content', 'justify-content'],
    ),
    CssPropertyInfo('order', inherited: false, initial: '0'),
    CssPropertyInfo('row-gap', inherited: false, initial: 'normal'),
    CssPropertyInfo('column-gap', inherited: false, initial: 'normal'),
    CssPropertyInfo(
      'gap',
      inherited: false,
      longhands: ['row-gap', 'column-gap'],
    ),
    // The `-webkit-` flexbox names Chrome accepts as aliases: each expands
    // to the longhands of the standard property.
    for (final MapEntry(key: alias, value: target)
        in CssFlexValues.aliases.entries)
      CssPropertyInfo(
        alias,
        inherited: false,
        longhands: switch (target) {
          'flex' => const ['flex-grow', 'flex-shrink', 'flex-basis'],
          'flex-flow' => const ['flex-direction', 'flex-wrap'],
          _ => [target],
        },
      ),
    // The legacy `display: -webkit-box` (with `-webkit-line-clamp`, the
    // usual way to clamp text to a few lines).
    for (final MapEntry(key: name, value: initial)
        in CssFlexValues.initialValues.entries)
      if (name.startsWith('-webkit-'))
        CssPropertyInfo(name, inherited: false, initial: initial),
  ]);

  // --- Value grammars ---

  /// The grammar of each supported longhand; values are never CSS-wide
  /// keywords or `var()` references here.
  static final Map<String, bool Function(String)> _grammars = {
    for (final name in const [
      'color',
      'background-color',
      'text-decoration-color',
      'border-top-color',
      'border-right-color',
      'border-bottom-color',
      'border-left-color',
      'outline-color',
    ])
      name: CssValues.isColor,
    'color-scheme': _colorScheme,
    'opacity': (v) => _single(v, (c) => CssValues.numberOrPercent(c) != null),
    'background-image': (v) => CssBackgroundParser.imageList(v) != null,
    'background-position': (v) => CssBackgroundParser.positionList(v) != null,
    'background-position-x': (v) =>
        CssBackgroundParser.positionAxisList(v, Axis.horizontal) != null,
    'background-position-y': (v) =>
        CssBackgroundParser.positionAxisList(v, Axis.vertical) != null,
    'background-size': (v) => CssBackgroundParser.sizeList(v) != null,
    'background-repeat': (v) => CssBackgroundParser.repeatList(v) != null,
    'background-origin': (v) =>
        CssBackgroundParser.boxList(v, clip: false) != null,
    'background-clip': (v) =>
        CssBackgroundParser.boxList(v, clip: true) != null,
    'box-shadow': (v) => CssBackgroundParser.boxShadows(v) != null,
    'text-shadow': (v) => CssBackgroundParser.textShadows(v) != null,
    'outline-style': (v) => CssBackgroundParser.outlineStyle(v) != null,
    'outline-width': (v) => CssValues.borderWidthOf(v) != null,
    'outline-offset': (v) => CssValues.lengthOf(v, percentages: false) != null,
    'font-style': (v) => CssValues.fontStyle(v) != null,
    'font-weight': (v) =>
        CssValues.fontWeight(v, parent: FontWeight.normal) != null,
    // Any viewport resolves the units: only the syntax is checked.
    'font-size': (v) =>
        CssValues.fontSize(
          v,
          parent: 16,
          root: 16,
          medium: 16,
          viewportWidth: 100,
          viewportHeight: 100,
        ) !=
        null,
    'line-height': _lineHeight,
    'font-family': (v) => CssValues.fontFamilies(v) != null,
    'font-variant-caps': (v) => CssValues.fontVariantCaps(v) != null,
    'font-variant-numeric': (v) => CssValues.fontVariantNumeric(v) != null,
    'font-stretch': (v) => CssValues.fontStretch(v) != null,
    'letter-spacing': (v) =>
        CssValues.keyword(v) == 'normal' || CssValues.lengthOf(v) != null,
    'text-align': (v) => CssValues.textAlign(v) != null,
    'text-transform': (v) => CssValues.textTransform(v) != null,
    'text-decoration-line': _textDecorationLine,
    'text-decoration-style': (v) => CssValues.textDecorationStyle(v) != null,
    'text-decoration-thickness': (v) =>
        _keywordIn(v, const {'auto', 'from-font'}) ||
        CssValues.lengthOf(v, negative: false) != null,
    'text-overflow': (v) => _keywordIn(v, const {'clip', 'ellipsis'}),
    'white-space': (v) => CssValues.whiteSpace(v) != null,
    'tab-size': (v) => CssValues.tabSize(v) != null,
    'word-break': (v) => CssValues.wordBreak(v) != null,
    'overflow-wrap': (v) => CssValues.overflowWrap(v) != null,
    'direction': (v) => _keywordIn(v, const {'ltr', 'rtl'}),
    'vertical-align': (v) => CssValues.verticalAlign(v) != null,
    'visibility': (v) => _keywordIn(v, const {'visible', 'hidden', 'collapse'}),
    'pointer-events': (v) => _keywordIn(v, const {
      'auto',
      'none',
      'visiblepainted',
      'visiblefill',
      'visiblestroke',
      'visible',
      'painted',
      'fill',
      'stroke',
      'all',
      'bounding-box',
    }),
    'list-style-type': (v) => CssValues.listStyleType(v) != null,
    'list-style-position': (v) => _keywordIn(v, const {'inside', 'outside'}),
    'list-style-image': (v) {
      if (CssValues.keyword(v) == 'none') return true;
      final component = CssValues.single(v);
      return component != null && CssValues.url(component) != null;
    },
    'display': (v) => CssValues.display(v) != null,
    'transform': (v) => CssValues.translations(v) != null,
    'box-sizing': (v) => CssValues.boxSizing(v) != null,
    'container-type': (v) =>
        const {'normal', 'inline-size', 'size'}.contains(CssValues.keyword(v)),
    'container-name': (v) {
      final words = CssValues.words(v);
      return words.isNotEmpty && words.every((part) => part is CssIdentToken);
    },
    // The intrinsic sizing keywords (`fit-content`, `min-content`,
    // `max-content`, `stretch` and the `-webkit-` forms Chrome accepts) are
    // valid too: `width:600px; width:-webkit-fill-available` fills the
    // containing block, as in Chrome.
    for (final name in const ['width', 'height', 'min-width', 'min-height'])
      name: (v) =>
          CssValues.keyword(v) == 'auto' ||
          CssValues.sizingKeyword(v) != null ||
          CssValues.lengthOf(v, negative: false) != null,
    for (final name in const ['max-width', 'max-height'])
      name: (v) =>
          CssValues.keyword(v) == 'none' ||
          CssValues.sizingKeyword(v) != null ||
          CssValues.lengthOf(v, negative: false) != null,
    'aspect-ratio': _aspectRatio,
    for (final side in const ['top', 'right', 'bottom', 'left']) ...{
      'margin-$side': (v) =>
          _single(v, (c) => CssLength.fromComponent(c) != null),
      'padding-$side': (v) => CssValues.lengthOf(v, negative: false) != null,
      'border-$side-width': (v) => CssValues.borderWidthOf(v) != null,
      'border-$side-style': (v) => CssValues.borderStyle(v) != null,
    },
    for (final corner in const [
      'top-left',
      'top-right',
      'bottom-right',
      'bottom-left',
    ])
      'border-$corner-radius': (v) => CssValues.cornerRadius(v) != null,
    'border-collapse': (v) => _keywordIn(v, const {'collapse', 'separate'}),
    'border-spacing': _borderSpacing,
    'table-layout': (v) => _keywordIn(v, const {'auto', 'fixed'}),
    'float': (v) => _keywordIn(v, const {
      'none',
      'left',
      'right',
      'inline-start',
      'inline-end',
    }),
    'clear': (v) => _keywordIn(v, const {
      'none',
      'left',
      'right',
      'both',
      'inline-start',
      'inline-end',
    }),
    for (final name in const ['overflow-x', 'overflow-y'])
      name: (v) =>
          _keywordIn(v, const {'visible', 'hidden', 'clip', 'scroll', 'auto'}),
    'object-fit': (v) => CssValues.objectFit(v) != null,
    for (final name in const ['flex-grow', 'flex-shrink'])
      name: (v) => CssValues.numberOf(v, min: 0) != null,
    'flex-basis': (v) =>
        _keywordIn(v, const {'auto', 'content'}) ||
        CssValues.lengthOf(v, negative: false) != null,
    for (final name in CssFlexValues.initialValues.keys)
      name: (v) => CssFlexValues.isValid(name, v) ?? false,
  };

  static bool _keywordIn(String value, Set<String> keywords) =>
      keywords.contains(CssValues.keyword(value));

  static bool _single(String value, bool Function(CssComponentValue) test) {
    final component = CssValues.single(value);
    return component != null && test(component);
  }

  static bool _colorScheme(String value) {
    final words = CssValues.words(value);
    if (words.isEmpty) return false;
    final names = [for (final word in words) CssValues.ident(word)];
    if (names.contains(null)) return false;
    if (names.length == 1 && names.single == 'normal') return true;
    if (names.contains('normal')) return false;
    final schemes = names.where((name) => name != 'only').length;
    final only = names.length - schemes;
    return schemes > 0 && only <= 1;
  }

  static bool _lineHeight(String value) {
    final component = CssValues.single(value);
    if (component == null) return false;
    if (CssValues.ident(component) == 'normal') return true;
    return CssValues.number(component, min: 0) != null ||
        CssValues.length(component, negative: false) != null;
  }

  static bool _textDecorationLine(String value) {
    final words = CssValues.words(value);
    if (words.isEmpty) return false;
    final names = [for (final word in words) CssValues.ident(word)];
    if (names.length == 1 && names.single == 'none') return true;
    const lines = {'underline', 'overline', 'line-through', 'blink'};
    return names.every(lines.contains) && names.toSet().length == names.length;
  }

  static bool _aspectRatio(String value) {
    final words = CssValues.words(value);
    var auto = false;
    final ratio = <CssComponentValue>[];
    for (final word in words) {
      if (CssValues.ident(word) == 'auto' && !auto) {
        auto = true;
      } else {
        ratio.add(word);
      }
    }
    if (ratio.isEmpty) return auto && words.length == 1;
    // `<number [0,inf]> [ / <number [0,inf]> ]?`
    if (ratio.length != 1 && ratio.length != 3) return false;
    if (CssValues.number(ratio[0], min: 0) == null) return false;
    if (ratio.length == 3) {
      final slash = ratio[1];
      return slash is CssDelimToken &&
          slash.value == '/' &&
          CssValues.number(ratio[2], min: 0) != null;
    }
    return true;
  }

  static bool _borderSpacing(String value) {
    final words = CssValues.words(value);
    if (words.isEmpty || words.length > 2) return false;
    return words.every(
      (word) =>
          CssValues.length(word, percentages: false, negative: false) != null,
    );
  }
}

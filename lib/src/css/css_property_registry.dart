/// The CSS properties the renderer understands, with their inheritance and
/// initial values.
///
/// Internal to the package. `@supports` declaration tests consult it today;
/// the value parsers of the cascade use it to expand shorthands and to reset
/// properties to their initial values.
library;

import 'package:flutter/foundation.dart';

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

  /// Whether `name: value` is a declaration the renderer accepts.
  ///
  /// For now this means a supported property ([isSupported]) with a value
  /// that is not blank. The value grammars of each property will replace
  /// this check; until then `@supports (display: grid)` is true because
  /// `display` is supported.
  static bool isValidValue(String property, String value) =>
      isSupported(property) && value.trim().isNotEmpty;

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
    CssPropertyInfo('background-size', inherited: false, initial: 'auto'),
    CssPropertyInfo('background-repeat', inherited: false, initial: 'repeat'),
    CssPropertyInfo(
      'background',
      inherited: false,
      longhands: [
        'background-image',
        'background-position',
        'background-size',
        'background-repeat',
        'background-color',
      ],
    ),
    // Fonts and text.
    CssPropertyInfo('font-style', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-weight', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-size', inherited: true, initial: 'medium'),
    CssPropertyInfo('line-height', inherited: true, initial: 'normal'),
    CssPropertyInfo('font-family', inherited: true),
    CssPropertyInfo(
      'font',
      inherited: true,
      longhands: [
        'font-style',
        'font-weight',
        'font-size',
        'line-height',
        'font-family',
      ],
    ),
    CssPropertyInfo('letter-spacing', inherited: true, initial: 'normal'),
    CssPropertyInfo('text-align', inherited: true, initial: 'start'),
    CssPropertyInfo('text-transform', inherited: true, initial: 'none'),
    CssPropertyInfo('text-decoration-line', inherited: false, initial: 'none'),
    CssPropertyInfo(
      'text-decoration-color',
      inherited: false,
      initial: 'currentcolor',
    ),
    CssPropertyInfo(
      'text-decoration',
      inherited: false,
      longhands: ['text-decoration-line', 'text-decoration-color'],
    ),
    CssPropertyInfo('text-overflow', inherited: false, initial: 'clip'),
    CssPropertyInfo('white-space', inherited: true, initial: 'normal'),
    CssPropertyInfo('word-break', inherited: true, initial: 'normal'),
    CssPropertyInfo('overflow-wrap', inherited: true, initial: 'normal'),
    CssPropertyInfo('direction', inherited: true, initial: 'ltr'),
    CssPropertyInfo('vertical-align', inherited: false, initial: 'baseline'),
    CssPropertyInfo('visibility', inherited: true, initial: 'visible'),
    CssPropertyInfo('pointer-events', inherited: true, initial: 'auto'),
    // Lists.
    CssPropertyInfo('list-style-type', inherited: true, initial: 'disc'),
    CssPropertyInfo(
      'list-style',
      inherited: true,
      longhands: ['list-style-type'],
    ),
    // Box model.
    CssPropertyInfo('display', inherited: false, initial: 'inline'),
    CssPropertyInfo('box-sizing', inherited: false, initial: 'content-box'),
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
    CssPropertyInfo('align-items', inherited: false, initial: 'normal'),
    CssPropertyInfo('justify-content', inherited: false, initial: 'normal'),
  ]);
}

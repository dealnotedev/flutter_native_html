import 'css_background_parser.dart';
import 'css_color.dart';
import 'css_flex_values.dart';
import 'css_length.dart';
import 'css_property_registry.dart';
import 'css_tokenizer.dart';
import 'css_values.dart';

/// Expands shorthands into their longhands and validates declarations, on
/// the component values of the CSS tokenizer.
///
/// [expand] runs when a declaration block is parsed, so the cascade compares
/// longhands (each keeping the priority of its declaration), and again after
/// `var()` substitution for a shorthand whose value referenced a custom
/// property. A value that does not match the property's grammar expands to
/// null and the declaration is dropped, so an earlier valid declaration of
/// the same property still applies.
class CssDeclarationExpander {
  const CssDeclarationExpander._();

  /// The longhands `property: value` sets, or null when the value is invalid
  /// for a supported property.
  ///
  /// A longhand maps to itself once its value is valid; a CSS-wide keyword
  /// sets every longhand of a shorthand; `all` sets every supported longhand
  /// but `direction`. Properties the renderer does not know (and custom
  /// properties) map to themselves unvalidated, so handlers can still read
  /// them. [property] must be lower case.
  static Map<String, String>? expand(String property, String value) {
    if (property.startsWith('--')) return {property: value};
    final info = CssPropertyRegistry.lookup(property);
    if (info == null) {
      if (property != 'all') return {property: value};
      final keyword = CssValues.wideKeyword(value);
      return keyword == null
          ? null
          : {
              for (final longhand in CssPropertyRegistry.allLonghands)
                longhand: keyword,
            };
    }
    if (value.trim().isEmpty) return null;
    final keyword = CssValues.wideKeyword(value);
    if (!info.isShorthand) {
      final valid =
          keyword != null ||
          CssPropertyRegistry.isValidLonghand(property, value);
      if (!valid) return null;
      // `background-position` is the shorthand of its axis longhands.
      if (property == 'background-position') {
        return {
          property: value,
          'background-position-x': 'initial',
          'background-position-y': 'initial',
        };
      }
      return {property: value};
    }
    if (keyword != null) {
      return {for (final longhand in info.longhands) longhand: keyword};
    }
    final source = _Source(value);
    final words = source.words;
    if (words.isEmpty) return null;
    final side = property.startsWith('border-')
        ? property.substring('border-'.length)
        : '';
    switch (property) {
      case 'margin' || 'padding':
        return _boxSides(source, property, (word) {
          final length = property == 'margin'
              ? CssLength.fromComponent(word)
              : CssValues.length(word, negative: false);
          return length != null;
        });
      case 'border-width':
        return _sides(source, 'border-%-width', _isBorderWidth);
      case 'border-style':
        return _sides(source, 'border-%-style', _isBorderStyle);
      case 'border-color':
        return _sides(source, 'border-%-color', CssColor.isValidComponent);
      case 'border':
        return _border(source, _sideNames);
      case 'border-radius':
        return _borderRadius(source);
      case 'flex':
        return _flex(source);
      case 'flex-flow':
        return CssFlexValues.flexFlow(value);
      case 'place-content':
        // `<align-content> <justify-content>?`; one value sets both.
        if (words.length > 2) return null;
        final align = source.text(words.first);
        final justify = words.length == 2 ? source.text(words.last) : align;
        if (CssFlexValues.alignContent(align) == null ||
            CssFlexValues.justifyContent(justify) == null) {
          // `place-content: safe center` is one value of two words.
          if (CssFlexValues.alignContent(value) == null ||
              CssFlexValues.justifyContent(value) == null) {
            return null;
          }
          return {'align-content': value, 'justify-content': value};
        }
        return {'align-content': align, 'justify-content': justify};
      case final alias when CssFlexValues.aliases.containsKey(alias):
        return expand(CssFlexValues.aliases[alias]!, value);
      case 'font':
        return _font(source);
      case 'background':
        return _background(source);
      case 'outline':
        return _outline(source);
      case '-webkit-box-shadow':
        return CssPropertyRegistry.isValidLonghand('box-shadow', value)
            ? {'box-shadow': value}
            : null;
      case 'list-style':
        return _listStyle(source);
      case 'overflow':
        if (words.length > 2) return null;
        final keywords = [for (final word in words) CssValues.ident(word)];
        if (!keywords.every(_overflowKeywords.contains)) return null;
        return {'overflow-x': keywords.first!, 'overflow-y': keywords.last!};
      case 'text-decoration':
        return _textDecoration(source);
      case 'font-variant':
        return _fontVariant(source);
      case 'gap':
        if (words.length > 2) return null;
        final texts = [for (final word in words) source.text(word)];
        if (!texts.every(
          (text) => CssPropertyRegistry.isValidLonghand('row-gap', text),
        )) {
          return null;
        }
        return {'row-gap': texts.first, 'column-gap': texts.last};
    }
    if (_sideNames.contains(side)) return _border(source, [side]);
    return null;
  }

  static const _sideNames = ['top', 'right', 'bottom', 'left'];
  static const _corners = [
    'top-left',
    'top-right',
    'bottom-right',
    'bottom-left',
  ];
  static const _overflowKeywords = {
    'visible',
    'hidden',
    'clip',
    'scroll',
    'auto',
  };

  static bool _isBorderWidth(CssComponentValue word) =>
      CssValues.borderWidth(word) != null;

  static bool _isBorderStyle(CssComponentValue word) =>
      CssValues.borderStyleKeyword(CssValues.ident(word)) != null;

  /// The four sides from one to four words (top, right, bottom, left).
  static List<T>? _four<T>(List<T> tokens) {
    if (tokens.isEmpty || tokens.length > 4) return null;
    final top = tokens[0];
    final right = tokens.length > 1 ? tokens[1] : top;
    return [
      top,
      right,
      tokens.length > 2 ? tokens[2] : top,
      tokens.length > 3 ? tokens[3] : right,
    ];
  }

  static Map<String, String>? _boxSides(
    _Source source,
    String property,
    bool Function(CssComponentValue) valid,
  ) => _sides(source, '$property-%', valid);

  /// Expands one to four words into `pattern` with `%` replaced by each side.
  static Map<String, String>? _sides(
    _Source source,
    String pattern,
    bool Function(CssComponentValue) valid,
  ) {
    final words = source.words;
    // An invalid shorthand must not partially overwrite an earlier value.
    if (!words.every(valid)) return null;
    final values = _four([for (final word in words) source.text(word)]);
    if (values == null) return null;
    return {
      for (var i = 0; i < _sideNames.length; i++)
        pattern.replaceFirst('%', _sideNames[i]): values[i],
    };
  }

  /// `border` and `border-<side>`: a width, a style and a colour in any
  /// order, each at most once; omitted parts are reset to their initial
  /// values. Anything else makes the declaration invalid.
  static Map<String, String>? _border(_Source source, List<String> sides) {
    String? width, style, color;
    for (final word in source.words) {
      if (style == null && _isBorderStyle(word)) {
        style = CssValues.ident(word);
      } else if (width == null && _isBorderWidth(word)) {
        width = source.text(word);
      } else if (color == null && CssColor.isValidComponent(word)) {
        color = source.text(word);
      } else {
        return null;
      }
    }
    return {
      for (final side in sides) ...{
        'border-$side-width': width ?? 'medium',
        'border-$side-style': style ?? 'none',
        'border-$side-color': color ?? 'currentcolor',
      },
    };
  }

  /// `border-radius: <lp>{1,4} [ / <lp>{1,4} ]?`: each corner gets its
  /// horizontal and (when it differs) vertical radius.
  static Map<String, String>? _borderRadius(_Source source) {
    final horizontal = <String>[];
    final vertical = <String>[];
    var slash = false;
    for (final word in source.words) {
      if (word is CssDelimToken && word.value == '/') {
        if (slash || horizontal.isEmpty) return null;
        slash = true;
        continue;
      }
      if (CssValues.length(word, negative: false) == null) return null;
      (slash ? vertical : horizontal).add(source.text(word));
    }
    if (slash && vertical.isEmpty) return null;
    final h = _four(horizontal);
    final v = slash ? _four(vertical) : h;
    if (h == null || v == null) return null;
    return {
      for (var i = 0; i < _corners.length; i++)
        'border-${_corners[i]}-radius': h[i] == v[i] ? h[i] : '${h[i]} ${v[i]}',
    };
  }

  /// `flex: none | auto | [<grow> <shrink>? || <basis>]`.
  static Map<String, String>? _flex(_Source source) {
    final words = source.words;
    if (words.length == 1) {
      switch (CssValues.ident(words.single)) {
        case 'none':
          return {'flex-grow': '0', 'flex-shrink': '0', 'flex-basis': 'auto'};
        case 'auto':
          return {'flex-grow': '1', 'flex-shrink': '1', 'flex-basis': 'auto'};
      }
    }
    if (words.length > 3) return null;
    String? grow, shrink, basis;
    bool isFactor(CssComponentValue word) =>
        CssValues.number(word, min: 0) != null;
    bool isBasis(CssComponentValue word) {
      final name = CssValues.ident(word);
      if (name != null) return name == 'auto' || name == 'content';
      return CssValues.length(word, negative: false) != null;
    }

    var i = 0;
    // The basis can go before or after the two consecutive factors.
    if (i < words.length && !isFactor(words[i]) && isBasis(words[i])) {
      basis = source.text(words[i++]);
    }
    if (i < words.length && isFactor(words[i])) {
      grow = source.text(words[i++]);
      if (i < words.length && isFactor(words[i])) {
        shrink = source.text(words[i++]);
      }
    }
    if (basis == null && i < words.length && isBasis(words[i])) {
      basis = source.text(words[i++]);
    }
    if (i != words.length || (grow == null && basis == null)) return null;
    return {
      'flex-grow': grow ?? '1',
      'flex-shrink': shrink ?? '1',
      // `flex: 1` is `1 1 0%`; a lone basis keeps the factors at 1.
      'flex-basis': basis ?? '0%',
    };
  }

  /// The system font keywords of the `font` shorthand. They expand to the
  /// platform UI font at the size browsers use for form controls.
  static const _systemFonts = {
    'caption',
    'icon',
    'menu',
    'message-box',
    'small-caption',
    'status-bar',
  };

  /// `font`: `[style || variant || weight || stretch]? size [/ line-height]?
  /// family#`, or a system font keyword. Every font longhand is set,
  /// omitted ones to their initial values.
  static Map<String, String>? _font(_Source source) {
    final words = source.words;
    if (words.length == 1) {
      final name = CssValues.ident(words.single);
      if (_systemFonts.contains(name)) {
        return _fontLonghands(
          size: '13.333333px',
          family: 'system-ui',
          weight: 'normal',
        );
      }
    }
    String? style, caps, weight, stretch;
    var normals = 0;
    var i = 0;
    for (; i < words.length; i++) {
      final word = words[i];
      final name = CssValues.ident(word);
      if (name == 'normal') {
        normals++;
      } else if (style == null && (name == 'italic' || name == 'oblique')) {
        style = name;
        // `oblique 10deg`
        if (name == 'oblique' &&
            i + 1 < words.length &&
            CssValues.fontStyle('oblique ${source.text(words[i + 1])}') !=
                null &&
            words[i + 1] is! CssIdentToken) {
          style = 'oblique ${source.text(words[++i])}';
        }
      } else if (caps == null && name == 'small-caps') {
        caps = name;
      } else if (weight == null && _isFontWeight(word)) {
        weight = source.text(word);
      } else if (stretch == null &&
          name != null &&
          CssValues.fontStretchKeywords.containsKey(name)) {
        stretch = name;
      } else {
        break;
      }
      final count =
          normals +
          (style == null ? 0 : 1) +
          (caps == null ? 0 : 1) +
          (weight == null ? 0 : 1) +
          (stretch == null ? 0 : 1);
      if (count > 4) return null;
    }
    // The size is required.
    if (i >= words.length) return null;
    final sizeWord = words[i++];
    if (!_isFontSize(sizeWord)) {
      // A number before the size was a weight when the size follows.
      return null;
    }
    String? lineHeight;
    if (i < words.length && words[i] is CssDelimToken) {
      if ((words[i] as CssDelimToken).value != '/') return null;
      if (i + 1 >= words.length) return null;
      final lineWord = words[i + 1];
      lineHeight = source.text(lineWord);
      if (!CssPropertyRegistry.isValidLonghand('line-height', lineHeight)) {
        return null;
      }
      i += 2;
    }
    if (i >= words.length) return null;
    final familyStart = words[i].start;
    final family = source.value.substring(familyStart).trim();
    if (CssValues.fontFamilies(family) == null) return null;
    return _fontLonghands(
      style: style,
      caps: caps,
      weight: weight,
      stretch: stretch,
      size: source.text(sizeWord),
      lineHeight: lineHeight,
      family: family,
    );
  }

  static Map<String, String> _fontLonghands({
    String? style,
    String? caps,
    String? weight,
    String? stretch,
    required String size,
    String? lineHeight,
    required String family,
  }) => {
    'font-style': style ?? 'normal',
    'font-variant-caps': caps ?? 'normal',
    'font-variant-numeric': 'normal',
    'font-weight': weight ?? 'normal',
    'font-stretch': stretch ?? 'normal',
    'font-size': size,
    'line-height': lineHeight ?? 'normal',
    'font-family': family,
  };

  static bool _isFontWeight(CssComponentValue word) {
    final name = CssValues.ident(word);
    if (name != null) {
      return name == 'bold' || name == 'bolder' || name == 'lighter';
    }
    final number = CssValues.number(word);
    return number != null && number >= 1 && number <= 1000;
  }

  static bool _isFontSize(CssComponentValue word) {
    final name = CssValues.ident(word);
    if (name != null) {
      return CssValues.fontSizeKeywords.containsKey(name) ||
          name == 'smaller' ||
          name == 'larger';
    }
    return CssValues.length(word, negative: false) != null;
  }

  /// `font-variant`: `normal`, `none`, or keywords of its sub-properties.
  /// Caps and numeric keywords set those longhands; ligature, east-asian,
  /// alternate, position and emoji keywords are valid but not rendered.
  static Map<String, String>? _fontVariant(_Source source) {
    final words = source.words;
    final keywords = [for (final word in words) CssValues.ident(word)];
    if (keywords.contains(null)) return null;
    if (keywords.length == 1 &&
        (keywords.single == 'normal' || keywords.single == 'none')) {
      return {'font-variant-caps': 'normal', 'font-variant-numeric': 'normal'};
    }
    String? caps;
    final numeric = <String>[];
    for (final keyword in keywords) {
      if (CssValues.fontVariantCapsKeyword(keyword) != null &&
          keyword != 'normal') {
        if (caps != null) return null;
        caps = keyword;
      } else if (_numericKeywords.contains(keyword)) {
        numeric.add(keyword!);
      } else if (!_otherVariantKeywords.contains(keyword)) {
        return null;
      }
    }
    if (numeric.isNotEmpty &&
        CssValues.fontVariantNumericKeywords(numeric) == null) {
      return null;
    }
    return {
      'font-variant-caps': caps ?? 'normal',
      'font-variant-numeric': numeric.isEmpty ? 'normal' : numeric.join(' '),
    };
  }

  static const _numericKeywords = {
    'lining-nums',
    'oldstyle-nums',
    'proportional-nums',
    'tabular-nums',
    'diagonal-fractions',
    'stacked-fractions',
    'ordinal',
    'slashed-zero',
  };

  static const _otherVariantKeywords = {
    'common-ligatures',
    'no-common-ligatures',
    'discretionary-ligatures',
    'no-discretionary-ligatures',
    'historical-ligatures',
    'no-historical-ligatures',
    'contextual',
    'no-contextual',
    'jis78',
    'jis83',
    'jis90',
    'jis04',
    'simplified',
    'traditional',
    'full-width',
    'proportional-width',
    'ruby',
    'historical-forms',
    'sub',
    'super',
    'emoji',
    'text',
    'unicode',
  };

  /// `list-style: <type> || <position> || <image>`.
  static Map<String, String>? _listStyle(_Source source) {
    String? type;
    String? position;
    String? image;
    var nones = 0;
    for (final word in source.words) {
      final name = CssValues.ident(word);
      if (name == 'none') {
        nones++;
      } else if (position == null && (name == 'inside' || name == 'outside')) {
        position = name;
      } else if (image == null && CssValues.url(word) != null) {
        image = source.text(word);
      } else if (type == null &&
          CssValues.listStyleType(source.text(word)) != null) {
        // The text as written: a string marker stays a string.
        type = source.text(word);
      } else {
        return null;
      }
    }
    // `none` sets whichever of the type and image is not otherwise given.
    final free = (type == null ? 1 : 0) + (image == null ? 1 : 0);
    if (nones > free) return null;
    if (type == null && nones > 0) type = 'none';
    return {
      'list-style-type': type ?? 'disc',
      'list-style-position': position ?? 'outside',
      'list-style-image': image ?? 'none',
    };
  }

  /// `text-decoration: <line> || <style> || <color> || <thickness>`. Every
  /// longhand the value omits is set to its initial value.
  static Map<String, String>? _textDecoration(_Source source) {
    final lines = <String>{};
    var none = false;
    String? style, color, thickness;
    for (final word in source.words) {
      final name = CssValues.ident(word);
      if (name == 'none' && lines.isEmpty && !none) {
        none = true;
      } else if (!none &&
          const {
            'underline',
            'overline',
            'line-through',
            'blink',
          }.contains(name) &&
          lines.add(name!)) {
        // A line keyword.
      } else if (style == null &&
          CssValues.textDecorationStyleKeyword(name) != null) {
        style = name;
      } else if (thickness == null &&
          (name == 'auto' ||
              name == 'from-font' ||
              (name == null &&
                  CssValues.length(word, negative: false) != null))) {
        thickness = source.text(word);
      } else if (color == null && CssColor.isValidComponent(word)) {
        color = source.text(word);
      } else {
        return null;
      }
    }
    return {
      'text-decoration-line': lines.isEmpty ? 'none' : lines.join(' '),
      'text-decoration-style': style ?? 'solid',
      'text-decoration-color': color ?? 'currentcolor',
      'text-decoration-thickness': thickness ?? 'auto',
    };
  }

  /// `background`: layers separated by commas, the colour only in the last.
  /// Every layer sets its entry of each layer list; an image the renderer
  /// cannot draw is `none`, and when the layers set no colour such an image
  /// contributes its first colour stop as the fallback colour. So does a
  /// single opaque gradient that covers the whole box, which then also
  /// gives the box a surface colour for contrast decisions.
  static Map<String, String>? _background(_Source source) {
    final groups = CssValues.splitCommas(source.components);
    if (groups.any((layer) => layer.isEmpty)) return null;
    final layers = <_BackgroundLayer>[];
    for (var l = 0; l < groups.length; l++) {
      final layer = _BackgroundLayer.parse(
        source,
        groups[l],
        allowColor: l == groups.length - 1,
      );
      if (layer == null) return null;
      layers.add(layer);
    }
    var fallbackColor = layers.last.color;
    // The colour taken from a gradient that covers the box, which later
    // `background-size`/`-repeat` longhands may shrink (a progress bar).
    String? coveringColor;
    if (fallbackColor == null) {
      for (final layer in layers) {
        final image = layer.image;
        if (image == null) continue;
        if (!layer.imageIsDrawn) {
          fallbackColor = firstGradientColor(image);
        } else if (layers.length == 1 &&
            layer.coversBoxOpaquely(source.value)) {
          fallbackColor = coveringColor = firstGradientColor(image);
        }
        break;
      }
    }
    String list(
      String? Function(_BackgroundLayer layer) value,
      String initial,
    ) => [for (final layer in layers) value(layer) ?? initial].join(', ');
    return {
      'background-image': list(
        (layer) => layer.imageIsDrawn ? layer.image : null,
        'none',
      ),
      // An omitted colour is the initial `transparent`; `initial` lets the
      // mapper drop lower-priority colours (an HTML `bgcolor`) instead of
      // painting a transparent fill.
      'background-color': fallbackColor ?? 'initial',
      'background-position': list((layer) => layer.position, '0% 0%'),
      'background-repeat': list((layer) => layer.repeat, 'repeat'),
      'background-size': list((layer) => layer.size, 'auto'),
      'background-origin': list((layer) => layer.origin, 'padding-box'),
      'background-clip': list((layer) => layer.clip, 'border-box'),
      gradientSurfaceProperty: coveringColor ?? 'none',
      // The shorthand resets the axis longhands of `background-position`.
      'background-position-x': 'initial',
      'background-position-y': 'initial',
    };
  }

  /// An internal property the `background` shorthand sets with the colour
  /// it gave `background-color` from a single opaque gradient that covers
  /// the box (`none` otherwise): when later longhands make the gradient
  /// smaller than the box and leave the rest uncovered, the computed style
  /// drops that colour again, as Chrome never paints it.
  static const gradientSurfaceProperty = '-flutter-native-html-gradient-color';

  /// `outline`: a colour, a style and a width in any order, each at most
  /// once.
  static Map<String, String>? _outline(_Source source) {
    String? color, style, width;
    for (final word in source.words) {
      final text = source.text(word);
      if (style == null &&
          CssPropertyRegistry.isValidLonghand('outline-style', text)) {
        style = text;
      } else if (width == null && _isBorderWidth(word)) {
        width = text;
      } else if (color == null && CssColor.isValidComponent(word)) {
        color = text;
      } else {
        return null;
      }
    }
    return {
      'outline-color': color ?? 'currentcolor',
      'outline-style': style ?? 'none',
      'outline-width': width ?? 'medium',
    };
  }

  /// The first colour in a gradient image, as CSS text, or null: the solid
  /// fallback for gradients the renderer cannot draw, and for templates that
  /// declare a solid `background` and then a gradient. The search is depth
  /// first and visits at most [_maxGradientNodes] component values.
  static String? firstGradientColor(String image) {
    final component = CssValues.single(image);
    if (component is! CssFunction ||
        !cssAsciiLowerCase(component.name).endsWith('gradient')) {
      return null;
    }
    final pending = <CssComponentValue>[...component.arguments.reversed];
    for (
      var visited = 0;
      pending.isNotEmpty && visited < _maxGradientNodes;
      visited++
    ) {
      final value = pending.removeLast();
      if (CssValues.isWhitespace(value)) continue;
      if (CssColor.isValidComponent(value)) {
        return image.substring(value.start, value.end);
      }
      final children = switch (value) {
        CssFunction(:final arguments) => arguments,
        CssSimpleBlock(:final content) => content,
        _ => const <CssComponentValue>[],
      };
      pending.addAll(children.reversed);
    }
    return null;
  }

  static const int _maxGradientNodes = 100000;
}

/// A declaration value with its component values, so expansions can hand
/// on the author's text of each part.
final class _Source {
  _Source(this.value) : components = parseComponentValues(value);

  final String value;
  final List<CssComponentValue> components;

  late final List<CssComponentValue> words = [
    for (final component in components)
      if (!CssValues.isWhitespace(component)) component,
  ];

  String text(CssComponentValue component) =>
      value.substring(component.start, component.end);
}

/// One layer of the `background` shorthand.
final class _BackgroundLayer {
  String? image;
  bool imageIsDrawn = false;
  String? position;
  String? size;
  String? repeat;
  String? origin;
  String? clip;
  String? color;

  /// Whether the layer is a gradient of opaque colours that fills the whole
  /// box: the default size, repeat, origin and clip.
  bool coversBoxOpaquely(String source) {
    final text = image;
    if (text == null ||
        (size != null && size != 'auto' && size != 'auto auto') ||
        (repeat != null && repeat != 'repeat') ||
        origin != null ||
        clip != null) {
      return false;
    }
    final component = CssValues.single(text);
    if (component is! CssFunction) return false;
    final gradient = CssBackgroundParser.gradient(text, component);
    return gradient != null && gradient.colors.every((color) => color.a >= 1);
  }

  static _BackgroundLayer? parse(
    _Source source,
    List<CssComponentValue> words, {
    required bool allowColor,
  }) {
    final layer = _BackgroundLayer();
    var hasImage = false, hasAttachment = false, boxes = 0;
    final repeats = <String>[];
    List<String>? position;
    var i = 0;
    while (i < words.length) {
      final word = words[i];
      final name = CssValues.ident(word);
      if (!hasImage && (name == 'none' || _isImage(word))) {
        hasImage = true;
        if (name != 'none') {
          layer.image = source.text(word);
          layer.imageIsDrawn =
              CssBackgroundParser.image(source.value, word) != null;
        }
        i++;
      } else if (repeats.isEmpty &&
          CssValues.backgroundRepeatKeyword(name) != null) {
        repeats.add(name!);
        if (name != 'repeat-x' && name != 'repeat-y' && i + 1 < words.length) {
          final next = CssValues.ident(words[i + 1]);
          if (const {'repeat', 'space', 'round', 'no-repeat'}.contains(next)) {
            repeats.add(next!);
            i++;
          }
        }
        i++;
      } else if (!hasAttachment &&
          const {'scroll', 'fixed', 'local'}.contains(name)) {
        hasAttachment = true;
        i++;
      } else if (boxes < 2 &&
          const {
            'border-box',
            'padding-box',
            'content-box',
            'text',
          }.contains(name)) {
        // One box sets the origin and the clip; two set them in that order.
        if (boxes == 0) {
          if (name != 'text') layer.origin = name;
          layer.clip = name;
        } else {
          if (name == 'text' && layer.origin == null) {
            // `text` cannot be an origin: it was the clip of `x text`.
            return null;
          }
          layer.clip = name;
        }
        boxes++;
        i++;
      } else if (position == null && _isPositionPart(word)) {
        position = [];
        while (i < words.length &&
            position.length < 4 &&
            _isPositionPart(words[i])) {
          position.add(source.text(words[i++]));
        }
        if (i < words.length &&
            words[i] is CssDelimToken &&
            (words[i] as CssDelimToken).value == '/') {
          i++;
          final size = <String>[];
          while (i < words.length && size.length < 2 && _isSizePart(words[i])) {
            size.add(source.text(words[i++]));
          }
          if (size.isEmpty) return null;
          final text = size.join(' ');
          if (!CssPropertyRegistry.isValidLonghand('background-size', text)) {
            return null;
          }
          layer.size = text;
        }
      } else if (allowColor &&
          layer.color == null &&
          CssColor.isValidComponent(word)) {
        layer.color = source.text(word);
        i++;
      } else {
        return null;
      }
    }
    if (position != null) {
      final text = position.join(' ');
      if (!CssPropertyRegistry.isValidLonghand('background-position', text)) {
        return null;
      }
      layer.position = text;
    }
    if (repeats.isNotEmpty) layer.repeat = repeats.join(' ');
    return layer;
  }

  static bool _isImage(CssComponentValue word) {
    if (CssValues.url(word) != null) return true;
    if (word is! CssFunction) return false;
    final name = cssAsciiLowerCase(word.name);
    return name.endsWith('gradient') ||
        name == 'image-set' ||
        name == '-webkit-image-set';
  }

  static bool _isPositionPart(CssComponentValue word) {
    final name = CssValues.ident(word);
    if (name != null) {
      return const {'left', 'right', 'top', 'bottom', 'center'}.contains(name);
    }
    return CssValues.length(word) != null;
  }

  static bool _isSizePart(CssComponentValue word) {
    final name = CssValues.ident(word);
    if (name != null) {
      return name == 'auto' || name == 'cover' || name == 'contain';
    }
    return CssValues.length(word, negative: false) != null;
  }
}

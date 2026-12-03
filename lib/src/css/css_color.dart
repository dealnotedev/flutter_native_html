import 'dart:math' as math;
import 'dart:ui';

import 'css_math.dart';
import 'css_tokenizer.dart';

/// Parses CSS color values into Flutter [Color]s (CSS Color Level 4 and the
/// `color-mix()` function of Level 5).
///
/// Supported: `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`; `rgb()`/`rgba()` and
/// `hsl()`/`hsla()` in comma and space syntax with percentages, `none` and
/// a slash alpha; `hwb()`; `lab()`, `lch()`, `oklab()` and `oklch()`
/// converted to sRGB and clipped to its gamut; `color()` in `srgb`,
/// `srgb-linear`, `display-p3`, `xyz`, `xyz-d50` and `xyz-d65`;
/// `color-mix()` in `srgb`, `srgb-linear`, `oklab` and `oklch` (and `lab`,
/// `lch`, `hsl`, `hwb`, `xyz`); `calc()` in channels; `transparent`, the
/// complete named-colour table, `currentColor` (when the caller supplies the
/// current colour) and the CSS system colours, light or dark following
/// the active colour scheme. A `var(--x, fallback)` reference that reaches
/// this parser unsubstituted uses its literal fallback.
///
/// Returns `null` for anything else so the caller can fall back to
/// inheritance.
class CssColor {
  const CssColor._();

  /// Parses [raw]. `currentColor` resolves to [currentColor] (null when it
  /// is not given); system colours use [colorScheme].
  static Color? tryParse(
    String? raw, {
    Color? currentColor,
    Brightness colorScheme = Brightness.light,
  }) {
    if (raw == null) return null;
    final value = _unwrapVar(raw.trim());
    if (value == null || value.isEmpty) return null;
    final single = _single(parseComponentValues(value));
    if (single == null) return null;
    return fromComponent(
      single,
      currentColor: currentColor,
      colorScheme: colorScheme,
    );
  }

  /// Whether [raw] is a colour: anything [tryParse] accepts, plus
  /// `currentColor` (which needs the element's colour to resolve).
  static bool isValid(String raw) {
    final value = _unwrapVar(raw.trim());
    if (value == null || value.isEmpty) return false;
    final single = _single(parseComponentValues(value));
    return single != null && isValidComponent(single);
  }

  /// Whether the component value [value] is a colour (see [isValid]).
  static bool isValidComponent(CssComponentValue value) =>
      fromComponent(value, currentColor: const Color(0xff000000)) != null;

  /// Parses one component value as a colour (see [tryParse]).
  static Color? fromComponent(
    CssComponentValue value, {
    Color? currentColor,
    Brightness colorScheme = Brightness.light,
  }) => _Parser(currentColor, colorScheme).color(value, 0);

  /// The system colour [name] (lower case, `canvastext`) in [colorScheme],
  /// or null when [name] is not one. The deprecated CSS2 system colours map
  /// to their CSS Color 4 equivalents.
  static Color? systemColor(String name, Brightness colorScheme) {
    final key = _systemAliases[name] ?? name;
    final palette = colorScheme == Brightness.dark ? _darkSystem : _lightSystem;
    return palette[key];
  }

  /// Whether [name] (lower case) is a system colour keyword.
  static bool isSystemColor(String name) =>
      _lightSystem.containsKey(name) || _systemAliases.containsKey(name);

  /// Email design systems often export a custom-property reference with a
  /// literal fallback and no definition. Substitution normally replaces it;
  /// a value that reaches this parser unsubstituted keeps its fallback.
  static String? _unwrapVar(String value) {
    var current = value;
    for (var nesting = 0; _startsWithVar(current); nesting++) {
      if (nesting >= 32 || !current.endsWith(')')) return null;
      var depth = 0;
      int? comma;
      for (var i = 4; i < current.length - 1; i++) {
        final ch = current.codeUnitAt(i);
        if (ch == 0x28) depth++;
        if (ch == 0x29) {
          if (depth == 0) return null;
          depth--;
        }
        if (ch == 0x2c && depth == 0 && comma == null) comma = i;
      }
      if (depth != 0 || comma == null) return null;
      final name = current.substring(4, comma).trim();
      if (!_customPropertyName.hasMatch(name)) return null;
      current = current.substring(comma + 1, current.length - 1).trim();
    }
    return current;
  }

  static bool _startsWithVar(String value) =>
      value.length > 4 && cssEqualsIgnoreCase(value.substring(0, 4), 'var(');

  static final RegExp _customPropertyName = RegExp(r'^--[\w-]+$');

  static CssComponentValue? _single(List<CssComponentValue> values) {
    CssComponentValue? single;
    for (final value in values) {
      if (value is CssToken && value.isWhitespace) continue;
      if (single != null) return null;
      single = value;
    }
    return single;
  }

  static Color? _hex(String hex) {
    for (var i = 0; i < hex.length; i++) {
      final c = hex.codeUnitAt(i) | 0x20;
      if (!((c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66))) {
        return null;
      }
    }
    String full;
    switch (hex.length) {
      case 3: // rgb
        full = 'ff${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
      case 4: // rgba
        full =
            '${hex[3]}${hex[3]}${hex[0]}${hex[0]}'
            '${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
      case 6: // rrggbb
        full = 'ff$hex';
      case 8: // rrggbbaa -> aarrggbb
        full = '${hex.substring(6, 8)}${hex.substring(0, 6)}';
      default:
        return null;
    }
    final intValue = int.tryParse(full, radix: 16);
    return intValue == null ? null : Color(intValue);
  }

  /// CSS Color 4 system colours in the light scheme (Chrome's values).
  static const Map<String, Color> _lightSystem = {
    'canvas': Color(0xFFFFFFFF),
    'canvastext': Color(0xFF000000),
    'linktext': Color(0xFF0000EE),
    'visitedtext': Color(0xFF551A8B),
    'activetext': Color(0xFFFF0000),
    'buttonface': Color(0xFFEFEFEF),
    'buttontext': Color(0xFF000000),
    'buttonborder': Color(0xFF767676),
    'field': Color(0xFFFFFFFF),
    'fieldtext': Color(0xFF000000),
    'graytext': Color(0xFF808080),
    'highlight': Color(0xFFB5D5FF),
    'highlighttext': Color(0xFF000000),
    'selecteditem': Color(0xFF0075FF),
    'selecteditemtext': Color(0xFFFFFFFF),
    'mark': Color(0xFFFFFF00),
    'marktext': Color(0xFF000000),
    'accentcolor': Color(0xFF0075FF),
    'accentcolortext': Color(0xFFFFFFFF),
  };

  /// The same system colours in the dark scheme (Chrome's values).
  static const Map<String, Color> _darkSystem = {
    'canvas': Color(0xFF121212),
    'canvastext': Color(0xFFFFFFFF),
    'linktext': Color(0xFF9E9EFF),
    'visitedtext': Color(0xFFD0ADF0),
    'activetext': Color(0xFFFF9E9E),
    'buttonface': Color(0xFF6B6B6B),
    'buttontext': Color(0xFFFFFFFF),
    'buttonborder': Color(0xFF6B6B6B),
    'field': Color(0xFF3B3B3B),
    'fieldtext': Color(0xFFFFFFFF),
    'graytext': Color(0xFF808080),
    'highlight': Color(0xFF99C8FF),
    'highlighttext': Color(0xFF000000),
    'selecteditem': Color(0xFF99C8FF),
    'selecteditemtext': Color(0xFF000000),
    'mark': Color(0xFFFFFF00),
    'marktext': Color(0xFF000000),
    'accentcolor': Color(0xFF99C8FF),
    'accentcolortext': Color(0xFF000000),
  };

  /// Deprecated CSS2 system colours, as CSS Color 4 maps them.
  static const Map<String, String> _systemAliases = {
    'activeborder': 'buttonborder',
    'activecaption': 'canvas',
    'appworkspace': 'canvas',
    'background': 'canvas',
    'buttonhighlight': 'buttonface',
    'buttonshadow': 'buttonface',
    'captiontext': 'canvastext',
    'inactiveborder': 'buttonborder',
    'inactivecaption': 'canvas',
    'inactivecaptiontext': 'graytext',
    'infobackground': 'canvas',
    'infotext': 'canvastext',
    'menu': 'canvas',
    'menutext': 'canvastext',
    'scrollbar': 'canvas',
    'threeddarkshadow': 'buttonborder',
    'threedface': 'buttonface',
    'threedhighlight': 'buttonborder',
    'threedlightshadow': 'buttonborder',
    'threedshadow': 'buttonborder',
    'window': 'canvas',
    'windowframe': 'buttonborder',
    'windowtext': 'canvastext',
  };

  /// The full set of CSS named colors (CSS Color Level 4), including the
  /// `grey`/`gray`, `cyan`/`aqua`, `magenta`/`fuchsia` aliases and
  /// `rebeccapurple`. Emails use these freely (both in CSS and legacy
  /// `bgcolor="aliceblue"` attributes), so the complete table is required.
  static const Map<String, Color> _named = {
    'transparent': Color(0x00000000),
    'aliceblue': Color(0xFFF0F8FF),
    'antiquewhite': Color(0xFFFAEBD7),
    'aqua': Color(0xFF00FFFF),
    'aquamarine': Color(0xFF7FFFD4),
    'azure': Color(0xFFF0FFFF),
    'beige': Color(0xFFF5F5DC),
    'bisque': Color(0xFFFFE4C4),
    'black': Color(0xFF000000),
    'blanchedalmond': Color(0xFFFFEBCD),
    'blue': Color(0xFF0000FF),
    'blueviolet': Color(0xFF8A2BE2),
    'brown': Color(0xFFA52A2A),
    'burlywood': Color(0xFFDEB887),
    'cadetblue': Color(0xFF5F9EA0),
    'chartreuse': Color(0xFF7FFF00),
    'chocolate': Color(0xFFD2691E),
    'coral': Color(0xFFFF7F50),
    'cornflowerblue': Color(0xFF6495ED),
    'cornsilk': Color(0xFFFFF8DC),
    'crimson': Color(0xFFDC143C),
    'cyan': Color(0xFF00FFFF),
    'darkblue': Color(0xFF00008B),
    'darkcyan': Color(0xFF008B8B),
    'darkgoldenrod': Color(0xFFB8860B),
    'darkgray': Color(0xFFA9A9A9),
    'darkgrey': Color(0xFFA9A9A9),
    'darkgreen': Color(0xFF006400),
    'darkkhaki': Color(0xFFBDB76B),
    'darkmagenta': Color(0xFF8B008B),
    'darkolivegreen': Color(0xFF556B2F),
    'darkorange': Color(0xFFFF8C00),
    'darkorchid': Color(0xFF9932CC),
    'darkred': Color(0xFF8B0000),
    'darksalmon': Color(0xFFE9967A),
    'darkseagreen': Color(0xFF8FBC8F),
    'darkslateblue': Color(0xFF483D8B),
    'darkslategray': Color(0xFF2F4F4F),
    'darkslategrey': Color(0xFF2F4F4F),
    'darkturquoise': Color(0xFF00CED1),
    'darkviolet': Color(0xFF9400D3),
    'deeppink': Color(0xFFFF1493),
    'deepskyblue': Color(0xFF00BFFF),
    'dimgray': Color(0xFF696969),
    'dimgrey': Color(0xFF696969),
    'dodgerblue': Color(0xFF1E90FF),
    'firebrick': Color(0xFFB22222),
    'floralwhite': Color(0xFFFFFAF0),
    'forestgreen': Color(0xFF228B22),
    'fuchsia': Color(0xFFFF00FF),
    'gainsboro': Color(0xFFDCDCDC),
    'ghostwhite': Color(0xFFF8F8FF),
    'gold': Color(0xFFFFD700),
    'goldenrod': Color(0xFFDAA520),
    'gray': Color(0xFF808080),
    'grey': Color(0xFF808080),
    'green': Color(0xFF008000),
    'greenyellow': Color(0xFFADFF2F),
    'honeydew': Color(0xFFF0FFF0),
    'hotpink': Color(0xFFFF69B4),
    'indianred': Color(0xFFCD5C5C),
    'indigo': Color(0xFF4B0082),
    'ivory': Color(0xFFFFFFF0),
    'khaki': Color(0xFFF0E68C),
    'lavender': Color(0xFFE6E6FA),
    'lavenderblush': Color(0xFFFFF0F5),
    'lawngreen': Color(0xFF7CFC00),
    'lemonchiffon': Color(0xFFFFFACD),
    'lightblue': Color(0xFFADD8E6),
    'lightcoral': Color(0xFFF08080),
    'lightcyan': Color(0xFFE0FFFF),
    'lightgoldenrodyellow': Color(0xFFFAFAD2),
    'lightgray': Color(0xFFD3D3D3),
    'lightgrey': Color(0xFFD3D3D3),
    'lightgreen': Color(0xFF90EE90),
    'lightpink': Color(0xFFFFB6C1),
    'lightsalmon': Color(0xFFFFA07A),
    'lightseagreen': Color(0xFF20B2AA),
    'lightskyblue': Color(0xFF87CEFA),
    'lightslategray': Color(0xFF778899),
    'lightslategrey': Color(0xFF778899),
    'lightsteelblue': Color(0xFFB0C4DE),
    'lightyellow': Color(0xFFFFFFE0),
    'lime': Color(0xFF00FF00),
    'limegreen': Color(0xFF32CD32),
    'linen': Color(0xFFFAF0E6),
    'magenta': Color(0xFFFF00FF),
    'maroon': Color(0xFF800000),
    'mediumaquamarine': Color(0xFF66CDAA),
    'mediumblue': Color(0xFF0000CD),
    'mediumorchid': Color(0xFFBA55D3),
    'mediumpurple': Color(0xFF9370DB),
    'mediumseagreen': Color(0xFF3CB371),
    'mediumslateblue': Color(0xFF7B68EE),
    'mediumspringgreen': Color(0xFF00FA9A),
    'mediumturquoise': Color(0xFF48D1CC),
    'mediumvioletred': Color(0xFFC71585),
    'midnightblue': Color(0xFF191970),
    'mintcream': Color(0xFFF5FFFA),
    'mistyrose': Color(0xFFFFE4E1),
    'moccasin': Color(0xFFFFE4B5),
    'navajowhite': Color(0xFFFFDEAD),
    'navy': Color(0xFF000080),
    'oldlace': Color(0xFFFDF5E6),
    'olive': Color(0xFF808000),
    'olivedrab': Color(0xFF6B8E23),
    'orange': Color(0xFFFFA500),
    'orangered': Color(0xFFFF4500),
    'orchid': Color(0xFFDA70D6),
    'palegoldenrod': Color(0xFFEEE8AA),
    'palegreen': Color(0xFF98FB98),
    'paleturquoise': Color(0xFFAFEEEE),
    'palevioletred': Color(0xFFDB7093),
    'papayawhip': Color(0xFFFFEFD5),
    'peachpuff': Color(0xFFFFDAB9),
    'peru': Color(0xFFCD853F),
    'pink': Color(0xFFFFC0CB),
    'plum': Color(0xFFDDA0DD),
    'powderblue': Color(0xFFB0E0E6),
    'purple': Color(0xFF800080),
    'rebeccapurple': Color(0xFF663399),
    'red': Color(0xFFFF0000),
    'rosybrown': Color(0xFFBC8F8F),
    'royalblue': Color(0xFF4169E1),
    'saddlebrown': Color(0xFF8B4513),
    'salmon': Color(0xFFFA8072),
    'sandybrown': Color(0xFFF4A460),
    'seagreen': Color(0xFF2E8B57),
    'seashell': Color(0xFFFFF5EE),
    'sienna': Color(0xFFA0522D),
    'silver': Color(0xFFC0C0C0),
    'skyblue': Color(0xFF87CEEB),
    'slateblue': Color(0xFF6A5ACD),
    'slategray': Color(0xFF708090),
    'slategrey': Color(0xFF708090),
    'snow': Color(0xFFFFFAFA),
    'springgreen': Color(0xFF00FF7F),
    'steelblue': Color(0xFF4682B4),
    'tan': Color(0xFFD2B48C),
    'teal': Color(0xFF008080),
    'thistle': Color(0xFFD8BFD8),
    'tomato': Color(0xFFFF6347),
    'turquoise': Color(0xFF40E0D0),
    'violet': Color(0xFFEE82EE),
    'wheat': Color(0xFFF5DEB3),
    'white': Color(0xFFFFFFFF),
    'whitesmoke': Color(0xFFF5F5F5),
    'yellow': Color(0xFFFFFF00),
    'yellowgreen': Color(0xFF9ACD32),
  };
}

/// An sRGB colour with unclamped, gamma-encoded channels in 0..1 and alpha.
typedef _Rgba = ({double r, double g, double b, double a});

/// One channel argument: a number, a percentage or `none`.
typedef _Channel = ({double value, bool percent, bool none});

final class _Parser {
  _Parser(this.currentColor, this.scheme);

  final Color? currentColor;
  final Brightness scheme;

  /// Deepest nesting of `color-mix()` and relative arguments.
  static const int _maxDepth = 16;

  Color? color(CssComponentValue value, int depth) {
    final rgba = _color(value, depth);
    if (rgba == null) return null;
    int channel(double v) => (v.clamp(0.0, 1.0) * 255).round();
    return Color.fromARGB(
      channel(rgba.a),
      channel(rgba.r),
      channel(rgba.g),
      channel(rgba.b),
    );
  }

  _Rgba? _color(CssComponentValue value, int depth) {
    switch (value) {
      case CssHashToken(value: final hex):
        return _fromColor(CssColor._hex(hex));
      case CssIdentToken(value: final name):
        final lower = cssAsciiLowerCase(name);
        if (lower == 'currentcolor') return _fromColor(currentColor);
        return _fromColor(
          CssColor._named[lower] ?? CssColor.systemColor(lower, scheme),
        );
      case CssFunction(:final name, :final arguments):
        if (depth >= _maxDepth) return null;
        return switch (cssAsciiLowerCase(name)) {
          'rgb' || 'rgba' => _rgb(arguments),
          'hsl' || 'hsla' => _hsl(arguments),
          'hwb' => _hwb(arguments),
          'lab' => _lab(arguments, ok: false),
          'oklab' => _lab(arguments, ok: true),
          'lch' => _lch(arguments, ok: false),
          'oklch' => _lch(arguments, ok: true),
          'color' => _colorFunction(arguments),
          'color-mix' => _mix(arguments, depth),
          _ => null,
        };
      default:
        return null;
    }
  }

  static _Rgba? _fromColor(Color? color) =>
      color == null ? null : (r: color.r, g: color.g, b: color.b, a: color.a);

  // --- Arguments ---

  /// The arguments of a colour function: the channels and an optional
  /// alpha, in comma (legacy) or space syntax. Null when malformed.
  ({List<_Channel> channels, _Channel? alpha, bool legacy})? _arguments(
    List<CssComponentValue> arguments, {
    int count = 3,
    bool allowLegacy = true,
  }) {
    final words = <CssComponentValue>[];
    var commas = 0;
    var slash = -1;
    for (final item in arguments) {
      if (item is CssToken && item.isWhitespace) continue;
      if (item is CssToken && item.type == CssTokenType.comma) {
        commas++;
        continue;
      }
      if (item is CssDelimToken && item.value == '/') {
        if (slash >= 0) return null;
        slash = words.length;
        continue;
      }
      words.add(item);
    }
    final legacy = commas > 0;
    if (legacy) {
      // `rgb(1, 2, 3)` / `rgba(1, 2, 3, 0.5)`: every value comma-separated,
      // no slash and no `none`.
      if (!allowLegacy || slash >= 0) return null;
      if (commas != words.length - 1) return null;
      if (words.length != count && words.length != count + 1) return null;
    } else {
      if (slash >= 0 && slash != count) return null;
      if (slash < 0 && words.length != count) return null;
      if (slash >= 0 && words.length != count + 1) return null;
    }
    final channels = <_Channel>[];
    for (final word in words) {
      final channel = _channel(word, allowNone: !legacy);
      if (channel == null) return null;
      channels.add(channel);
    }
    return (
      channels: channels.sublist(0, count),
      alpha: channels.length > count ? channels[count] : null,
      legacy: legacy,
    );
  }

  _Channel? _channel(CssComponentValue word, {required bool allowNone}) {
    switch (word) {
      case CssNumberToken(:final value) when value.isFinite:
        return (value: value, percent: false, none: false);
      case CssPercentageToken(:final value) when value.isFinite:
        return (value: value, percent: true, none: false);
      case CssDimensionToken(:final value, :final unit) when value.isFinite:
        // Hue angles.
        final degrees = switch (cssAsciiLowerCase(unit)) {
          'deg' => value,
          'rad' => value * 180 / math.pi,
          'grad' => value * 0.9,
          'turn' => value * 360,
          _ => null,
        };
        return degrees == null
            ? null
            : (value: degrees, percent: false, none: false);
      case CssIdentToken(:final value)
          when allowNone && cssEqualsIgnoreCase(value, 'none'):
        return (value: 0, percent: false, none: true);
      case CssFunction():
        final number = CssMathExpression.tryParse(word, CssMathType.angle);
        if (number != null) {
          return (value: number.evaluate() ?? 0, percent: false, none: false);
        }
        final percent = CssMathExpression.tryParse(
          word,
          CssMathType.numberPercentage,
        );
        if (percent != null) {
          final value = percent.evaluate(percentBase: 100);
          return value == null
              ? null
              : (value: value, percent: false, none: false);
        }
        return null;
      default:
        return null;
    }
  }

  /// An alpha channel: a number (0..1) or a percentage.
  static double _alpha(_Channel? alpha) {
    if (alpha == null) return 1;
    if (alpha.none) return 0;
    final value = alpha.percent ? alpha.value / 100 : alpha.value;
    return value.clamp(0.0, 1.0);
  }

  // --- Functions ---

  _Rgba? _rgb(List<CssComponentValue> arguments) {
    final args = _arguments(arguments);
    if (args == null) return null;
    final channels = args.channels;
    // The legacy syntax takes three numbers or three percentages.
    if (args.legacy &&
        channels.any((c) => c.percent) != channels.every((c) => c.percent)) {
      return null;
    }
    double channel(_Channel c) =>
        c.percent ? c.value / 100 : (c.none ? 0 : c.value / 255);
    return (
      r: channel(channels[0]),
      g: channel(channels[1]),
      b: channel(channels[2]),
      a: _alpha(args.alpha),
    );
  }

  _Rgba? _hsl(List<CssComponentValue> arguments) {
    final args = _arguments(arguments);
    if (args == null) return null;
    final [h, s, l] = args.channels;
    if (h.percent) return null;
    // The legacy syntax requires percentages for saturation and lightness.
    if (args.legacy && (!s.percent || !l.percent)) return null;
    final rgb = _hslToRgb(h.value, s.value / 100, l.value / 100);
    return (r: rgb.$1, g: rgb.$2, b: rgb.$3, a: _alpha(args.alpha));
  }

  _Rgba? _hwb(List<CssComponentValue> arguments) {
    final args = _arguments(arguments, allowLegacy: false);
    if (args == null) return null;
    final [h, w, b] = args.channels;
    if (h.percent) return null;
    final rgb = _hwbToRgb(h.value, w.value / 100, b.value / 100);
    return (r: rgb.$1, g: rgb.$2, b: rgb.$3, a: _alpha(args.alpha));
  }

  _Rgba? _lab(List<CssComponentValue> arguments, {required bool ok}) {
    final args = _arguments(arguments, allowLegacy: false);
    if (args == null) return null;
    final [l, a, b] = args.channels;
    // Percentages: L of 100 (lab) or 1 (oklab); a and b of 125 or 0.4.
    final lightness = l.percent ? l.value / 100 * (ok ? 1 : 100) : l.value;
    final range = ok ? 0.4 : 125;
    double axis(_Channel c) => c.percent ? c.value / 100 * range : c.value;
    final rgb = ok
        ? _oklabToSrgb(lightness, axis(a), axis(b))
        : _labToSrgb(lightness, axis(a), axis(b));
    return (r: rgb.$1, g: rgb.$2, b: rgb.$3, a: _alpha(args.alpha));
  }

  _Rgba? _lch(List<CssComponentValue> arguments, {required bool ok}) {
    final args = _arguments(arguments, allowLegacy: false);
    if (args == null) return null;
    final [l, c, h] = args.channels;
    if (h.percent) return null;
    final lightness = l.percent ? l.value / 100 * (ok ? 1 : 100) : l.value;
    final chroma = math.max(
      0.0,
      c.percent ? c.value / 100 * (ok ? 0.4 : 150) : c.value,
    );
    final radians = h.value * math.pi / 180;
    final a = chroma * math.cos(radians);
    final b = chroma * math.sin(radians);
    final rgb = ok
        ? _oklabToSrgb(lightness, a, b)
        : _labToSrgb(lightness, a, b);
    return (r: rgb.$1, g: rgb.$2, b: rgb.$3, a: _alpha(args.alpha));
  }

  /// `color(<space> c1 c2 c3 [/ alpha])`.
  _Rgba? _colorFunction(List<CssComponentValue> arguments) {
    final words = [
      for (final item in arguments)
        if (!(item is CssToken && item.isWhitespace)) item,
    ];
    if (words.isEmpty) return null;
    final space = words.first;
    if (space is! CssIdentToken) return null;
    final rest = arguments.sublist(arguments.indexOf(space) + 1);
    final args = _arguments(rest, allowLegacy: false);
    if (args == null) return null;
    final [c1, c2, c3] = [
      for (final c in args.channels) c.percent ? c.value / 100 : c.value,
    ];
    final (double, double, double)? rgb = switch (cssAsciiLowerCase(
      space.value,
    )) {
      'srgb' => (c1, c2, c3),
      'srgb-linear' => (_encode(c1), _encode(c2), _encode(c3)),
      'display-p3' => _xyzToSrgb(
        _linearP3ToXyz(_decode(c1), _decode(c2), _decode(c3)),
      ),
      'xyz' || 'xyz-d65' => _xyzToSrgb((c1, c2, c3)),
      'xyz-d50' => _xyzToSrgb(_d50ToD65((c1, c2, c3))),
      _ => null,
    };
    if (rgb == null) return null;
    return (r: rgb.$1, g: rgb.$2, b: rgb.$3, a: _alpha(args.alpha));
  }

  /// `color-mix(in <space> [<hue> hue]?, <color> <p>?, <color> <p>?)`.
  _Rgba? _mix(List<CssComponentValue> arguments, int depth) {
    final parts = <List<CssComponentValue>>[[]];
    for (final item in arguments) {
      if (item is CssToken && item.type == CssTokenType.comma) {
        parts.add([]);
      } else if (!(item is CssToken && item.isWhitespace)) {
        parts.last.add(item);
      }
    }
    if (parts.length != 3) return null;
    final method = parts[0];
    if (method.length < 2 || method.length > 4) return null;
    if (_ident(method[0]) != 'in') return null;
    final space = _ident(method[1]);
    var hue = 'shorter';
    if (method.length > 2) {
      if (method.length != 4 || _ident(method[3]) != 'hue') return null;
      hue = _ident(method[2]) ?? '';
      if (!const {
        'shorter',
        'longer',
        'increasing',
        'decreasing',
      }.contains(hue)) {
        return null;
      }
    }
    final first = _mixPart(parts[1], depth);
    final second = _mixPart(parts[2], depth);
    if (first == null || second == null) return null;
    var p1 = first.percent;
    var p2 = second.percent;
    if (p1 == null && p2 == null) {
      p1 = p2 = 50;
    } else if (p1 == null) {
      p1 = 100 - p2!;
    } else {
      p2 ??= 100 - p1;
    }
    if (p1 < 0 || p2 < 0 || p1 > 100 || p2 > 100) return null;
    final sum = p1 + p2;
    if (sum <= 0) return null;
    // Percentages summing below 100% scale the result's alpha down.
    final alphaScale = sum < 100 ? sum / 100 : 1.0;
    final t = p2 / sum;
    final mixed = _mixIn(space, hue, first.color, second.color, t);
    if (mixed == null) return null;
    return (r: mixed.r, g: mixed.g, b: mixed.b, a: mixed.a * alphaScale);
  }

  ({_Rgba color, double? percent})? _mixPart(
    List<CssComponentValue> words,
    int depth,
  ) {
    if (words.isEmpty || words.length > 2) return null;
    _Rgba? color;
    double? percent;
    for (final word in words) {
      if (word is CssPercentageToken && percent == null) {
        percent = word.value;
      } else if (color == null) {
        color = _color(word, depth + 1);
        if (color == null) return null;
      } else {
        return null;
      }
    }
    return color == null ? null : (color: color, percent: percent);
  }

  static String? _ident(CssComponentValue value) =>
      value is CssIdentToken ? cssAsciiLowerCase(value.value) : null;

  /// Interpolates [a] to [b] by [t] in [space] with premultiplied alpha.
  static _Rgba? _mixIn(String? space, String hue, _Rgba a, _Rgba b, double t) {
    (double, double, double) Function(_Rgba)? to;
    (double, double, double) Function((double, double, double))? from;
    int? hueIndex;
    switch (space) {
      case 'srgb':
        to = (c) => (c.r, c.g, c.b);
        from = (v) => v;
      case 'srgb-linear':
        to = (c) => (_decode(c.r), _decode(c.g), _decode(c.b));
        from = (v) => (_encode(v.$1), _encode(v.$2), _encode(v.$3));
      case 'oklab':
        to = (c) => _srgbToOklab(c.r, c.g, c.b);
        from = (v) => _oklabToSrgb(v.$1, v.$2, v.$3);
      case 'oklch':
        to = (c) => _toPolar(_srgbToOklab(c.r, c.g, c.b));
        from = (v) {
          final (l, a, b) = _fromPolar(v);
          return _oklabToSrgb(l, a, b);
        };
        hueIndex = 2;
      case 'lab':
        to = (c) => _srgbToLab(c.r, c.g, c.b);
        from = (v) => _labToSrgb(v.$1, v.$2, v.$3);
      case 'lch':
        to = (c) => _toPolar(_srgbToLab(c.r, c.g, c.b));
        from = (v) {
          final (l, a, b) = _fromPolar(v);
          return _labToSrgb(l, a, b);
        };
        hueIndex = 2;
      case 'hsl':
        to = (c) => _rgbToHsl(c.r, c.g, c.b);
        from = (v) => _hslToRgb(v.$1, v.$2, v.$3);
        hueIndex = 0;
      case 'xyz' || 'xyz-d65':
        to = (c) => _srgbToXyz(c.r, c.g, c.b);
        from = _xyzToSrgb;
      default:
        return null;
    }
    final ca = to(a);
    final cb = to(b);
    final alpha = a.a + (b.a - a.a) * t;
    List<double> premultiplied((double, double, double) c, double alphaOf) => [
      for (final (i, v) in [c.$1, c.$2, c.$3].indexed)
        i == hueIndex ? v : v * alphaOf,
    ];
    final pa = premultiplied(ca, a.a);
    final pb = premultiplied(cb, b.a);
    if (hueIndex != null) {
      var h1 = pa[hueIndex] % 360;
      var h2 = pb[hueIndex] % 360;
      final delta = h2 - h1;
      switch (hue) {
        case 'shorter':
          if (delta > 180) {
            h1 += 360;
          } else if (delta < -180) {
            h2 += 360;
          }
        case 'longer':
          if (delta > 0 && delta < 180) {
            h1 += 360;
          } else if (delta > -180 && delta <= 0) {
            h2 += 360;
          }
        case 'increasing':
          if (delta < 0) h2 += 360;
        case 'decreasing':
          if (delta > 0) h1 += 360;
      }
      pa[hueIndex] = h1;
      pb[hueIndex] = h2;
    }
    final mixed = [for (var i = 0; i < 3; i++) pa[i] + (pb[i] - pa[i]) * t];
    final unpremultiplied = [
      for (final (i, v) in mixed.indexed)
        i == hueIndex ? v : (alpha == 0 ? 0.0 : v / alpha),
    ];
    final rgb = from((
      unpremultiplied[0],
      unpremultiplied[1],
      unpremultiplied[2],
    ));
    return (r: rgb.$1, g: rgb.$2, b: rgb.$3, a: alpha);
  }
}

// --- Colour space conversions (CSS Color 4, section 18) ---

(double, double, double) _hslToRgb(double h, double s, double l) {
  final hue = h % 360;
  final sat = s.clamp(0.0, 1.0);
  final light = l.clamp(0.0, 1.0);
  double f(double n) {
    final k = (n + hue / 30) % 12;
    final a = sat * math.min(light, 1 - light);
    return light - a * math.max(-1, math.min(math.min(k - 3, 9 - k), 1));
  }

  return (f(0), f(8), f(4));
}

(double, double, double) _rgbToHsl(double r, double g, double b) {
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final l = (maxC + minC) / 2;
  final d = maxC - minC;
  var h = 0.0;
  var s = 0.0;
  if (d != 0) {
    s = l == 0 || l == 1 ? 0 : (maxC - l) / math.min(l, 1 - l);
    if (maxC == r) {
      h = (g - b) / d + (g < b ? 6 : 0);
    } else if (maxC == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h *= 60;
  }
  return (h, s, l);
}

(double, double, double) _hwbToRgb(double h, double w, double b) {
  var white = w.clamp(0.0, 1.0);
  var black = b.clamp(0.0, 1.0);
  if (white + black >= 1) {
    final gray = white / (white + black);
    return (gray, gray, gray);
  }
  final (r, g, bl) = _hslToRgb(h, 1, 0.5);
  double channel(double c) => c * (1 - white - black) + white;
  return (channel(r), channel(g), channel(bl));
}

/// sRGB transfer function: gamma-encoded to linear light.
double _decode(double c) {
  final abs = c.abs();
  final linear = abs <= 0.04045
      ? abs / 12.92
      : math.pow((abs + 0.055) / 1.055, 2.4).toDouble();
  return c < 0 ? -linear : linear;
}

/// Linear light to gamma-encoded sRGB.
double _encode(double c) {
  final abs = c.abs();
  final encoded = abs > 0.0031308
      ? 1.055 * math.pow(abs, 1 / 2.4).toDouble() - 0.055
      : 12.92 * abs;
  return c < 0 ? -encoded : encoded;
}

(double, double, double) _srgbToXyz(double r, double g, double b) {
  final lr = _decode(r), lg = _decode(g), lb = _decode(b);
  return (
    0.41239079926595934 * lr + 0.357584339383878 * lg + 0.1804807884018343 * lb,
    0.21263900587151027 * lr +
        0.715168678767756 * lg +
        0.07219231536073371 * lb,
    0.01933081871559182 * lr +
        0.11919477979462598 * lg +
        0.9505321522496607 * lb,
  );
}

(double, double, double) _xyzToSrgb((double, double, double) xyz) {
  final (x, y, z) = xyz;
  final r =
      3.2409699419045226 * x - 1.537383177570094 * y - 0.4986107602930034 * z;
  final g =
      -0.9692436362808796 * x +
      1.8759675015077202 * y +
      0.04155505740717559 * z;
  final b =
      0.05563007969699366 * x -
      0.20397695888897652 * y +
      1.0569715142428786 * z;
  // Gamut clipping happens when the channels are quantized.
  return (_encode(r), _encode(g), _encode(b));
}

(double, double, double) _linearP3ToXyz(double r, double g, double b) => (
  0.4865709486482162 * r + 0.26566769316909306 * g + 0.1982172852343625 * b,
  0.2289745640697488 * r + 0.6917385218365064 * g + 0.079286914093745 * b,
  0.0 * r + 0.04511338185890264 * g + 1.043944368900976 * b,
);

(double, double, double) _d50ToD65((double, double, double) xyz) {
  final (x, y, z) = xyz;
  return (
    0.9554734527042182 * x - 0.023098536874261423 * y + 0.0632593086610217 * z,
    -0.028369706963208136 * x +
        1.0099954580058226 * y +
        0.021041398966943008 * z,
    0.012314001688319899 * x -
        0.020507696433477912 * y +
        1.3303659366080753 * z,
  );
}

(double, double, double) _d65ToD50((double, double, double) xyz) {
  final (x, y, z) = xyz;
  return (
    1.0479298208405488 * x + 0.022946793341019088 * y - 0.05019222954313557 * z,
    0.029627815688159344 * x + 0.990434484573249 * y - 0.01707382502938514 * z,
    -0.009243058152591178 * x +
        0.015055144896577895 * y +
        0.7518742899580008 * z,
  );
}

const double _labEpsilon = 216 / 24389;
const double _labKappa = 24389 / 27;
const List<double> _d50White = [
  0.3457 / 0.3585,
  1.0,
  (1 - 0.3457 - 0.3585) / 0.3585,
];

(double, double, double) _labToSrgb(double l, double a, double b) {
  final fy = (l + 16) / 116;
  final fx = a / 500 + fy;
  final fz = fy - b / 200;
  final x = math.pow(fx, 3) > _labEpsilon
      ? math.pow(fx, 3).toDouble()
      : (116 * fx - 16) / _labKappa;
  final y = l > _labKappa * _labEpsilon
      ? math.pow((l + 16) / 116, 3).toDouble()
      : l / _labKappa;
  final z = math.pow(fz, 3) > _labEpsilon
      ? math.pow(fz, 3).toDouble()
      : (116 * fz - 16) / _labKappa;
  return _xyzToSrgb(
    _d50ToD65((x * _d50White[0], y * _d50White[1], z * _d50White[2])),
  );
}

(double, double, double) _srgbToLab(double r, double g, double b) {
  final (x, y, z) = _d65ToD50(_srgbToXyz(r, g, b));
  double f(double v) => v > _labEpsilon
      ? math.pow(v, 1 / 3).toDouble()
      : (_labKappa * v + 16) / 116;
  final fx = f(x / _d50White[0]);
  final fy = f(y / _d50White[1]);
  final fz = f(z / _d50White[2]);
  return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz));
}

double _cbrt(double v) =>
    v < 0 ? -math.pow(-v, 1 / 3).toDouble() : math.pow(v, 1 / 3).toDouble();

(double, double, double) _oklabToSrgb(double l, double a, double b) {
  final lp = l + 0.3963377773761749 * a + 0.2158037573099136 * b;
  final mp = l - 0.1055613458156586 * a - 0.0638541728258133 * b;
  final sp = l - 0.0894841775298119 * a - 1.2914855480194092 * b;
  final lc = lp * lp * lp, mc = mp * mp * mp, sc = sp * sp * sp;
  final r =
      4.0767416360759583 * lc -
      3.3077115392580629 * mc +
      0.2309699031821043 * sc;
  final g =
      -1.2684379732850315 * lc +
      2.6097573492876882 * mc -
      0.3413193760026570 * sc;
  final bl =
      -0.0041960761386756 * lc -
      0.7034186179359362 * mc +
      1.7076146940746117 * sc;
  return (_encode(r), _encode(g), _encode(bl));
}

(double, double, double) _srgbToOklab(double r, double g, double b) {
  final lr = _decode(r), lg = _decode(g), lb = _decode(b);
  final l = _cbrt(
    0.4122214694707629 * lr + 0.5363325372617349 * lg + 0.0514459932675022 * lb,
  );
  final m = _cbrt(
    0.2119034958178252 * lr + 0.6806995506452344 * lg + 0.1073969535369406 * lb,
  );
  final s = _cbrt(
    0.0883024591900564 * lr + 0.2817188391361215 * lg + 0.6299787016738223 * lb,
  );
  return (
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  );
}

/// Lab-like to LCh-like: lightness, chroma, hue in degrees.
(double, double, double) _toPolar((double, double, double) lab) {
  final (l, a, b) = lab;
  final chroma = math.sqrt(a * a + b * b);
  var hue = math.atan2(b, a) * 180 / math.pi;
  if (hue < 0) hue += 360;
  return (l, chroma, hue);
}

(double, double, double) _fromPolar((double, double, double) lch) {
  final (l, c, h) = lch;
  final radians = h * math.pi / 180;
  return (l, c * math.cos(radians), c * math.sin(radians));
}

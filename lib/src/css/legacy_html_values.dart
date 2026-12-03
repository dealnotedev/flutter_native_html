/// The HTML microsyntaxes that presentational attributes use: legacy
/// colours, legacy font sizes, dimension values and non-negative integers
/// (WHATWG HTML §2.3.4 and §15.3). Internal to the package.
library;

import 'dart:ui';

import 'css_color.dart';
import 'css_length.dart';

/// The parsers of HTML's legacy attribute values.
abstract final class LegacyHtmlValues {
  /// The "rules for parsing a legacy colour value" (`bgcolor`, `color`,
  /// `text`, `link`): `#rgb`, `#rrggbb` and named colours as in CSS, and
  /// anything else through the legacy hex algorithm, so `chucknorris` is
  /// `#c00000` and the five-digit `#FFFFF` is `#fffff0`. Null (no hint) for
  /// the empty string and `transparent`.
  static Color? color(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    var input = _stripAsciiWhitespace(raw);
    final lower = input.toLowerCase();
    if (lower == 'transparent') return null;
    if (_letters.hasMatch(lower) && lower != 'currentcolor') {
      final named = CssColor.tryParse(lower);
      if (named != null) return named;
    }
    if (input.length == 4 && input.startsWith('#')) {
      final short = CssColor.tryParse(input);
      if (short != null) return short;
    }
    // Characters outside the BMP count as two zero digits.
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      buffer.write(rune > 0xffff ? '00' : String.fromCharCode(rune));
    }
    input = buffer.toString();
    if (input.length > 128) input = input.substring(0, 128);
    if (input.startsWith('#')) input = input.substring(1);
    final digits = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      digits.write(_hexDigit.hasMatch(c) ? c : '0');
    }
    var hex = digits.toString();
    while (hex.isEmpty || hex.length % 3 != 0) {
      hex += '0';
    }
    var length = hex.length ~/ 3;
    var parts = [
      hex.substring(0, length),
      hex.substring(length, 2 * length),
      hex.substring(2 * length),
    ];
    if (length > 8) {
      parts = [for (final part in parts) part.substring(length - 8)];
      length = 8;
    }
    while (length > 2 && parts.every((part) => part.startsWith('0'))) {
      parts = [for (final part in parts) part.substring(1)];
      length--;
    }
    if (length > 2) {
      parts = [for (final part in parts) part.substring(0, 2)];
    }
    final rgb = [for (final part in parts) int.parse(part, radix: 16)];
    return Color.fromARGB(0xff, rgb[0], rgb[1], rgb[2]);
  }

  /// The CSS font-size keyword (`x-small` … `xxx-large`) of a `<font size>`
  /// value by the "rules for parsing a legacy font size": `1`–`7`, or `+n`
  /// / `-n` relative to 3, clamped to 1–7. Null when the value has no
  /// digits.
  static String? fontSizeKeyword(String? raw) {
    if (raw == null) return null;
    final input = _stripAsciiWhitespace(raw);
    var i = 0;
    var mode = 0;
    if (input.startsWith('+')) {
      mode = 1;
      i = 1;
    } else if (input.startsWith('-')) {
      mode = -1;
      i = 1;
    }
    final start = i;
    while (i < input.length && _isAsciiDigit(input.codeUnitAt(i))) {
      i++;
    }
    if (i == start) return null;
    // Long digit runs clamp anyway; avoid integer overflow.
    final digits = input.substring(start, i);
    var value = digits.length > 3 ? 1000 : int.parse(digits);
    if (mode == 1) value = 3 + value;
    if (mode == -1) value = 3 - value;
    return _fontSizeKeywords[value.clamp(1, 7) - 1];
  }

  /// The size in logical px of a CSS absolute font-size keyword, as in the
  /// CSS value parser (`medium` is 16px).
  static double? fontSizeKeywordPx(String keyword) => _keywordPx[keyword];

  /// The "rules for parsing non-negative integers": leading digits after
  /// optional whitespace and an optional `+`. Null on failure.
  static int? nonNegativeInteger(String? raw) {
    if (raw == null) return null;
    final input = _stripAsciiWhitespace(raw);
    var i = 0;
    if (input.startsWith('+')) i = 1;
    final start = i;
    while (i < input.length && _isAsciiDigit(input.codeUnitAt(i))) {
      i++;
    }
    if (i == start) return null;
    final digits = input.substring(start, i);
    return digits.length > 9 ? 999999999 : int.parse(digits);
  }

  /// The "rules for parsing dimension values": a number of px, or a
  /// percentage when a `%` follows the digits (`600;` is 600px, `50%` is
  /// 50%, `10em` is 10px). Null on failure.
  static CssLength? dimension(String? raw) {
    if (raw == null) return null;
    final match = _dimension.firstMatch(raw);
    if (match == null) return null;
    final value = double.tryParse(match.group(1)!);
    if (value == null || !value.isFinite || value > 1000000) return null;
    return match.group(2) == '%'
        ? CssLength(value, CssLengthUnit.percent)
        : CssLength(value, CssLengthUnit.px);
  }

  static String _stripAsciiWhitespace(String value) {
    var start = 0;
    var end = value.length;
    while (start < end && _isAsciiWhitespace(value.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isAsciiWhitespace(value.codeUnitAt(end - 1))) {
      end--;
    }
    return value.substring(start, end);
  }

  static bool _isAsciiWhitespace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0c || c == 0x0d;

  static bool _isAsciiDigit(int c) => c >= 0x30 && c <= 0x39;

  static final RegExp _letters = RegExp(r'^[a-z]+$');
  static final RegExp _hexDigit = RegExp(r'^[0-9a-fA-F]$');
  static final RegExp _dimension = RegExp(r'^[\t\n\f\r ]*(\d+(?:\.\d+)?)(%?)');

  static const _fontSizeKeywords = [
    'x-small',
    'small',
    'medium',
    'large',
    'x-large',
    'xx-large',
    'xxx-large',
  ];

  static const _keywordPx = {
    'xx-small': 9.0,
    'x-small': 10.0,
    'small': 13.0,
    'medium': 16.0,
    'large': 18.0,
    'x-large': 24.0,
    'xx-large': 32.0,
    'xxx-large': 48.0,
  };
}

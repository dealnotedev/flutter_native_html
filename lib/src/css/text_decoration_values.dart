/// The `text-decoration` properties: the shorthand and its longhands
/// (`-line`, `-style`, `-color`, `-thickness`) and `text-underline-offset`
/// (CSS Text Decoration 3 and 4). Internal to the package.
library;

import 'package:flutter/painting.dart';

import 'css_color.dart';
import 'css_length.dart';

/// The decoration an element declares itself, read from its computed
/// declarations. Each field is null when no declaration sets it.
class DeclaredTextDecoration {
  DeclaredTextDecoration._();

  /// `text-decoration-line`: [TextDecoration.none] for `none`.
  TextDecoration? line;

  /// Whether `text-decoration-style` was declared ([style] null then means
  /// the initial `solid`).
  bool styleDeclared = false;

  /// `text-decoration-style`.
  TextDecorationStyle? style;

  /// Whether `text-decoration-color` was declared ([color] null then means
  /// `currentcolor`).
  bool colorDeclared = false;

  /// `text-decoration-color`; null for `currentcolor`.
  Color? color;

  /// Whether `text-decoration-thickness` was declared ([thickness] null
  /// then means `auto` / `from-font`).
  bool thicknessDeclared = false;

  /// `text-decoration-thickness` in logical px.
  double? thickness;

  /// Whether `text-underline-offset` was declared.
  bool offsetDeclared = false;

  /// `text-underline-offset` in logical px; null for `auto`.
  double? underlineOffset;

  /// Reads the decoration properties from [declarations], applied in their
  /// (cascade) order so a later shorthand resets an earlier longhand and a
  /// later longhand refines an earlier shorthand. Lengths resolve against
  /// [fontSize], the element's own font size, `rem` against [rootFontSize]
  /// and the viewport units against [viewportWidth] and [viewportHeight].
  ///
  /// The style sheet parser expands the shorthand into its longhands, each
  /// set to its initial value when the shorthand omits it, so a shorthand
  /// resets an earlier style, colour or thickness. A CSS-wide `initial` or
  /// `unset` on a longhand (none of them inherits) declares the initial
  /// value.
  static DeclaredTextDecoration? from(
    Map<String, String> declarations, {
    required double fontSize,
    required double rootFontSize,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    DeclaredTextDecoration? result;
    double? length(String value) {
      final keyword = value.trim().toLowerCase();
      if (keyword == 'auto' || keyword == 'from-font') return null;
      final px = CssLength.tryParse(value)?.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        percentBase: fontSize,
        viewportWidth: viewportWidth,
        viewportHeight: viewportHeight,
      );
      return px != null && px.isFinite ? px : null;
    }

    for (final MapEntry(key: property, :value) in declarations.entries) {
      switch (property) {
        case 'text-decoration':
          final parsed = _shorthand(value, length);
          if (parsed == null) break;
          final target = result ??= DeclaredTextDecoration._();
          target
            ..line = parsed.line
            ..styleDeclared = true
            ..style = parsed.style
            ..colorDeclared = true
            ..color = parsed.color
            ..thicknessDeclared = true
            ..thickness = parsed.thickness;
        case 'text-decoration-line':
          final line = _line(value);
          if (line != null) (result ??= DeclaredTextDecoration._()).line = line;
        case 'text-decoration-style':
          final keyword = value.trim().toLowerCase();
          final style = _style(keyword);
          if (style != null || _isInitial(keyword)) {
            (result ??= DeclaredTextDecoration._())
              ..styleDeclared = true
              ..style = style;
          }
        case 'text-decoration-color':
          final keyword = value.trim().toLowerCase();
          final color = CssColor.tryParse(value);
          if (color == null &&
              keyword != 'currentcolor' &&
              !_isInitial(keyword)) {
            break;
          }
          (result ??= DeclaredTextDecoration._())
            ..colorDeclared = true
            ..color = color;
        case 'text-decoration-thickness':
          (result ??= DeclaredTextDecoration._())
            ..thicknessDeclared = true
            ..thickness = length(value);
        case 'text-underline-offset':
          (result ??= DeclaredTextDecoration._())
            ..offsetDeclared = true
            ..underlineOffset = length(value);
      }
    }
    return result;
  }

  static ({
    TextDecoration line,
    TextDecorationStyle? style,
    Color? color,
    double? thickness,
  })?
  _shorthand(String value, double? Function(String) length) {
    final tokens = _tokens(value);
    if (tokens.isEmpty) return null;
    final lines = <TextDecoration>[];
    var none = false;
    TextDecorationStyle? style;
    Color? color;
    double? thickness;
    for (final token in tokens) {
      final keyword = token.toLowerCase();
      switch (keyword) {
        case 'none':
          none = true;
        case 'underline':
          lines.add(TextDecoration.underline);
        case 'overline':
          lines.add(TextDecoration.overline);
        case 'line-through':
          lines.add(TextDecoration.lineThrough);
        case 'blink':
        case 'auto':
        case 'from-font':
        case 'currentcolor':
        case 'initial':
        case 'unset':
        case 'inherit':
          break;
        default:
          final parsedStyle = _style(keyword);
          if (parsedStyle != null) {
            style = parsedStyle;
            continue;
          }
          final parsedColor = CssColor.tryParse(token);
          if (parsedColor != null) {
            color = parsedColor;
            continue;
          }
          thickness = length(token);
      }
    }
    return (
      line: none || lines.isEmpty
          ? TextDecoration.none
          : TextDecoration.combine(lines),
      style: style,
      color: color,
      thickness: thickness,
    );
  }

  static TextDecoration? _line(String value) {
    final lines = <TextDecoration>[];
    for (final token in _tokens(value)) {
      switch (token.toLowerCase()) {
        case 'none' || 'initial' || 'unset':
          return TextDecoration.none;
        case 'underline':
          lines.add(TextDecoration.underline);
        case 'overline':
          lines.add(TextDecoration.overline);
        case 'line-through':
          lines.add(TextDecoration.lineThrough);
        case 'blink':
          break;
        default:
          return null;
      }
    }
    return lines.isEmpty ? null : TextDecoration.combine(lines);
  }

  /// `initial`, or `unset` on these non-inherited properties.
  static bool _isInitial(String keyword) =>
      keyword == 'initial' || keyword == 'unset';

  static TextDecorationStyle? _style(String keyword) => switch (keyword) {
    'solid' => TextDecorationStyle.solid,
    'double' => TextDecorationStyle.double,
    'dotted' => TextDecorationStyle.dotted,
    'dashed' => TextDecorationStyle.dashed,
    'wavy' => TextDecorationStyle.wavy,
    _ => null,
  };

  /// Splits on whitespace outside parentheses (`rgb(0, 0, 0)` stays whole).
  static List<String> _tokens(String value) {
    final tokens = <String>[];
    final buffer = StringBuffer();
    var depth = 0;
    for (final rune in value.runes) {
      final c = String.fromCharCode(rune);
      if (c == '(') depth++;
      if (c == ')' && depth > 0) depth--;
      if (depth == 0 && (c == ' ' || c == '\t' || c == '\n')) {
        if (buffer.isNotEmpty) tokens.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(c);
      }
    }
    if (buffer.isNotEmpty) tokens.add(buffer.toString());
    return tokens;
  }
}

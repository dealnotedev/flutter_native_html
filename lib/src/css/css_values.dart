/// Property value parsing on the component values of the CSS tokenizer.
///
/// [CssValues] holds the pieces every value grammar shares (CSS-wide
/// keywords, splitting a value into words and comma groups, lengths and
/// numbers with their range restrictions) and the typed parsers of the
/// keyword and composite values the renderer understands. The property
/// registry validates declarations with them and the declaration mapper
/// turns the cascaded values into an `HtmlStyle` with the same functions,
/// so a value is accepted exactly when it is rendered.
///
/// Internal to the package.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'css_color.dart';
import 'css_length.dart';
import 'css_math.dart';
import 'css_tokenizer.dart';
import 'html_style.dart';

/// The intrinsic sizing keywords of `width`, `height` and their `min-` and
/// `max-` forms (CSS Box Sizing 3 and 4), as Chrome reads them
/// ([CssValues.sizingKeyword]). The declaration mapper reads them as
/// `auto` (`none` for the `max-` forms); the layout resolves the widths
/// from the box's intrinsic sizes.
enum CssSizingKeyword {
  /// `min-content`: the box's min-content width (its longest unbreakable
  /// run of content).
  minContent,

  /// `max-content`: the box's max-content width (its content on one line),
  /// which may overflow its containing block.
  maxContent,

  /// `fit-content`: the shrink-to-fit width, the max-content width kept to
  /// the available width but not below the min-content width.
  fitContent,

  /// `stretch` (`-webkit-fill-available`): the containing block's width
  /// less the box's margins.
  stretch,
}

/// One two-dimensional translation in a CSS transform list.
typedef CssTranslation = ({CssLength? x, CssLength? y});

/// Shared value parsers.
abstract final class CssValues {
  /// The CSS-wide keywords, valid for every property.
  static const Set<String> wideKeywords = {
    'inherit',
    'initial',
    'unset',
    'revert',
    'revert-layer',
  };

  /// The CSS-wide keyword [value] is (lower case), or null.
  static String? wideKeyword(String value) {
    final trimmed = value.trim();
    if (trimmed.length < 5 || trimmed.length > 12) return null;
    final lower = cssAsciiLowerCase(trimmed);
    return wideKeywords.contains(lower) ? lower : null;
  }

  /// Whether [value] references a custom property (`var(`, any case).
  static bool hasVar(String value) {
    for (var i = value.indexOf('('); i >= 3; i = value.indexOf('(', i + 1)) {
      if (cssEqualsIgnoreCase(value.substring(i - 3, i), 'var')) return true;
    }
    return false;
  }

  /// The top-level component values of [value] without whitespace.
  static List<CssComponentValue> words(String value) => [
    for (final component in parseComponentValues(value))
      if (!isWhitespace(component)) component,
  ];

  /// The top-level comma-separated groups of [value], each without
  /// whitespace. A group is empty for `a,,b` or a trailing comma.
  static List<List<CssComponentValue>> commaGroups(String value) =>
      splitCommas(parseComponentValues(value));

  /// [values] split at top-level commas, whitespace dropped.
  static List<List<CssComponentValue>> splitCommas(
    List<CssComponentValue> values,
  ) {
    final groups = <List<CssComponentValue>>[[]];
    for (final value in values) {
      if (value is CssToken && value.type == CssTokenType.comma) {
        groups.add([]);
      } else if (!isWhitespace(value)) {
        groups.last.add(value);
      }
    }
    return groups;
  }

  /// Whether [value] is a whitespace token.
  static bool isWhitespace(CssComponentValue value) =>
      value is CssToken && value.isWhitespace;

  /// The identifier [value] is, lower case, or null.
  static String? ident(CssComponentValue value) =>
      value is CssIdentToken ? cssAsciiLowerCase(value.value) : null;

  /// The single identifier [value] consists of, lower case, or null.
  static String? keyword(String value) {
    final trimmed = value.trim();
    // Fast path: a plain ASCII keyword without escapes or comments.
    var plain = trimmed.isNotEmpty;
    for (var i = 0; i < trimmed.length && plain; i++) {
      final c = trimmed.codeUnitAt(i) | 0x20;
      plain =
          (c >= 0x61 && c <= 0x7a) ||
          (i > 0 && (c == 0x2d || (c >= 0x30 && c <= 0x39))) ||
          (i == 0 && c == 0x2d && trimmed.length > 1);
    }
    if (plain) {
      final first = trimmed.codeUnitAt(0);
      // `-1` is a number and `--x` is not a keyword the grammars use.
      if (first != 0x2d ||
          (trimmed.length > 1 &&
              !(trimmed.codeUnitAt(1) >= 0x30 &&
                  trimmed.codeUnitAt(1) <= 0x39))) {
        return cssAsciiLowerCase(trimmed);
      }
    }
    final all = words(value);
    return all.length == 1 ? ident(all.single) : null;
  }

  /// The single component value of [value], or null when it has none or
  /// more than one.
  static CssComponentValue? single(String value) {
    final all = words(value);
    return all.length == 1 ? all.single : null;
  }

  // --- Numbers and lengths ---

  /// A `<length>` or `<length-percentage>` (with [percentages]) from one
  /// component value: a dimension, a percentage, unitless zero or a math
  /// function. With [negative] false, a negative literal is invalid; a
  /// negative math result is clamped where it is used.
  static CssLength? length(
    CssComponentValue value, {
    bool percentages = true,
    bool negative = true,
  }) {
    if (value is CssIdentToken) return null; // `auto` is not a <length>
    final length = CssLength.fromComponent(value);
    if (length == null) return null;
    if (!percentages) {
      if (length.unit == CssLengthUnit.percent) return null;
      if (length.isCalc) {
        // Reparse as a pure <length>: `calc(10% + 1px)` is invalid here.
        if (CssMathExpression.tryParse(value, CssMathType.length) == null) {
          return null;
        }
      }
    }
    if (!negative && !length.isCalc && length.value < 0) return null;
    return length;
  }

  /// [length] of a whole declaration value.
  static CssLength? lengthOf(
    String value, {
    bool percentages = true,
    bool negative = true,
  }) {
    final component = single(value);
    return component == null
        ? null
        : length(component, percentages: percentages, negative: negative);
  }

  /// The supported `transform` values: `none` and lists of translations.
  static List<CssTranslation>? translations(String value) {
    if (keyword(value) == 'none') return const [];
    final functions = words(value);
    if (functions.isEmpty || functions.length > 32) return null;
    final translations = <CssTranslation>[];
    for (final function in functions) {
      if (function is! CssFunction) return null;
      final args = splitCommas(function.arguments);
      if (args.length > 2 || args.any((arg) => arg.length != 1)) return null;
      final first = length(args[0].single);
      final second = args.length == 2 ? length(args[1].single) : null;
      if (first == null || (args.length == 2 && second == null)) return null;
      switch (cssAsciiLowerCase(function.name)) {
        case 'translate':
          translations.add((x: first, y: second));
        case 'translatex' when second == null:
          translations.add((x: first, y: null));
        case 'translatey' when second == null:
          translations.add((x: null, y: first));
        default:
          return null;
      }
    }
    return List.unmodifiable(translations);
  }

  /// A `<number>` from one component value: a number token or a math
  /// function computing to a number. Null when not finite or below [min].
  static double? number(CssComponentValue value, {double? min}) {
    double? result;
    if (value is CssNumberToken) {
      result = value.value;
    } else if (value is CssFunction) {
      result = CssMathExpression.tryParse(
        value,
        CssMathType.number,
      )?.evaluate();
    }
    if (result == null || !result.isFinite) return null;
    if (min != null && result < min) return null;
    return result;
  }

  /// [number] of a whole declaration value.
  static double? numberOf(String value, {double? min}) {
    final component = single(value);
    return component == null ? null : number(component, min: min);
  }

  /// A `<number>` or a `<percentage>` as a fraction (`50%` is 0.5).
  static double? numberOrPercent(CssComponentValue value) {
    if (value is CssPercentageToken) {
      return value.value.isFinite ? value.value / 100 : null;
    }
    if (value is CssFunction) {
      final expression = CssMathExpression.tryParse(
        value,
        CssMathType.numberPercentage,
      );
      final result = expression?.evaluate(percentBase: 1);
      return result != null && result.isFinite ? result : null;
    }
    return number(value);
  }

  // --- Keyword properties ---

  /// The `display` [value] as the single keyword it is equivalent to, in
  /// lower case: the two-value syntax of CSS Display 3 maps to the legacy
  /// keywords (`block flow-root` is `flow-root`, `inline flex` is
  /// `inline-flex`, `block list-item` is `list-item`), and a list item
  /// whose inside is `flow-root` is `flow-root list-item`. Null for a
  /// value that is not a valid `display`.
  static String? displayKeyword(String value) {
    final single = keyword(value);
    if (single != null) {
      // `flow` alone is `block flow`; Chrome has no run-in boxes.
      return switch (single) {
        'flow' => 'block',
        'run-in' => null,
        // Old WebKit names Chrome still accepts.
        '-webkit-flex' => 'flex',
        '-webkit-inline-flex' => 'inline-flex',
        _ => single,
      };
    }
    final parts = words(value);
    if (parts.length < 2 || parts.length > 3) return null;
    String? outside;
    String? inside;
    var listItem = false;
    for (final part in parts) {
      final word = ident(part);
      switch (word) {
        case 'block' || 'inline' when outside == null:
          outside = word;
        case 'flow' || 'flow-root' || 'table' || 'flex' || 'grid' || 'ruby'
            when inside == null:
          inside = word;
        case 'list-item' when !listItem:
          listItem = true;
        default:
          return null;
      }
    }
    if (listItem) {
      // `list-item` combines only with an outside and `flow`/`flow-root`.
      if (inside != null && inside != 'flow' && inside != 'flow-root') {
        return null;
      }
      if (outside == 'inline') return null;
      return inside == 'flow-root' ? 'flow-root list-item' : 'list-item';
    }
    final inline = outside == 'inline';
    return switch (inside ?? 'flow') {
      'flow' => inline ? 'inline' : 'block',
      'flow-root' => inline ? 'inline-block' : 'flow-root',
      'table' => inline ? 'inline-table' : 'table',
      'flex' => inline ? 'inline-flex' : 'flex',
      'grid' => inline ? 'inline-grid' : 'grid',
      _ => null,
    };
  }

  /// `tab-size`: a non-negative number of spaces or a non-negative length,
  /// or null.
  static CssTabSize? tabSize(String value) {
    final component = single(value);
    if (component == null) return null;
    if (component is CssNumberToken) {
      final spaces = component.value;
      return spaces.isFinite && spaces >= 0 ? CssTabSize.spaces(spaces) : null;
    }
    final length = CssValues.length(component, percentages: false);
    if (length == null || length.isAuto) return null;
    if (!length.isCalc && length.value < 0) return null;
    return CssTabSize.length(length);
  }

  /// `display`, or null for a value the renderer does not support (it is
  /// then dropped, so an earlier fallback applies).
  ///
  /// An inline flex container (`inline-flex`, the legacy
  /// `-webkit-inline-box`) is an [CssDisplay.inlineBlock] whose content is
  /// laid out as flex items ([HtmlStyle.flexbox] says so); `-webkit-box`
  /// is a [CssDisplay.flex]. A grid container without explicit column
  /// tracks is laid out as a block (an inline one as an inline-block): its
  /// items stack, but it keeps the box behaviour of its display type (a
  /// new formatting context, an atomic inline). A `table-caption` outside
  /// a table sits in an anonymous table, so it is laid out as a table
  /// (shrink-to-fit), and `table-column`/`table-column-group` render
  /// nothing, as in Chrome. See [renderedAsDisplayed] for `@supports`.
  static CssDisplay? display(String value) => switch (displayKeyword(value)) {
    'none' || 'table-column' || 'table-column-group' => CssDisplay.none,
    'inline' => CssDisplay.inline,
    'inline-block' ||
    'inline-flex' ||
    'inline-grid' ||
    '-webkit-inline-box' => CssDisplay.inlineBlock,
    'block' || 'flow-root' || 'grid' => CssDisplay.block,
    'flex' || '-webkit-box' => CssDisplay.flex,
    'contents' => CssDisplay.contents,
    'list-item' || 'flow-root list-item' => CssDisplay.listItem,
    'table' || 'table-caption' => CssDisplay.table,
    // An inline-level table flows in line with siblings (treated like
    // inline-block: content-sized, horizontal flow).
    'inline-table' => CssDisplay.inlineBlock,
    'table-row' => CssDisplay.tableRow,
    'table-row-group' ||
    'table-header-group' ||
    'table-footer-group' => CssDisplay.tableRowGroup,
    'table-cell' => CssDisplay.tableCell,
    _ => null,
  };

  /// Whether a valid `display` [value] is also laid out the way it asks
  /// for: false for grid containers, which are accepted but laid out as
  /// blocks and inline-blocks (so `@supports (display: grid)` is false).
  static bool renderedAsDisplayed(String value) =>
      switch (displayKeyword(value)) {
        'grid' || 'inline-grid' => false,
        _ => true,
      };

  /// `text-align`. `start` and `end` stay logical: the style resolver
  /// resolves them against the element's direction (and `match-parent`
  /// against the parent's; the `-webkit-` values also align block children
  /// there).
  static TextAlign? textAlign(String value) => switch (keyword(value)) {
    'left' || '-webkit-left' => TextAlign.left,
    'right' || '-webkit-right' => TextAlign.right,
    'start' || 'match-parent' => TextAlign.start,
    'end' => TextAlign.end,
    'center' || '-webkit-center' => TextAlign.center,
    'justify' => TextAlign.justify,
    _ => null,
  };

  /// `text-transform`.
  static CssTextTransform? textTransform(String value) =>
      switch (keyword(value)) {
        'none' => CssTextTransform.none,
        'uppercase' => CssTextTransform.uppercase,
        'lowercase' => CssTextTransform.lowercase,
        'capitalize' => CssTextTransform.capitalize,
        'full-width' => CssTextTransform.fullWidth,
        _ => null,
      };

  /// `white-space`.
  static CssWhiteSpace? whiteSpace(String value) => switch (keyword(value)) {
    'normal' => CssWhiteSpace.normal,
    'nowrap' => CssWhiteSpace.nowrap,
    'pre' => CssWhiteSpace.pre,
    'pre-wrap' || 'break-spaces' => CssWhiteSpace.preWrap,
    'pre-line' => CssWhiteSpace.preLine,
    _ => null,
  };

  /// `word-break`.
  static CssWordBreak? wordBreak(String value) => switch (keyword(value)) {
    'normal' || 'auto-phrase' => CssWordBreak.normal,
    'break-all' => CssWordBreak.breakAll,
    'break-word' => CssWordBreak.breakWord,
    'keep-all' => CssWordBreak.keepAll,
    _ => null,
  };

  /// `overflow-wrap` (and its alias `word-wrap`).
  static CssOverflowWrap? overflowWrap(String value) =>
      switch (keyword(value)) {
        'normal' => CssOverflowWrap.normal,
        'break-word' => CssOverflowWrap.breakWord,
        'anywhere' => CssOverflowWrap.anywhere,
        _ => null,
      };

  /// `border-*-style`: every CSS style is kept as a distinct value.
  static CssBorderStyle? borderStyle(String value) =>
      borderStyleKeyword(keyword(value));

  /// [borderStyle] of a lower-case keyword.
  static CssBorderStyle? borderStyleKeyword(String? keyword) =>
      switch (keyword) {
        'none' => CssBorderStyle.none,
        'hidden' => CssBorderStyle.hidden,
        'solid' => CssBorderStyle.solid,
        'dashed' => CssBorderStyle.dashed,
        'dotted' => CssBorderStyle.dotted,
        'double' => CssBorderStyle.doubleLine,
        'groove' => CssBorderStyle.groove,
        'ridge' => CssBorderStyle.ridge,
        'inset' => CssBorderStyle.inset,
        'outset' => CssBorderStyle.outset,
        _ => null,
      };

  /// `text-decoration-style`.
  static TextDecorationStyle? textDecorationStyle(String value) =>
      textDecorationStyleKeyword(keyword(value));

  /// [textDecorationStyle] of a lower-case keyword.
  static TextDecorationStyle? textDecorationStyleKeyword(String? keyword) =>
      switch (keyword) {
        'solid' => TextDecorationStyle.solid,
        'double' => TextDecorationStyle.double,
        'dotted' => TextDecorationStyle.dotted,
        'dashed' => TextDecorationStyle.dashed,
        'wavy' => TextDecorationStyle.wavy,
        _ => null,
      };

  /// `border-*-width` from one component value: `thin` (1px), `medium`
  /// (3px), `thick` (5px) or a non-negative length.
  static CssLength? borderWidth(CssComponentValue value) =>
      switch (ident(value)) {
        'thin' => const CssLength(1, CssLengthUnit.px),
        'medium' => const CssLength(3, CssLengthUnit.px),
        'thick' => const CssLength(5, CssLengthUnit.px),
        null => length(value, percentages: false, negative: false),
        _ => null,
      };

  /// [borderWidth] of a whole declaration value.
  static CssLength? borderWidthOf(String value) {
    final component = single(value);
    return component == null ? null : borderWidth(component);
  }

  /// `font-style`: `normal`, `italic`, or `oblique` with an optional angle.
  static FontStyle? fontStyle(String value) {
    final all = words(value);
    if (all.isEmpty || all.length > 2) return null;
    final first = ident(all.first);
    if (all.length == 2) {
      final angle = all[1];
      final valid =
          first == 'oblique' &&
          ((angle is CssDimensionToken &&
                  const {
                    'deg',
                    'rad',
                    'grad',
                    'turn',
                  }.contains(cssAsciiLowerCase(angle.unit))) ||
              CssMathExpression.tryParse(angle, CssMathType.angle) != null);
      return valid ? FontStyle.italic : null;
    }
    return switch (first) {
      'normal' => FontStyle.normal,
      'italic' || 'oblique' => FontStyle.italic,
      _ => null,
    };
  }

  /// `font-weight` against the [parent] weight: `normal`, `bold`, a number
  /// in 1..1000, or `bolder`/`lighter` relative to [parent] per the CSS
  /// Fonts table.
  static FontWeight? fontWeight(String value, {required FontWeight parent}) {
    final component = single(value);
    return component == null ? null : fontWeightOf(component, parent: parent);
  }

  /// [fontWeight] from one component value.
  static FontWeight? fontWeightOf(
    CssComponentValue value, {
    required FontWeight parent,
  }) {
    switch (ident(value)) {
      case 'normal':
        return FontWeight.normal;
      case 'bold':
        return FontWeight.bold;
      case 'bolder':
        return bolder(parent);
      case 'lighter':
        return lighter(parent);
      case null:
        final weight = number(value);
        if (weight == null || weight < 1 || weight > 1000) return null;
        return FontWeight(weight.round().clamp(1, 1000));
    }
    return null;
  }

  /// The `bolder` weight relative to [parent] (CSS Fonts 4, 2.2.1).
  static FontWeight bolder(FontWeight parent) {
    final w = parent.value;
    if (w < 350) return FontWeight.w400;
    if (w < 550) return FontWeight.w700;
    if (w < 900) return FontWeight.w900;
    return parent;
  }

  /// The `lighter` weight relative to [parent] (CSS Fonts 4, 2.2.1).
  static FontWeight lighter(FontWeight parent) {
    final w = parent.value;
    if (w < 100) return parent;
    if (w < 550) return FontWeight.w100;
    if (w < 750) return FontWeight.w400;
    return FontWeight.w700;
  }

  /// The ratio of each absolute font-size keyword to `medium` (CSS Fonts 4,
  /// 2.5.1).
  static const Map<String, double> fontSizeKeywords = {
    'xx-small': 3 / 5,
    'x-small': 3 / 4,
    'small': 8 / 9,
    'medium': 1,
    'large': 6 / 5,
    'x-large': 3 / 2,
    'xx-large': 2,
    'xxx-large': 3,
  };

  /// Chrome's sizes of the absolute keywords `xx-small` to `xxx-large` for
  /// a `medium` of 9 to 16px (Blink's standards-mode font size table); other
  /// sizes scale by [fontSizeKeywords].
  static const List<List<double>> _keywordSizeTable = [
    [9, 9, 9, 9, 11, 14, 18, 27],
    [9, 9, 9, 10, 12, 15, 20, 30],
    [9, 9, 10, 11, 13, 17, 22, 33],
    [9, 9, 10, 12, 14, 18, 24, 36],
    [9, 10, 12, 13, 14, 19, 26, 39],
    [9, 10, 12, 14, 15, 20, 28, 42],
    [9, 10, 13, 15, 16, 21, 30, 45],
    [9, 10, 13, 16, 18, 24, 32, 48],
  ];

  static const _keywordOrder = [
    'xx-small',
    'x-small',
    'small',
    'medium',
    'large',
    'x-large',
    'xx-large',
    'xxx-large',
  ];

  /// The size of the absolute font-size keyword [name] when `medium` is
  /// [medium] px, as Chrome computes it; null for another name.
  static double? fontSizeKeyword(String name, double medium) {
    final ratio = fontSizeKeywords[name];
    if (ratio == null) return null;
    final row = medium.round();
    if (row >= 9 && row <= 16 && (medium - row).abs() < 1e-9) {
      return _keywordSizeTable[row - 9][_keywordOrder.indexOf(name)];
    }
    return medium * ratio;
  }

  /// The ratio of `larger` (and inverse of `smaller`) to the parent size.
  static const double relativeFontSizeRatio = 1.2;

  /// `font-size` in px: an absolute keyword for a `medium` of [medium] (see
  /// [fontSizeKeyword]), `smaller`
  /// and `larger` relative to [parent], a non-negative length (`em` and
  /// percentages relative to [parent], `rem` to [root]) or a math function.
  /// Null for an invalid value.
  static double? fontSize(
    String value, {
    required double parent,
    required double root,
    required double medium,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    final component = single(value);
    return component == null
        ? null
        : fontSizeOf(
            component,
            parent: parent,
            root: root,
            medium: medium,
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
          );
  }

  /// [fontSize] from one component value.
  static double? fontSizeOf(
    CssComponentValue value, {
    required double parent,
    required double root,
    required double medium,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    final name = ident(value);
    if (name != null) {
      if (fontSizeKeyword(name, medium) case final size?) return size;
      return switch (name) {
        'smaller' => parent / relativeFontSizeRatio,
        'larger' => parent * relativeFontSizeRatio,
        _ => null,
      };
    }
    final size = length(value, negative: false);
    if (size == null) return null;
    final px = size.resolve(
      fontSize: parent,
      rootFontSize: root,
      percentBase: parent,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
    );
    if (px == null || px.isNaN) return null;
    // A math result below zero is clamped, as for any non-negative property.
    return px.clamp(0.0, CssMathExpression.maxMagnitude);
  }

  /// The family names of a `font-family` value, quotes removed and
  /// identifier sequences joined by single spaces, or null when it is not a
  /// valid family list. Results are cached by value string: real messages
  /// repeat one long stack on thousands of elements.
  static List<String>? fontFamilies(String value) {
    final cached = _familyCache[value];
    if (cached != null || _familyCache.containsKey(value)) return cached;
    final result = _parseFamilies(value);
    if (_familyCache.length >= _familyCacheLimit) _familyCache.clear();
    _familyCache[value] = result;
    return result;
  }

  static const int _familyCacheLimit = 512;
  static final Map<String, List<String>?> _familyCache = {};

  /// How many family lists have been parsed (cache misses), for tests.
  @visibleForTesting
  static int debugFamilyListParses = 0;

  static List<String>? _parseFamilies(String value) {
    debugFamilyListParses++;
    final families = <String>[];
    for (final group in commaGroups(value)) {
      final family = familyName(group);
      if (family == null) return null;
      families.add(family);
    }
    return families.isEmpty ? null : List.unmodifiable(families);
  }

  /// One family of a family list: a string, or a sequence of identifiers
  /// (`Segoe UI`). CSS-wide keywords and `default` cannot be family names.
  static String? familyName(List<CssComponentValue> words) {
    if (words.isEmpty) return null;
    if (words.length == 1 && words.single is CssStringToken) {
      final name = (words.single as CssStringToken).value.trim();
      return name.isEmpty ? null : name;
    }
    final parts = <String>[];
    for (final word in words) {
      if (word is! CssIdentToken) return null;
      parts.add(word.value);
    }
    if (parts.length == 1) {
      final lower = cssAsciiLowerCase(parts.single);
      if (wideKeywords.contains(lower) || lower == 'default') return null;
    }
    return parts.join(' ');
  }

  /// `font-stretch` as a percentage: a keyword or a non-negative
  /// percentage.
  static double? fontStretch(String value) {
    final component = single(value);
    return component == null ? null : fontStretchOf(component);
  }

  /// The `font-stretch` keywords and their percentages.
  static const Map<String, double> fontStretchKeywords = {
    'ultra-condensed': 50,
    'extra-condensed': 62.5,
    'condensed': 75,
    'semi-condensed': 87.5,
    'normal': 100,
    'semi-expanded': 112.5,
    'expanded': 125,
    'extra-expanded': 150,
    'ultra-expanded': 200,
  };

  /// [fontStretch] from one component value.
  static double? fontStretchOf(CssComponentValue value) {
    if (ident(value) case final name?) return fontStretchKeywords[name];
    if (value is CssPercentageToken) {
      return value.value.isFinite && value.value >= 0 ? value.value : null;
    }
    return null;
  }

  /// `font-variant-caps`.
  static CssFontVariantCaps? fontVariantCaps(String value) =>
      fontVariantCapsKeyword(keyword(value));

  /// [fontVariantCaps] of a lower-case keyword.
  static CssFontVariantCaps? fontVariantCapsKeyword(String? keyword) =>
      switch (keyword) {
        'normal' => CssFontVariantCaps.normal,
        'small-caps' => CssFontVariantCaps.smallCaps,
        'all-small-caps' => CssFontVariantCaps.allSmallCaps,
        'petite-caps' => CssFontVariantCaps.petiteCaps,
        'all-petite-caps' => CssFontVariantCaps.allPetiteCaps,
        'unicase' => CssFontVariantCaps.unicase,
        'titling-caps' => CssFontVariantCaps.titlingCaps,
        _ => null,
      };

  /// `font-variant-numeric`: `normal` or at most one keyword of each group.
  static CssFontVariantNumeric? fontVariantNumeric(String value) {
    final all = words(value);
    if (all.isEmpty) return null;
    final keywords = [for (final word in all) ident(word)];
    if (keywords.length == 1 && keywords.single == 'normal') {
      return CssFontVariantNumeric.normal;
    }
    return fontVariantNumericKeywords(keywords);
  }

  /// [fontVariantNumeric] of lower-case keywords (no `normal`).
  static CssFontVariantNumeric? fontVariantNumericKeywords(
    List<String?> keywords,
  ) {
    CssNumericFigure? figure;
    CssNumericSpacing? spacing;
    CssNumericFraction? fraction;
    var ordinal = false;
    var slashedZero = false;
    for (final keyword in keywords) {
      switch (keyword) {
        case 'lining-nums' || 'oldstyle-nums' when figure == null:
          figure = keyword == 'lining-nums'
              ? CssNumericFigure.lining
              : CssNumericFigure.oldstyle;
        case 'proportional-nums' || 'tabular-nums' when spacing == null:
          spacing = keyword == 'tabular-nums'
              ? CssNumericSpacing.tabular
              : CssNumericSpacing.proportional;
        case 'diagonal-fractions' || 'stacked-fractions' when fraction == null:
          fraction = keyword == 'stacked-fractions'
              ? CssNumericFraction.stacked
              : CssNumericFraction.diagonal;
        case 'ordinal' when !ordinal:
          ordinal = true;
        case 'slashed-zero' when !slashedZero:
          slashedZero = true;
        default:
          return null;
      }
    }
    return CssFontVariantNumeric(
      figure: figure,
      spacing: spacing,
      fraction: fraction,
      ordinal: ordinal,
      slashedZero: slashedZero,
    );
  }

  /// `list-style-type`: a counter style name or a string marker. The
  /// renderer draws the common styles; another name is kept as written.
  static String? listStyleType(String value) {
    final component = single(value);
    if (component is CssStringToken) return component.value;
    final name = component == null ? null : ident(component);
    if (name == null || wideKeywords.contains(name) || name == 'default') {
      return null;
    }
    return name;
  }

  /// `vertical-align`: a keyword or a length-percentage, lower case.
  static String? verticalAlign(String value) {
    final component = single(value);
    if (component == null) return null;
    if (ident(component) case final name?) {
      return const {
            'baseline',
            'sub',
            'super',
            'text-top',
            'text-bottom',
            'middle',
            'top',
            'bottom',
          }.contains(name)
          ? name
          : null;
    }
    return length(component) == null ? null : cssAsciiLowerCase(value.trim());
  }

  /// `background-repeat`: one or two repeat keywords.
  static CssBackgroundRepeat? backgroundRepeat(String value) {
    final all = words(value);
    if (all.isEmpty || all.length > 2) return null;
    final keywords = [for (final word in all) ident(word)];
    if (keywords.length == 1) return backgroundRepeatKeyword(keywords.single);
    bool repeats(String? k) => k == 'repeat' || k == 'space' || k == 'round';
    final (x, y) = (keywords[0], keywords[1]);
    if (!repeats(x) && x != 'no-repeat') return null;
    if (!repeats(y) && y != 'no-repeat') return null;
    return switch ((repeats(x), repeats(y))) {
      (true, true) => CssBackgroundRepeat.repeat,
      (true, false) => CssBackgroundRepeat.repeatX,
      (false, true) => CssBackgroundRepeat.repeatY,
      (false, false) => CssBackgroundRepeat.noRepeat,
    };
  }

  /// [backgroundRepeat] of one lower-case keyword.
  static CssBackgroundRepeat? backgroundRepeatKeyword(String? keyword) =>
      switch (keyword) {
        'repeat' || 'space' || 'round' => CssBackgroundRepeat.repeat,
        'repeat-x' => CssBackgroundRepeat.repeatX,
        'repeat-y' => CssBackgroundRepeat.repeatY,
        'no-repeat' => CssBackgroundRepeat.noRepeat,
        _ => null,
      };

  /// `object-fit`.
  static BoxFit? objectFit(String value) => switch (keyword(value)) {
    'fill' => BoxFit.fill,
    'contain' => BoxFit.contain,
    'cover' => BoxFit.cover,
    'none' => BoxFit.none,
    'scale-down' => BoxFit.scaleDown,
    _ => null,
  };

  /// `box-sizing`.
  static CssBoxSizing? boxSizing(String value) => switch (keyword(value)) {
    'content-box' => CssBoxSizing.contentBox,
    'border-box' => CssBoxSizing.borderBox,
    _ => null,
  };

  /// The intrinsic sizing keyword of a `width`, `height`, `min-*` or
  /// `max-*` value, with the prefixed forms Chrome accepts
  /// (`-webkit-fit-content`, `-webkit-min-content`, `-webkit-max-content`,
  /// `-webkit-fill-available`); null for anything else. Chrome rejects the
  /// `-moz-` forms (`-moz-fit-content`, `-moz-available`), which are then
  /// invalid like any unknown keyword.
  static CssSizingKeyword? sizingKeyword(String value) =>
      switch (keyword(value)) {
        'min-content' || '-webkit-min-content' => CssSizingKeyword.minContent,
        'max-content' || '-webkit-max-content' => CssSizingKeyword.maxContent,
        'fit-content' || '-webkit-fit-content' => CssSizingKeyword.fitContent,
        'stretch' || '-webkit-fill-available' => CssSizingKeyword.stretch,
        _ => null,
      };

  /// `align-items`. `normal` behaves as `stretch` for flex items.
  static CrossAxisAlignment? alignItems(String value) =>
      switch (keyword(value)) {
        'normal' || 'stretch' => CrossAxisAlignment.stretch,
        'center' => CrossAxisAlignment.center,
        'start' || 'flex-start' || 'self-start' => CrossAxisAlignment.start,
        'end' || 'flex-end' || 'self-end' => CrossAxisAlignment.end,
        'baseline' => CrossAxisAlignment.baseline,
        _ => null,
      };

  /// `justify-content`. `normal` behaves as `flex-start` in a flex row.
  static MainAxisAlignment? justifyContent(String value) =>
      switch (keyword(value)) {
        'normal' ||
        'start' ||
        'flex-start' ||
        'left' ||
        'stretch' => MainAxisAlignment.start,
        'center' => MainAxisAlignment.center,
        'end' || 'flex-end' || 'right' => MainAxisAlignment.end,
        'space-between' => MainAxisAlignment.spaceBetween,
        'space-around' => MainAxisAlignment.spaceAround,
        'space-evenly' => MainAxisAlignment.spaceEvenly,
        _ => null,
      };

  /// A `<url>`: the URL of a `url(...)` token or of the `url("...")`
  /// function, or null.
  static String? url(CssComponentValue value) {
    if (value is CssUrlToken) return value.value;
    if (value is CssFunction && cssEqualsIgnoreCase(value.name, 'url')) {
      final args = [
        for (final argument in value.arguments)
          if (!isWhitespace(argument)) argument,
      ];
      if (args.length == 1 && args.single is CssStringToken) {
        return (args.single as CssStringToken).value;
      }
    }
    return null;
  }

  /// Whether [value] is an image the renderer draws: `url()` or
  /// `linear-gradient()`.
  static bool isRenderedImage(CssComponentValue value) =>
      url(value) != null ||
      (value is CssFunction &&
          cssEqualsIgnoreCase(value.name, 'linear-gradient'));

  /// Whether [value] is a colour (`currentColor` and system colours
  /// included).
  static bool isColor(String value) => CssColor.isValid(value);

  // --- Background ---

  /// `background-position`: one to four keywords and length-percentages.
  /// The image is aligned in the space left after sizing it, then shifted
  /// by fixed offsets: a third or fourth part offsets from a named edge.
  /// Null for an invalid value.
  static ({Alignment alignment, Offset offset})? backgroundPosition(
    String value, {
    required double fontSize,
    required double rootFontSize,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    final all = words(value);
    if (all.isEmpty || all.length > 4) return null;
    final tokens = <Object>[
      for (final word in all)
        if (ident(word) case final name?)
          name
        else if (length(word) case final length?)
          length
        else
          false,
    ];
    if (tokens.contains(false)) return null;
    bool isKeyword(Object token) =>
        token is String &&
        const {'left', 'right', 'top', 'bottom', 'center'}.contains(token);
    if (tokens.any((token) => token is String && !isKeyword(token))) {
      return null;
    }
    if (tokens.length == 1) tokens.add('center');

    final split = tokens.length > 2 && !isKeyword(tokens[1]) ? 2 : 1;
    var x = tokens.sublist(0, split);
    var y = tokens.sublist(split);
    if (x.first == 'top' ||
        x.first == 'bottom' ||
        y.first == 'left' ||
        y.first == 'right') {
      if (!isKeyword(x.first) || !isKeyword(y.first)) return null;
      (x, y) = (y, x);
    }

    ({double anchor, double shift})? axis(List<Object> values, Axis axis) {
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
      final length = values.last;
      if (length is! CssLength) return null;
      final anchor = edge ?? -1.0;
      final sign = anchor == 1 ? -1.0 : 1.0;
      if (length.unit == CssLengthUnit.percent) {
        return (anchor: anchor + sign * length.value / 50, shift: 0);
      }
      // `calc(50% + 10px)`: the percentage of the free space and a fixed
      // shift, which is all a position is.
      if (length.isCalc) {
        final linear = length.expression!
            .simplify(
              fontSize: fontSize,
              rootFontSize: rootFontSize,
              viewportWidth: viewportWidth,
              viewportHeight: viewportHeight,
            )
            .linear;
        if (linear != null &&
            linear.fraction.isFinite &&
            linear.offset.isFinite) {
          return (
            anchor: anchor + sign * linear.fraction * 2,
            shift: sign * linear.offset,
          );
        }
      }
      final pixels = length.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        viewportWidth: viewportWidth,
        viewportHeight: viewportHeight,
        percentBase: length.isCalc ? 0 : null,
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

  /// Normalises `background-size` to a value the renderer draws: `cover`,
  /// `contain`, `100%` (scale to the box width), or a px width like `16px`
  /// (a sized sprite, e.g. an image bullet). Other values draw the image at
  /// its natural size (null).
  static String? backgroundSize(
    String value, {
    double fontSize = 16,
    double rootFontSize = 16,
  }) {
    final all = words(value);
    if (all.isEmpty || all.length > 2) return null;
    final first = all.first;
    final name = ident(first);
    if (all.length == 1 && (name == 'cover' || name == 'contain')) {
      return name;
    }
    final width = length(first, negative: false);
    if (width == null) return null;
    // `100%` or `100% 100%` / `100% auto`: treat as full-width scale.
    if (width.unit == CssLengthUnit.percent) {
      return width.value == 100 ? '100%' : null;
    }
    final px = width.isCalc
        ? null
        : width.resolve(fontSize: fontSize, rootFontSize: rootFontSize);
    return px == null || !px.isFinite ? null : '${_trim(px)}px';
  }

  static String _trim(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();

  // --- Border radius ---

  /// One `border-*-radius` longhand: one or two non-negative
  /// length-percentages (horizontal, vertical).
  static (CssLength, CssLength)? cornerRadius(String value) {
    final all = words(value);
    if (all.isEmpty || all.length > 2) return null;
    final horizontal = length(all[0], negative: false);
    final vertical = all.length == 2
        ? length(all[1], negative: false)
        : horizontal;
    if (horizontal == null || vertical == null) return null;
    return (horizontal, vertical);
  }
}

/// Per-corner, possibly elliptical border radii whose lengths may be
/// percentages of the box (or `em`/`calc()` lengths): resolved against the
/// border box in [toRRect], so they also work in intrinsically sized table
/// cells. Overlapping radii are scaled down together as CSS requires.
@immutable
class CssCornerRadii extends BorderRadius {
  /// Creates radii from `(horizontal, vertical)` lengths per corner.
  const CssCornerRadii({
    required this.topLeftRadii,
    required this.topRightRadii,
    required this.bottomRightRadii,
    required this.bottomLeftRadii,
    required this.fontSize,
  }) : super.all(Radius.zero);

  /// The top-left corner's horizontal and vertical radius.
  final (CssLength, CssLength) topLeftRadii;

  /// The top-right corner's horizontal and vertical radius.
  final (CssLength, CssLength) topRightRadii;

  /// The bottom-right corner's horizontal and vertical radius.
  final (CssLength, CssLength) bottomRightRadii;

  /// The bottom-left corner's horizontal and vertical radius.
  final (CssLength, CssLength) bottomLeftRadii;

  /// The element's font size, for `em` radii.
  final double fontSize;

  Radius _radius((CssLength, CssLength) radii, Size size) {
    double resolve(CssLength length, double base) {
      final value = length.resolve(
        fontSize: fontSize,
        rootFontSize: fontSize,
        percentBase: base,
        fallback: 0,
      );
      return value == null || !value.isFinite || value < 0 ? 0 : value;
    }

    return Radius.elliptical(
      resolve(radii.$1, size.width),
      resolve(radii.$2, size.height),
    );
  }

  @override
  RRect toRRect(Rect rect) {
    final size = rect.size;
    var tl = _radius(topLeftRadii, size);
    var tr = _radius(topRightRadii, size);
    var br = _radius(bottomRightRadii, size);
    var bl = _radius(bottomLeftRadii, size);
    // CSS Backgrounds 3, 5.5: scale every radius by the smallest ratio of a
    // side's length to the sum of the radii along it, when that is below 1.
    var factor = 1.0;
    void limit(double length, double sum) {
      if (sum > 0 && length < sum) factor = math.min(factor, length / sum);
    }

    limit(size.width, tl.x + tr.x);
    limit(size.width, bl.x + br.x);
    limit(size.height, tl.y + bl.y);
    limit(size.height, tr.y + br.y);
    if (factor < 1) {
      tl *= factor;
      tr *= factor;
      br *= factor;
      bl *= factor;
    }
    return RRect.fromRectAndCorners(
      rect,
      topLeft: tl,
      topRight: tr,
      bottomRight: br,
      bottomLeft: bl,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CssCornerRadii &&
      other.topLeftRadii == topLeftRadii &&
      other.topRightRadii == topRightRadii &&
      other.bottomRightRadii == bottomRightRadii &&
      other.bottomLeftRadii == bottomLeftRadii &&
      other.fontSize == fontSize;

  @override
  int get hashCode => Object.hash(
    CssCornerRadii,
    topLeftRadii,
    topRightRadii,
    bottomRightRadii,
    bottomLeftRadii,
    fontSize,
  );

  @override
  String toString() =>
      'CssCornerRadii($topLeftRadii, $topRightRadii, $bottomRightRadii, '
      '$bottomLeftRadii)';
}

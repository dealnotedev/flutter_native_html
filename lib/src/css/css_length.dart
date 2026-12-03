import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';

import 'css_math.dart';
import 'css_tokenizer.dart';

/// CSS length units, as a [CssLength] keeps them.
///
/// Absolute units other than `pt` (`pc`, `in`, `cm`, `mm`, `Q`) are
/// converted to [px] when parsed, and `ex` and `ch` to half an [em] (the
/// renderer has no font metrics for them). Viewport units keep their axis:
/// the `s`, `l` and `d` variants and the logical `vi`/`vb` map to [vw],
/// [vh], [vmin] and [vmax]. A math function (`calc()`, `min()`, `max()`,
/// `clamp()`) is [calc], with its [CssLength.expression].
enum CssLengthUnit {
  /// CSS pixels.
  px,

  /// Points: 1pt is 96/72 px.
  pt,

  /// The element's font size.
  em,

  /// The root element's font size.
  rem,

  /// A percentage of a base the property defines.
  percent,

  /// `auto` (`none` for the `max-*` sizing properties).
  auto,

  /// A unitless zero.
  zero,

  /// 1% of the viewport width.
  vw,

  /// 1% of the viewport height.
  vh,

  /// 1% of the smaller viewport dimension.
  vmin,

  /// 1% of the larger viewport dimension.
  vmax,

  /// A math function; see [CssLength.expression].
  calc,
}

/// An immutable CSS length value (number + unit) that can be resolved to
/// logical pixels once the surrounding context (parent font size, percentage
/// base) is known.
@immutable
class CssLength {
  /// A length of [value] [unit]s.
  const CssLength(this.value, this.unit) : expression = null;

  /// A math function length (`calc(100% - 40px)`), [CssLengthUnit.calc].
  const CssLength.calc(CssMathExpression this.expression)
    : value = 0,
      unit = CssLengthUnit.calc;

  /// The number of [unit]s; 0 for [CssLengthUnit.calc].
  final double value;

  /// The unit of [value].
  final CssLengthUnit unit;

  /// The expression of a [CssLengthUnit.calc] length, null otherwise.
  final CssMathExpression? expression;

  /// A unitless zero.
  static const CssLength zero = CssLength(0, CssLengthUnit.zero);

  /// `auto`.
  static const CssLength auto = CssLength(0, CssLengthUnit.auto);

  /// The `content` keyword of `flex-basis`: the item's content size,
  /// whatever its `width` or `height`. It is [isAuto] for every other use.
  static const CssLength content = CssLength(1, CssLengthUnit.auto);

  /// Whether this is [content].
  bool get isContent => unit == CssLengthUnit.auto && value == 1;

  /// Whether this is `auto`.
  bool get isAuto => unit == CssLengthUnit.auto;

  /// Whether this is a math function ([CssLengthUnit.calc]).
  bool get isCalc => unit == CssLengthUnit.calc;

  /// Whether resolving this length needs a percentage base: a percentage, or
  /// a math function with a percentage in it.
  bool get hasPercentage =>
      unit == CssLengthUnit.percent || (expression?.hasPercentage ?? false);

  /// Parses a single CSS length such as `12px`, `1.5em`, `0.8ex`, `2cm`,
  /// `50vw`, `80%`, `1e3px`, `calc(100% - 20px)`, `0` or `auto`. Returns
  /// `null` when the value is unparseable, not finite, or not a length.
  ///
  /// A unitless number is read as px, which is what HTML presentational
  /// attributes (`width="600"`) mean. CSS declarations do not allow that
  /// except for zero; their value grammars parse with [allowUnitless] false.
  static CssLength? tryParse(String? raw, {bool allowUnitless = true}) {
    if (raw == null) return null;
    final cache = allowUnitless ? _lenientCache : _strictCache;
    final cached = cache[raw];
    if (cached != null || cache.containsKey(raw)) return cached;
    final values = parseComponentValues(raw);
    CssComponentValue? single;
    for (final value in values) {
      if (value is CssToken && value.isWhitespace) continue;
      if (single != null) {
        single = null;
        break;
      }
      single = value;
    }
    final result = single == null
        ? null
        : fromComponent(single, allowUnitless: allowUnitless);
    if (cache.length >= _cacheLimit) cache.clear();
    if (raw.length <= _maxCachedLength) cache[raw] = result;
    return result;
  }

  static const int _cacheLimit = 4096;
  static const int _maxCachedLength = 256;
  static final Map<String, CssLength?> _lenientCache = {};
  static final Map<String, CssLength?> _strictCache = {};

  /// Reads a length from one component value of a declaration (see
  /// [tryParse]). `auto` is accepted; percentages and math functions too.
  @internal
  static CssLength? fromComponent(
    CssComponentValue value, {
    bool allowUnitless = false,
  }) {
    switch (value) {
      case CssIdentToken(:final value):
        return cssEqualsIgnoreCase(value, 'auto') ? auto : null;
      case CssNumberToken(:final value):
        if (!value.isFinite) return null;
        if (value == 0) return zero;
        return allowUnitless ? CssLength(value, CssLengthUnit.px) : null;
      case CssPercentageToken(:final value):
        return value.isFinite ? CssLength(value, CssLengthUnit.percent) : null;
      case CssDimensionToken(:final value, :final unit):
        if (!value.isFinite) return null;
        final converted = _units[cssAsciiLowerCase(unit)];
        if (converted == null) return null;
        final scaled = value * converted.$2;
        return scaled.isFinite ? CssLength(scaled, converted.$1) : null;
      case CssFunction():
        final expression = CssMathExpression.tryParse(
          value,
          CssMathType.lengthPercentage,
        );
        if (expression == null) return null;
        // Kept as a math function even when constant, so properties that
        // cannot be negative clamp its result instead of rejecting it;
        // [computed] folds it to px.
        return CssLength.calc(expression);
      default:
        return null;
    }
  }

  /// Dimension units as `(unit, factor)`: the value is multiplied by the
  /// factor and kept in the unit.
  static const Map<String, (CssLengthUnit, double)> _units = {
    'px': (CssLengthUnit.px, 1),
    'pt': (CssLengthUnit.pt, 1),
    'pc': (CssLengthUnit.px, 16),
    'in': (CssLengthUnit.px, 96),
    'cm': (CssLengthUnit.px, 96 / 2.54),
    'mm': (CssLengthUnit.px, 96 / 25.4),
    'q': (CssLengthUnit.px, 96 / 101.6),
    'em': (CssLengthUnit.em, 1),
    'rem': (CssLengthUnit.rem, 1),
    // No font metrics: an x-height and a "0" advance are half an em, the
    // fallback browsers use for fonts without the corresponding metrics.
    'ex': (CssLengthUnit.em, 0.5),
    'ch': (CssLengthUnit.em, 0.5),
    'rex': (CssLengthUnit.rem, 0.5),
    'rch': (CssLengthUnit.rem, 0.5),
    'vw': (CssLengthUnit.vw, 1),
    'svw': (CssLengthUnit.vw, 1),
    'lvw': (CssLengthUnit.vw, 1),
    'dvw': (CssLengthUnit.vw, 1),
    'vi': (CssLengthUnit.vw, 1),
    'svi': (CssLengthUnit.vw, 1),
    'lvi': (CssLengthUnit.vw, 1),
    'dvi': (CssLengthUnit.vw, 1),
    'vh': (CssLengthUnit.vh, 1),
    'svh': (CssLengthUnit.vh, 1),
    'lvh': (CssLengthUnit.vh, 1),
    'dvh': (CssLengthUnit.vh, 1),
    'vb': (CssLengthUnit.vh, 1),
    'svb': (CssLengthUnit.vh, 1),
    'lvb': (CssLengthUnit.vh, 1),
    'dvb': (CssLengthUnit.vh, 1),
    'vmin': (CssLengthUnit.vmin, 1),
    'svmin': (CssLengthUnit.vmin, 1),
    'lvmin': (CssLengthUnit.vmin, 1),
    'dvmin': (CssLengthUnit.vmin, 1),
    'vmax': (CssLengthUnit.vmax, 1),
    'svmax': (CssLengthUnit.vmax, 1),
    'lvmax': (CssLengthUnit.vmax, 1),
    'dvmax': (CssLengthUnit.vmax, 1),
  };

  /// Resolves this length to logical pixels.
  ///
  /// [fontSize] is the current (parent) font size for `em`; [rootFontSize] for
  /// `rem`; [percentBase] is the value `%` is relative to (e.g. container
  /// width); [viewportWidth] and [viewportHeight] size the viewport units.
  /// When a base is unknown pass `null` and the fallback is returned.
  double? resolve({
    required double fontSize,
    required double rootFontSize,
    double? percentBase,
    double? fallback,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    switch (unit) {
      case CssLengthUnit.zero:
        return 0;
      case CssLengthUnit.px:
        return value;
      case CssLengthUnit.pt:
        return value * 96.0 / 72.0;
      case CssLengthUnit.em:
        return value * fontSize;
      case CssLengthUnit.rem:
        return value * rootFontSize;
      case CssLengthUnit.percent:
        return percentBase == null ? fallback : value / 100.0 * percentBase;
      case CssLengthUnit.auto:
        return fallback;
      case CssLengthUnit.vw ||
          CssLengthUnit.vh ||
          CssLengthUnit.vmin ||
          CssLengthUnit.vmax:
        final width = viewportWidth;
        final height = viewportHeight ?? viewportWidth;
        if (width == null || height == null) return fallback;
        final base = switch (unit) {
          CssLengthUnit.vw => width,
          CssLengthUnit.vh => height,
          CssLengthUnit.vmin => width < height ? width : height,
          _ => width > height ? width : height,
        };
        return value / 100 * base;
      case CssLengthUnit.calc:
        return expression!.evaluate(
              fontSize: fontSize,
              rootFontSize: rootFontSize,
              percentBase: percentBase,
              viewportWidth: viewportWidth,
              viewportHeight: viewportHeight ?? viewportWidth,
            ) ??
            fallback;
    }
  }

  /// This length with every unit that the given sizes resolve converted to
  /// px: what CSS calls the computed value. `rem` uses [rootFontSize] and the
  /// viewport units [viewportWidth] and [viewportHeight] (the width when the
  /// height is unknown); `em` is converted only when [fontSize] is given.
  /// Percentages are kept, and a math function is simplified to px and
  /// percentages, becoming a plain px or percentage length when it can.
  CssLength computed({
    double? fontSize,
    required double rootFontSize,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    switch (unit) {
      case CssLengthUnit.em when fontSize != null:
        return CssLength(value * fontSize, CssLengthUnit.px);
      case CssLengthUnit.rem:
        return CssLength(value * rootFontSize, CssLengthUnit.px);
      case CssLengthUnit.vw ||
              CssLengthUnit.vh ||
              CssLengthUnit.vmin ||
              CssLengthUnit.vmax
          when viewportWidth != null:
        final px = resolve(
          fontSize: 0,
          rootFontSize: rootFontSize,
          viewportWidth: viewportWidth,
          viewportHeight: viewportHeight,
        );
        return px == null ? this : CssLength(px, CssLengthUnit.px);
      case CssLengthUnit.calc:
        final simplified = expression!.simplify(
          fontSize: fontSize,
          rootFontSize: rootFontSize,
          viewportWidth: viewportWidth,
          viewportHeight: viewportHeight ?? viewportWidth,
        );
        if (!simplified.isContextDependent) {
          return CssLength(simplified.evaluate() ?? 0, CssLengthUnit.px);
        }
        if (simplified.linear case (
          :final fraction,
          :final offset,
        ) when offset == 0) {
          return CssLength(fraction * 100, CssLengthUnit.percent);
        }
        return CssLength.calc(simplified);
      default:
        return this;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CssLength &&
      other.unit == unit &&
      other.value == value &&
      other.expression == expression;

  @override
  int get hashCode => Object.hash(value, unit, expression);

  @override
  String toString() => unit == CssLengthUnit.calc
      ? 'CssLength($expression)'
      : 'CssLength($value, $unit)';
}

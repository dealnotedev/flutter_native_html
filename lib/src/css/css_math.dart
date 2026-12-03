/// CSS math functions (CSS Values and Units Level 4, section 10): `calc()`,
/// `min()`, `max()` and `clamp()`, nested to any depth up to
/// [CssMathExpression.maxDepth], with mixed units and percentages.
///
/// Expressions are parsed from the component values of the CSS tokenizer and
/// type-checked like browsers do (`10px + 5` and `1px * 2px` are invalid).
/// Units whose size is known when styles are computed (absolute units, `em`,
/// `rem`, viewport units) fold away in [CssMathExpression.simplify]; what is
/// left is a linear expression in px and percentages, or a tree with `min`
/// and `max` nodes, that layout resolves against the containing block.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'css_tokenizer.dart';

/// What a math expression must compute to, as the property grammar using it
/// requires.
enum CssMathType {
  /// A `<number>` (`opacity`, `line-height`, `flex-grow`, `font-weight`).
  number,

  /// A `<length>` without percentages (`border-width`, `letter-spacing`).
  length,

  /// A `<length-percentage>` (`width`, `margin`, `padding`, `font-size`).
  lengthPercentage,

  /// A `<number>` or a `<percentage>` (`opacity`, colour channels); a pure
  /// percentage is resolved against a base of 1 by the caller.
  numberPercentage,

  /// An `<angle>` or a `<number>` of degrees (colour hues).
  angle,
}

/// The unit of a leaf after parse-time conversion: absolute lengths become
/// px, `ex` and `ch` become half an `em`, viewport units keep their axis.
enum _Unit { number, percent, px, em, rem, vw, vh, vmin, vmax, deg }

/// Type flags: a sum of a length and a percentage has both.
const int _tNumber = 0;
const int _tLength = 1;
const int _tPercent = 2;
const int _tAngle = 4;
const int _invalid = -1;

/// A parsed, type-checked CSS math expression.
@immutable
final class CssMathExpression {
  const CssMathExpression._(this._root, this.type);

  /// Deepest nesting of functions and parentheses that is parsed.
  static const int maxDepth = 32;

  /// Largest magnitude a result can have. CSS clamps an infinite result to
  /// the largest value the property supports; layout never needs more than
  /// this, and it keeps every result finite.
  static const double maxMagnitude = 1e6;

  final _Node _root;

  /// The type this expression was parsed as.
  final CssMathType type;

  /// The math function names, lower case. `-webkit-calc()` is an alias of
  /// `calc()` that old email templates still emit.
  static const Set<String> functionNames = {
    'calc',
    '-webkit-calc',
    'min',
    'max',
    'clamp',
  };

  /// Parses [source], one math function such as `calc(100% - 40px)`, as
  /// [type]. Returns null when [source] is not a single math function, is
  /// malformed, or computes to another type (`calc(1px * 2px)`).
  static CssMathExpression? parse(
    String source, [
    CssMathType type = CssMathType.lengthPercentage,
  ]) {
    CssComponentValue? single;
    for (final value in parseComponentValues(source)) {
      if (value is CssToken && value.isWhitespace) continue;
      if (single != null) return null;
      single = value;
    }
    return single == null ? null : tryParse(single, type);
  }

  /// Whether [value] is a math function (`calc()`, `min()`, ...).
  @internal
  static bool isMathFunction(CssComponentValue value) =>
      value is CssFunction &&
      functionNames.contains(cssAsciiLowerCase(value.name));

  /// Parses the math function [value] as [type], or returns null when it is
  /// not a math function, is malformed, or computes to another type.
  @internal
  static CssMathExpression? tryParse(
    CssComponentValue value,
    CssMathType type,
  ) {
    if (!isMathFunction(value)) return null;
    final root = _Parser().function(value as CssFunction, 0);
    if (root == null) return null;
    final t = _typeOf(root);
    final ok = switch (type) {
      CssMathType.number => t == _tNumber,
      CssMathType.length => t == _tLength,
      CssMathType.lengthPercentage =>
        t == _tLength || t == _tPercent || t == (_tLength | _tPercent),
      CssMathType.numberPercentage => t == _tNumber || t == _tPercent,
      CssMathType.angle => t == _tAngle || t == _tNumber,
    };
    return ok ? CssMathExpression._(root, type) : null;
  }

  /// Whether the expression has a percentage that needs a base.
  bool get hasPercentage => _hasUnit(_root, _Unit.percent);

  /// Whether the expression still has a unit [evaluate] needs context for
  /// (`em`, `rem`, viewport units or percentages).
  bool get isContextDependent => !_isConstant(_root);

  /// Evaluates the expression. [percentBase] is what `100%` is;
  /// [fontSize] and [rootFontSize] size `em` and `rem`; [viewportWidth] and
  /// [viewportHeight] size the viewport units. Returns null when a unit the
  /// expression uses has no size. A NaN result is 0 and an infinite one is
  /// clamped to [maxMagnitude], as CSS specifies for top-level calculations.
  double? evaluate({
    double? fontSize,
    double? rootFontSize,
    double? percentBase,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    final value = _evaluate(
      _root,
      _Context(
        fontSize,
        rootFontSize,
        percentBase,
        viewportWidth,
        viewportHeight,
      ),
    );
    if (value == null) return null;
    if (value.isNaN) return 0;
    return value.clamp(-maxMagnitude, maxMagnitude).toDouble();
  }

  /// The expression with every unit whose size is given folded to px
  /// (and constant subtrees folded to values). The result depends only on
  /// what was not given: usually the percentage base.
  CssMathExpression simplify({
    double? fontSize,
    double? rootFontSize,
    double? viewportWidth,
    double? viewportHeight,
  }) {
    final context = _Context(
      fontSize,
      rootFontSize,
      null,
      viewportWidth,
      viewportHeight,
    );
    final simplified = _simplify(_root, context);
    return identical(simplified, _root)
        ? this
        : CssMathExpression._(simplified, type);
  }

  /// The expression as `fraction × base + offset` when it is linear in a
  /// percentage and px (`calc(100% - 40px)` is 1.0 and -40), or null when
  /// it has other units or `min()`/`max()`/`clamp()` nodes. Call it on a
  /// [simplify]d expression.
  ({double fraction, double offset})? get linear {
    final form = _linear(_root, const _Context(null, null, null, null, null));
    if (form == null) return null;
    for (final unit in form.keys) {
      if (unit != _Unit.px && unit != _Unit.percent) return null;
    }
    final offset = form[_Unit.px] ?? 0;
    final fraction = (form[_Unit.percent] ?? 0) / 100;
    if (!offset.isFinite || !fraction.isFinite) return null;
    return (fraction: fraction, offset: offset);
  }

  @override
  bool operator ==(Object other) =>
      other is CssMathExpression && other.type == type && other._root == _root;

  @override
  int get hashCode => Object.hash(type, _root);

  @override
  String toString() => 'calc($_root)';
}

// --- Nodes ---

@immutable
sealed class _Node {
  const _Node();
}

final class _Value extends _Node {
  const _Value(this.value, this.unit);

  final double value;
  final _Unit unit;

  @override
  bool operator ==(Object other) =>
      other is _Value &&
      other.unit == unit &&
      (other.value == value || (other.value.isNaN && value.isNaN));

  @override
  int get hashCode => Object.hash(value, unit);

  @override
  String toString() => switch (unit) {
    _Unit.number => '$value',
    _Unit.percent => '$value%',
    _ => '$value${unit.name}',
  };
}

/// A sum of terms; subtraction is a sum with a negated term.
final class _Sum extends _Node {
  const _Sum(this.terms);

  final List<_Node> terms;

  @override
  bool operator ==(Object other) =>
      other is _Sum && listEquals(other.terms, terms);

  @override
  int get hashCode => Object.hashAll(terms);

  @override
  String toString() => '(${terms.join(' + ')})';
}

/// A product of factors; division multiplies by an [_Invert].
final class _Product extends _Node {
  const _Product(this.factors);

  final List<_Node> factors;

  @override
  bool operator ==(Object other) =>
      other is _Product && listEquals(other.factors, factors);

  @override
  int get hashCode => Object.hashAll([_Product, ...factors]);

  @override
  String toString() => '(${factors.join(' * ')})';
}

/// The reciprocal of a number.
final class _Invert extends _Node {
  const _Invert(this.node);

  final _Node node;

  @override
  bool operator ==(Object other) => other is _Invert && other.node == node;

  @override
  int get hashCode => Object.hash(_Invert, node);

  @override
  String toString() => '1 / $node';
}

/// `min()` ([isMin]) or `max()`.
final class _MinMax extends _Node {
  const _MinMax(this.isMin, this.args);

  final bool isMin;
  final List<_Node> args;

  @override
  bool operator ==(Object other) =>
      other is _MinMax && other.isMin == isMin && listEquals(other.args, args);

  @override
  int get hashCode => Object.hashAll([isMin, ...args]);

  @override
  String toString() => '${isMin ? 'min' : 'max'}(${args.join(', ')})';
}

/// `clamp(min, value, max)`: `max(min, min(value, max))`.
final class _Clamp extends _Node {
  const _Clamp(this.lower, this.value, this.upper);

  final _Node lower;
  final _Node value;
  final _Node upper;

  @override
  bool operator ==(Object other) =>
      other is _Clamp &&
      other.lower == lower &&
      other.value == value &&
      other.upper == upper;

  @override
  int get hashCode => Object.hash(_Clamp, lower, value, upper);

  @override
  String toString() => 'clamp($lower, $value, $upper)';
}

// --- Parsing ---

/// Converts a dimension unit to a leaf unit and the factor its value is
/// multiplied by, or null for an unsupported unit.
(_Unit, double)? _dimensionUnit(String unit) =>
    switch (cssAsciiLowerCase(unit)) {
      'px' => (_Unit.px, 1),
      'pt' => (_Unit.px, 96 / 72),
      'pc' => (_Unit.px, 16),
      'in' => (_Unit.px, 96),
      'cm' => (_Unit.px, 96 / 2.54),
      'mm' => (_Unit.px, 96 / 25.4),
      'q' => (_Unit.px, 96 / 101.6),
      'em' => (_Unit.em, 1),
      'rem' => (_Unit.rem, 1),
      // Without font metrics, one x-height and one "0" advance are both
      // approximated as half an em, as browsers do for fonts that lack them.
      'ex' || 'ch' => (_Unit.em, 0.5),
      'rex' || 'rch' => (_Unit.rem, 0.5),
      'vw' ||
      'svw' ||
      'lvw' ||
      'dvw' ||
      'vi' ||
      'svi' ||
      'lvi' ||
      'dvi' => (_Unit.vw, 1),
      'vh' ||
      'svh' ||
      'lvh' ||
      'dvh' ||
      'vb' ||
      'svb' ||
      'lvb' ||
      'dvb' => (_Unit.vh, 1),
      'vmin' || 'svmin' || 'lvmin' || 'dvmin' => (_Unit.vmin, 1),
      'vmax' || 'svmax' || 'lvmax' || 'dvmax' => (_Unit.vmax, 1),
      'deg' => (_Unit.deg, 1),
      'rad' => (_Unit.deg, 180 / math.pi),
      'grad' => (_Unit.deg, 0.9),
      'turn' => (_Unit.deg, 360),
      _ => null,
    };

final class _Parser {
  _Node? function(CssFunction function, int depth) {
    if (depth >= CssMathExpression.maxDepth) return null;
    final name = cssAsciiLowerCase(function.name);
    final args = _splitCommas(function.arguments);
    switch (name) {
      case 'calc' || '-webkit-calc':
        if (args.length != 1) return null;
        return sum(args.single, depth + 1);
      case 'min' || 'max':
        if (args.isEmpty) return null;
        final nodes = <_Node>[];
        for (final arg in args) {
          final node = sum(arg, depth + 1);
          if (node == null) return null;
          nodes.add(node);
        }
        return _MinMax(name == 'min', nodes);
      case 'clamp':
        if (args.length != 3) return null;
        final lower = sum(args[0], depth + 1);
        final value = sum(args[1], depth + 1);
        final upper = sum(args[2], depth + 1);
        if (lower == null || value == null || upper == null) return null;
        return _Clamp(lower, value, upper);
    }
    return null;
  }

  /// `<calc-sum>`: products joined by `+` and `-`, which must have
  /// whitespace on both sides.
  _Node? sum(List<CssComponentValue> items, int depth) {
    var start = 0;
    var end = items.length;
    while (start < end && _isWhitespace(items[start])) {
      start++;
    }
    while (end > start && _isWhitespace(items[end - 1])) {
      end--;
    }
    if (start >= end) return null;
    final terms = <_Node>[];
    var negate = false;
    var termStart = start;
    for (var i = start; i <= end; i++) {
      final item = i < end ? items[i] : null;
      final sign =
          item is CssDelimToken && (item.value == '+' || item.value == '-')
          ? item.value
          : null;
      if (item != null && sign == null) continue;
      if (item != null) {
        // A sign without whitespace around it is not an operator.
        if (i == start ||
            i + 1 >= end ||
            !_isWhitespace(items[i - 1]) ||
            !_isWhitespace(items[i + 1])) {
          return null;
        }
      }
      final term = product(items.sublist(termStart, i), depth);
      if (term == null) return null;
      terms.add(
        negate ? _Product([const _Value(-1, _Unit.number), term]) : term,
      );
      negate = sign == '-';
      termStart = i + 1;
    }
    return terms.length == 1 ? terms.single : _Sum(terms);
  }

  /// `<calc-product>`: values joined by `*` and `/`.
  _Node? product(List<CssComponentValue> items, int depth) {
    final words = [
      for (final item in items)
        if (!_isWhitespace(item)) item,
    ];
    if (words.isEmpty || words.length.isEven) return null;
    final first = value(words[0], depth);
    if (first == null) return null;
    final factors = <_Node>[first];
    for (var i = 1; i < words.length; i += 2) {
      final op = words[i];
      if (op is! CssDelimToken || (op.value != '*' && op.value != '/')) {
        return null;
      }
      final operand = value(words[i + 1], depth);
      if (operand == null) return null;
      factors.add(op.value == '/' ? _Invert(operand) : operand);
    }
    return factors.length == 1 ? factors.single : _Product(factors);
  }

  /// `<calc-value>`: a number, dimension, percentage, constant, a
  /// parenthesized sum or a nested math function.
  _Node? value(CssComponentValue item, int depth) {
    switch (item) {
      case CssNumberToken(:final value):
        return _Value(value, _Unit.number);
      case CssPercentageToken(:final value):
        return _Value(value, _Unit.percent);
      case CssDimensionToken(:final value, :final unit):
        final converted = _dimensionUnit(unit);
        if (converted == null) return null;
        return _Value(value * converted.$2, converted.$1);
      case CssIdentToken(:final value):
        return switch (cssAsciiLowerCase(value)) {
          'e' => const _Value(math.e, _Unit.number),
          'pi' => const _Value(math.pi, _Unit.number),
          'infinity' => const _Value(double.infinity, _Unit.number),
          '-infinity' => const _Value(double.negativeInfinity, _Unit.number),
          'nan' => const _Value(double.nan, _Unit.number),
          _ => null,
        };
      case CssSimpleBlock(open: CssTokenType.leftParen, :final content):
        if (depth >= CssMathExpression.maxDepth) return null;
        return sum(content, depth + 1);
      case CssFunction():
        // [sum] already counted this level.
        return function(item, depth);
      default:
        return null;
    }
  }
}

bool _isWhitespace(CssComponentValue value) =>
    value is CssToken && value.type == CssTokenType.whitespace;

List<List<CssComponentValue>> _splitCommas(List<CssComponentValue> items) {
  final parts = <List<CssComponentValue>>[];
  var current = <CssComponentValue>[];
  for (final item in items) {
    if (item is CssToken && item.type == CssTokenType.comma) {
      parts.add(current);
      current = [];
    } else {
      current.add(item);
    }
  }
  parts.add(current);
  return parts;
}

// --- Type checking ---

int _unitType(_Unit unit) => switch (unit) {
  _Unit.number => _tNumber,
  _Unit.percent => _tPercent,
  _Unit.deg => _tAngle,
  _ => _tLength,
};

/// Whether types [a] and [b] can be added: equal, or lengths and
/// percentages mixed.
int _addTypes(int a, int b) {
  if (a == _invalid || b == _invalid) return _invalid;
  if (a == b) return a;
  const lengthPercent = _tLength | _tPercent;
  if ((a | b) & ~lengthPercent == 0 && a != _tNumber && b != _tNumber) {
    return lengthPercent;
  }
  return _invalid;
}

int _typeOf(_Node node) {
  switch (node) {
    case _Value(:final unit):
      return _unitType(unit);
    case _Sum(:final terms):
      var type = _typeOf(terms.first);
      for (final term in terms.skip(1)) {
        type = _addTypes(type, _typeOf(term));
      }
      return type;
    case _Product(:final factors):
      var type = _tNumber;
      for (final factor in factors) {
        final t = _typeOf(factor);
        if (t == _invalid) return _invalid;
        if (t == _tNumber) continue;
        // At most one factor may carry a unit.
        if (type != _tNumber) return _invalid;
        type = t;
      }
      return type;
    case _Invert(:final node):
      // Only a number can be divided by.
      return _typeOf(node) == _tNumber ? _tNumber : _invalid;
    case _MinMax(:final args):
      var type = _typeOf(args.first);
      for (final arg in args.skip(1)) {
        type = _addTypes(type, _typeOf(arg));
      }
      return type;
    case _Clamp(:final lower, :final value, :final upper):
      return _addTypes(
        _addTypes(_typeOf(lower), _typeOf(value)),
        _typeOf(upper),
      );
  }
}

// --- Evaluation ---

@immutable
final class _Context {
  const _Context(
    this.fontSize,
    this.rootFontSize,
    this.percentBase,
    this.viewportWidth,
    this.viewportHeight,
  );

  final double? fontSize;
  final double? rootFontSize;
  final double? percentBase;
  final double? viewportWidth;
  final double? viewportHeight;

  /// How many px one [unit] is, or null when it has no size here. Numbers
  /// and degrees are 1.
  double? scale(_Unit unit) {
    final width = viewportWidth;
    final height = viewportHeight;
    return switch (unit) {
      _Unit.number || _Unit.deg || _Unit.px => 1,
      _Unit.percent => percentBase == null ? null : percentBase! / 100,
      _Unit.em => fontSize,
      _Unit.rem => rootFontSize,
      _Unit.vw => width == null ? null : width / 100,
      _Unit.vh => height == null ? null : height / 100,
      _Unit.vmin =>
        width == null || height == null ? null : math.min(width, height) / 100,
      _Unit.vmax =>
        width == null || height == null ? null : math.max(width, height) / 100,
    };
  }
}

double? _evaluate(_Node node, _Context context) {
  switch (node) {
    case _Value(:final value, :final unit):
      final scale = context.scale(unit);
      return scale == null ? null : value * scale;
    case _Sum(:final terms):
      var total = 0.0;
      for (final term in terms) {
        final value = _evaluate(term, context);
        if (value == null) return null;
        total += value;
      }
      return total;
    case _Product(:final factors):
      var total = 1.0;
      for (final factor in factors) {
        final value = _evaluate(factor, context);
        if (value == null) return null;
        total *= value;
      }
      return total;
    case _Invert(:final node):
      final value = _evaluate(node, context);
      return value == null ? null : 1 / value;
    case _MinMax(:final isMin, :final args):
      double? result;
      for (final arg in args) {
        final value = _evaluate(arg, context);
        if (value == null) return null;
        if (value.isNaN) return double.nan;
        result = result == null
            ? value
            : isMin
            ? math.min(result, value)
            : math.max(result, value);
      }
      return result;
    case _Clamp(:final lower, :final value, :final upper):
      final low = _evaluate(lower, context);
      final v = _evaluate(value, context);
      final high = _evaluate(upper, context);
      if (low == null || v == null || high == null) return null;
      if (low.isNaN || v.isNaN || high.isNaN) return double.nan;
      return math.max(low, math.min(v, high));
  }
}

bool _hasUnit(_Node node, _Unit unit) => switch (node) {
  _Value(unit: final u) => u == unit,
  _Sum(:final terms) => terms.any((t) => _hasUnit(t, unit)),
  _Product(:final factors) => factors.any((f) => _hasUnit(f, unit)),
  _Invert(:final node) => _hasUnit(node, unit),
  _MinMax(:final args) => args.any((a) => _hasUnit(a, unit)),
  _Clamp(:final lower, :final value, :final upper) =>
    _hasUnit(lower, unit) || _hasUnit(value, unit) || _hasUnit(upper, unit),
};

bool _isConstant(_Node node) => switch (node) {
  _Value(:final unit) =>
    unit == _Unit.number || unit == _Unit.px || unit == _Unit.deg,
  _Sum(:final terms) => terms.every(_isConstant),
  _Product(:final factors) => factors.every(_isConstant),
  _Invert(:final node) => _isConstant(node),
  _MinMax(:final args) => args.every(_isConstant),
  _Clamp(:final lower, :final value, :final upper) =>
    _isConstant(lower) && _isConstant(value) && _isConstant(upper),
};

// --- Simplification ---

/// A linear form: the coefficient of each unit. Units the context sizes are
/// folded into px.
typedef _Linear = Map<_Unit, double>;

_Linear? _linear(_Node node, _Context context) {
  switch (node) {
    case _Value(:final value, :final unit):
      if (unit == _Unit.percent) return {_Unit.percent: value};
      final scale = context.scale(unit);
      if (scale == null) return {unit: value};
      // Lengths fold into px; numbers and angles stay what they are.
      final target = _unitType(unit) == _tLength ? _Unit.px : unit;
      return {target: value * scale};
    case _Sum(:final terms):
      final result = <_Unit, double>{};
      for (final term in terms) {
        final form = _linear(term, context);
        if (form == null) return null;
        form.forEach((unit, value) {
          result[unit] = (result[unit] ?? 0) + value;
        });
      }
      return result;
    case _Product(:final factors):
      var scale = 1.0;
      _Linear? dimensioned;
      for (final factor in factors) {
        final form = _linear(factor, context);
        if (form == null) return null;
        final number = _numberOf(form);
        if (number != null) {
          scale *= number;
        } else if (dimensioned == null) {
          dimensioned = form;
        } else {
          return null;
        }
      }
      if (dimensioned == null) return {_Unit.number: scale};
      return {
        for (final MapEntry(:key, :value) in dimensioned.entries)
          key: value * scale,
      };
    case _Invert(:final node):
      final form = _linear(node, context);
      final number = form == null ? null : _numberOf(form);
      return number == null ? null : {_Unit.number: 1 / number};
    case _MinMax() || _Clamp():
      return null;
  }
}

/// The value of a form that is a plain number, or null.
double? _numberOf(_Linear form) {
  if (form.isEmpty) return 0;
  if (form.length == 1 && form.containsKey(_Unit.number)) {
    return form[_Unit.number];
  }
  return null;
}

/// A form as a node: a single value or a sum of values in a stable order.
_Node _fromLinear(_Linear form, int type) {
  final terms = <_Node>[
    for (final unit in _Unit.values)
      if (form[unit] case final value? when value != 0 || form.length == 1)
        _Value(value, unit),
  ];
  if (terms.isEmpty) {
    // Everything cancelled: zero of the expression's own type.
    final unit = switch (type) {
      _tNumber => _Unit.number,
      _tAngle => _Unit.deg,
      _ => _Unit.px,
    };
    return _Value(0, unit);
  }
  return terms.length == 1 ? terms.single : _Sum(terms);
}

_Node _simplify(_Node node, _Context context) {
  final form = _linear(node, context);
  if (form != null) return _fromLinear(form, _typeOf(node));
  switch (node) {
    case _MinMax(:final isMin, :final args):
      final simplified = [for (final arg in args) _simplify(arg, context)];
      if (simplified.every(_isConstant)) {
        return _fold(_MinMax(isMin, simplified), node);
      }
      return _MinMax(isMin, simplified);
    case _Clamp(:final lower, :final value, :final upper):
      final result = _Clamp(
        _simplify(lower, context),
        _simplify(value, context),
        _simplify(upper, context),
      );
      return _isConstant(result) ? _fold(result, node) : result;
    case _Sum(:final terms):
      return _Sum([for (final term in terms) _simplify(term, context)]);
    case _Product(:final factors):
      return _Product([
        for (final factor in factors) _simplify(factor, context),
      ]);
    case _Invert(node: final inner):
      return _Invert(_simplify(inner, context));
    case _Value():
      return node;
  }
}

/// A constant [node] evaluated to a single value of [original]'s type.
_Node _fold(_Node node, _Node original) {
  final value = _evaluate(node, const _Context(null, null, null, null, null));
  final unit = switch (_typeOf(original)) {
    _tNumber => _Unit.number,
    _tAngle => _Unit.deg,
    _ => _Unit.px,
  };
  return _Value(value ?? 0, unit);
}

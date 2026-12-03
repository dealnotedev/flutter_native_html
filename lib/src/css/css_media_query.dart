/// Media Queries Level 4: parsing `@media` preludes and `<style media>`
/// attributes, and evaluating them against a [CssMediaEnvironment].
///
/// Supported: the media types `all`, `screen` and `print` (which never
/// matches here) with `only` and `not`; comma-separated lists; `and`, `or`
/// and `not` conditions in any nesting; the range syntax
/// (`(width >= 600px)`, `(400px < width <= 800px)`) and the `min-`/`max-`
/// prefixes; and the features `width`, `height`, `device-width`,
/// `device-height`, `aspect-ratio`, `device-aspect-ratio`, `orientation`,
/// `resolution` and `-webkit-device-pixel-ratio`, `prefers-color-scheme`,
/// `prefers-reduced-motion`, `prefers-contrast`, `hover`, `any-hover`,
/// `pointer`, `any-pointer`, `color`, `color-index`, `monochrome`, `grid`,
/// `update`, `scripting` and a few constant ones (`forced-colors`,
/// `color-gamut`, `dynamic-range`, `display-mode`, `overflow-block`,
/// `overflow-inline`, `prefers-reduced-transparency`).
///
/// Unknown features and malformed parenthesized groups evaluate to
/// "unknown", which counts as false, and a syntax error turns only its own
/// query of a list into `not all`: the other queries of the list still
/// apply.
///
/// Internal to the package.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../config/html_media_features.dart';
import 'css_tokenizer.dart';

/// Bits for the parts of a [CssMediaEnvironment] a media query reads (see
/// [CssMediaQuery.dependencies]).
abstract final class CssMediaDependency {
  /// [CssMediaEnvironment.width].
  static const int width = 1 << 0;

  /// [CssMediaEnvironment.height].
  static const int height = 1 << 1;

  /// [CssMediaEnvironment.deviceWidth] (which defaults to the width).
  static const int deviceWidth = 1 << 2;

  /// [CssMediaEnvironment.deviceHeight] (which defaults to the height).
  static const int deviceHeight = 1 << 3;

  /// [CssMediaEnvironment.devicePixelRatio].
  static const int resolution = 1 << 4;

  /// [CssMediaEnvironment.colorScheme].
  static const int colorScheme = 1 << 5;

  /// [CssMediaEnvironment.reducedMotion].
  static const int reducedMotion = 1 << 6;

  /// [CssMediaEnvironment.highContrast].
  static const int contrast = 1 << 7;

  /// [CssMediaEnvironment.pointer].
  static const int pointer = 1 << 8;

  /// [CssMediaEnvironment.hover].
  static const int hover = 1 << 9;

  /// Every part that follows the layout size: the width and height and the
  /// device size (which defaults to them).
  static const int size = width | height | deviceWidth | deviceHeight;
}

/// The values media queries are evaluated against.
@immutable
final class CssMediaEnvironment {
  /// Creates an environment. [height] null means the height is unknown:
  /// features that need it (`height`, `aspect-ratio`, `orientation`) then
  /// evaluate to unknown, which never matches.
  const CssMediaEnvironment({
    required this.width,
    this.height,
    this.deviceWidth,
    this.deviceHeight,
    this.devicePixelRatio = 1,
    this.colorScheme = Brightness.light,
    this.reducedMotion = false,
    this.highContrast = false,
    this.pointer = HtmlPointerAccuracy.coarse,
    this.hover = false,
  });

  /// The environment of a host with no media information besides [width]
  /// and [colorScheme]: unknown height, a pixel ratio of 1, no motion or
  /// contrast preference, and the pointer and hover of [platform] (the
  /// current target platform by default).
  factory CssMediaEnvironment.fallback(
    double width, {
    Brightness colorScheme = Brightness.light,
    TargetPlatform? platform,
  }) {
    final target = platform ?? defaultTargetPlatform;
    return CssMediaEnvironment(
      width: width,
      colorScheme: colorScheme,
      pointer: platformPointer(target),
      hover: platformHover(target),
    );
  }

  /// Combines host values with the [overrides] of
  /// [HtmlRenderConfig.mediaFeatures] (an override wins over the host).
  factory CssMediaEnvironment.resolve({
    required double width,
    double? height,
    double? devicePixelRatio,
    bool? disableAnimations,
    bool? highContrast,
    Brightness colorScheme = Brightness.light,
    HtmlMediaFeatures? overrides,
    TargetPlatform? platform,
  }) {
    final target = platform ?? defaultTargetPlatform;
    return CssMediaEnvironment(
      width: width,
      height: overrides?.viewportHeight ?? height,
      deviceWidth: overrides?.deviceWidth,
      deviceHeight: overrides?.deviceHeight,
      devicePixelRatio: overrides?.devicePixelRatio ?? devicePixelRatio ?? 1,
      colorScheme: colorScheme,
      reducedMotion:
          overrides?.prefersReducedMotion ?? disableAnimations ?? false,
      highContrast: overrides?.prefersHighContrast ?? highContrast ?? false,
      pointer: overrides?.pointer ?? platformPointer(target),
      hover: overrides?.hover ?? platformHover(target),
    );
  }

  /// The primary pointer of [platform]: coarse (touch) on mobile platforms,
  /// fine (mouse) on desktop ones.
  static HtmlPointerAccuracy platformPointer(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia => HtmlPointerAccuracy.coarse,
        _ => HtmlPointerAccuracy.fine,
      };

  /// Whether the primary pointer of [platform] can hover.
  static bool platformHover(TargetPlatform platform) =>
      platformPointer(platform) == HtmlPointerAccuracy.fine;

  /// The `width` feature: the width the message is laid out at.
  final double width;

  /// The `height` feature, or null when unknown.
  final double? height;

  /// The `device-width` feature; null follows [width].
  final double? deviceWidth;

  /// The `device-height` feature; null follows [height].
  final double? deviceHeight;

  /// The `resolution` feature, in `dppx`.
  final double devicePixelRatio;

  /// The `prefers-color-scheme` feature.
  final Brightness colorScheme;

  /// Whether `prefers-reduced-motion: reduce` matches.
  final bool reducedMotion;

  /// Whether `prefers-contrast: more` matches.
  final bool highContrast;

  /// The `pointer` and `any-pointer` features.
  final HtmlPointerAccuracy pointer;

  /// Whether `hover: hover` and `any-hover: hover` match.
  final bool hover;

  /// [deviceWidth], or [width] when it follows the width.
  double get effectiveDeviceWidth => deviceWidth ?? width;

  /// [deviceHeight], or [height] when it follows the height.
  double? get effectiveDeviceHeight => deviceHeight ?? height;

  /// A copy with the given values replaced.
  CssMediaEnvironment copyWith({double? width, Brightness? colorScheme}) {
    if ((width == null || width == this.width) &&
        (colorScheme == null || colorScheme == this.colorScheme)) {
      return this;
    }
    return CssMediaEnvironment(
      width: width ?? this.width,
      height: height,
      deviceWidth: deviceWidth,
      deviceHeight: deviceHeight,
      devicePixelRatio: devicePixelRatio,
      colorScheme: colorScheme ?? this.colorScheme,
      reducedMotion: reducedMotion,
      highContrast: highContrast,
      pointer: pointer,
      hover: hover,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CssMediaEnvironment &&
      other.width == width &&
      other.height == height &&
      other.deviceWidth == deviceWidth &&
      other.deviceHeight == deviceHeight &&
      other.devicePixelRatio == devicePixelRatio &&
      other.colorScheme == colorScheme &&
      other.reducedMotion == reducedMotion &&
      other.highContrast == highContrast &&
      other.pointer == pointer &&
      other.hover == hover;

  @override
  int get hashCode => Object.hash(
    width,
    height,
    deviceWidth,
    deviceHeight,
    devicePixelRatio,
    colorScheme,
    reducedMotion,
    highContrast,
    pointer,
    hover,
  );

  @override
  String toString() =>
      'CssMediaEnvironment(${width}x$height, dpr $devicePixelRatio, '
      '${colorScheme.name})';
}

/// A media condition guarding style rules: a parsed [CssMediaQueryList], or
/// the conjunction of nested ones.
sealed class CssMediaQuery {
  const CssMediaQuery();

  /// Parses a media query list such as `screen and (max-width: 600px)`.
  static CssMediaQueryList parse(String text) {
    final tokens = CssTokenList(text);
    return CssMediaQueryList.parseTokens(tokens, 0, tokens.length);
  }

  /// Whether the condition holds in [environment].
  bool matches(CssMediaEnvironment environment);

  /// The [CssMediaDependency] bits of the environment values the result can
  /// depend on; zero for a constant condition (`screen`, `print`).
  int get dependencies;

  /// Both this condition and [other] (a nested `@media`).
  CssMediaQuery and(CssMediaQuery other) => CssMediaConjunction([
    ...switch (this) {
      CssMediaConjunction(:final parts) => parts,
      _ => [this],
    },
    ...switch (other) {
      CssMediaConjunction(:final parts) => parts,
      _ => [other],
    },
  ]);
}

/// Several media conditions that must all hold (nested `@media` rules).
final class CssMediaConjunction extends CssMediaQuery {
  /// Creates the conjunction of [parts].
  CssMediaConjunction(this.parts)
    : dependencies = parts.fold(0, (bits, part) => bits | part.dependencies);

  /// The conditions.
  final List<CssMediaQuery> parts;

  @override
  final int dependencies;

  @override
  bool matches(CssMediaEnvironment environment) =>
      parts.every((part) => part.matches(environment));
}

/// A comma-separated media query list; it matches when any query matches,
/// and an empty list matches everything.
final class CssMediaQueryList extends CssMediaQuery {
  CssMediaQueryList._(this._queries)
    : dependencies = _queries.fold(0, (bits, q) => bits | q.dependencies);

  /// Parses the media query list in tokens `[start, end)` of [tokens].
  factory CssMediaQueryList.parseTokens(
    CssTokenList tokens,
    int start,
    int end,
  ) {
    final parser = _MediaParser(tokens);
    final first = tokens.skipWhitespace(start, end);
    if (first >= end) return CssMediaQueryList._(const []);
    final queries = <_Query>[];
    var partStart = first;
    while (true) {
      var j = partStart;
      while (j < end && tokens[j].type != CssTokenType.comma) {
        j = tokens.skip(j);
      }
      queries.add(parser.query(partStart, math.min(j, end)) ?? _Query.invalid);
      if (j >= end) break;
      partStart = j + 1;
    }
    return CssMediaQueryList._(queries);
  }

  final List<_Query> _queries;

  @override
  final int dependencies;

  /// The number of queries in the list.
  int get length => _queries.length;

  @override
  bool matches(CssMediaEnvironment environment) {
    if (_queries.isEmpty) return true;
    for (final query in _queries) {
      if (query.evaluate(environment) == true) return true;
    }
    return false;
  }
}

// --- Evaluation tree ---

/// One media query: `[not|only] type [and condition]` or a condition.
final class _Query {
  const _Query(this.negated, this.type, this.condition);

  /// A query with a syntax error: `not all`.
  static const _Query invalid = _Query(true, 'all', null);

  final bool negated;

  /// The media type, lower case; null for a bare condition (`all`).
  final String? type;
  final _Node? condition;

  int get dependencies => condition?.dependencies ?? 0;

  bool? evaluate(CssMediaEnvironment environment) {
    final type = this.type;
    // `print` and the deprecated types never match on a screen.
    final typeMatches = type == null || type == 'all' || type == 'screen';
    final condition = this.condition;
    final bool? result;
    if (!typeMatches) {
      result = false;
    } else if (condition == null) {
      result = true;
    } else {
      result = condition.evaluate(environment);
    }
    if (negated && result != null) return !result;
    return result;
  }
}

/// A node of a media condition, evaluated in three-valued logic: true,
/// false or null (unknown).
sealed class _Node {
  const _Node();

  bool? evaluate(CssMediaEnvironment environment);

  int get dependencies;
}

final class _Not extends _Node {
  const _Not(this.child);

  final _Node child;

  @override
  bool? evaluate(CssMediaEnvironment environment) {
    final result = child.evaluate(environment);
    return result == null ? null : !result;
  }

  @override
  int get dependencies => child.dependencies;
}

final class _And extends _Node {
  _And(this.children)
    : dependencies = children.fold(0, (bits, c) => bits | c.dependencies);

  final List<_Node> children;

  @override
  final int dependencies;

  @override
  bool? evaluate(CssMediaEnvironment environment) {
    var unknown = false;
    for (final child in children) {
      final result = child.evaluate(environment);
      if (result == false) return false;
      if (result == null) unknown = true;
    }
    return unknown ? null : true;
  }
}

final class _Or extends _Node {
  _Or(this.children)
    : dependencies = children.fold(0, (bits, c) => bits | c.dependencies);

  final List<_Node> children;

  @override
  final int dependencies;

  @override
  bool? evaluate(CssMediaEnvironment environment) {
    var unknown = false;
    for (final child in children) {
      final result = child.evaluate(environment);
      if (result == true) return true;
      if (result == null) unknown = true;
    }
    return unknown ? null : false;
  }
}

/// A `<general-enclosed>` group or an unknown feature: always unknown.
final class _Unknown extends _Node {
  const _Unknown();

  @override
  bool? evaluate(CssMediaEnvironment environment) => null;

  @override
  int get dependencies => 0;
}

enum _Op { lt, le, eq, ge, gt }

_Op _flip(_Op op) => switch (op) {
  _Op.lt => _Op.gt,
  _Op.le => _Op.ge,
  _Op.eq => _Op.eq,
  _Op.ge => _Op.le,
  _Op.gt => _Op.lt,
};

bool _compare(double actual, _Op op, double expected) => switch (op) {
  _Op.lt => actual < expected,
  _Op.le => actual <= expected,
  _Op.eq => actual == expected,
  _Op.ge => actual >= expected,
  _Op.gt => actual > expected,
};

/// A range feature (`width`, `resolution`, …) compared with one or two
/// values, or tested in a boolean context when [tests] is empty.
final class _RangeFeature extends _Node {
  const _RangeFeature(this.feature, this.tests);

  final _FeatureInfo feature;

  /// `feature op value` tests that must all hold.
  final List<(_Op, double)> tests;

  @override
  int get dependencies => feature.dependencies;

  @override
  bool? evaluate(CssMediaEnvironment environment) {
    final actual = feature.number!(environment);
    if (actual == null) return null;
    if (tests.isEmpty) return actual != 0;
    for (final (op, expected) in tests) {
      final bool holds;
      if (feature.type == _ValueType.ratio && op == _Op.eq) {
        // Ratios compare exactly up to rounding of the division.
        holds = (actual - expected).abs() <= 1e-9 * math.max(1, expected);
      } else {
        holds = _compare(actual, op, expected);
      }
      if (!holds) return false;
    }
    return true;
  }
}

/// A discrete feature (`orientation`, `hover`, …) compared with a keyword,
/// or tested in a boolean context when [keyword] is null.
final class _KeywordFeature extends _Node {
  const _KeywordFeature(this.feature, this.keyword);

  final _FeatureInfo feature;
  final String? keyword;

  @override
  int get dependencies => feature.dependencies;

  @override
  bool? evaluate(CssMediaEnvironment environment) {
    final actual = feature.keyword!(environment);
    if (actual == null) return null;
    final keyword = this.keyword;
    if (keyword == null) return !feature.falseKeywords.contains(actual);
    return actual == keyword;
  }
}

// --- Feature table ---

enum _ValueType { length, ratio, resolution, integer, number, keyword }

final class _FeatureInfo {
  const _FeatureInfo.range(
    this.type,
    this.number, {
    this.dependencies = 0,
    this.prefixed = true,
  }) : keyword = null,
       keywords = const {},
       falseKeywords = const {};

  const _FeatureInfo.keywords(
    this.keywords,
    this.keyword, {
    this.dependencies = 0,
    this.falseKeywords = const {},
  }) : type = _ValueType.keyword,
       number = null,
       prefixed = false;

  final _ValueType type;
  final double? Function(CssMediaEnvironment)? number;
  final String? Function(CssMediaEnvironment)? keyword;

  /// The valid keywords of a discrete feature.
  final Set<String> keywords;

  /// Keywords that make the boolean context false (`none`, …).
  final Set<String> falseKeywords;

  final int dependencies;

  /// Whether `min-` and `max-` prefixed names exist.
  final bool prefixed;
}

double? _aspectRatio(double width, double? height) {
  if (height == null || height <= 0) return null;
  return width / height;
}

final Map<String, _FeatureInfo> _features = {
  'width': _FeatureInfo.range(
    _ValueType.length,
    (e) => e.width,
    dependencies: CssMediaDependency.width,
  ),
  'height': _FeatureInfo.range(
    _ValueType.length,
    (e) => e.height,
    dependencies: CssMediaDependency.height,
  ),
  'device-width': _FeatureInfo.range(
    _ValueType.length,
    (e) => e.effectiveDeviceWidth,
    dependencies: CssMediaDependency.deviceWidth | CssMediaDependency.width,
  ),
  'device-height': _FeatureInfo.range(
    _ValueType.length,
    (e) => e.effectiveDeviceHeight,
    dependencies: CssMediaDependency.deviceHeight | CssMediaDependency.height,
  ),
  'aspect-ratio': _FeatureInfo.range(
    _ValueType.ratio,
    (e) => _aspectRatio(e.width, e.height),
    dependencies: CssMediaDependency.width | CssMediaDependency.height,
  ),
  'device-aspect-ratio': _FeatureInfo.range(
    _ValueType.ratio,
    (e) => _aspectRatio(e.effectiveDeviceWidth, e.effectiveDeviceHeight),
    dependencies: CssMediaDependency.size,
  ),
  'orientation': _FeatureInfo.keywords(const {'portrait', 'landscape'}, (e) {
    final height = e.height;
    if (height == null) return null;
    return height >= e.width ? 'portrait' : 'landscape';
  }, dependencies: CssMediaDependency.width | CssMediaDependency.height),
  'resolution': _FeatureInfo.range(
    _ValueType.resolution,
    (e) => e.devicePixelRatio,
    dependencies: CssMediaDependency.resolution,
  ),
  '-webkit-device-pixel-ratio': _FeatureInfo.range(
    _ValueType.number,
    (e) => e.devicePixelRatio,
    dependencies: CssMediaDependency.resolution,
  ),
  'color': _FeatureInfo.range(_ValueType.integer, (_) => 8),
  'color-index': _FeatureInfo.range(_ValueType.integer, (_) => 0),
  'monochrome': _FeatureInfo.range(_ValueType.integer, (_) => 0),
  'grid': _FeatureInfo.range(_ValueType.integer, (_) => 0, prefixed: false),
  'update': _FeatureInfo.keywords(
    const {'none', 'slow', 'fast'},
    (_) => 'fast',
    falseKeywords: const {'none'},
  ),
  'scripting': _FeatureInfo.keywords(
    const {'none', 'initial-only', 'enabled'},
    (_) => 'none',
    falseKeywords: const {'none'},
  ),
  'prefers-color-scheme': _FeatureInfo.keywords(
    const {'light', 'dark'},
    (e) => e.colorScheme == Brightness.dark ? 'dark' : 'light',
    dependencies: CssMediaDependency.colorScheme,
  ),
  'prefers-reduced-motion': _FeatureInfo.keywords(
    const {'no-preference', 'reduce'},
    (e) => e.reducedMotion ? 'reduce' : 'no-preference',
    dependencies: CssMediaDependency.reducedMotion,
    falseKeywords: const {'no-preference'},
  ),
  'prefers-contrast': _FeatureInfo.keywords(
    const {'no-preference', 'more', 'less', 'custom'},
    (e) => e.highContrast ? 'more' : 'no-preference',
    dependencies: CssMediaDependency.contrast,
    falseKeywords: const {'no-preference'},
  ),
  'hover': _FeatureInfo.keywords(
    const {'none', 'hover'},
    (e) => e.hover ? 'hover' : 'none',
    dependencies: CssMediaDependency.hover,
    falseKeywords: const {'none'},
  ),
  'any-hover': _FeatureInfo.keywords(
    const {'none', 'hover'},
    (e) => e.hover ? 'hover' : 'none',
    dependencies: CssMediaDependency.hover,
    falseKeywords: const {'none'},
  ),
  'pointer': _FeatureInfo.keywords(
    const {'none', 'coarse', 'fine'},
    (e) => e.pointer.name,
    dependencies: CssMediaDependency.pointer,
    falseKeywords: const {'none'},
  ),
  'any-pointer': _FeatureInfo.keywords(
    const {'none', 'coarse', 'fine'},
    (e) => e.pointer.name,
    dependencies: CssMediaDependency.pointer,
    falseKeywords: const {'none'},
  ),
  'forced-colors': _FeatureInfo.keywords(
    const {'none', 'active'},
    (_) => 'none',
    falseKeywords: const {'none'},
  ),
  'color-gamut': _FeatureInfo.keywords(const {
    'srgb',
    'p3',
    'rec2020',
  }, (_) => 'srgb'),
  'dynamic-range': _FeatureInfo.keywords(const {
    'standard',
    'high',
  }, (_) => 'standard'),
  'video-dynamic-range': _FeatureInfo.keywords(const {
    'standard',
    'high',
  }, (_) => 'standard'),
  'display-mode': _FeatureInfo.keywords(const {
    'fullscreen',
    'standalone',
    'minimal-ui',
    'browser',
    'picture-in-picture',
    'window-controls-overlay',
  }, (_) => 'browser'),
  'overflow-block': _FeatureInfo.keywords(
    const {'none', 'scroll', 'paged'},
    (_) => 'scroll',
    falseKeywords: const {'none'},
  ),
  'overflow-inline': _FeatureInfo.keywords(
    const {'none', 'scroll'},
    (_) => 'scroll',
    falseKeywords: const {'none'},
  ),
  'prefers-reduced-transparency': _FeatureInfo.keywords(
    const {'no-preference', 'reduce'},
    (_) => 'no-preference',
    falseKeywords: const {'no-preference'},
  ),
};

/// Pixels per unit of the absolute and font-relative lengths a media query
/// accepts. Font-relative units use the initial font size (16px).
const Map<String, double> _lengthUnits = {
  'px': 1,
  'em': 16,
  'rem': 16,
  'ex': 8,
  'rex': 8,
  'ch': 8,
  'rch': 8,
  'cap': 11.2,
  'ic': 16,
  'lh': 19.2,
  'rlh': 19.2,
  'in': 96,
  'cm': 96 / 2.54,
  'mm': 96 / 25.4,
  'q': 96 / 101.6,
  'pt': 96 / 72,
  'pc': 16,
};

/// `dppx` per unit of the resolution units.
const Map<String, double> _resolutionUnits = {
  'dppx': 1,
  'x': 1,
  'dpi': 1 / 96,
  'dpcm': 2.54 / 96,
};

// --- Parser ---

final class _MediaParser {
  _MediaParser(this.t);

  final CssTokenList t;

  /// Deepest nesting of parenthesized conditions that is parsed; deeper
  /// groups count as unknown.
  static const int _maxDepth = 32;

  static const _reservedTypes = {'only', 'not', 'and', 'or', 'layer'};

  /// The non-whitespace component values of `[start, end)`, as indices.
  List<int> _units(int start, int end) {
    final units = <int>[];
    for (var i = start; i < end; i = t.skip(i)) {
      if (!t[i].isWhitespace) units.add(i);
    }
    return units;
  }

  String? _ident(int index) {
    final token = t[index];
    return token is CssIdentToken ? cssAsciiLowerCase(token.value) : null;
  }

  /// One query of a list, or null on a syntax error.
  _Query? query(int start, int end) {
    final units = _units(start, end);
    if (units.isEmpty) return null;
    var p = 0;
    var negated = false;
    final first = _ident(units[0]);
    if ((first == 'not' || first == 'only') &&
        units.length > 1 &&
        _ident(units[1]) != null) {
      negated = first == 'not';
      p = 1;
    }
    final type = _ident(units[p]);
    if (type != null && !(p == 0 && type == 'not')) {
      if (_reservedTypes.contains(type)) return null;
      p++;
      if (p == units.length) return _Query(negated, type, null);
      if (_ident(units[p]) != 'and' || p + 1 >= units.length) return null;
      final condition = _condition(units.sublist(p + 1), false, 0);
      return condition == null ? null : _Query(negated, type, condition);
    }
    if (p != 0) return null;
    final condition = _condition(units, true, 0);
    return condition == null ? null : _Query(false, null, condition);
  }

  _Node? _condition(List<int> units, bool allowOr, int depth) {
    if (units.isEmpty) return null;
    if (_ident(units[0]) == 'not') {
      if (units.length != 2) return null;
      final child = _inParens(units[1], depth);
      return child == null ? null : _Not(child);
    }
    final first = _inParens(units[0], depth);
    if (first == null) return null;
    if (units.length == 1) return first;
    final op = _ident(units[1]);
    if (op != 'and' && !(op == 'or' && allowOr)) return null;
    final children = [first];
    for (var k = 1; k < units.length; k += 2) {
      if (k + 1 >= units.length || _ident(units[k]) != op) return null;
      final child = _inParens(units[k + 1], depth);
      if (child == null) return null;
      children.add(child);
    }
    return op == 'and' ? _And(children) : _Or(children);
  }

  _Node? _inParens(int index, int depth) {
    final token = t[index];
    if (token.type == CssTokenType.function) return const _Unknown();
    if (token.type != CssTokenType.leftParen) return null;
    final close = t.closeOf(index);
    if (depth >= _maxDepth) return const _Unknown();
    final inner = _units(index + 1, math.min(close, t.length));
    if (inner.isNotEmpty &&
        (t[inner[0]].type == CssTokenType.leftParen ||
            _ident(inner[0]) == 'not')) {
      final condition = _condition(inner, true, depth + 1);
      if (condition != null) return condition;
    }
    return _feature(inner) ?? const _Unknown();
  }

  /// A `<media-feature>` from the units inside its parentheses, or null
  /// when they are not one (the group is then general-enclosed).
  _Node? _feature(List<int> units) {
    if (units.isEmpty) return null;
    final name = _ident(units[0]);
    if (units.length == 1) {
      if (name == null) return null;
      final feature = _features[name];
      if (feature == null) return const _Unknown();
      return feature.type == _ValueType.keyword
          ? _KeywordFeature(feature, null)
          : _RangeFeature(feature, const []);
    }
    if (name != null && t[units[1]].type == CssTokenType.colon) {
      return _plain(name, units.sublist(2));
    }
    return _range(units);
  }

  _Node? _plain(String name, List<int> valueUnits) {
    var op = _Op.eq;
    var base = name;
    if (name.startsWith('min-')) {
      op = _Op.ge;
      base = name.substring(4);
    } else if (name.startsWith('max-')) {
      op = _Op.le;
      base = name.substring(4);
    } else if (name == '-webkit-min-device-pixel-ratio') {
      op = _Op.ge;
      base = '-webkit-device-pixel-ratio';
    } else if (name == '-webkit-max-device-pixel-ratio') {
      op = _Op.le;
      base = '-webkit-device-pixel-ratio';
    }
    final feature = _features[base];
    if (feature == null) return const _Unknown();
    if (op != _Op.eq && !feature.prefixed) return const _Unknown();
    if (feature.type == _ValueType.keyword) {
      if (valueUnits.length != 1) return null;
      final keyword = _ident(valueUnits[0]);
      if (keyword == null || !feature.keywords.contains(keyword)) return null;
      return _KeywordFeature(feature, keyword);
    }
    final (value, used) = _value(feature.type, valueUnits, 0);
    if (value == null || used != valueUnits.length) return null;
    return _RangeFeature(feature, [(op, value)]);
  }

  /// `name op value`, `value op name` or `value op name op value`.
  _Node? _range(List<int> units) {
    final operands = <(int, int)>[];
    final ops = <_Op>[];
    var p = 0;
    while (true) {
      final end = _operandEnd(units, p);
      if (end == p) return null;
      operands.add((p, end));
      p = end;
      if (p >= units.length) break;
      final (op, next) = _operator(units, p);
      if (op == null || next >= units.length) return null;
      ops.add(op);
      p = next;
    }
    if (ops.isEmpty || ops.length > 2) return null;
    bool isName(int operand) {
      final (start, end) = operands[operand];
      return end - start == 1 && _ident(units[start]) != null;
    }

    final int nameAt;
    if (operands.length == 2) {
      if (isName(0)) {
        nameAt = 0;
      } else if (isName(1)) {
        nameAt = 1;
      } else {
        return null;
      }
    } else {
      if (!isName(1)) return null;
      nameAt = 1;
    }
    final feature = _features[_ident(units[operands[nameAt].$1])!];
    if (feature == null) return const _Unknown();
    if (feature.type == _ValueType.keyword) return null;
    double? valueOf(int operand) {
      final (start, end) = operands[operand];
      final (value, used) = _value(feature.type, units.sublist(start, end), 0);
      return used == end - start ? value : null;
    }

    if (operands.length == 2) {
      final value = valueOf(1 - nameAt);
      if (value == null) return null;
      // `value op name` reads as `name (flipped op) value`.
      final op = nameAt == 0 ? ops[0] : _flip(ops[0]);
      return _RangeFeature(feature, [(op, value)]);
    }
    // value op name op value: both operators point the same way.
    final less = ops.every((op) => op == _Op.lt || op == _Op.le);
    final greater = ops.every((op) => op == _Op.gt || op == _Op.ge);
    if (!less && !greater) return null;
    final low = valueOf(0);
    final high = valueOf(2);
    if (low == null || high == null) return null;
    return _RangeFeature(feature, [(_flip(ops[0]), low), (ops[1], high)]);
  }

  /// The end of an operand starting at [p]: a number, dimension or ident,
  /// or a `number / number` ratio.
  int _operandEnd(List<int> units, int p) {
    if (p >= units.length) return p;
    final type = t[units[p]].type;
    if (type != CssTokenType.number &&
        type != CssTokenType.dimension &&
        type != CssTokenType.ident) {
      return p;
    }
    if (type == CssTokenType.number &&
        p + 2 < units.length &&
        _isDelim(units[p + 1], '/')) {
      return p + 3;
    }
    return p + 1;
  }

  bool _isDelim(int index, String value) {
    final token = t[index];
    return token is CssDelimToken && token.value == value;
  }

  /// A comparison operator at [p]: `<`, `<=`, `>`, `>=` or `=`.
  (_Op?, int) _operator(List<int> units, int p) {
    final token = t[units[p]];
    if (token is! CssDelimToken) return (null, p);
    final followedByEquals =
        p + 1 < units.length &&
        _isDelim(units[p + 1], '=') &&
        t[units[p + 1]].start == token.end;
    switch (token.value) {
      case '=':
        return (_Op.eq, p + 1);
      case '<':
        return followedByEquals ? (_Op.le, p + 2) : (_Op.lt, p + 1);
      case '>':
        return followedByEquals ? (_Op.ge, p + 2) : (_Op.gt, p + 1);
    }
    return (null, p);
  }

  /// Reads a value of [type] from [units] at [p]; returns the value (null
  /// when invalid) and the index after it.
  (double?, int) _value(_ValueType type, List<int> units, int p) {
    if (p >= units.length) return (null, p);
    final token = t[units[p]];
    switch (type) {
      case _ValueType.length:
        if (token is CssDimensionToken) {
          final scale = _lengthUnits[cssAsciiLowerCase(token.unit)];
          if (scale == null) return (null, p);
          return (token.value * scale, p + 1);
        }
        if (token is CssNumberToken && token.value == 0) return (0, p + 1);
        return (null, p);
      case _ValueType.resolution:
        if (token is CssDimensionToken) {
          final scale = _resolutionUnits[cssAsciiLowerCase(token.unit)];
          if (scale == null || token.value < 0) return (null, p);
          return (token.value * scale, p + 1);
        }
        return (null, p);
      case _ValueType.integer:
        if (token is CssNumberToken && token.isInteger) {
          return (token.value, p + 1);
        }
        return (null, p);
      case _ValueType.number:
        if (token is CssNumberToken) return (token.value, p + 1);
        return (null, p);
      case _ValueType.ratio:
        if (token is! CssNumberToken || token.value < 0) return (null, p);
        if (p + 2 < units.length && _isDelim(units[p + 1], '/')) {
          final denominator = t[units[p + 2]];
          if (denominator is! CssNumberToken || denominator.value < 0) {
            return (null, p);
          }
          if (denominator.value == 0) {
            return (token.value == 0 ? null : double.infinity, p + 3);
          }
          return (token.value / denominator.value, p + 3);
        }
        return (token.value, p + 1);
      case _ValueType.keyword:
        return (null, p);
    }
  }
}

/// Parsers for the background, box-shadow and outline values of
/// [CssBackgroundLayers], [CssBoxShadow] and [CssOutline].
///
/// Internal to the package. Each parser returns null for a value that does
/// not match the property's grammar, so the same functions serve the value
/// grammars of the property registry (the declaration is dropped and an
/// earlier valid one applies) and the declaration mapper (computed values).
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'css_background_values.dart';
import 'css_color.dart';
import 'css_length.dart';
import 'css_math.dart';
import 'css_tokenizer.dart';
import 'css_values.dart';
import 'html_style.dart';

/// The context lengths and colours are computed in.
final class CssBackgroundContext {
  /// A context with the element's [fontSize], the root's [rootFontSize],
  /// the viewport size and the element's [currentColor].
  const CssBackgroundContext({
    this.fontSize = 16,
    this.rootFontSize = 16,
    this.viewportWidth,
    this.viewportHeight,
    this.currentColor = const Color(0xff000000),
    this.colorScheme = Brightness.light,
  });

  /// A context for grammar checks: any sizes resolve the units.
  static const syntax = CssBackgroundContext(
    viewportWidth: 100,
    viewportHeight: 100,
  );

  /// The element's font size, for `em`.
  final double fontSize;

  /// The root element's font size, for `rem`.
  final double rootFontSize;

  /// The viewport width, for `vw`.
  final double? viewportWidth;

  /// The viewport height, for `vh`.
  final double? viewportHeight;

  /// The element's colour, for `currentColor`.
  final Color currentColor;

  /// The colour scheme of system colours.
  final Brightness colorScheme;

  /// [length] with font-relative and viewport units converted to px.
  CssLength compute(CssLength length) => length.computed(
    fontSize: fontSize,
    rootFontSize: rootFontSize,
    viewportWidth: viewportWidth,
    viewportHeight: viewportHeight,
  );

  /// [length] in px (percentages resolve against zero), or null.
  double? px(CssLength length) {
    final value = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      percentBase: length.isCalc ? 0 : null,
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
    );
    return value != null && value.isFinite ? value : null;
  }

  /// The colour [value] is, or null.
  Color? color(CssComponentValue value) => CssColor.fromComponent(
    value,
    currentColor: currentColor,
    colorScheme: colorScheme,
  );
}

/// Parsers for background layers, gradients, shadows and outlines.
abstract final class CssBackgroundParser {
  // --- Images ---

  /// The `<image>` [value] is (part of [source]), or null when it is not
  /// one the renderer draws: `url()` or a gradient.
  static CssImage? image(
    String source,
    CssComponentValue value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) {
    final url = CssValues.url(value);
    if (url != null) return CssUrlImage(url);
    if (value is CssFunction) return gradient(source, value, context);
    return null;
  }

  /// `background-image`: a comma list of `none` or images. Null when any
  /// layer is not one the renderer draws.
  static List<CssImage?>? imageList(
    String value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) {
    // The `background` shorthand writes the initial value for every
    // element with a colour only: skip the tokenizer for it.
    if (value == 'none') return const [null];
    final layers = CssValues.commaGroups(value);
    final result = <CssImage?>[];
    for (final layer in layers) {
      if (layer.length != 1) return null;
      final word = layer.single;
      if (CssValues.ident(word) == 'none') {
        result.add(null);
        continue;
      }
      final parsed = image(value, word, context);
      if (parsed == null) return null;
      result.add(parsed);
    }
    return List.unmodifiable(result);
  }

  /// The gradient function [value] (part of [source]), or null when it is
  /// not a valid gradient: `linear-`, `radial-` and `conic-gradient()`,
  /// their `repeating-` forms, the legacy `-webkit-` linear and radial
  /// forms, and `-webkit-gradient(linear, ...)`.
  static CssGradient? gradient(
    String source,
    CssFunction value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) {
    var name = cssAsciiLowerCase(value.name);
    if (name == '-webkit-gradient') {
      return _webkitGradient(source, value, context);
    }
    var legacy = false;
    if (name.startsWith('-webkit-')) {
      legacy = true;
      name = name.substring('-webkit-'.length);
    }
    var repeating = false;
    if (name.startsWith('repeating-')) {
      repeating = true;
      name = name.substring('repeating-'.length);
    }
    final groups = CssValues.splitCommas(value.arguments);
    if (groups.any((group) => group.isEmpty)) return null;
    return switch (name) {
      'linear-gradient' => _linear(source, groups, repeating, legacy, context),
      'radial-gradient' => _radial(source, groups, repeating, legacy, context),
      'conic-gradient' when !legacy => _conic(
        source,
        groups,
        repeating,
        context,
      ),
      _ => null,
    };
  }

  static CssLinearGradient? _linear(
    String source,
    List<List<CssComponentValue>> groups,
    bool repeating,
    bool legacy,
    CssBackgroundContext context,
  ) {
    var angle = 180.0;
    Alignment? corner;
    var first = 0;
    final head = _withoutInterpolation(groups.first);
    if (head == null) return null;
    if (head.length != groups.first.length || head.isEmpty) {
      // `in <colorspace>` alone, or with a direction.
      first = 1;
    }
    if (head.isNotEmpty) {
      final direction = legacy ? _legacyDirection(head) : _direction(head);
      if (direction != null) {
        (angle, corner) = direction;
        first = 1;
      } else if (first == 1) {
        return null;
      }
    }
    final stops = _stops(groups.sublist(first), context);
    if (stops == null) return null;
    return CssLinearGradient(
      stops: stops,
      repeating: repeating,
      angle: angle,
      corner: corner,
      // A legacy corner start: the gradient runs from that corner to the
      // opposite one (Chrome), not perpendicular to the other diagonal.
      line: legacy && corner != null
          ? (
              CssBoxPoint((1 - corner.x) / 2, (1 - corner.y) / 2),
              CssBoxPoint((1 + corner.x) / 2, (1 + corner.y) / 2),
            )
          : null,
    );
  }

  /// A standard direction: an angle or `to <side-or-corner>`.
  static (double, Alignment?)? _direction(List<CssComponentValue> words) {
    if (words.length == 1) {
      final angle = _angle(words.single);
      return angle == null ? null : (angle, null);
    }
    if (CssValues.ident(words.first) != 'to') return null;
    final sides = _sides(words.sublist(1));
    if (sides == null) return null;
    final (x, y) = sides;
    if (x != 0 && y != 0) return (0, Alignment(x, y));
    return (_sideAngle(x, y), null);
  }

  /// A legacy (`-webkit-`) direction: an angle counter-clockwise from the
  /// right, or the side or corner the gradient starts at.
  static (double, Alignment?)? _legacyDirection(List<CssComponentValue> words) {
    if (words.length == 1) {
      final angle = _angle(words.single);
      if (angle != null) return (90 - angle, null);
    }
    final sides = _sides(words);
    if (sides == null) return null;
    final (x, y) = sides;
    // The gradient runs away from the named start.
    if (x != 0 && y != 0) return (0, Alignment(-x, -y));
    return (_sideAngle(-x, -y), null);
  }

  /// One or two side keywords as (horizontal, vertical) signs, or null.
  static (double, double)? _sides(List<CssComponentValue> words) {
    if (words.isEmpty || words.length > 2) return null;
    double x = 0, y = 0;
    var horizontal = false, vertical = false;
    for (final word in words) {
      switch (CssValues.ident(word)) {
        case 'left' when !horizontal:
          x = -1;
          horizontal = true;
        case 'right' when !horizontal:
          x = 1;
          horizontal = true;
        case 'top' when !vertical:
          y = -1;
          vertical = true;
        case 'bottom' when !vertical:
          y = 1;
          vertical = true;
        default:
          return null;
      }
    }
    return (x, y);
  }

  static double _sideAngle(double x, double y) => switch ((x, y)) {
    (0, -1) => 0,
    (1, 0) => 90,
    (0, 1) => 180,
    _ => 270,
  };

  static CssRadialGradient? _radial(
    String source,
    List<List<CssComponentValue>> groups,
    bool repeating,
    bool legacy,
    CssBackgroundContext context,
  ) {
    var first = 0;
    CssBackgroundPosition center = CssBackgroundPosition.center;
    ({
      CssRadialShape shape,
      CssRadialExtent? extent,
      CssLength? rx,
      CssLength? ry,
    })?
    ending;
    if (legacy) {
      // `-webkit-radial-gradient([<position>,]? [<shape> || <size>,]? ...)`.
      final position = _position(source, groups.first, context);
      if (position != null) {
        center = position;
        first = 1;
      }
      if (first < groups.length) {
        final legacyEnding = _legacyEnding(groups[first], context);
        if (legacyEnding != null) {
          ending = legacyEnding;
          first++;
        }
      }
    } else {
      final head = _withoutInterpolation(groups.first);
      if (head == null) return null;
      final hadInterpolation = head.length != groups.first.length;
      if (head.isEmpty) {
        first = 1;
      } else {
        final at = head.indexWhere((word) => CssValues.ident(word) == 'at');
        final shapeWords = at < 0 ? head : head.sublist(0, at);
        if (at >= 0) {
          final position = _position(source, head.sublist(at + 1), context);
          if (position == null) return null;
          center = position;
        }
        if (shapeWords.isNotEmpty) {
          ending = _ending(shapeWords, context);
          if (ending == null) {
            if (at >= 0 || hadInterpolation) return null;
          }
        }
        if (at >= 0 || ending != null || hadInterpolation) first = 1;
      }
    }
    final stops = _stops(groups.sublist(first), context);
    if (stops == null) return null;
    return CssRadialGradient(
      stops: stops,
      repeating: repeating,
      shape: ending?.shape ?? CssRadialShape.ellipse,
      extent: ending == null ? CssRadialExtent.farthestCorner : ending.extent,
      radiusX: ending?.rx,
      radiusY: ending?.ry,
      center: center,
    );
  }

  static const _extents = {
    'closest-side': CssRadialExtent.closestSide,
    'closest-corner': CssRadialExtent.closestCorner,
    'farthest-side': CssRadialExtent.farthestSide,
    'farthest-corner': CssRadialExtent.farthestCorner,
  };

  /// `<radial-shape> || <radial-size>`.
  static ({
    CssRadialShape shape,
    CssRadialExtent? extent,
    CssLength? rx,
    CssLength? ry,
  })?
  _ending(List<CssComponentValue> words, CssBackgroundContext context) {
    CssRadialShape? shape;
    CssRadialExtent? extent;
    final lengths = <CssLength>[];
    var sizeSeen = false;
    var lastWasSize = false;
    for (final word in words) {
      final name = CssValues.ident(word);
      if (name == 'circle' || name == 'ellipse') {
        if (shape != null) return null;
        shape = name == 'circle'
            ? CssRadialShape.circle
            : CssRadialShape.ellipse;
        lastWasSize = false;
        continue;
      }
      if (name != null && _extents.containsKey(name)) {
        if (sizeSeen) return null;
        extent = _extents[name];
        sizeSeen = true;
        lastWasSize = false;
        continue;
      }
      final length = CssValues.length(word, negative: false);
      if (length == null) return null;
      // The lengths of one size are adjacent.
      if (sizeSeen && !lastWasSize) return null;
      if (extent != null) return null;
      sizeSeen = true;
      lastWasSize = true;
      lengths.add(context.compute(length));
      if (lengths.length > 2) return null;
    }
    if (lengths.length == 1) {
      // One length is a circle's radius; no percentages.
      if (shape == CssRadialShape.ellipse) return null;
      if (lengths.single.hasPercentage) return null;
      return (
        shape: CssRadialShape.circle,
        extent: null,
        rx: lengths.single,
        ry: lengths.single,
      );
    }
    if (lengths.length == 2) {
      if (shape == CssRadialShape.circle) return null;
      return (
        shape: CssRadialShape.ellipse,
        extent: null,
        rx: lengths[0],
        ry: lengths[1],
      );
    }
    if (shape == null && extent == null) return null;
    return (
      shape: shape ?? CssRadialShape.ellipse,
      extent: extent ?? CssRadialExtent.farthestCorner,
      rx: null,
      ry: null,
    );
  }

  /// The legacy `<shape> || <size>` group: extents, `cover` (farthest
  /// corner), `contain` (closest side), or two lengths.
  static ({
    CssRadialShape shape,
    CssRadialExtent? extent,
    CssLength? rx,
    CssLength? ry,
  })?
  _legacyEnding(List<CssComponentValue> words, CssBackgroundContext context) {
    CssRadialShape? shape;
    CssRadialExtent? extent;
    final lengths = <CssLength>[];
    for (final word in words) {
      final name = CssValues.ident(word);
      if ((name == 'circle' || name == 'ellipse') && shape == null) {
        shape = name == 'circle'
            ? CssRadialShape.circle
            : CssRadialShape.ellipse;
      } else if (extent == null && lengths.isEmpty && name != null) {
        extent = switch (name) {
          'cover' => CssRadialExtent.farthestCorner,
          'contain' => CssRadialExtent.closestSide,
          _ => _extents[name],
        };
        if (extent == null) return null;
      } else if (extent == null && lengths.length < 2 && name == null) {
        final length = CssValues.length(word, negative: false);
        if (length == null) return null;
        lengths.add(context.compute(length));
      } else {
        return null;
      }
    }
    if (lengths.length == 1) return null;
    if (lengths.length == 2) {
      return (
        shape: shape ?? CssRadialShape.ellipse,
        extent: null,
        rx: lengths[0],
        ry: shape == CssRadialShape.circle ? lengths[0] : lengths[1],
      );
    }
    if (shape == null && extent == null) return null;
    return (
      shape: shape ?? CssRadialShape.ellipse,
      extent: extent ?? CssRadialExtent.farthestCorner,
      rx: null,
      ry: null,
    );
  }

  static CssConicGradient? _conic(
    String source,
    List<List<CssComponentValue>> groups,
    bool repeating,
    CssBackgroundContext context,
  ) {
    var first = 0;
    var from = 0.0;
    CssBackgroundPosition center = CssBackgroundPosition.center;
    final head = _withoutInterpolation(groups.first);
    if (head == null) return null;
    final hadInterpolation = head.length != groups.first.length;
    if (head.isEmpty) {
      first = 1;
    } else {
      var i = 0;
      var matched = false;
      if (CssValues.ident(head[0]) == 'from') {
        if (head.length < 2) return null;
        final angle = _angle(head[1]);
        if (angle == null) return null;
        from = angle;
        i = 2;
        matched = true;
      }
      if (i < head.length && CssValues.ident(head[i]) == 'at') {
        final position = _position(source, head.sublist(i + 1), context);
        if (position == null) return null;
        center = position;
        i = head.length;
        matched = true;
      }
      if (matched && i != head.length) return null;
      if (!matched && hadInterpolation) return null;
      if (matched || hadInterpolation) first = 1;
    }
    final stops = _stops(groups.sublist(first), context, angular: true);
    if (stops == null) return null;
    return CssConicGradient(
      stops: stops,
      repeating: repeating,
      from: from,
      center: center,
    );
  }

  /// `-webkit-gradient(linear, <point>, <point>, <stops>)`: the WebKit
  /// gradient syntax, drawn as the linear gradient between the two points
  /// when they are keywords or percentages. Other forms are null.
  static CssLinearGradient? _webkitGradient(
    String source,
    CssFunction value,
    CssBackgroundContext context,
  ) {
    final groups = CssValues.splitCommas(value.arguments);
    if (groups.length < 3 || groups.any((group) => group.isEmpty)) {
      return null;
    }
    if (groups[0].length != 1 ||
        CssValues.ident(groups[0].single) != 'linear') {
      return null;
    }
    final startPoint = _webkitPoint(groups[1]);
    final end = _webkitPoint(groups[2]);
    if (startPoint == null || end == null) return null;
    final stops = <(double, Color)>[];
    for (final group in groups.sublist(3)) {
      if (group.length != 1 || group.single is! CssFunction) return null;
      final stop = group.single as CssFunction;
      final args = CssValues.splitCommas(stop.arguments);
      final name = cssAsciiLowerCase(stop.name);
      double? at;
      Color? color;
      if ((name == 'from' || name == 'to') && args.length == 1) {
        at = name == 'from' ? 0 : 1;
        color = args.single.length == 1
            ? context.color(args.single.single)
            : null;
      } else if (name == 'color-stop' && args.length == 2) {
        if (args[0].length == 1) at = CssValues.numberOrPercent(args[0].single);
        color = args[1].length == 1 ? context.color(args[1].single) : null;
      }
      if (at == null || color == null) return null;
      stops.add((at, color));
    }
    if (stops.isEmpty) return null;
    // WebKit sorts the stops by position.
    final ordered = [
      for (var i = 0; i < stops.length; i++) (stops[i].$1, i, stops[i].$2),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
    final list = [
      for (final (at, _, color) in ordered)
        CssGradientStop(color, CssLength(at * 100, CssLengthUnit.percent)),
    ];
    if (startPoint.dx != 0 ||
        startPoint.dy != 0 ||
        end.dx != 0 ||
        end.dy != 0) {
      // Px points: the stops along the line between them.
      if (startPoint == end) return null;
      return CssLinearGradient(stops: list, line: (startPoint, end));
    }
    final dx = end.x - startPoint.x;
    final dy = end.y - startPoint.y;
    if (dx == 0 && dy == 0) return null;
    final start = (startPoint.x, startPoint.y);
    if (dx == 0 || dy == 0) {
      final angle = dx == 0 ? (dy > 0 ? 180.0 : 0.0) : (dx > 0 ? 90.0 : 270.0);
      // Points inside the box shorten the gradient line.
      final span = dx == 0 ? dy.abs() : dx.abs();
      final offset = dx == 0
          ? (dy > 0 ? start.$2 : 1 - start.$2)
          : (dx > 0 ? start.$1 : 1 - start.$1);
      return CssLinearGradient(
        stops: [
          for (final stop in list)
            CssGradientStop(
              stop.color!,
              CssLength(
                (offset + stop.position!.value / 100 * span) * 100,
                CssLengthUnit.percent,
              ),
            ),
        ],
        angle: angle,
      );
    }
    return CssLinearGradient(
      stops: list,
      corner: Alignment(dx.sign, dy.sign),
      line: (startPoint, end),
    );
  }

  /// A `-webkit-gradient` point: keywords, percentages or numbers (px)
  /// for each axis, or null.
  static CssBoxPoint? _webkitPoint(List<CssComponentValue> words) {
    if (words.length != 2) return null;
    // A share of the box and a px offset.
    (double, double)? axis(CssComponentValue word, bool horizontal) {
      switch (CssValues.ident(word)) {
        case 'left' when horizontal:
          return (0, 0);
        case 'right' when horizontal:
          return (1, 0);
        case 'top' when !horizontal:
          return (0, 0);
        case 'bottom' when !horizontal:
          return (1, 0);
        case 'center':
          return (0.5, 0);
      }
      if (word is CssPercentageToken && word.value.isFinite) {
        return (word.value / 100, 0);
      }
      if (word is CssNumberToken && word.value.isFinite) {
        return (0, word.value.toDouble());
      }
      return null;
    }

    final x = axis(words[0], true);
    final y = axis(words[1], false);
    if (x == null || y == null) return null;
    return CssBoxPoint(x.$1, y.$1, dx: x.$2, dy: y.$2);
  }

  /// [words] without a leading or trailing `in <colorspace> [<hue> hue]?`
  /// (the interpolation space is not modelled), or null when it is
  /// malformed.
  static List<CssComponentValue>? _withoutInterpolation(
    List<CssComponentValue> words,
  ) {
    final at = words.indexWhere((word) => CssValues.ident(word) == 'in');
    if (at < 0) return words;
    final space = at + 1;
    if (space >= words.length || CssValues.ident(words[space]) == null) {
      return null;
    }
    var end = space + 1;
    // An optional `<hue-interpolation-method>`: `shorter hue` and so on.
    if (end + 1 < words.length &&
        CssValues.ident(words[end + 1]) == 'hue' &&
        const {
          'shorter',
          'longer',
          'increasing',
          'decreasing',
        }.contains(CssValues.ident(words[end]))) {
      end += 2;
    }
    // The interpolation comes before or after the direction, not inside it.
    if (at != 0 && end != words.length) return null;
    return [...words.sublist(0, at), ...words.sublist(end)];
  }

  /// The colour stop list of a gradient: at least one colour stop, hints
  /// only between colour stops, a stop being `<color> <position>{0,2}`.
  static List<CssGradientStop>? _stops(
    List<List<CssComponentValue>> groups,
    CssBackgroundContext context, {
    bool angular = false,
  }) {
    if (groups.isEmpty) return null;
    final result = <CssGradientStop>[];
    var previousHint = true; // a hint may not come first
    for (final group in groups) {
      final color = context.color(group.first);
      if (color == null) {
        // An interpolation hint: one position between two colour stops.
        if (group.length != 1 || previousHint) return null;
        final position = _stopPosition(group.single, context, angular);
        if (position == null) return null;
        result.add(CssGradientStop.hint(position));
        previousHint = true;
        continue;
      }
      if (group.length > 3) return null;
      final positions = <CssLength>[];
      for (final word in group.skip(1)) {
        final position = _stopPosition(word, context, angular);
        if (position == null) return null;
        positions.add(position);
      }
      if (positions.isEmpty) {
        result.add(CssGradientStop(color));
      } else {
        for (final position in positions) {
          result.add(CssGradientStop(color, position));
        }
      }
      previousHint = false;
    }
    if (previousHint) return null; // ends with a hint
    return List.unmodifiable(result);
  }

  /// A stop position: a length-percentage, or for a conic gradient an
  /// angle-percentage (as a percentage of a turn).
  static CssLength? _stopPosition(
    CssComponentValue word,
    CssBackgroundContext context,
    bool angular,
  ) {
    if (angular) {
      if (word is CssPercentageToken) {
        return word.value.isFinite
            ? CssLength(word.value, CssLengthUnit.percent)
            : null;
      }
      final degrees = _angle(word);
      return degrees == null
          ? null
          : CssLength(degrees / 360 * 100, CssLengthUnit.percent);
    }
    final length = CssValues.length(word);
    return length == null ? null : context.compute(length);
  }

  /// An `<angle>` (or a unitless zero) in degrees, or null.
  static double? _angle(CssComponentValue word) {
    switch (word) {
      case CssNumberToken(:final value):
        return value == 0 ? 0 : null;
      case CssDimensionToken(:final value, :final unit):
        if (!value.isFinite) return null;
        final factor = switch (cssAsciiLowerCase(unit)) {
          'deg' => 1.0,
          'grad' => 0.9,
          'rad' => 180 / math.pi,
          'turn' => 360.0,
          _ => null,
        };
        if (factor == null) return null;
        final degrees = value * factor;
        return degrees.isFinite ? degrees : null;
      case CssFunction():
        final expression = CssMathExpression.tryParse(word, CssMathType.angle);
        final degrees = expression?.evaluate();
        return degrees != null && degrees.isFinite ? degrees : null;
      default:
        return null;
    }
  }

  /// A `<position>` (as `background-position` parses it) of [words].
  static CssBackgroundPosition? _position(
    String source,
    List<CssComponentValue> words,
    CssBackgroundContext context,
  ) {
    if (words.isEmpty || words.length > 4) return null;
    final text = source.substring(words.first.start, words.last.end);
    return position(text, context);
  }

  // --- Layer properties ---

  /// One `background-position` layer.
  static CssBackgroundPosition? position(
    String value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) {
    final parsed = CssValues.backgroundPosition(
      value,
      fontSize: context.fontSize,
      rootFontSize: context.rootFontSize,
      viewportWidth: context.viewportWidth ?? 100,
      viewportHeight: context.viewportHeight ?? context.viewportWidth ?? 100,
    );
    return parsed == null
        ? null
        : CssBackgroundPosition(parsed.alignment, parsed.offset);
  }

  /// `background-position-x` ([axis] horizontal) or `-y`: a comma list of
  /// one axis of a position each (`50px`, `right 10px`, `center`), as
  /// positions that are `top` (`left`) on the other axis.
  static List<CssBackgroundPosition>? positionAxisList(
    String value,
    Axis axis, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) => _list(value, (group, text) {
    // The other axis' keyword may not stand in for this one.
    final words = text.toLowerCase().split(RegExp(r'\s+'));
    final other = axis == Axis.horizontal
        ? {'top', 'bottom'}
        : {'left', 'right'};
    if (words.any(other.contains)) return null;
    return position(
      axis == Axis.horizontal ? '$text top' : 'left $text',
      context,
    );
  });

  /// `background-position`: a comma list.
  static List<CssBackgroundPosition>? positionList(
    String value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) => value == '0% 0%'
      ? const [CssBackgroundPosition.topLeft]
      : _list(value, (group, text) => position(text, context));

  /// One `background-size` layer.
  static CssBackgroundSize? size(
    List<CssComponentValue> words, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) {
    if (words.isEmpty || words.length > 2) return null;
    if (words.length == 1) {
      switch (CssValues.ident(words.single)) {
        case 'cover':
          return CssBackgroundSize.cover;
        case 'contain':
          return CssBackgroundSize.contain;
      }
    }
    CssLength? side(CssComponentValue word) {
      if (CssValues.ident(word) == 'auto') return CssLength.auto;
      final length = CssValues.length(word, negative: false);
      return length == null ? null : context.compute(length);
    }

    final width = side(words[0]);
    final height = words.length == 2 ? side(words[1]) : CssLength.auto;
    if (width == null || height == null) return null;
    return CssBackgroundSize(
      width: width.isAuto ? null : width,
      height: height.isAuto ? null : height,
    );
  }

  /// `background-size`: a comma list.
  static List<CssBackgroundSize>? sizeList(
    String value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) => value == 'auto'
      ? const [CssBackgroundSize.auto]
      : _list(value, (group, text) => size(group, context));

  /// One `background-repeat` layer: one or two repeat keywords.
  static CssBackgroundRepeatStyle? repeat(List<CssComponentValue> words) {
    if (words.isEmpty || words.length > 2) return null;
    final names = [for (final word in words) CssValues.ident(word)];
    CssRepeat? axis(String? name) => switch (name) {
      'repeat' => CssRepeat.repeat,
      'space' => CssRepeat.space,
      'round' => CssRepeat.round,
      'no-repeat' => CssRepeat.noRepeat,
      _ => null,
    };
    if (names.length == 1) {
      switch (names.single) {
        case 'repeat-x':
          return const CssBackgroundRepeatStyle(
            CssRepeat.repeat,
            CssRepeat.noRepeat,
          );
        case 'repeat-y':
          return const CssBackgroundRepeatStyle(
            CssRepeat.noRepeat,
            CssRepeat.repeat,
          );
      }
      final both = axis(names.single);
      return both == null ? null : CssBackgroundRepeatStyle(both, both);
    }
    final x = axis(names[0]);
    final y = axis(names[1]);
    return x == null || y == null ? null : CssBackgroundRepeatStyle(x, y);
  }

  /// `background-repeat`: a comma list.
  static List<CssBackgroundRepeatStyle>? repeatList(String value) =>
      value == 'repeat'
      ? const [CssBackgroundRepeatStyle.repeat]
      : _list(value, (group, text) => repeat(group));

  /// One `background-origin` or (with [clip]) `background-clip` box.
  static CssBackgroundBox? box(
    List<CssComponentValue> words, {
    required bool clip,
  }) {
    if (words.length != 1) return null;
    return switch (CssValues.ident(words.single)) {
      'border-box' => CssBackgroundBox.borderBox,
      'padding-box' => CssBackgroundBox.paddingBox,
      'content-box' => CssBackgroundBox.contentBox,
      'text' when clip => CssBackgroundBox.text,
      _ => null,
    };
  }

  /// `background-origin` or (with [clip]) `background-clip`: a comma list.
  static List<CssBackgroundBox>? boxList(String value, {required bool clip}) =>
      switch (value) {
        'padding-box' => const [CssBackgroundBox.paddingBox],
        'border-box' => const [CssBackgroundBox.borderBox],
        _ => _list(value, (group, text) => box(group, clip: clip)),
      };

  static List<T>? _list<T>(
    String value,
    T? Function(List<CssComponentValue> group, String text) parse,
  ) {
    final groups = CssValues.commaGroups(value);
    final result = <T>[];
    for (final group in groups) {
      if (group.isEmpty) return null;
      final text = value.substring(group.first.start, group.last.end);
      final parsed = parse(group, text);
      if (parsed == null) return null;
      result.add(parsed);
    }
    return List.unmodifiable(result);
  }

  // --- Shadows ---

  /// `box-shadow`: `none` (an empty list) or a comma list of shadows, each
  /// `inset? && <length>{2,4} && <color>?`. Null when invalid.
  static List<CssBoxShadow>? boxShadows(
    String value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) => _shadows(value, context, box: true);

  /// `text-shadow`: `none` (an empty list) or a comma list of shadows, each
  /// `<length>{2,3} && <color>?` (no spread, no `inset`). Null when
  /// invalid.
  static List<CssBoxShadow>? textShadows(
    String value, [
    CssBackgroundContext context = CssBackgroundContext.syntax,
  ]) => _shadows(value, context, box: false);

  static List<CssBoxShadow>? _shadows(
    String value,
    CssBackgroundContext context, {
    required bool box,
  }) {
    final groups = CssValues.commaGroups(value);
    if (groups.length == 1 &&
        groups.single.length == 1 &&
        CssValues.ident(groups.single.single) == 'none') {
      return const [];
    }
    final result = <CssBoxShadow>[];
    for (final group in groups) {
      final shadow = _shadow(group, context, box: box);
      if (shadow == null) return null;
      result.add(shadow);
    }
    return List.unmodifiable(result);
  }

  static CssBoxShadow? _shadow(
    List<CssComponentValue> words,
    CssBackgroundContext context, {
    required bool box,
  }) {
    if (words.isEmpty) return null;
    var inset = false;
    Color? color;
    final lengths = <double>[];
    var lengthsDone = false;
    for (final word in words) {
      if (box && CssValues.ident(word) == 'inset') {
        if (inset) return null;
        inset = true;
        if (lengths.isNotEmpty) lengthsDone = true;
        continue;
      }
      final length = CssValues.length(word, percentages: false);
      if (length != null) {
        if (lengthsDone || lengths.length >= (box ? 4 : 3)) return null;
        final px = context.px(length);
        if (px == null) return null;
        lengths.add(px);
        continue;
      }
      final parsed = context.color(word);
      if (parsed == null || color != null) return null;
      color = parsed;
      if (lengths.isNotEmpty) lengthsDone = true;
    }
    if (lengths.length < 2) return null;
    final blur = lengths.length > 2 ? lengths[2] : 0.0;
    if (blur < 0) return null;
    return CssBoxShadow(
      color: color ?? context.currentColor,
      offset: Offset(lengths[0], lengths[1]),
      blur: blur,
      spread: lengths.length > 3 ? lengths[3] : 0,
      inset: inset,
    );
  }

  // --- Outline ---

  /// `outline-style`: a border style other than `hidden`, or `auto`
  /// (drawn solid).
  static CssBorderStyle? outlineStyle(String value) {
    final name = CssValues.keyword(value);
    if (name == 'auto') return CssBorderStyle.solid;
    if (name == 'hidden') return null;
    return CssValues.borderStyleKeyword(name);
  }
}

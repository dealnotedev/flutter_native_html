/// Turns a [CssGradient] into a shader for a gradient box: the colour stop
/// fix-up and interpolation hints of CSS Images 3/4, premultiplied colour
/// interpolation, and the gradient geometry of each kind.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_background_values.dart';
import '../../css/css_length.dart';

/// One colour stop of a resolved gradient: [offset] px along the gradient
/// ray (or a fraction of a turn for a conic gradient) and its [color].
@immutable
class CssResolvedStop {
  /// A stop of [color] at [offset].
  const CssResolvedStop(this.offset, this.color);

  /// The position along the gradient ray.
  final double offset;

  /// The colour at [offset].
  final Color color;

  @override
  bool operator ==(Object other) =>
      other is CssResolvedStop &&
      other.offset == offset &&
      other.color == color;

  @override
  int get hashCode => Object.hash(offset, color);

  @override
  String toString() => 'CssResolvedStop($offset, $color)';
}

/// The colour stops of [stops] on a gradient ray of [length] px, as CSS
/// places them (CSS Images 3, "color stop fix-up"):
///
/// 1. A first or last colour stop without a position is at 0 or [length].
/// 2. A position before an earlier one moves up to it.
/// 3. Runs of colour stops without positions are spread evenly between the
///    positioned colour stops around them.
///
/// Interpolation hints become intermediate stops on the hint's curve (CSS
/// Images 4). The result keeps hard stops (two stops at one offset) and is
/// sorted by offset. With [hints] false the hints are dropped instead.
List<CssResolvedStop> resolveCssColorStops(
  List<CssGradientStop> stops,
  double length, {
  bool hints = true,
}) {
  if (stops.isEmpty) return const [];
  final n = stops.length;
  double? px(CssLength? position) {
    if (position == null) return null;
    final value = position.resolve(
      fontSize: 16,
      rootFontSize: 16,
      percentBase: length,
      fallback: 0,
    );
    return value == null || !value.isFinite ? 0 : value;
  }

  final positions = <double?>[for (final stop in stops) px(stop.position)];
  // 1. The ends of the ray.
  if (positions.first == null) positions[0] = 0;
  if (positions.last == null) positions[n - 1] = length;
  // 2. Never before an earlier position.
  var largest = double.negativeInfinity;
  for (var i = 0; i < n; i++) {
    final position = positions[i];
    if (position == null) continue;
    if (position < largest) {
      positions[i] = largest;
    } else {
      largest = position;
    }
  }
  // 3. Spread unpositioned colour stops between positioned colour stops.
  var previous = 0;
  for (var i = 1; i < n; i++) {
    if (positions[i] == null || stops[i].isHint) continue;
    final gap = [
      for (var k = previous + 1; k < i; k++)
        if (!stops[k].isHint) k,
    ];
    if (gap.any((k) => positions[k] == null)) {
      final start = positions[previous]!;
      final end = positions[i]!;
      for (var g = 0; g < gap.length; g++) {
        positions[gap[g]] ??=
            start + (end - start) * (g + 1) / (gap.length + 1);
      }
    }
    previous = i;
  }
  // Hints between spread stops may now sit outside their stops: keep them
  // between their neighbours.
  for (var i = 1; i < n - 1; i++) {
    if (!stops[i].isHint) continue;
    final low = positions[i - 1]!;
    final high = positions[i + 1]!;
    positions[i] = positions[i]!.clamp(low, math.max(low, high));
  }

  final result = <CssResolvedStop>[];
  for (var i = 0; i < n; i++) {
    final stop = stops[i];
    if (stop.isHint) continue;
    final position = positions[i]!;
    final color = stop.color!;
    if (i + 2 < n && stops[i + 1].isHint) {
      result.add(CssResolvedStop(position, color));
      final next = stops[i + 2].color!;
      final end = positions[i + 2]!;
      final hint = positions[i + 1]!;
      // A huge stop list keeps its hints linear: the curve's extra stops
      // would multiply it.
      if (hints && n <= _maxSmoothedStops) {
        _hintStops(result, position, end, hint, color, next);
      }
      continue;
    }
    result.add(CssResolvedStop(position, color));
  }
  return result;
}

/// Adds the stops between [p1] (colour [c1], already added) and [p2] that
/// follow the interpolation hint at [hint].
void _hintStops(
  List<CssResolvedStop> out,
  double p1,
  double p2,
  double hint,
  Color c1,
  Color c2,
) {
  if (p2 <= p1) return;
  if (hint <= p1) {
    // A hint at the first stop: the second colour starts at once.
    out.add(CssResolvedStop(p1, c2));
    return;
  }
  if (hint >= p2) {
    out.add(CssResolvedStop(p2, c1));
    return;
  }
  final h = (hint - p1) / (p2 - p1);
  if ((h - 0.5).abs() < 1e-9) return; // linear: no extra stops
  final exponent = math.log(0.5) / math.log(h);
  const steps = 16;
  for (var k = 1; k < steps; k++) {
    final t = k / steps;
    final weight = math.pow(t, exponent).toDouble();
    out.add(
      CssResolvedStop(p1 + (p2 - p1) * t, lerpPremultiplied(c1, c2, weight)),
    );
  }
}

/// Above this many stops a gradient gets no extra stops for interpolation
/// hints or premultiplied alpha, so a hostile stop list cannot grow
/// sixteenfold.
const int _maxSmoothedStops = 256;

/// The colour [t] of the way from [a] to [b], interpolated in premultiplied
/// sRGB as CSS gradients are (a transparent end takes the other end's hue).
Color lerpPremultiplied(Color a, Color b, double t) {
  final alpha = a.a + (b.a - a.a) * t;
  if (alpha <= 0) return const Color(0x00000000);
  double channel(double x, double y) =>
      ((x * a.a + (y * b.a - x * a.a) * t) / alpha).clamp(0.0, 1.0);
  return Color.from(
    alpha: alpha.clamp(0.0, 1.0),
    red: channel(a.r, b.r),
    green: channel(a.g, b.g),
    blue: channel(a.b, b.b),
  );
}

/// [stops] made ready for a Skia gradient, which interpolates
/// unpremultiplied colours: segments between stops of different alpha get
/// premultiplied intermediate colours, and a transparent stop takes its
/// neighbour's hue on each side.
List<CssResolvedStop> premultipliedStops(List<CssResolvedStop> stops) {
  if (stops.length < 2) return stops;
  final out = <CssResolvedStop>[];
  for (var i = 0; i + 1 < stops.length; i++) {
    final a = stops[i];
    final b = stops[i + 1];
    var start = a.color;
    var end = b.color;
    if (start.a == 0 && end.a > 0) start = end.withValues(alpha: 0);
    if (end.a == 0 && start.a > 0) end = start.withValues(alpha: 0);
    out.add(CssResolvedStop(a.offset, start));
    if (start.a != end.a &&
        start.a > 0 &&
        end.a > 0 &&
        b.offset > a.offset &&
        stops.length <= _maxSmoothedStops) {
      const steps = 8;
      for (var k = 1; k < steps; k++) {
        final t = k / steps;
        out.add(
          CssResolvedStop(
            a.offset + (b.offset - a.offset) * t,
            lerpPremultiplied(start, end, t),
          ),
        );
      }
    }
    out.add(CssResolvedStop(b.offset, end));
  }
  return out;
}

/// The colour of [stops] (sorted, non-empty) at [offset].
Color colorAt(List<CssResolvedStop> stops, double offset) {
  if (offset <= stops.first.offset) return stops.first.color;
  for (var i = 1; i < stops.length; i++) {
    final b = stops[i];
    if (offset <= b.offset) {
      final a = stops[i - 1];
      final span = b.offset - a.offset;
      return span <= 0
          ? b.color
          : lerpPremultiplied(a.color, b.color, (offset - a.offset) / span);
    }
  }
  return stops.last.color;
}

/// The average colour of a repeating gradient whose stops span no length.
Color _averageColor(List<CssResolvedStop> stops) {
  var a = 0.0, r = 0.0, g = 0.0, b = 0.0;
  for (final stop in stops) {
    final color = stop.color;
    a += color.a;
    r += color.r * color.a;
    g += color.g * color.a;
    b += color.b * color.a;
  }
  if (a <= 0) return const Color(0x00000000);
  return Color.from(
    alpha: a / stops.length,
    red: r / a,
    green: g / a,
    blue: b / a,
  );
}

/// [stops] limited to offsets in [low, high], with the colours at the ends
/// interpolated.
List<CssResolvedStop> _clipStops(
  List<CssResolvedStop> stops,
  double low,
  double high,
) {
  final out = <CssResolvedStop>[CssResolvedStop(low, colorAt(stops, low))];
  for (final stop in stops) {
    if (stop.offset > low && stop.offset < high) out.add(stop);
  }
  out.add(CssResolvedStop(high, colorAt(stops, high)));
  return out;
}

/// The kind of a [CssGradientGeometry].
enum CssGradientKind {
  /// A linear gradient.
  linear,

  /// A radial gradient.
  radial,

  /// A conic gradient.
  conic,
}

/// The geometry a gradient is drawn with in a box: what [cssGradientShader]
/// builds its shader from. Exposed for tests.
@immutable
class CssGradientGeometry {
  const CssGradientGeometry._({
    required this.kind,
    required this.stops,
    required this.repeating,
    this.start = Offset.zero,
    this.end = Offset.zero,
    this.center = Offset.zero,
    this.radiusX = 0,
    this.radiusY = 0,
    this.startAngle = 0,
    this.solid,
  });

  /// The kind of gradient.
  final CssGradientKind kind;

  /// The stops, with offsets as fractions from [start] to [end] (linear),
  /// of [radiusX] (radial) or of a turn from [startAngle] (conic).
  final List<CssResolvedStop> stops;

  /// Whether the pattern repeats.
  final bool repeating;

  /// The start point of a linear gradient (offset 0).
  final Offset start;

  /// The end point of a linear gradient (offset 1).
  final Offset end;

  /// The centre of a radial or conic gradient.
  final Offset center;

  /// The horizontal radius of a radial gradient's ending shape.
  final double radiusX;

  /// The vertical radius of a radial gradient's ending shape.
  final double radiusY;

  /// A conic gradient's start angle in degrees, clockwise from up.
  final double startAngle;

  /// A single colour drawn instead (a degenerate gradient), or null.
  final Color? solid;
}

/// The geometry of [gradient] in a gradient box [rect], or null when it
/// paints nothing.
CssGradientGeometry? cssGradientGeometry(CssGradient gradient, Rect rect) {
  if (rect.isEmpty || !rect.isFinite) return null;
  switch (gradient) {
    case CssLinearGradient():
      final line = gradient.line;
      final Offset direction;
      final double length;
      final Offset origin;
      if (line != null) {
        // From the gradient's start point to its end point.
        final from = line.$1.resolve(rect);
        final span = line.$2.resolve(rect) - from;
        length = span.distance;
        if (length <= 0 || !length.isFinite) return null;
        direction = span / length;
        origin = from;
      } else {
        final degrees = gradient.angleFor(rect.size);
        final radians = degrees * math.pi / 180;
        direction = Offset(math.sin(radians), -math.cos(radians));
        length =
            (rect.width * math.sin(radians)).abs() +
            (rect.height * math.cos(radians)).abs();
        if (length <= 0) return null;
        origin = rect.center - direction * (length / 2);
      }
      var stops = resolveCssColorStops(gradient.stops, length);
      if (stops.isEmpty) return null;
      if (gradient.repeating) {
        final first = stops.first.offset;
        final last = stops.last.offset;
        if (last - first <= 1e-6) {
          return CssGradientGeometry._(
            kind: CssGradientKind.linear,
            stops: stops,
            repeating: true,
            solid: _averageColor(stops),
          );
        }
        return CssGradientGeometry._(
          kind: CssGradientKind.linear,
          stops: [
            for (final stop in stops)
              CssResolvedStop(
                (stop.offset - first) / (last - first),
                stop.color,
              ),
          ],
          repeating: true,
          start: origin + direction * first,
          end: origin + direction * last,
        );
      }
      final low = math.min(0.0, stops.first.offset);
      final high = math.max(length, stops.last.offset);
      if (stops.length == 1) stops = [stops.single, stops.single];
      return CssGradientGeometry._(
        kind: CssGradientKind.linear,
        stops: [
          for (final stop in stops)
            CssResolvedStop((stop.offset - low) / (high - low), stop.color),
        ],
        repeating: false,
        start: origin + direction * low,
        end: origin + direction * high,
      );
    case CssRadialGradient():
      final center = gradient.center.pointIn(rect);
      final (rx, ry) = _radialRadii(gradient, rect, center);
      final stops = resolveCssColorStops(gradient.stops, rx);
      if (stops.isEmpty) return null;
      if (rx <= 0 || ry <= 0) {
        return CssGradientGeometry._(
          kind: CssGradientKind.radial,
          stops: stops,
          repeating: gradient.repeating,
          center: center,
          solid: gradient.repeating ? _averageColor(stops) : stops.last.color,
        );
      }
      return _ray(CssGradientKind.radial, gradient.repeating, stops, (
        normalized,
        from,
        to,
      ) {
        return CssGradientGeometry._(
          kind: CssGradientKind.radial,
          stops: normalized,
          repeating: gradient.repeating,
          center: center,
          radiusX: rx,
          radiusY: ry,
          // For a radial gradient [start] and [end] carry the ray span.
          start: Offset(from, 0),
          end: Offset(to, 0),
        );
      });
    case CssConicGradient():
      final center = gradient.center.pointIn(rect);
      final stops = resolveCssColorStops(gradient.stops, 1);
      if (stops.isEmpty) return null;
      return _ray(CssGradientKind.conic, gradient.repeating, stops, (
        normalized,
        from,
        to,
      ) {
        return CssGradientGeometry._(
          kind: CssGradientKind.conic,
          stops: normalized,
          repeating: gradient.repeating,
          center: center,
          startAngle: gradient.from,
          start: Offset(from, 0),
          end: Offset(to, 0),
        );
      });
  }
}

/// A gradient along a ray that starts at 0 (radial, conic): for a repeating
/// gradient the span between the first and last stop moved to start at or
/// after 0, otherwise the stops limited to the ray from 0 to the last stop.
CssGradientGeometry? _ray(
  CssGradientKind kind,
  bool repeating,
  List<CssResolvedStop> stops,
  CssGradientGeometry Function(
    List<CssResolvedStop> normalized,
    double from,
    double to,
  )
  build,
) {
  var first = stops.first.offset;
  var last = stops.last.offset;
  if (repeating) {
    final period = last - first;
    if (period <= 1e-6) {
      return CssGradientGeometry._(
        kind: kind,
        stops: stops,
        repeating: true,
        solid: _averageColor(stops),
      );
    }
    // The pattern is the same a whole number of periods further out.
    final shift = first < 0 ? (-first / period).ceil() * period : 0.0;
    first += shift;
    last += shift;
    return build(
      [
        for (final stop in stops)
          CssResolvedStop((stop.offset + shift - first) / period, stop.color),
      ],
      first,
      last,
    );
  }
  if (last <= 0) {
    return CssGradientGeometry._(
      kind: kind,
      stops: stops,
      repeating: false,
      solid: stops.last.color,
    );
  }
  final clipped = first < 0 ? _clipStops(stops, 0, last) : stops;
  final list = clipped.length == 1 ? [clipped.single, clipped.single] : clipped;
  return build(
    [for (final stop in list) CssResolvedStop(stop.offset / last, stop.color)],
    0,
    last,
  );
}

/// The radii of [gradient]'s ending shape around [center] in [rect].
(double, double) _radialRadii(
  CssRadialGradient gradient,
  Rect rect,
  Offset center,
) {
  final circle = gradient.shape == CssRadialShape.circle;
  final rx = gradient.radiusX;
  if (gradient.extent == null && rx != null) {
    double resolve(CssLength length, double base) => math.max(
      0,
      length.resolve(
            fontSize: 16,
            rootFontSize: 16,
            percentBase: base,
            fallback: 0,
          ) ??
          0,
    );
    final x = resolve(rx, rect.width);
    final y = circle ? x : resolve(gradient.radiusY ?? rx, rect.height);
    return (x, y);
  }
  final left = (center.dx - rect.left).abs();
  final right = (rect.right - center.dx).abs();
  final top = (center.dy - rect.top).abs();
  final bottom = (rect.bottom - center.dy).abs();
  final closestX = math.min(left, right);
  final closestY = math.min(top, bottom);
  final farthestX = math.max(left, right);
  final farthestY = math.max(top, bottom);
  switch (gradient.extent ?? CssRadialExtent.farthestCorner) {
    case CssRadialExtent.closestSide:
      if (circle) {
        final r = math.min(closestX, closestY);
        return (r, r);
      }
      return (closestX, closestY);
    case CssRadialExtent.farthestSide:
      if (circle) {
        final r = math.max(farthestX, farthestY);
        return (r, r);
      }
      return (farthestX, farthestY);
    case CssRadialExtent.closestCorner:
      if (circle) {
        final r = math.sqrt(closestX * closestX + closestY * closestY);
        return (r, r);
      }
      // The ellipse through the corner with the closest-side aspect ratio.
      return _ellipseThrough(closestX, closestY);
    case CssRadialExtent.farthestCorner:
      if (circle) {
        final r = math.sqrt(farthestX * farthestX + farthestY * farthestY);
        return (r, r);
      }
      return _ellipseThrough(farthestX, farthestY);
  }
}

/// The ellipse with the aspect ratio x:y through the corner (x, y): the
/// sides scaled by sqrt(2).
(double, double) _ellipseThrough(double x, double y) =>
    (x * math.sqrt2, y * math.sqrt2);

/// A shader painting [gradient] in the gradient box [rect], or null when
/// it paints nothing. A degenerate gradient (no length) gives a solid
/// colour through [solidColor] instead.
ui.Shader? cssGradientShader(
  CssGradient gradient,
  Rect rect, {
  void Function(Color color)? solidColor,
}) {
  final geometry = cssGradientGeometry(gradient, rect);
  if (geometry == null) return null;
  if (geometry.solid != null) {
    solidColor?.call(geometry.solid!);
    return null;
  }
  final stops = premultipliedStops(geometry.stops);
  final colors = [for (final stop in stops) stop.color];
  final offsets = [for (final stop in stops) stop.offset.clamp(0.0, 1.0)];
  final tileMode = geometry.repeating
      ? ui.TileMode.repeated
      : ui.TileMode.clamp;
  switch (geometry.kind) {
    case CssGradientKind.linear:
      return ui.Gradient.linear(
        geometry.start,
        geometry.end,
        colors,
        offsets,
        tileMode,
      );
    case CssGradientKind.radial:
      final from = geometry.start.dx;
      final to = geometry.end.dx;
      final matrix = geometry.radiusY == geometry.radiusX
          ? null
          : _scaleAbout(
              geometry.center,
              1,
              geometry.radiusY / geometry.radiusX,
            );
      if (from > 0) {
        return ui.Gradient.radial(
          geometry.center,
          to,
          colors,
          offsets,
          tileMode,
          matrix,
          geometry.center,
          from,
        );
      }
      return ui.Gradient.radial(
        geometry.center,
        to,
        colors,
        offsets,
        tileMode,
        matrix,
      );
    case CssGradientKind.conic:
      // Skia's sweep starts at 3 o'clock; CSS at 12 o'clock.
      final from = geometry.start.dx * 2 * math.pi;
      final to = geometry.end.dx * 2 * math.pi;
      return ui.Gradient.sweep(
        geometry.center,
        colors,
        offsets,
        tileMode,
        from,
        to,
        _rotateAbout(
          geometry.center,
          (geometry.startAngle - 90) * math.pi / 180,
        ),
      );
  }
}

Float64List _scaleAbout(Offset center, double sx, double sy) {
  final m = Matrix4.identity()
    ..translateByDouble(center.dx, center.dy, 0, 1)
    ..scaleByDouble(sx, sy, 1, 1)
    ..translateByDouble(-center.dx, -center.dy, 0, 1);
  return m.storage;
}

Float64List _rotateAbout(Offset center, double radians) {
  final m = Matrix4.identity()
    ..translateByDouble(center.dx, center.dy, 0, 1)
    ..rotateZ(radians)
    ..translateByDouble(-center.dx, -center.dy, 0, 1);
  return m.storage;
}

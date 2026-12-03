/// Paints CSS borders of every style the way Chrome does: solid bands with
/// diagonal joins between differently coloured sides, the shaded 3D styles
/// (inset, outset, groove, ridge), double lines, and dashes and dots that
/// stay inside the border box.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../css/html_style.dart';
import 'box_geometry.dart';

/// One side as painted: [width] px of [style] in [color].
class _Side {
  const _Side(this.width, this.style, this.color);

  final double width;
  final CssBorderStyle style;
  final Color color;

  bool get visible => width > 0 && !style.isNone && color.a > 0;

  bool get banded =>
      style.paintsSolid ||
      (style == CssBorderStyle.doubleLine && width < 3) ||
      ((style == CssBorderStyle.dashed || style == CssBorderStyle.dotted) &&
          width < 1);
}

/// Which side of the box.
enum _Edge { top, right, bottom, left }

/// The painted width of [side]: its width, or [hairline] for a hairline.
double cssPaintedBorderWidth(CssBorderSide? side, double hairline) {
  if (side == null || side.style.isNone) return 0;
  if (side.hairline) return hairline;
  return side.width > 0 && side.width.isFinite ? side.width : 0;
}

/// The layout widths of [borders]: what the border takes from the box
/// (a hairline takes nothing).
EdgeInsets cssBorderInsets(CssBorders? borders) {
  double width(CssBorderSide? side) =>
      side == null || side.style.isNone || side.hairline
      ? 0
      : (side.width > 0 && side.width.isFinite ? side.width : 0);
  return EdgeInsets.fromLTRB(
    width(borders?.left),
    width(borders?.top),
    width(borders?.right),
    width(borders?.bottom),
  );
}

/// Chrome's two shades of a 3D border colour: the darker one for the sides
/// in shadow, the lighter one for the lit sides.
///
/// Measured in Chrome 159 (`border: 20px inset <color>`): gray gives
/// rgb(44,44,44) / rgb(212,212,212), black rgb(84,84,84) / rgb(168,168,168)
/// (a colour too close to black is lightened first), white
/// rgb(171,171,171) / white, rgb(236,236,236) keeps its own colour on the
/// lit sides. Alpha is kept.
(Color dark, Color light) cssBorderShades(Color color) {
  int channel(double value) => (value * 255).round().clamp(0, 255);
  final r = channel(color.r), g = channel(color.g), b = channel(color.b);
  final toBlack = r * r + g * g + b * b;
  final toWhite =
      (255 - r) * (255 - r) + (255 - g) * (255 - g) + (255 - b) * (255 - b);
  // Thresholds: the distances of rgb(32,32,32) from black and of
  // rgb(235,235,235) from white.
  if (toBlack <= 3 * 32 * 32) {
    final base = _chromeLight(color);
    return (base, _chromeLight(base));
  }
  return (
    _chromeDark(color),
    toWhite >= 3 * 20 * 20 ? _chromeLight(color) : color,
  );
}

const double _scale = 255.99998; // nextafterf(256, 0)

/// Blink's `Color::Light()`.
Color _chromeLight(Color color) {
  final r = color.r, g = color.g, b = color.b;
  final v = math.max(r, math.max(g, b));
  if (v == 0) {
    return Color.from(
      alpha: color.a,
      red: 0x54 / 255,
      green: 0x54 / 255,
      blue: 0x54 / 255,
    );
  }
  final multiplier = math.min(1.0, v + 0.33) / v;
  double c(double x) => (multiplier * x * _scale).floor().clamp(0, 255) / 255;
  return Color.from(alpha: color.a, red: c(r), green: c(g), blue: c(b));
}

/// Blink's `Color::Dark()`.
Color _chromeDark(Color color) {
  final r = color.r, g = color.g, b = color.b;
  if (r >= 1 && g >= 1 && b >= 1) {
    return Color.from(
      alpha: color.a,
      red: 0xab / 255,
      green: 0xab / 255,
      blue: 0xab / 255,
    );
  }
  final v = math.max(r, math.max(g, b));
  final multiplier = v == 0 ? 0.0 : math.max(0.0, (v - 0.33) / v);
  double c(double x) => (multiplier * x * _scale).floor().clamp(0, 255) / 255;
  return Color.from(alpha: color.a, red: c(r), green: c(g), blue: c(b));
}

/// The colour [style] paints on [edge] with [color]: the shade of a 3D
/// style, [color] otherwise. For `groove` and `ridge`, [outerHalf] picks
/// the outer or inner half.
Color _shade(
  Color color,
  CssBorderStyle style,
  _Edge edge, {
  bool outerHalf = true,
}) {
  final insetLike = switch (style) {
    CssBorderStyle.inset => true,
    CssBorderStyle.outset => false,
    CssBorderStyle.groove => outerHalf,
    CssBorderStyle.ridge => !outerHalf,
    _ => null,
  };
  if (insetLike == null) return color;
  final topLeft = edge == _Edge.top || edge == _Edge.left;
  final (dark, light) = cssBorderShades(color);
  return topLeft == insetLike ? dark : light;
}

/// Paints [borders] inside the border box [outer] (with its radii).
/// [hairline] is the painted width of a hairline side (one device pixel).
void paintCssBorders(
  Canvas canvas,
  RRect outer,
  CssBorders borders, {
  double hairline = 1,
}) {
  _Side side(CssBorderSide? side) => side == null
      ? const _Side(0, CssBorderStyle.none, Color(0x00000000))
      : _Side(cssPaintedBorderWidth(side, hairline), side.style, side.color);
  final sides = {
    _Edge.top: side(borders.top),
    _Edge.right: side(borders.right),
    _Edge.bottom: side(borders.bottom),
    _Edge.left: side(borders.left),
  };
  if (!sides.values.any((side) => side.visible)) return;
  final widths = EdgeInsets.fromLTRB(
    sides[_Edge.left]!.visible ? sides[_Edge.left]!.width : 0,
    sides[_Edge.top]!.visible ? sides[_Edge.top]!.width : 0,
    sides[_Edge.right]!.visible ? sides[_Edge.right]!.width : 0,
    sides[_Edge.bottom]!.visible ? sides[_Edge.bottom]!.width : 0,
  );
  final inner = deflateRRect(outer, widths);

  // One pass when every side is the same solid band.
  final first = sides[_Edge.top]!;
  final uniform = sides.values.every(
    (side) =>
        side.visible &&
        side.width == first.width &&
        side.style == first.style &&
        side.color == first.color,
  );
  if (uniform && first.style == CssBorderStyle.solid) {
    canvas.drawDRRect(outer, inner, Paint()..color = first.color);
    return;
  }
  if (uniform &&
      (first.style == CssBorderStyle.dashed ||
          first.style == CssBorderStyle.dotted) &&
      !first.banded) {
    if (isRectangular(outer)) {
      // Square corners: each side on its own from corner to corner, with a
      // dash or dot at both corners, as Chrome draws them.
      for (final edge in _Edge.values) {
        _paintPatternedSide(canvas, outer.outerRect, edge, first);
      }
      return;
    }
    _paintPatternedRing(canvas, outer, first);
    return;
  }

  for (final MapEntry(key: edge, value: side) in sides.entries) {
    if (!side.visible) continue;
    canvas.save();
    canvas.clipPath(_wedge(outer.outerRect, widths, edge));
    _paintSide(canvas, outer, inner, widths, edge, side);
    canvas.restore();
  }
}

/// The area of [edge]'s side: from its outer edge to the diagonal joins
/// with the neighbouring sides (the lines from each outer corner through
/// the inner corner), up to the middle of the box.
Path _wedge(Rect rect, EdgeInsets widths, _Edge edge) {
  final center = rect.center;
  Offset join(Offset corner, Offset direction) {
    // Follow the join line until it reaches a centre line of the box.
    var s = double.infinity;
    if (direction.dy != 0) {
      s = math.min(s, (center.dy - corner.dy) / direction.dy);
    }
    if (direction.dx != 0) {
      s = math.min(s, (center.dx - corner.dx) / direction.dx);
    }
    if (!s.isFinite || s < 0) return corner;
    return corner + direction * s;
  }

  final tl = rect.topLeft, tr = rect.topRight;
  final br = rect.bottomRight, bl = rect.bottomLeft;
  final dTL = Offset(widths.left, widths.top);
  final dTR = Offset(-widths.right, widths.top);
  final dBR = Offset(-widths.right, -widths.bottom);
  final dBL = Offset(widths.left, -widths.bottom);
  final (a, b, da, db) = switch (edge) {
    _Edge.top => (tl, tr, dTL, dTR),
    _Edge.right => (tr, br, dTR, dBR),
    _Edge.bottom => (br, bl, dBR, dBL),
    _Edge.left => (bl, tl, dBL, dTL),
  };
  final ja = join(a, da), jb = join(b, db);
  // The sides are painted in order (top, right, bottom, left), each
  // clipped with anti-aliasing. Where two sides share a diagonal, the
  // side painted first reaches 1px past it, so the second one's
  // anti-aliased edge blends over that side instead of leaving a light
  // seam on the diagonal.
  Offset across(Offset corner, Offset join, Offset towards) {
    final along = join - corner;
    final length = along.distance;
    if (length <= 0) return Offset.zero;
    var normal = Offset(-along.dy, along.dx) / length;
    final inside = towards - corner;
    if (normal.dx * inside.dx + normal.dy * inside.dy > 0) normal = -normal;
    return normal;
  }

  final (extendA, extendB) = switch (edge) {
    _Edge.top => (true, true),
    _Edge.right => (false, true),
    _Edge.bottom => (false, true),
    _Edge.left => (false, false),
  };
  final path = Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy);
  if (extendB) {
    final shift = across(b, jb, a);
    final b2 = b + shift, jb2 = jb + shift;
    path
      ..lineTo(b2.dx, b2.dy)
      ..lineTo(jb2.dx, jb2.dy);
  } else {
    path.lineTo(jb.dx, jb.dy);
  }
  path.lineTo(center.dx, center.dy);
  if (extendA) {
    final shift = across(a, ja, b);
    final ja2 = ja + shift, a2 = a + shift;
    path
      ..lineTo(ja2.dx, ja2.dy)
      ..lineTo(a2.dx, a2.dy);
  } else {
    path.lineTo(ja.dx, ja.dy);
  }
  return path..close();
}

void _paintSide(
  Canvas canvas,
  RRect outer,
  RRect inner,
  EdgeInsets widths,
  _Edge edge,
  _Side side,
) {
  final style = side.style;
  if (side.banded) {
    if (style == CssBorderStyle.groove || style == CssBorderStyle.ridge) {
      // Chrome splits a band of a whole width at ceil(width / 2) from its
      // top or left edge on every side: a 3px groove is 2px outer + 1px
      // inner at the top and left, 2px inner + 1px outer at the bottom
      // and right.
      double half(double width) => width == width.roundToDouble()
          ? (width / 2).ceilToDouble()
          : width / 2;
      final middle = deflateRRect(
        outer,
        EdgeInsets.fromLTRB(
          half(widths.left),
          half(widths.top),
          widths.right - half(widths.right),
          widths.bottom - half(widths.bottom),
        ),
      );
      canvas.drawDRRect(
        outer,
        middle,
        Paint()..color = _shade(side.color, style, edge),
      );
      canvas.drawDRRect(
        middle,
        inner,
        Paint()..color = _shade(side.color, style, edge, outerHalf: false),
      );
      return;
    }
    canvas.drawDRRect(
      outer,
      inner,
      Paint()..color = _shade(side.color, style, edge),
    );
    return;
  }
  if (style == CssBorderStyle.doubleLine) {
    // Two lines of (width + 1) / 3 whole px each, the rest a gap: 7px is
    // 2 + 3 + 2 in Chrome.
    double line(double width) =>
        width >= 3 ? ((width + 1) / 3).floorToDouble() : width / 3;
    final lines = EdgeInsets.fromLTRB(
      line(widths.left),
      line(widths.top),
      line(widths.right),
      line(widths.bottom),
    );
    final paint = Paint()..color = side.color;
    canvas.drawDRRect(outer, deflateRRect(outer, lines), paint);
    canvas.drawDRRect(deflateRRect(outer, widths - lines), inner, paint);
    return;
  }
  if (!isRectangular(outer)) {
    // A rounded box: the side's dashes or dots follow the rounded ring
    // (the wedge keeps this side's part of it), inside the border box.
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(outer)
        ..addRRect(inner),
    );
    _paintPatternedRing(canvas, outer, side);
    canvas.restore();
    return;
  }
  _paintPatternedSide(canvas, outer.outerRect, edge, side);
}

/// The dashes or dots of [edge]'s side of [rect], along the side's centre
/// line from corner to corner.
void _paintPatternedSide(Canvas canvas, Rect rect, _Edge edge, _Side side) {
  final w = side.width;
  final (start, end) = switch (edge) {
    _Edge.top => (
      Offset(rect.left, rect.top + w / 2),
      Offset(rect.right, rect.top + w / 2),
    ),
    _Edge.right => (
      Offset(rect.right - w / 2, rect.top),
      Offset(rect.right - w / 2, rect.bottom),
    ),
    _Edge.bottom => (
      Offset(rect.right, rect.bottom - w / 2),
      Offset(rect.left, rect.bottom - w / 2),
    ),
    _Edge.left => (
      Offset(rect.left + w / 2, rect.bottom),
      Offset(rect.left + w / 2, rect.top),
    ),
  };
  _paintPatternedLine(canvas, start, end, side);
}

/// Chrome's dash and gap for a side of [width]: dashes 3w with 2w gaps
/// below 3px, 2w with w gaps from 3px; dots of w with w gaps.
(double dash, double gap) _pattern(_Side side) {
  final w = side.width;
  if (side.style == CssBorderStyle.dotted) return (w, w);
  return w >= 3 ? (2 * w, w) : (3 * w, 2 * w);
}

/// The gap that fits whole dashes into [length], starting and (on an open
/// line) ending with a dash: Blink's `StrokeData::SelectBestDashGap`.
double selectCssDashGap(
  double length,
  double dash,
  double gap, {
  bool closed = false,
}) {
  final minDashes = ((length + gap) / (dash + gap)).floorToDouble();
  final maxDashes = minDashes + 1;
  final minGaps = closed ? minDashes : minDashes - 1;
  final maxGaps = closed ? maxDashes : maxDashes - 1;
  final minGap = minGaps <= 0 ? gap : (length - minDashes * dash) / minGaps;
  final maxGap = maxGaps <= 0 ? gap : (length - maxDashes * dash) / maxGaps;
  return maxGap <= 0 || (minGap - gap).abs() < (maxGap - gap).abs()
      ? minGap
      : maxGap;
}

void _paintPatternedLine(Canvas canvas, Offset start, Offset end, _Side side) {
  final length = (end - start).distance;
  if (length <= 0) return;
  final (dash, preferredGap) = _pattern(side);
  if (length <= dash) {
    _drawDash(canvas, start, end, side);
    return;
  }
  final direction = (end - start) / length;
  // Square dots and dashes on a line along whole pixels (thin borders of a
  // pixel-aligned box): whole-pixel steps keep them crisp; fractional ones
  // blur a 1px dotted border into a flat grey line.
  final aligned =
      (side.style == CssBorderStyle.dashed || side.width < 3) &&
      (direction.dx == 0 || direction.dy == 0) &&
      _whole(direction.dx == 0 ? start.dy : start.dx) &&
      _whole(length);
  if (aligned && side.style == CssBorderStyle.dotted && side.width == 1) {
    // Chrome's 1px dots: on every other pixel from the second, counted
    // from the top or left corner, and on both corner pixels.
    final reversed = direction.dx < 0 || direction.dy < 0;
    final from = reversed ? end : start;
    final step = reversed ? -direction : direction;
    final count = length.round();
    for (var i = 0; i < count; i++) {
      if (i.isOdd || i == 0 || i == count - 1) {
        _drawDash(
          canvas,
          from + step * i.toDouble(),
          from + step * (i + 1.0),
          side,
        );
      }
    }
    return;
  }
  final gap = math.max(0.0, selectCssDashGap(length, dash, preferredGap));
  for (var at = 0.0; at < length - 1e-6; at += dash + gap) {
    var from = at;
    var to = math.min(at + dash, length);
    if (aligned) {
      from = from.roundToDouble();
      to = math.min(math.max(to.roundToDouble(), from + 1), length);
    }
    _drawDash(canvas, start + direction * from, start + direction * to, side);
    if (dash + gap <= 0) break;
  }
}

bool _whole(double value) => (value - value.roundToDouble()).abs() < 1e-6;

void _drawDash(Canvas canvas, Offset from, Offset to, _Side side) {
  final w = side.width;
  final paint = Paint()..color = side.color;
  if (side.style == CssBorderStyle.dotted && w >= 3) {
    // Round dots (Chrome draws square dots below 3px).
    canvas.drawCircle((from + to) / 2, w / 2, paint);
    return;
  }
  paint
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.butt;
  canvas.drawLine(from, to, paint);
}

/// A uniform dashed or dotted border along the (rounded) ring's centre.
void _paintPatternedRing(Canvas canvas, RRect outer, _Side side) {
  final w = side.width;
  final centre = deflateRRect(outer, EdgeInsets.all(w / 2));
  if (centre.width <= 0 || centre.height <= 0) return;
  final path = Path()..addRRect(centre);
  final (dash, preferredGap) = _pattern(side);
  for (final metric in path.computeMetrics()) {
    final length = metric.length;
    final gap = math.max(
      0.0,
      selectCssDashGap(length, dash, preferredGap, closed: true),
    );
    final paint = Paint()..color = side.color;
    for (var at = 0.0; at < length - 1e-6; at += dash + gap) {
      if (side.style == CssBorderStyle.dotted && w >= 3) {
        final tangent = metric.getTangentForOffset(
          math.min(at + dash / 2, length),
        );
        if (tangent != null) canvas.drawCircle(tangent.position, w / 2, paint);
      } else {
        canvas.drawPath(
          metric.extractPath(at, math.min(at + dash, length)),
          Paint()
            ..color = side.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..strokeCap = StrokeCap.butt,
        );
      }
      if (dash + gap <= 0) break;
    }
  }
}

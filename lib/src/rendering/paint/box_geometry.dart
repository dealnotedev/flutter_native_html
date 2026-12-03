/// The CSS box shapes decorations paint into: the border box with its
/// (possibly elliptical, per-corner) radii, and the padding and content
/// boxes inside it, whose radii shrink by the insets.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// The border box [rect] with [radius], its overlapping radii scaled down
/// together as CSS Backgrounds 3 (5.5) requires.
RRect cssOuterRRect(Rect rect, BorderRadius? radius) {
  if (radius == null) return RRect.fromRectAndRadius(rect, Radius.zero);
  return radius.toRRect(rect).scaleRadii();
}

/// [outer] shrunk by [insets]: the inner edge of a border (the padding box),
/// each corner radius reduced by the adjacent insets and never negative.
RRect deflateRRect(RRect outer, EdgeInsets insets) {
  final left = outer.left + insets.left;
  final top = outer.top + insets.top;
  final right = math.max(left, outer.right - insets.right);
  final bottom = math.max(top, outer.bottom - insets.bottom);
  Radius shrink(Radius radius, double dx, double dy) =>
      Radius.elliptical(math.max(0, radius.x - dx), math.max(0, radius.y - dy));
  return RRect.fromLTRBAndCorners(
    left,
    top,
    right,
    bottom,
    topLeft: shrink(outer.tlRadius, insets.left, insets.top),
    topRight: shrink(outer.trRadius, insets.right, insets.top),
    bottomRight: shrink(outer.brRadius, insets.right, insets.bottom),
    bottomLeft: shrink(outer.blRadius, insets.left, insets.bottom),
  );
}

/// [shape] grown by [spread] px on every side (shrunk when negative), with
/// the corner radii a box shadow's spread gives (CSS Backgrounds 3, 7.1.1):
/// a radius below the spread grows by less, so a square corner stays
/// square. Null when the shape vanishes.
RRect? spreadRRect(RRect shape, double spread) {
  if (spread == 0) return shape;
  final rect = shape.outerRect.inflate(spread);
  if (rect.width <= 0 || rect.height <= 0) return null;
  double grow(double radius) {
    if (radius <= 0) return 0;
    if (spread < 0) return math.max(0, radius + spread);
    if (radius >= spread) return radius + spread;
    final ratio = radius / spread;
    return radius + spread * (1 + math.pow(ratio - 1, 3));
  }

  Radius corner(Radius radius) =>
      Radius.elliptical(grow(radius.x), grow(radius.y));
  return RRect.fromRectAndCorners(
    rect,
    topLeft: corner(shape.tlRadius),
    topRight: corner(shape.trRadius),
    bottomRight: corner(shape.brRadius),
    bottomLeft: corner(shape.blRadius),
  ).scaleRadii();
}

/// Whether [shape] has no rounded corner.
bool isRectangular(RRect shape) =>
    shape.tlRadius == Radius.zero &&
    shape.trRadius == Radius.zero &&
    shape.brRadius == Radius.zero &&
    shape.blRadius == Radius.zero;

/// Clips [canvas] to [shape] (a plain rectangle clip when it has no radii).
void clipToShape(Canvas canvas, RRect shape) {
  if (isRectangular(shape)) {
    canvas.clipRect(shape.outerRect);
  } else {
    canvas.clipRRect(shape);
  }
}

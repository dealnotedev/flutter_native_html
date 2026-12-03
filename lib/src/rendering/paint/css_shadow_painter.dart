/// Paints CSS box shadows: outer shadows outside the border box (never
/// under it, as in Chrome), inner shadows inside the padding box, both
/// following the border radius, blurred with a standard deviation of half
/// the blur radius.
library;

import 'package:flutter/painting.dart';

import '../../css/css_background_values.dart';
import 'box_geometry.dart';

/// Paints the outer shadows of [shadows] around [borderBox], last shadow
/// first so the first one is on top.
void paintOuterShadows(
  Canvas canvas,
  RRect borderBox,
  List<CssBoxShadow> shadows,
) {
  for (final shadow in shadows.reversed) {
    if (shadow.inset || shadow.color.a == 0) continue;
    final shape = spreadRRect(borderBox.shift(shadow.offset), shadow.spread);
    if (shape == null) continue;
    final reach = shadow.blur * 1.5 + 1;
    final bounds = shape.outerRect
        .inflate(reach)
        .expandToInclude(borderBox.outerRect.inflate(1));
    canvas.save();
    // The shadow shows only outside the border box, even under a
    // transparent background.
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(bounds)
        ..addRRect(borderBox),
    );
    canvas.drawRRect(shape, _shadowPaint(shadow));
    canvas.restore();
  }
}

/// Paints the inner (`inset`) shadows of [shadows] inside [paddingBox],
/// last shadow first.
void paintInsetShadows(
  Canvas canvas,
  RRect paddingBox,
  List<CssBoxShadow> shadows,
) {
  if (paddingBox.width <= 0 || paddingBox.height <= 0) return;
  for (final shadow in shadows.reversed) {
    if (!shadow.inset || shadow.color.a == 0) continue;
    final hole = spreadRRect(paddingBox.shift(shadow.offset), -shadow.spread);
    final reach =
        shadow.blur * 1.5 + shadow.offset.distance + shadow.spread.abs() + 1;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(paddingBox.outerRect.inflate(reach));
    if (hole != null) path.addRRect(hole);
    canvas.save();
    clipToShape(canvas, paddingBox);
    canvas.drawPath(path, _shadowPaint(shadow));
    canvas.restore();
  }
}

/// The largest blur standard deviation painted (a 1000px blur radius).
const double _maxSigma = 500;

Paint _shadowPaint(CssBoxShadow shadow) {
  final paint = Paint()..color = shadow.color;
  if (shadow.blur > 0) {
    // CSS: a Gaussian blur with a standard deviation of half the blur
    // radius (Chrome's 20px blur measures sigma 10).
    // Bounded so an absurd blur cannot make the blur pass unbounded.
    paint.maskFilter = MaskFilter.blur(
      BlurStyle.normal,
      (shadow.blur / 2).clamp(0.0, _maxSigma),
    );
  }
  return paint;
}

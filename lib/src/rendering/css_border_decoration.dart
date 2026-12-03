import 'package:flutter/painting.dart';

import '../css/html_style.dart';

/// Whether [borders] need the CSS border painter rather than a Flutter
/// [Border]: a visible side that is not solid (dashed, dotted, double or a
/// shaded 3D style), or, with a [radius], sides Flutter cannot round
/// (different colours, or a visible side next to a missing one).
bool cssBordersNeedPainter(CssBorders? borders, {BorderRadius? radius}) {
  if (borders == null) return false;
  final sides = [borders.top, borders.right, borders.bottom, borders.left];
  bool visible(CssBorderSide? side) =>
      side != null &&
      !side.style.isNone &&
      (side.hairline || side.width > 0) &&
      side.color.a > 0;
  if (sides.any(
    (side) => visible(side) && side!.style != CssBorderStyle.solid,
  )) {
    return true;
  }
  // Neighbouring sides of different colours meet on a diagonal, which
  // Flutter's border painter draws with a light anti-aliased seam.
  for (var i = 0; i < 4; i++) {
    final side = sides[i], next = sides[(i + 1) % 4];
    if (visible(side) && visible(next) && side!.color != next!.color) {
      return true;
    }
  }
  if (radius == null) return false;
  final border = borders.toBorder();
  if (border == null || border.isUniform) return false;
  final solid = [
    border.top,
    border.right,
    border.bottom,
    border.left,
  ].where((side) => side.style == BorderStyle.solid);
  return !(solid.every((side) => side.width > 0) &&
      solid.map((side) => side.color).toSet().length == 1);
}

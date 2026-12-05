import 'package:flutter/rendering.dart';

/// Selects the innermost block wide enough to be a useful reading target.
Rect? htmlZoomDoubleTapTarget(RenderBox child, Offset globalPoint) {
  if (!child.hasSize || child.size.width <= 0) return null;
  final hit = BoxHitTestResult();
  child.hitTest(hit, position: child.globalToLocal(globalPoint));
  for (final entry in hit.path) {
    final target = entry.target;
    if (target is! RenderBox || target is RenderParagraph || !target.hasSize) {
      continue;
    }
    final bounds = MatrixUtils.transformRect(
      target.getTransformTo(child),
      Offset.zero & target.size,
    );
    if (bounds.width >= child.size.width * 0.3 &&
        bounds.width <= child.size.width * 0.9) {
      return bounds;
    }
  }
  return null;
}

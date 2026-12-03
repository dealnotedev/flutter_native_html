import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The constraints a table row (or a CSS flex line) gives a cell it stretches
/// to [height] at [width].
///
/// The cell is at least [height] tall, and its content sees (about) [height]
/// as its maximum height, so percentage heights inside the cell resolve
/// against the row, as in browsers. The constraints are deliberately not
/// tight: a tightly constrained child is a relayout boundary, and a cell whose
/// content changes size later (an image decoding after the first frame) must
/// still make its row lay out again, even from an empty, zero-height row. The
/// maximum height is therefore a hair (a millionth of a pixel per 1000px)
/// above [height]; content that fills it overlaps the next row by that much,
/// which no display can show.
BoxConstraints stretchedCellConstraints(double width, double height) {
  final slack = math.max(1e-6, height * 1e-9);
  return BoxConstraints(
    minWidth: width,
    maxWidth: width,
    minHeight: height,
    maxHeight: height + slack,
  );
}

/// Fills the offered width when it is bounded, like
/// `SizedBox(width: double.infinity)`, and otherwise lets the child size
/// itself.
///
/// `SizedBox(width: double.infinity)` throws "BoxConstraints forces an
/// infinite width" when a table is laid out without a width bound (for
/// example inside a horizontal scroll view).
class FillWidth extends SingleChildRenderObjectWidget {
  /// Creates a box that fills a bounded width.
  const FillWidth({super.key, super.child});

  @override
  RenderFillWidth createRenderObject(BuildContext context) => RenderFillWidth();
}

/// The render object behind [FillWidth].
class RenderFillWidth extends RenderProxyBox {
  /// Creates the render object; see [FillWidth].
  RenderFillWidth({RenderBox? child}) : super(child);

  static BoxConstraints _childConstraints(BoxConstraints constraints) =>
      constraints.hasBoundedWidth
      ? constraints.tighten(width: constraints.maxWidth)
      : constraints;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    final childConstraints = _childConstraints(constraints);
    if (child == null) return childConstraints.smallest;
    return child.getDryLayout(childConstraints);
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    final childConstraints = _childConstraints(constraints);
    if (child == null) {
      size = childConstraints.smallest;
      return;
    }
    child.layout(childConstraints, parentUsesSize: true);
    size = child.size;
  }
}

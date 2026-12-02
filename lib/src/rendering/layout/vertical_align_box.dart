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

/// Places table-cell content inside a box that its row stretches, without
/// laying the content out once more for every stretch.
///
/// Browsers stretch every cell of a table row to the row's height and then
/// position the cell's content by `vertical-align`. A table that first
/// measures its row and then stretches the cells lays each cell out twice,
/// first with an unbounded and then with a bounded height. With Flutter's
/// [Align] both layouts reach the content, and a nested table inside that
/// content repeats the doubling at each level, which made layout cost grow as
/// 2^depth.
///
/// This box behaves like an [Align] without size factors (the content gets
/// the incoming constraints loosened, and the full width when [fillWidth] is
/// set), but it remembers the size its content measured with an unbounded
/// height. When a parent measures the box again with an unbounded height while
/// nothing inside it has changed, the box reports that size without laying the
/// content out. The stretch that follows gives the content the same bounded
/// constraints as before, so the content is not laid out at all.
///
/// A parent that lays this box out with an unbounded height must therefore
/// always lay it out once more with its final, bounded height (as
/// [RenderTable] does for `TableCellVerticalAlignment.intrinsicHeight` cells,
/// and as this package's spanning table and proportional row do), or only
/// ever with unbounded heights.
class VerticalAlignBox extends SingleChildRenderObjectWidget {
  /// Creates a box that aligns [child] by [alignment] inside the space a
  /// parent row gives it.
  const VerticalAlignBox({
    super.key,
    this.alignment = Alignment.topLeft,
    this.fillWidth = false,
    super.child,
  });

  /// Where the child sits when the box is wider or taller than the child.
  /// The x component follows `text-align`, the y component `vertical-align`.
  final Alignment alignment;

  /// Whether the child is given the box's whole (bounded) width instead of
  /// a loose width it may shrink below.
  final bool fillWidth;

  @override
  RenderVerticalAlignBox createRenderObject(BuildContext context) =>
      RenderVerticalAlignBox(alignment: alignment, fillWidth: fillWidth);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderVerticalAlignBox renderObject,
  ) {
    renderObject
      ..alignment = alignment
      ..fillWidth = fillWidth;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<Alignment>('alignment', alignment))
      ..add(FlagProperty('fillWidth', value: fillWidth, ifTrue: 'fill width'));
  }
}

/// The render object behind [VerticalAlignBox].
class RenderVerticalAlignBox extends RenderShiftedBox {
  /// Creates the render object; see [VerticalAlignBox].
  RenderVerticalAlignBox({
    this._alignment = Alignment.topLeft,
    this._fillWidth = false,
    RenderBox? child,
  }) : super(child);

  /// See [VerticalAlignBox.alignment].
  Alignment get alignment => _alignment;
  Alignment _alignment;
  set alignment(Alignment value) {
    if (value == _alignment) return;
    _alignment = value;
    markNeedsLayout();
  }

  /// See [VerticalAlignBox.fillWidth].
  bool get fillWidth => _fillWidth;
  bool _fillWidth;
  set fillWidth(bool value) {
    if (value == _fillWidth) return;
    _fillWidth = value;
    markNeedsLayout();
  }

  /// Whether the child (or a property) may have changed since the last
  /// layout. While false, a measurement for unchanged constraints is reused.
  bool _mayHaveChanged = true;
  BoxConstraints? _measuredConstraints;
  Size? _measuredChildSize;

  @override
  void markNeedsLayout() {
    _mayHaveChanged = true;
    super.markNeedsLayout();
  }

  /// Constraints for the child: the incoming ones loosened, with the whole
  /// width when [fillWidth] is set and the width is bounded.
  BoxConstraints childConstraintsFor(BoxConstraints constraints) {
    final loose = constraints.loosen();
    return _fillWidth && constraints.hasBoundedWidth
        ? loose.tighten(width: constraints.maxWidth)
        : loose;
  }

  // The full bounded width, but only as tall as the content or the row's
  // minimum: a stretching parent passes the row height as the minimum and a
  // hair more as the maximum (see [stretchedCellConstraints]).
  Size _sizeFor(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : childSize.width,
          childSize.height,
        ),
      );

  Offset _offsetFor(Size size, Size childSize) {
    // Content larger than the box stays at its top-left corner instead of
    // moving out of the box (a cell grows to its content in CSS).
    final dx = math.max(0.0, size.width - childSize.width);
    final dy = math.max(0.0, size.height - childSize.height);
    return Offset(dx * (_alignment.x + 1) / 2, dy * (_alignment.y + 1) / 2);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _sizeFor(
      constraints,
      child.getDryLayout(childConstraintsFor(constraints)),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    final childConstraints = childConstraintsFor(constraints);
    final result = child.getDryBaseline(childConstraints, baseline);
    if (result == null) return null;
    final childSize = child.getDryLayout(childConstraints);
    return result + _offsetFor(_sizeFor(constraints, childSize), childSize).dy;
  }

  @override
  void performLayout() {
    final child = this.child;
    final reuse = !_mayHaveChanged;
    _mayHaveChanged = false;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final childConstraints = childConstraintsFor(constraints);
    final Size childSize;
    if (constraints.hasBoundedHeight) {
      child.layout(childConstraints, parentUsesSize: true);
      childSize = child.size;
    } else if (reuse &&
        childConstraints == _measuredConstraints &&
        _measuredChildSize != null &&
        // A tightly constrained child is a relayout boundary whose changes
        // never reach this box, so its old measurement cannot be trusted.
        !child.constraints.isTight) {
      // A row measuring this cell again. The child has not changed since it
      // was measured with these constraints; the stretch that follows gives
      // it its current constraints back.
      childSize = _measuredChildSize!;
    } else {
      child.layout(childConstraints, parentUsesSize: true);
      childSize = child.size;
      _measuredConstraints = childConstraints;
      _measuredChildSize = childSize;
    }
    size = _sizeFor(constraints, childSize);
    (child.parentData! as BoxParentData).offset = _offsetFor(size, child.size);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<Alignment>('alignment', _alignment))
      ..add(FlagProperty('fillWidth', value: _fillWidth, ifTrue: 'fill width'));
  }
}

/// The root of a Flutter [Table] cell that the table stretches to its row's
/// height.
///
/// [RenderTable] lays a `TableCellVerticalAlignment.intrinsicHeight` cell out
/// twice: once to measure the row and once at the row height with tight
/// constraints. A tight layout makes the cell a relayout boundary, so when an
/// image inside it decodes after the first frame the cell would re-lay out
/// at the stale row height and the row would never grow or shrink.
///
/// This box passes the row height on as [stretchedCellConstraints] (never as
/// a tight height), so the cell's content keeps reporting changes upwards,
/// and it forwards every change of its own layout to the table (through the
/// boxes [Table] puts around each cell) so the row height follows the
/// content.
class StretchedCellBox extends SingleChildRenderObjectWidget {
  /// Wraps a table cell's [child].
  const StretchedCellBox({super.key, super.child});

  @override
  RenderStretchedCellBox createRenderObject(BuildContext context) =>
      RenderStretchedCellBox();
}

/// The render object behind [StretchedCellBox].
class RenderStretchedCellBox extends RenderProxyBox {
  /// Creates the render object; see [StretchedCellBox].
  RenderStretchedCellBox({RenderBox? child}) : super(child);

  /// The incoming constraints, with a tight height loosened by a hair; see
  /// [stretchedCellConstraints].
  static BoxConstraints childConstraintsFor(BoxConstraints constraints) =>
      constraints.hasTightHeight && constraints.hasBoundedHeight
      ? stretchedCellConstraints(
          constraints.maxWidth,
          constraints.maxHeight,
        ).copyWith(minWidth: constraints.minWidth)
      : constraints;

  /// How many ancestors [markNeedsLayout] looks through for the table.
  static const int _maxTableDistance = 8;

  @override
  void markNeedsLayout() {
    super.markNeedsLayout();
    // The table's row height depends on this cell even though the table's
    // final layout of the cell is tight (a relayout boundary). Without this
    // a change inside the cell would stop here. Flutter's [Table] wraps each
    // cell in its own boxes (cell semantics), and those are tightly laid out
    // relayout boundaries too, so every box up to the table is marked. With
    // intrinsic column widths their cached intrinsics happened to carry the
    // change up; with fixed or percentage columns nothing did.
    RenderObject? node = parent;
    for (var i = 0; node != null && i < _maxTableDistance; i++) {
      node.markNeedsLayout();
      if (node is RenderTable) return;
      node = node.parent;
    }
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return constraints.constrain(
      child.getDryLayout(childConstraintsFor(constraints)),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(childConstraintsFor(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(childConstraintsFor(constraints), parentUsesSize: true);
    size = constraints.constrain(child.size);
  }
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

/// Gives a child that needs a bounded width (a [Row] with flexible cells) its
/// maximum intrinsic width when the incoming width is unbounded, and passes
/// bounded constraints through unchanged.
class BoundedWidth extends SingleChildRenderObjectWidget {
  /// Creates a box that bounds an unbounded width.
  const BoundedWidth({super.key, super.child});

  @override
  RenderBoundedWidth createRenderObject(BuildContext context) =>
      RenderBoundedWidth();
}

/// The render object behind [BoundedWidth].
class RenderBoundedWidth extends RenderProxyBox {
  /// Creates the render object; see [BoundedWidth].
  RenderBoundedWidth({RenderBox? child}) : super(child);

  BoxConstraints _childConstraints(BoxConstraints constraints) {
    if (constraints.hasBoundedWidth) return constraints;
    final child = this.child;
    if (child == null) return constraints;
    return constraints.tighten(
      width: child.getMaxIntrinsicWidth(double.infinity),
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return child.getDryLayout(_childConstraints(constraints));
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = child.size;
  }
}

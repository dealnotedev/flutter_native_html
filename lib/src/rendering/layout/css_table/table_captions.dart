import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../dry_baseline.dart';

/// A table grid with its captions above ([top] of the children) and below
/// it, sized like a CSS table box (CSS Tables 3, Chrome): the box is as wide
/// as the grid, or as the widest caption's min-content width when that is
/// wider (the grid then fills it); the captions wrap within that width.
///
/// A caption's max-content width never widens the table, so a long caption
/// over a narrow auto-width table wraps instead of centring the grid under
/// one long line.
class CssTableWithCaptions extends MultiChildRenderObjectWidget {
  /// Creates the box: [top] captions, the grid, then the bottom captions.
  const CssTableWithCaptions({
    super.key,
    required this.top,
    required super.children,
  });

  /// How many of the children are captions above the grid; the child after
  /// them is the grid.
  final int top;

  @override
  RenderCssTableWithCaptions createRenderObject(BuildContext context) =>
      RenderCssTableWithCaptions(top: top);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssTableWithCaptions renderObject,
  ) {
    renderObject.top = top;
  }
}

/// The render object behind [CssTableWithCaptions].
class RenderCssTableWithCaptions extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MultiChildLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MultiChildLayoutParentData> {
  /// Creates the render object; see [CssTableWithCaptions].
  RenderCssTableWithCaptions({required this._top});

  int _top;

  /// See [CssTableWithCaptions.top].
  int get top => _top;
  set top(int value) {
    if (value == _top) return;
    _top = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MultiChildLayoutParentData) {
      child.parentData = MultiChildLayoutParentData();
    }
  }

  List<RenderBox> get _children {
    final children = <RenderBox>[];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      children.add(child);
    }
    return children;
  }

  RenderBox? get _grid {
    final children = _children;
    return _top < children.length ? children[_top] : null;
  }

  Iterable<RenderBox> get _captions sync* {
    final children = _children;
    for (var i = 0; i < children.length; i++) {
      if (i != _top) yield children[i];
    }
  }

  double _captionMin(double height) => _captions.fold(
    0.0,
    (width, caption) => math.max(width, caption.getMinIntrinsicWidth(height)),
  );

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _grid?.getMinIntrinsicWidth(height) ?? 0,
    _captionMin(double.infinity),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _grid?.getMaxIntrinsicWidth(height) ?? 0,
    _captionMin(double.infinity),
  );

  @override
  double computeMinIntrinsicHeight(double width) => _children.fold(
    0.0,
    (sum, child) => sum + child.getMinIntrinsicHeight(width),
  );

  @override
  double computeMaxIntrinsicHeight(double width) => _children.fold(
    0.0,
    (sum, child) => sum + child.getMaxIntrinsicHeight(width),
  );

  /// The grid's constraints: at least as wide as the widest caption's
  /// min-content width.
  BoxConstraints _gridConstraints(BoxConstraints constraints) {
    final captionMin = math.min(
      _captionMin(double.infinity),
      constraints.maxWidth,
    );
    return BoxConstraints(
      minWidth: math.max(constraints.minWidth, captionMin),
      maxWidth: constraints.maxWidth,
    );
  }

  ({Size size, List<(RenderBox, double)> placements}) _compute(
    BoxConstraints constraints, {
    required bool dry,
  }) {
    final grid = _grid;
    final gridConstraints = _gridConstraints(constraints);
    final gridSize = grid == null
        ? gridConstraints.smallest
        : dry
        ? grid.getDryLayout(gridConstraints)
        : (grid..layout(gridConstraints, parentUsesSize: true)).size;
    final width = constraints.constrainWidth(gridSize.width);
    final captionConstraints = BoxConstraints.tightFor(width: width);
    final placements = <(RenderBox, double)>[];
    var y = 0.0;
    final children = _children;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      placements.add((child, y));
      if (identical(child, grid)) {
        y += gridSize.height;
      } else {
        y += dry
            ? child.getDryLayout(captionConstraints).height
            : (child..layout(captionConstraints, parentUsesSize: true))
                  .size
                  .height;
      }
    }
    return (
      size: constraints.constrain(Size(width, y)),
      placements: placements,
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _compute(constraints, dry: true).size;

  @override
  void performLayout() {
    final result = _compute(constraints, dry: false);
    size = result.size;
    for (final (child, y) in result.placements) {
      (child.parentData! as MultiChildLayoutParentData).offset = Offset(0, y);
    }
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    // A table's baseline is its grid's first row (CSS 2.1 §17.5.3).
    final grid = _grid;
    if (grid == null) return null;
    final result = grid.getDistanceToActualBaseline(baseline);
    if (result == null) return null;
    return result + (grid.parentData! as MultiChildLayoutParentData).offset.dy;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final grid = _grid;
    if (grid == null) return null;
    final result = _compute(constraints, dry: true);
    for (final (child, y) in result.placements) {
      if (!identical(child, grid)) continue;
      final gridBaseline = cssDryBaselineOf(
        grid,
        _gridConstraints(constraints),
        baseline,
      );
      return gridBaseline == null ? null : gridBaseline + y;
    }
    return null;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

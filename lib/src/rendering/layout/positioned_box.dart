import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/css_values.dart' show CssTranslation;

/// Identifies a positioned element's border box inside its layout wrappers.
class CssPositioningReference {
  CssPositioningReference(this.borders);

  final EdgeInsets borders;
}

/// Marks the box before its margins and block alignment are applied.
class CssPositionedBorderBox extends SingleChildRenderObjectWidget {
  const CssPositionedBorderBox({
    super.key,
    required this.reference,
    required super.child,
  });

  final CssPositioningReference reference;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCssPositionedBorderBox(reference);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    final box = renderObject as _RenderCssPositionedBorderBox;
    if (box.reference == reference) return;
    box.reference = reference;
    box.markNeedsLayout();
  }
}

class _RenderCssPositionedBorderBox extends RenderProxyBox {
  _RenderCssPositionedBorderBox(this.reference);

  CssPositioningReference reference;
  // The layer reads this through intervening layout wrappers.
  Size borderSize = Size.zero;

  @override
  void performLayout() {
    super.performLayout();
    borderSize = size;
  }
}

_RenderCssPositionedBorderBox? _positionedBorderBox(
  RenderBox? box,
  CssPositioningReference? ref,
) {
  if (ref == null) return null;
  for (var depth = 0; box != null && depth < 24; depth++) {
    if (box is _RenderCssPositionedBorderBox && box.reference == ref) {
      return box;
    }
    box = switch (box) {
      RenderCssAbsoluteLayer(:final firstChild) => firstChild,
      RenderObjectWithChildMixin<RenderBox>(:final child) => child,
      ContainerRenderObjectMixin<RenderBox, ContainerBoxParentData<RenderBox>>(
        childCount: 1,
        :final firstChild,
      ) =>
        firstChild,
      _ => null,
    };
  }
  return null;
}

/// The `top`, `right`, `bottom` and `left` of a positioned box (CSS
/// Positioned Layout 3), with the font sizes their `em` and `rem` units
/// resolve against. A null side is `auto`.
@immutable
class CssBoxOffsets {
  /// Creates the offsets.
  const CssBoxOffsets({
    this.top,
    this.right,
    this.bottom,
    this.left,
    this.fontSize = 16,
    this.rootFontSize = 16,
    this.translations = const [],
  });

  /// The offsets that are all `auto`.
  static const none = CssBoxOffsets();

  /// The top offset, or null for `auto`.
  final CssLength? top;

  /// The right offset, or null for `auto`.
  final CssLength? right;

  /// The bottom offset, or null for `auto`.
  final CssLength? bottom;

  /// The left offset, or null for `auto`.
  final CssLength? left;

  /// The font size `em` resolves against.
  final double fontSize;

  /// The font size `rem` resolves against.
  final double rootFontSize;

  /// Paint translations, resolved against the element's own border box.
  final List<CssTranslation> translations;

  /// Whether every side is `auto`.
  bool get isNone =>
      top == null && right == null && bottom == null && left == null;

  /// [length] in px; a percentage of [base] (0 when [base] is null).
  double? resolve(CssLength? length, double? base) {
    if (length == null || length.isAuto) return null;
    final value = length.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
      percentBase: base,
      fallback: 0,
    );
    return value != null && value.isFinite ? value : 0;
  }

  Offset translationFor(Size box) {
    var x = 0.0;
    var y = 0.0;
    for (final translation in translations) {
      x += resolve(translation.x, box.width) ?? 0;
      y += resolve(translation.y, box.height) ?? 0;
    }
    return x.isFinite && y.isFinite ? Offset(x, y) : Offset.zero;
  }

  @override
  bool operator ==(Object other) =>
      other is CssBoxOffsets &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left &&
      other.fontSize == fontSize &&
      other.rootFontSize == rootFontSize &&
      listEquals(other.translations, translations);

  @override
  int get hashCode => Object.hash(
    top,
    right,
    bottom,
    left,
    fontSize,
    rootFontSize,
    Object.hashAll(translations),
  );

  @override
  String toString() =>
      'CssBoxOffsets(top: $top, right: $right, bottom: $bottom, '
      'left: $left)';
}

/// A relatively positioned box (`position:relative` or `sticky`): [child]
/// is laid out where it is and drawn, hit and reported to assistive
/// technologies moved by its [offsets], without moving anything else.
///
/// `left` wins over `right` and `top` over `bottom`; percentages of `left`
/// and `right` resolve against the width the box is laid out in, those of
/// `top` and `bottom` count as zero (the containing block's height is not
/// known). [zIndex] orders positioned siblings in a [FloatFlow]-like flow.
class CssRelativePosition extends SingleChildRenderObjectWidget {
  /// Moves [child] by [offsets].
  const CssRelativePosition({
    super.key,
    this.offsets = CssBoxOffsets.none,
    this.zIndex,
    this.reference,
    super.child,
  });

  /// The box's offsets.
  final CssBoxOffsets offsets;

  /// The box's `z-index`, or null for `auto`.
  final int? zIndex;
  final CssPositioningReference? reference;

  @override
  RenderCssRelativePosition createRenderObject(BuildContext context) =>
      RenderCssRelativePosition(
        offsets: offsets,
        zIndex: zIndex,
        reference: reference,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssRelativePosition renderObject,
  ) {
    renderObject
      ..offsets = offsets
      ..reference = reference
      ..zIndex = zIndex;
  }
}

/// The render object of a [CssRelativePosition].
class RenderCssRelativePosition extends RenderProxyBox {
  /// Creates the box.
  RenderCssRelativePosition({
    CssBoxOffsets offsets = CssBoxOffsets.none,
    int? zIndex,
    CssPositioningReference? reference,
    RenderBox? child,
  }) : _offsets = offsets, // ignore: prefer_initializing_formals
       _zIndex = zIndex, // ignore: prefer_initializing_formals
       _reference = reference, // ignore: prefer_initializing_formals
       super(child);

  /// How many of these boxes are attached: without any, no flow searches
  /// its blocks for one ([cssPaintLayerOf]).
  static int _attached = 0;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _attached++;
  }

  @override
  void detach() {
    _attached--;
    super.detach();
  }

  CssBoxOffsets _offsets;

  /// The box's offsets.
  CssBoxOffsets get offsets => _offsets;
  set offsets(CssBoxOffsets value) {
    if (value == _offsets) return;
    _offsets = value;
    markNeedsLayout();
  }

  CssPositioningReference? _reference;
  set reference(CssPositioningReference? value) {
    if (value == _reference) return;
    _reference = value;
    markNeedsLayout();
  }

  int? _zIndex;

  /// The box's `z-index`, or null for `auto`.
  int? get zIndex => _zIndex;
  set zIndex(int? value) {
    if (value == _zIndex) return;
    _zIndex = value;
    // The flow around it orders its children by it.
    parent?.markNeedsLayout();
    markNeedsPaint();
  }

  Offset _delta = Offset.zero;

  /// How far the box is drawn from where it is laid out.
  Offset get delta => _delta;

  @override
  void performLayout() {
    super.performLayout();
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : null;
    final offsets = _offsets;
    final left = offsets.resolve(offsets.left, width);
    final right = offsets.resolve(offsets.right, width);
    final top = offsets.resolve(offsets.top, null);
    final bottom = offsets.resolve(offsets.bottom, null);
    var delta = Offset(
      left ?? (right == null ? 0 : -right),
      top ?? -(bottom ?? 0),
    );
    if (offsets.translations.isNotEmpty) {
      final borderBox = _positionedBorderBox(child, _reference);
      delta += offsets.translationFor(borderBox?.borderSize ?? size);
    }
    _delta = delta.isFinite ? delta : Offset.zero;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset + _delta);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(_delta.dx, _delta.dy, 0, 1);
  }

  // Hit where it is drawn, and where an absolutely positioned box it holds
  // reaches outside it.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!(_delta & size).contains(position)) {
      final layer = _absoluteLayer();
      if (layer == null) return false;
      final at = _delta + _offsetOf(layer);
      final hit = result.addWithPaintOffset(
        offset: at,
        position: position,
        hitTest: (result, transformed) =>
            layer.hitTest(result, position: transformed),
      );
      if (hit) result.add(BoxHitTestEntry(this, position));
      return hit;
    }
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  /// The layer of absolutely positioned boxes this box is the containing
  /// block of, through the single-child boxes of its decoration.
  RenderCssAbsoluteLayer? _absoluteLayer() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 12; depth++) {
      if (node is RenderCssAbsoluteLayer) return node;
      if (node is! RenderObjectWithChildMixin<RenderBox>) return null;
      node = node.child;
    }
    return null;
  }

  /// The offset of [node], a laid-out descendant, in the child's box.
  Offset _offsetOf(RenderObject node) {
    var offset = Offset.zero;
    RenderObject? current = node;
    while (current != null && !identical(current, this)) {
      final data = current.parentData;
      if (data is BoxParentData && !identical(current, child)) {
        offset += data.offset;
      }
      current = current.parent;
    }
    return offset;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: _delta,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<Offset>('delta', _delta))
      ..add(IntProperty('zIndex', _zIndex, ifNull: 'auto'));
  }
}

/// The paint layer of the relatively positioned box [box] is, or wraps in
/// single-child proxies: null for a box that is not positioned, else its
/// `z-index` (0 for `auto`).
int? cssPaintLayerOf(RenderBox box, {bool deep = true}) {
  RenderObject? node = box;
  for (var depth = 0; node != null && depth < 8; depth++) {
    if (node is RenderCssRelativePosition) return node.zIndex ?? 0;
    // A box with an outline: outlines are painted after the content of
    // the boxes around them (CSS 2.1 Appendix E), so an outline shows over
    // the next block or cell.
    if (node is RenderCssOutlineLayer) return 0;
    if (node is! RenderProxyBox) break;
    node = node.child;
  }
  // A plain block (a wrapper `<div>`, a list) holding a positioned box
  // with `z-index` `auto` or above, which paints over the boxes after the
  // block: the block is painted (and hit) with the positioned boxes, which
  // its normal-flow content does not overlap.
  return deep &&
          RenderCssRelativePosition._attached > 0 &&
          _holdsPositioned(box)
      ? 0
      : null;
}

/// Marks a box that draws an outline: the flow it is in paints it after
/// the boxes around it ([cssPaintLayerOf]).
class CssOutlineLayer extends SingleChildRenderObjectWidget {
  /// Marks [child].
  const CssOutlineLayer({super.key, required super.child});

  @override
  RenderCssOutlineLayer createRenderObject(BuildContext context) =>
      RenderCssOutlineLayer();
}

/// The render object of [CssOutlineLayer].
class RenderCssOutlineLayer extends RenderProxyBox {}

/// Hits the relatively positioned boxes inside [box] at [position] (in
/// [box]'s coordinates) where they are drawn outside [box]: a box moved by
/// `top` below its table cell is still hit over the next row.
bool cssHitPositionedOutside(
  RenderBox box,
  BoxHitTestResult result,
  Offset position,
) {
  var budget = 256;
  bool visit(RenderObject node, Offset at, int depth) {
    if (budget-- <= 0 || depth > 24) return false;
    if (node is RenderCssRelativePosition) {
      return result.addWithPaintOffset(
        offset: at,
        position: position,
        hitTest: (result, transformed) =>
            node.hitTest(result, position: transformed),
      );
    }
    var hit = false;
    node.visitChildren((child) {
      if (hit) return;
      final data = child.parentData;
      final offset = data is BoxParentData ? data.offset : Offset.zero;
      hit = visit(child, at + offset, depth + 1);
    });
    return hit;
  }

  var hit = false;
  box.visitChildren((child) {
    if (hit) return;
    final data = child.parentData;
    hit = visit(child, data is BoxParentData ? data.offset : Offset.zero, 1);
  });
  return hit;
}

/// Whether a box of [box]'s subtree, a few levels down, is relatively
/// positioned with a `z-index` of `auto` or above. The search is bounded:
/// a large subtree is not walked on every layout.
bool _holdsPositioned(RenderBox box) {
  var budget = 256;
  bool visit(RenderObject node, int depth) {
    if (budget-- <= 0 || depth > 24) return false;
    if (node is RenderCssRelativePosition) return (node.zIndex ?? 0) >= 0;
    var found = false;
    node.visitChildren((child) {
      if (!found) found = visit(child, depth + 1);
    });
    return found;
  }

  var found = false;
  box.visitChildren((child) {
    if (!found) found = visit(child, 1);
  });
  return found;
}

/// The children of a flow in CSS painting order (CSS 2.1 Appendix E): the
/// positioned ones with a negative `z-index`, the others ([isFloat] ones
/// after the blocks), then the positioned ones with `z-index` `auto` or 0
/// in document order and those with a positive one; within a layer in
/// document order. Null when no child is positioned (document order with
/// floats last).
List<RenderBox>? cssPaintOrder(
  Iterable<RenderBox> children,
  bool Function(RenderBox child) isFloat, {
  bool deep = true,
}) {
  final layered = <(int, int, RenderBox)>[];
  final blocks = <RenderBox>[];
  final floats = <RenderBox>[];
  var index = 0;
  for (final child in children) {
    final layer = cssPaintLayerOf(child, deep: deep);
    if (layer != null) {
      layered.add((layer, index++, child));
    } else if (isFloat(child)) {
      floats.add(child);
    } else {
      blocks.add(child);
    }
  }
  if (layered.isEmpty) return null;
  layered.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
  return [
    for (final (layer, _, child) in layered)
      if (layer < 0) child,
    ...blocks,
    ...floats,
    for (final (layer, _, child) in layered)
      if (layer >= 0) child,
  ];
}

/// A box ([children] first) with the absolutely positioned boxes it is the
/// containing block of (`position:absolute` or `fixed` descendants, each
/// wrapped in a [CssAbsoluteItem]).
///
/// The box is laid out as if they were not there; each of them is placed
/// by its offsets in the box's padding box ([insets] inside the box's
/// edges): `left` and `right` (or its own width) set its width, else it
/// shrinks to its content up to the space left; `top` and `bottom` (or its
/// own height) set its height. It is kept within the box's width (a mail
/// view never scrolls sideways), and one placed entirely outside it (the
/// `left:-9999px` hiding idiom) is not drawn. They are drawn over the box
/// in `z-index` order (a negative one under it), and hit first.
class CssAbsoluteLayer extends MultiChildRenderObjectWidget {
  /// Creates the layer.
  const CssAbsoluteLayer({
    super.key,
    this.insets = EdgeInsets.zero,
    this.reference,
    required super.children,
  });

  /// The padding box's distance from the box's edges (its margins and
  /// borders).
  final EdgeInsets insets;
  final CssPositioningReference? reference;

  @override
  RenderCssAbsoluteLayer createRenderObject(BuildContext context) =>
      RenderCssAbsoluteLayer(insets: insets, reference: reference);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssAbsoluteLayer renderObject,
  ) {
    renderObject
      ..insets = insets
      ..reference = reference;
  }
}

/// Places [child], an absolutely positioned box, in its [CssAbsoluteLayer].
class CssAbsoluteItem extends ParentDataWidget<CssAbsoluteParentData> {
  /// Configures [child].
  const CssAbsoluteItem({
    super.key,
    this.offsets = CssBoxOffsets.none,
    this.fillsWidth = false,
    this.ownWidth = false,
    this.zIndex,
    this.reference,
    required super.child,
  });

  /// The box's offsets.
  final CssBoxOffsets offsets;

  /// Whether the box sizes its own width against the containing block (a
  /// fixed or percentage `width`): it gets the whole width left.
  final bool fillsWidth;

  /// Whether the box has a width of its own (a fixed `width`): it keeps it
  /// whatever the space its offsets leave.
  final bool ownWidth;

  /// The box's `z-index`, or null for `auto`.
  final int? zIndex;
  final CssPositioningReference? reference;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as CssAbsoluteParentData;
    if (data.offsets == offsets &&
        data.fillsWidth == fillsWidth &&
        data.ownWidth == ownWidth &&
        data.reference == reference &&
        data.zIndex == zIndex) {
      return;
    }
    data
      ..offsets = offsets
      ..fillsWidth = fillsWidth
      ..ownWidth = ownWidth
      ..reference = reference
      ..zIndex = zIndex;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => CssAbsoluteLayer;
}

/// The parent data of a [CssAbsoluteLayer]'s children.
class CssAbsoluteParentData extends ContainerBoxParentData<RenderBox> {
  /// The box's offsets; [CssBoxOffsets.none] for the layer's own box.
  CssBoxOffsets offsets = CssBoxOffsets.none;

  /// See [CssAbsoluteItem.fillsWidth].
  bool fillsWidth = false;

  /// See [CssAbsoluteItem.ownWidth].
  bool ownWidth = false;

  /// The box's `z-index`.
  int? zIndex;
  CssPositioningReference? reference;

  /// Whether the box lies entirely outside its containing block and is not
  /// drawn.
  bool hidden = false;
}

/// The render object of a [CssAbsoluteLayer].
class RenderCssAbsoluteLayer extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, CssAbsoluteParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, CssAbsoluteParentData> {
  /// Creates the layer.
  RenderCssAbsoluteLayer({
    EdgeInsets insets = EdgeInsets.zero,
    CssPositioningReference? reference,
  }) : _insets = insets, // ignore: prefer_initializing_formals
       _reference = reference; // ignore: prefer_initializing_formals

  EdgeInsets _insets;
  set insets(EdgeInsets value) {
    if (value == _insets) return;
    _insets = value;
    markNeedsLayout();
  }

  CssPositioningReference? _reference;
  set reference(CssPositioningReference? value) {
    if (value == _reference) return;
    _reference = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! CssAbsoluteParentData) {
      child.parentData = CssAbsoluteParentData();
    }
  }

  CssAbsoluteParentData _data(RenderBox child) =>
      child.parentData! as CssAbsoluteParentData;

  // The positioned boxes in painting order.
  List<RenderBox> _ordered() {
    final boxes = <(int, int, RenderBox)>[];
    var index = 0;
    for (var child = childAfter(firstChild!); child != null;) {
      boxes.add((_data(child).zIndex ?? 0, index++, child));
      child = childAfter(child);
    }
    boxes.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
    return [for (final (_, _, box) in boxes) box];
  }

  @override
  void performLayout() {
    final main = firstChild;
    if (main == null) {
      size = constraints.smallest;
      return;
    }
    main.layout(constraints, parentUsesSize: true);
    size = main.size;
    _data(main).offset = Offset.zero;
    final borderBox = _positionedBorderBox(main, _reference);
    final block = borderBox == null
        ? _insets.deflateRect(Offset.zero & size)
        : _reference!.borders.deflateRect(
            MatrixUtils.transformRect(
              borderBox.getTransformTo(this),
              Offset.zero & borderBox.borderSize,
            ),
          );
    final cbWidth = math.max(0.0, block.width);
    final cbHeight = math.max(0.0, block.height);
    for (var child = childAfter(main); child != null;) {
      final data = _data(child);
      final offsets = data.offsets;
      final left = offsets.resolve(offsets.left, cbWidth);
      final right = offsets.resolve(offsets.right, cbWidth);
      final top = offsets.resolve(offsets.top, cbHeight);
      final bottom = offsets.resolve(offsets.bottom, cbHeight);
      final room = math.max(0.0, cbWidth - (left ?? 0) - (right ?? 0));
      final double width;
      if (data.fillsWidth || (left != null && right != null)) {
        width = room;
      } else if (data.ownWidth) {
        // Its own width, within the containing block's.
        width = math.min(child.getMaxIntrinsicWidth(double.infinity), cbWidth);
      } else {
        // Shrink-to-fit.
        width = math.min(child.getMaxIntrinsicWidth(double.infinity), room);
      }
      final height = top != null && bottom != null
          ? math.max(0.0, cbHeight - top - bottom)
          : null;
      child.layout(
        height == null
            ? BoxConstraints.tightFor(width: width)
            : BoxConstraints.tightFor(width: width, height: height),
        parentUsesSize: true,
      );
      final box = child.size;
      var x = left != null
          ? block.left + left
          : right != null
          ? block.right - right - box.width
          : block.left;
      var y = top != null
          ? block.top + top
          : bottom != null
          ? block.bottom - bottom - box.height
          : block.top;
      if (offsets.translations.isNotEmpty) {
        final borderBox = _positionedBorderBox(child, data.reference);
        final shift = offsets.translationFor(borderBox?.borderSize ?? box);
        x += shift.dx;
        y += shift.dy;
      }
      data.hidden =
          !x.isFinite ||
          !y.isFinite ||
          (box.width > 0 &&
              (x + box.width <= block.left + 0.5 || x >= block.right - 0.5));
      if (!data.hidden) {
        x = x.clamp(0.0, math.max(0.0, size.width - box.width));
      }
      data.offset = data.hidden ? Offset.zero : Offset(x, y);
      child = childAfter(child);
    }
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      firstChild?.getDryLayout(constraints) ?? constraints.smallest;

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => firstChild?.getDryBaseline(constraints, baseline);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      firstChild?.getDistanceToActualBaseline(baseline);

  @override
  double computeMinIntrinsicWidth(double height) =>
      firstChild?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      firstChild?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      firstChild?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      firstChild?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    final main = firstChild;
    if (main == null) return;
    final ordered = _ordered();
    for (final box in ordered) {
      if ((_data(box).zIndex ?? 0) < 0 && !_data(box).hidden) {
        context.paintChild(box, _data(box).offset + offset);
      }
    }
    context.paintChild(main, offset);
    for (final box in ordered) {
      if ((_data(box).zIndex ?? 0) >= 0 && !_data(box).hidden) {
        context.paintChild(box, _data(box).offset + offset);
      }
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_data(child).hidden) {
      transform.setZero();
      return;
    }
    super.applyPaintTransform(child, transform);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (!_data(child).hidden) visitor(child);
    }
  }

  // An absolute box reaching outside the layer is hit where it is drawn.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final main = firstChild;
    if (main == null) return false;
    bool hit(RenderBox box) => result.addWithPaintOffset(
      offset: _data(box).offset,
      position: position,
      hitTest: (result, transformed) =>
          box.hitTest(result, position: transformed),
    );
    final ordered = _ordered().reversed.toList();
    for (final box in ordered) {
      if ((_data(box).zIndex ?? 0) >= 0 && !_data(box).hidden && hit(box)) {
        return true;
      }
    }
    if (size.contains(position) && hit(main)) return true;
    for (final box in ordered) {
      if ((_data(box).zIndex ?? 0) < 0 && !_data(box).hidden && hit(box)) {
        return true;
      }
    }
    return false;
  }
}

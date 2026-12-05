import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The part of a fieldset's top border covered by its legend.
class CssLegendGap {
  double _left = 0;
  double _width = 0;

  /// The segment to leave empty when painting the top border.
  Rect across(Rect bounds, double borderWidth) =>
      Rect.fromLTWH(bounds.left + _left, bounds.top, _width, borderWidth);
}

/// Positions the first legend over the top border, before the fieldset body.
class CssFieldsetContent extends MultiChildRenderObjectWidget {
  CssFieldsetContent({
    super.key,
    required this.gap,
    required this.insets,
    required this.topBorder,
    required this.direction,
    required Widget legend,
    required Widget body,
  }) : super(children: [legend, body]);

  final CssLegendGap gap;
  final EdgeInsets insets;
  final double topBorder;
  final TextDirection direction;

  @override
  RenderBox createRenderObject(BuildContext context) =>
      _RenderFieldsetContent(gap, insets, topBorder, direction);

  @override
  void updateRenderObject(BuildContext context, RenderBox renderObject) {
    (renderObject as _RenderFieldsetContent).update(
      gap,
      insets,
      topBorder,
      direction,
    );
  }
}

class _FieldsetParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFieldsetContent extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FieldsetParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FieldsetParentData> {
  _RenderFieldsetContent(
    this._gap,
    this._insets,
    this._topBorder,
    this._direction,
  );

  CssLegendGap _gap;
  EdgeInsets _insets;
  double _topBorder;
  TextDirection _direction;

  RenderBox get _legend => firstChild!;
  RenderBox get _body => lastChild!;

  void update(
    CssLegendGap gap,
    EdgeInsets insets,
    double topBorder,
    TextDirection direction,
  ) {
    if (identical(_gap, gap) &&
        _insets == insets &&
        _topBorder == topBorder &&
        _direction == direction) {
      return;
    }
    _gap = gap;
    _insets = insets;
    _topBorder = topBorder;
    _direction = direction;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FieldsetParentData) {
      child.parentData = _FieldsetParentData();
    }
  }

  BoxConstraints _legendConstraints(double width) => BoxConstraints.tightFor(
    width: math.min(width, _legend.getMaxIntrinsicWidth(double.infinity)),
  );

  double _legendTop(double height) => _topBorder / 2 - _insets.top - height / 2;

  double _bodyTop(double legendHeight) =>
      math.max(0, _legendTop(legendHeight) + legendHeight);

  BoxConstraints _bodyConstraints(BoxConstraints box, double y) => box.copyWith(
    minHeight: math.max(0, box.minHeight - y),
    maxHeight: math.max(0, box.maxHeight - y),
  );

  @override
  void performLayout() {
    _legend.layout(
      _legendConstraints(constraints.maxWidth),
      parentUsesSize: true,
    );
    final y = _bodyTop(_legend.size.height);
    _body.layout(_bodyConstraints(constraints, y), parentUsesSize: true);
    size = constraints.constrain(
      Size(
        math.max(_legend.size.width, _body.size.width),
        y + _body.size.height,
      ),
    );
    final x = _direction == TextDirection.rtl
        ? size.width - _legend.size.width
        : 0.0;
    (_legend.parentData! as _FieldsetParentData).offset = Offset(
      x,
      _legendTop(_legend.size.height),
    );
    (_body.parentData! as _FieldsetParentData).offset = Offset(0, y);
    _gap
      .._left = x + _insets.left
      .._width = _legend.size.width;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final legend = _legend.getDryLayout(
      _legendConstraints(constraints.maxWidth),
    );
    final y = _bodyTop(legend.height);
    final body = _body.getDryLayout(_bodyConstraints(constraints, y));
    return constraints.constrain(
      Size(math.max(legend.width, body.width), y + body.height),
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _legend.getMinIntrinsicWidth(height),
    _body.getMinIntrinsicWidth(height),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _legend.getMaxIntrinsicWidth(height),
    _body.getMaxIntrinsicWidth(height),
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      _bodyTop(_legend.getMinIntrinsicHeight(width)) +
      _body.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _bodyTop(_legend.getMaxIntrinsicHeight(width)) +
      _body.getMaxIntrinsicHeight(width);

  @override
  void paint(PaintingContext context, Offset offset) {
    context.paintChild(
      _body,
      offset + (_body.parentData! as _FieldsetParentData).offset,
    );
    context.paintChild(
      _legend,
      offset + (_legend.parentData! as _FieldsetParentData).offset,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

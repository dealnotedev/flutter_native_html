import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/list_counter_styles.dart';
import 'dry_baseline.dart';
import 'float_flow.dart';

/// The two children of a [CssListItemBox].
enum CssListItemSlot {
  /// The item's content (its flowed children).
  content,

  /// The outside marker.
  marker,
}

/// The content box of a CSS list item (`display: list-item`) with its
/// outside marker (CSS Lists 3, as Chrome lays it out).
///
/// The content takes the item's whole width, so its text aligns and its
/// blocks stretch as in any block. The [marker] hangs outside it: its
/// inline-end edge touches the content's inline-start edge (the left edge
/// in a left-to-right item, the right edge in a right-to-left one), and its
/// baseline sits on the baseline of the content's first line box, wherever
/// that line is (below a nested block's padding, in a table's first cell,
/// below a tall image). The marker never changes the content's width or
/// height.
///
/// When the content has no line box (an empty item, or one holding only
/// empty blocks or a block image), the marker sits on a line of its own at
/// the top of the content, and the item is at least [emptyLineHeight] tall
/// (Chrome gives an empty list item the line of its marker): its content
/// when it has no blocks, its border box when it has ([blockEdges]).
class CssListItemBox
    extends SlottedMultiChildRenderObjectWidget<CssListItemSlot, RenderBox> {
  /// Lays [content] out with [marker] beside its first line.
  const CssListItemBox({
    super.key,
    required this.content,
    this.marker,
    required this.textDirection,
    required this.emptyLineHeight,
    required this.emptyLineBaseline,
    this.markerHasOwnHeight = false,
    this.markerInset = 0,
    this.blockEdges = 0,
  });

  /// The item's vertical padding and borders, in px, when its content is
  /// blocks (empty `<p>`s, a block image): an item without line boxes is
  /// then at least [emptyLineHeight] tall with them, as Chrome extends the
  /// item's border box (not its content) to the marker's line when it
  /// positions the marker without line boxes. Zero for an item without
  /// blocks, whose marker's line is a line of its content.
  final double blockEdges;

  /// The item's padding and border at the inline start, in px: the marker
  /// hangs outside the item's border box (CSS Lists 3, as Chrome draws
  /// it), not beside the padded content.
  final double markerInset;

  /// The item's content.
  final Widget content;

  /// The outside marker, already including the space between it and the
  /// content; null for an item without a marker that still keeps its line
  /// when empty.
  final Widget? marker;

  /// The item's direction: the marker hangs at the inline start.
  final TextDirection textDirection;

  /// The height of one line of the item's text: the least height of an item
  /// whose content has no line box.
  final double emptyLineHeight;

  /// The distance from the top of that line to its baseline.
  final double emptyLineBaseline;

  /// Whether the marker is as tall as it is drawn in an empty item's line
  /// (an image marker). A text or symbol marker takes the item's
  /// line-height there, like the item's text: a `line-height:0` empty item
  /// has no height (its marker overflows it), as in Chrome.
  final bool markerHasOwnHeight;

  @override
  Iterable<CssListItemSlot> get slots => CssListItemSlot.values;

  @override
  Widget? childForSlot(CssListItemSlot slot) => switch (slot) {
    CssListItemSlot.content => content,
    CssListItemSlot.marker => marker,
  };

  @override
  RenderCssListItem createRenderObject(BuildContext context) =>
      RenderCssListItem(
        textDirection: textDirection,
        emptyLineHeight: emptyLineHeight,
        emptyLineBaseline: emptyLineBaseline,
        markerHasOwnHeight: markerHasOwnHeight,
        markerInset: markerInset,
        blockEdges: blockEdges,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssListItem renderObject,
  ) {
    renderObject
      ..textDirection = textDirection
      ..emptyLineHeight = emptyLineHeight
      ..emptyLineBaseline = emptyLineBaseline
      ..markerHasOwnHeight = markerHasOwnHeight
      ..markerInset = markerInset
      ..blockEdges = blockEdges;
  }
}

/// The render object of [CssListItemBox].
///
/// In a flow with floats its content takes part in the flow like the
/// content of any block ([CssFloatParticipant]): its lines wrap beside the
/// floats before it, its own floats overhang it, and the marker hangs
/// before the first line wherever a float moves that line's start.
class RenderCssListItem extends RenderBox
    with
        SlottedContainerRenderObjectMixin<CssListItemSlot, RenderBox>,
        CssFloatParticipant {
  /// Creates the render object; see [CssListItemBox].
  RenderCssListItem({
    required this._textDirection,
    required this._emptyLineHeight,
    required this._emptyLineBaseline,
    this._markerHasOwnHeight = false,
    this._markerInset = 0,
    this._blockEdges = 0,
  });

  double _blockEdges;

  /// See [CssListItemBox.blockEdges].
  double get blockEdges => _blockEdges;
  set blockEdges(double value) {
    if (value == _blockEdges) return;
    _blockEdges = value;
    markNeedsLayout();
  }

  /// The least height of content without line boxes.
  double get _emptyContentHeight =>
      math.max(0.0, _emptyLineHeight - _blockEdges);

  double _markerInset;

  /// See [CssListItemBox.markerInset].
  double get markerInset => _markerInset;
  set markerInset(double value) {
    if (value == _markerInset) return;
    _markerInset = value;
    markNeedsLayout();
  }

  /// The block of the content that takes part in a flow around floats,
  /// with its offset in the content.
  (CssFloatParticipant, Offset)? get _participant {
    final content = _content;
    return content == null ? null : cssFloatParticipantIn(content);
  }

  @override
  List<CssCarriedFloat> get carriedFloats {
    final participant = _participant?.$1;
    if (participant == null) return const [];
    final carried = participant.carriedFloats;
    if (carried.isEmpty) return const [];
    final at = cssOffsetIn(participant, this);
    return [for (final float in carried) float.shift(at)];
  }

  double _floatOverhang = 0;

  @override
  double get floatOverhang => _floatOverhang;

  double _firstLineStart = 0;

  @override
  double get firstLineStart => _firstLineStart;

  bool _markerHasOwnHeight;

  /// See [CssListItemBox.markerHasOwnHeight].
  bool get markerHasOwnHeight => _markerHasOwnHeight;
  set markerHasOwnHeight(bool value) {
    if (value == _markerHasOwnHeight) return;
    _markerHasOwnHeight = value;
    markNeedsLayout();
  }

  /// The semantics nodes of list items, which a [CssListSemantics] above
  /// them marks as its items.
  static final _itemNodes = Expando<bool>('CssListItemNode');

  /// Whether [node] is the semantics node of a list item.
  static bool isItemNode(SemanticsNode node) => _itemNodes[node] ?? false;

  TextDirection _textDirection;

  /// See [CssListItemBox.textDirection].
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  double _emptyLineHeight;

  /// See [CssListItemBox.emptyLineHeight].
  double get emptyLineHeight => _emptyLineHeight;
  set emptyLineHeight(double value) {
    if (value == _emptyLineHeight) return;
    _emptyLineHeight = value;
    markNeedsLayout();
  }

  double _emptyLineBaseline;

  /// See [CssListItemBox.emptyLineBaseline].
  double get emptyLineBaseline => _emptyLineBaseline;
  set emptyLineBaseline(double value) {
    if (value == _emptyLineBaseline) return;
    _emptyLineBaseline = value;
    markNeedsLayout();
  }

  RenderBox? get _content => childForSlot(CssListItemSlot.content);
  RenderBox? get _marker => childForSlot(CssListItemSlot.marker);

  Offset _markerOffset = Offset.zero;

  @override
  Iterable<RenderBox> get children => [?_marker, ?_content];

  static const _markerConstraints = BoxConstraints();

  @override
  double computeMinIntrinsicWidth(double height) =>
      _content?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _content?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) => math.max(
    _content?.getMinIntrinsicHeight(width) ?? 0,
    _emptyContentHeight,
  );

  @override
  double computeMaxIntrinsicHeight(double width) => math.max(
    _content?.getMaxIntrinsicHeight(width) ?? 0,
    _emptyContentHeight,
  );

  /// The layout of the item: its size, the marker's top and its baseline,
  /// from the content's [contentSize] and first [contentBaseline] and the
  /// marker's [markerSize] and [markerBaseline].
  ({Size size, double markerTop}) _place(
    BoxConstraints constraints,
    Size contentSize,
    double? contentBaseline,
    Size? markerSize,
    double? markerBaseline,
  ) {
    if (contentBaseline != null) {
      final top = markerSize == null
          ? 0.0
          : contentBaseline - (markerBaseline ?? markerSize.height);
      return (size: constraints.constrain(contentSize), markerTop: top);
    }
    // No line box: the marker is on a line of its own at the top.
    var top = 0.0;
    var bottom = _emptyLineHeight;
    if (markerSize != null) {
      top = math.max(
        0.0,
        _emptyLineBaseline - (markerBaseline ?? markerSize.height),
      );
      if (_markerHasOwnHeight) {
        bottom = math.max(bottom, top + markerSize.height);
      }
    }
    // Beside blocks, the line extends the item's border box.
    final height = math.max(
      contentSize.height,
      math.max(0.0, bottom - _blockEdges),
    );
    return (
      size: constraints.constrain(Size(contentSize.width, height)),
      markerTop: top,
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final content = _content;
    final contentSize = content?.getDryLayout(constraints) ?? Size.zero;
    final contentBaseline = content == null
        ? null
        : cssDryBaselineOf(content, constraints, TextBaseline.alphabetic);
    final marker = _marker;
    final markerSize = marker?.getDryLayout(_markerConstraints);
    final markerBaseline = marker == null
        ? null
        : cssDryBaselineOf(marker, _markerConstraints, TextBaseline.alphabetic);
    return _place(
      constraints,
      contentSize,
      contentBaseline,
      markerSize,
      markerBaseline,
    ).size;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final content = _content;
    final contentBaseline = content == null
        ? null
        : cssDryBaselineOf(content, constraints, baseline);
    if (contentBaseline != null) return contentBaseline;
    final marker = _marker;
    if (marker == null) return null;
    final contentSize = content?.getDryLayout(constraints) ?? Size.zero;
    final markerSize = marker.getDryLayout(_markerConstraints);
    final markerBaseline =
        cssDryBaselineOf(marker, _markerConstraints, baseline) ??
        markerSize.height;
    final placed = _place(
      constraints,
      contentSize,
      null,
      markerSize,
      markerBaseline,
    );
    return placed.markerTop + markerBaseline;
  }

  @override
  void performLayout() {
    final content = _content;
    var contentSize = Size.zero;
    double? contentBaseline;
    if (content != null) {
      // The floats around the item are around its content.
      if (_participant case (final participant, final inset)) {
        final floats = floatExclusions;
        invokeLayoutCallback<BoxConstraints>(
          (_) => participant.floatExclusions = floats == null
              ? null
              : [for (final float in floats) float.shift(-inset)],
        );
      }
      content.layout(constraints, parentUsesSize: true);
      contentSize = content.size;
      contentBaseline = content.getDistanceToBaseline(
        TextBaseline.alphabetic,
        onlyReal: true,
      );
      (content.parentData! as BoxParentData).offset = Offset.zero;
    }
    final marker = _marker;
    Size? markerSize;
    double? markerBaseline;
    if (marker != null) {
      marker.layout(_markerConstraints, parentUsesSize: true);
      markerSize = marker.size;
      markerBaseline = marker.getDistanceToBaseline(
        TextBaseline.alphabetic,
        onlyReal: true,
      );
    }
    final placed = _place(
      constraints,
      contentSize,
      contentBaseline,
      markerSize,
      markerBaseline,
    );
    size = placed.size;
    final participant = _participant?.$1;
    if (participant == null) {
      _floatOverhang = 0;
      _firstLineStart = 0;
    } else {
      // The flow after the item goes on below its content's last block,
      // or below the marker's own line when the content has no line box.
      var inFlow = contentSize.height - participant.floatOverhang;
      if (contentBaseline == null) {
        inFlow = math.max(inFlow, _emptyContentHeight);
      }
      _floatOverhang = math.max(0.0, size.height - inFlow);
      _firstLineStart =
          cssOffsetIn(participant, this).dx + participant.firstLineStart;
    }
    if (marker != null) {
      // Outside the border box, or before a first line that a float
      // moved.
      final lineStart = floatExclusions == null ? 0.0 : firstLineStart;
      final left = _textDirection == TextDirection.rtl
          ? size.width + _markerInset
          : (lineStart > 0.5 ? lineStart : -_markerInset) - markerSize!.width;
      _markerOffset = Offset(left, placed.markerTop);
      (marker.parentData! as BoxParentData).offset = _markerOffset;
    }
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final content = _content;
    final contentBaseline = content?.getDistanceToActualBaseline(baseline);
    if (contentBaseline != null) return contentBaseline;
    final marker = _marker;
    if (marker == null) return null;
    return _markerOffset.dy +
        (marker.getDistanceToActualBaseline(baseline) ?? marker.size.height);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final content = _content;
    if (content != null) context.paintChild(content, offset);
    final marker = _marker;
    if (marker != null) context.paintChild(marker, offset + _markerOffset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in [?_content, ?_marker]) {
      final parentData = child.parentData! as BoxParentData;
      final hit = result.addWithPaintOffset(
        offset: parentData.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    // One node per item: its marker and text read together, and a list
    // above gives it the list-item role.
    config.isSemanticBoundary = true;
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    _itemNodes[node] = true;
    super.assembleSemanticsNode(node, config, children);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    // The marker reads first ("1. Milk").
    final marker = _marker;
    if (marker != null) visitor(marker);
    final content = _content;
    if (content != null) visitor(content);
  }
}

/// The semantics of a list (`<ul>`, `<ol>`, `<menu>`, `<dir>`): a node with
/// the [SemanticsRole.list] role, whose list items ([CssListItemBox]) get
/// the [SemanticsRole.listItem] role.
///
/// Flutter requires a list item's parent node to be the list, so the role
/// is given here, to the item nodes that are the list node's children: an
/// item whose node ends up elsewhere (inside a link or a table cell between
/// it and its list) keeps a plain node.
class CssListSemantics extends SingleChildRenderObjectWidget {
  /// Marks [child] as a list.
  const CssListSemantics({super.key, super.child});

  @override
  RenderCssListSemantics createRenderObject(BuildContext context) =>
      RenderCssListSemantics();
}

/// The render object of [CssListSemantics].
class RenderCssListSemantics extends RenderProxyBox {
  /// Creates the render object; see [CssListSemantics].
  RenderCssListSemantics({RenderBox? child}) : super(child);

  final _wrappers = Expando<SemanticsNode>('CssListItemRole');

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..role = SemanticsRole.list;
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    // An item node is wrapped in a node with the list-item role, in the
    // list's coordinate system (no transform, a rect at the item's place),
    // so the item node keeps its geometry when it is reused.
    final wrapped = <SemanticsNode>[];
    for (final child in children) {
      if (!RenderCssListItem.isItemNode(child)) {
        wrapped.add(child);
        continue;
      }
      final wrapper = _wrappers[child] ??= SemanticsNode();
      wrapper
        ..transform = null
        ..rect = child.transform == null
            ? child.rect
            : MatrixUtils.transformRect(child.transform!, child.rect)
        ..updateWith(
          config: SemanticsConfiguration()..role = SemanticsRole.listItem,
          childrenInInversePaintOrder: [child],
        );
      wrapped.add(wrapper);
    }
    node.updateWith(config: config, childrenInInversePaintOrder: wrapped);
  }
}

/// The shape of a bullet marker (`disc`, `circle`, `square`) as Chrome
/// draws it: a square of [size] px whose top is [top] px below the top of
/// the font's ascent, in a box [advance] px wide whose baseline is the
/// text's.
///
/// Chrome sizes the bullet from the font's ascent `a` (rounded):
/// `size = (a * 2 ~/ 3 + 1) ~/ 2` and `top = 3 * (a - a * 2 ~/ 3) ~/ 2`, so
/// a bullet looks the same in every font.
class CssListMarkerSymbol extends LeafRenderObjectWidget {
  /// Draws [symbol] in [color].
  const CssListMarkerSymbol({
    super.key,
    required this.symbol,
    required this.color,
    required this.size,
    required this.ascent,
    required this.top,
    required this.advance,
    required this.textDirection,
  });

  /// The shape.
  final CssMarkerSymbol symbol;

  /// The colour of the item's text.
  final Color color;

  /// The shape's width and height.
  final double size;

  /// The font's ascent: the box's baseline.
  final double ascent;

  /// The distance from the top of the box to the top of the shape.
  final double top;

  /// The width of the box, the space after the shape included.
  final double advance;

  /// The direction the box is laid out in: the shape is at its start
  /// (outside a list item, its outer edge; inside, before the space).
  final TextDirection textDirection;

  @override
  RenderCssListMarkerSymbol createRenderObject(BuildContext context) =>
      RenderCssListMarkerSymbol(
        symbol: symbol,
        color: color,
        shapeSize: size,
        ascent: ascent,
        top: top,
        advance: advance,
        shapeAtLeft: _shapeAtLeft,
      );

  bool get _shapeAtLeft => textDirection == TextDirection.ltr;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssListMarkerSymbol renderObject,
  ) {
    renderObject
      ..symbol = symbol
      ..color = color
      ..shapeSize = size
      ..ascent = ascent
      ..top = top
      ..advance = advance
      ..shapeAtLeft = _shapeAtLeft;
  }
}

/// The render object of [CssListMarkerSymbol].
class RenderCssListMarkerSymbol extends RenderBox {
  /// Creates the render object; see [CssListMarkerSymbol].
  RenderCssListMarkerSymbol({
    required this._symbol,
    required this._color,
    required this._shapeSize,
    required this._ascent,
    required this._top,
    required this._advance,
    required this._shapeAtLeft,
  });

  CssMarkerSymbol _symbol;

  /// See [CssListMarkerSymbol.symbol].
  CssMarkerSymbol get symbol => _symbol;
  set symbol(CssMarkerSymbol value) {
    if (value == _symbol) return;
    _symbol = value;
    markNeedsPaint();
  }

  Color _color;

  /// See [CssListMarkerSymbol.color].
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  double _shapeSize;

  /// See [CssListMarkerSymbol.size].
  double get shapeSize => _shapeSize;
  set shapeSize(double value) {
    if (value == _shapeSize) return;
    _shapeSize = value;
    markNeedsLayout();
  }

  double _ascent;

  /// See [CssListMarkerSymbol.ascent].
  double get ascent => _ascent;
  set ascent(double value) {
    if (value == _ascent) return;
    _ascent = value;
    markNeedsLayout();
  }

  double _top;

  /// See [CssListMarkerSymbol.top].
  double get top => _top;
  set top(double value) {
    if (value == _top) return;
    _top = value;
    markNeedsLayout();
  }

  double _advance;

  /// See [CssListMarkerSymbol.advance].
  double get advance => _advance;
  set advance(double value) {
    if (value == _advance) return;
    _advance = value;
    markNeedsLayout();
  }

  bool _shapeAtLeft;

  /// Whether the shape is at the left edge of the box.
  bool get shapeAtLeft => _shapeAtLeft;
  set shapeAtLeft(bool value) {
    if (value == _shapeAtLeft) return;
    _shapeAtLeft = value;
    markNeedsPaint();
  }

  Size get _size => Size(
    math.max(_advance, _shapeSize),
    math.max(_ascent, _top + _shapeSize),
  );

  @override
  double computeMinIntrinsicWidth(double height) => _size.width;

  @override
  double computeMaxIntrinsicWidth(double height) => _size.width;

  @override
  double computeMinIntrinsicHeight(double width) => _size.height;

  @override
  double computeMaxIntrinsicHeight(double width) => _size.height;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.constrain(_size);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => _ascent;

  @override
  void performLayout() {
    size = constraints.constrain(_size);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _ascent;

  /// The shape's rectangle in the box.
  @visibleForTesting
  Rect get shapeRect {
    final left = _shapeAtLeft ? 0.0 : size.width - _shapeSize;
    return Rect.fromLTWH(left, _top, _shapeSize, _shapeSize);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shapeSize <= 0 || _color.a == 0) return;
    final rect = shapeRect.shift(offset);
    final paint = Paint()..color = _color;
    final canvas = context.canvas;
    switch (_symbol) {
      case CssMarkerSymbol.disc:
        canvas.drawOval(rect, paint);
      case CssMarkerSymbol.circle:
        // A one-pixel ring inside the square.
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
        canvas.drawOval(rect.deflate(0.5), paint);
      case CssMarkerSymbol.square:
        canvas.drawRect(rect, paint);
    }
  }
}

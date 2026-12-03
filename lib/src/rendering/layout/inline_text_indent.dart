import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';

/// Resolves a `text-indent` [length] against the block's content [width]
/// (percentages; an unbounded width counts as zero, as for the intrinsic
/// sizes).
double resolveTextIndent(CssLength length, double width) {
  final base = width.isFinite ? width : 0.0;
  final px = length.resolve(fontSize: 0, rootFontSize: 0, percentBase: base);
  return px != null && px.isFinite ? px : 0;
}

/// The space a positive `text-indent` takes at the start of the first
/// line: an inline box as wide as [length], a percentage of the
/// paragraph's width resolved during layout.
class TextIndentSpacer extends LeafRenderObjectWidget {
  /// Creates the indentation of [length].
  const TextIndentSpacer({super.key, required this.length});

  /// The indentation.
  final CssLength length;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTextIndentSpacer(length);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderTextIndentSpacer).length = length;
  }
}

class _RenderTextIndentSpacer extends RenderBox {
  _RenderTextIndentSpacer(this._length);

  CssLength _length;
  set length(CssLength value) {
    if (value == _length) return;
    _length = value;
    markNeedsLayout();
  }

  double _width(double maxWidth) =>
      math.max(0, resolveTextIndent(_length, maxWidth));

  @override
  void performLayout() {
    size = constraints.constrain(Size(_width(constraints.maxWidth), 0));
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.constrain(Size(_width(constraints.maxWidth), 0));

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => 0;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => 0;

  @override
  double computeMinIntrinsicWidth(double height) => _width(double.infinity);

  @override
  double computeMaxIntrinsicWidth(double height) => _width(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;

  @override
  bool hitTestSelf(Offset position) => false;
}

/// A paragraph whose first line starts [firstLine] from the start edge
/// and whose other lines start [otherLines] from it: a negative
/// `text-indent` (the hanging bullet of an Outlook or Word list item,
/// `text-indent:-18pt`) or the `hanging` keyword.
///
/// The paragraph is laid out [otherLines] narrower and its first line is
/// drawn moved by [firstLine] minus [otherLines]. Flutter's text layout has
/// no per-line indentation, so the first line wraps where a line as wide as
/// the others would (Chrome gives it the extra width of a negative indent).
/// A paragraph with inline boxes is not moved.
class TextIndent extends SingleChildRenderObjectWidget {
  /// Indents the paragraph in [child].
  const TextIndent({
    super.key,
    required this.firstLine,
    required this.otherLines,
    required this.textDirection,
    required super.child,
  });

  /// Where the first line starts, from the start edge.
  final CssLength firstLine;

  /// Where the other lines start, from the start edge (not negative).
  final CssLength otherLines;

  /// The paragraph's direction: which edge is the start.
  final TextDirection textDirection;

  @override
  RenderTextIndent createRenderObject(BuildContext context) => RenderTextIndent(
    firstLine: firstLine,
    otherLines: otherLines,
    textDirection: textDirection,
  );

  @override
  void updateRenderObject(BuildContext context, RenderTextIndent renderObject) {
    renderObject
      ..firstLine = firstLine
      ..otherLines = otherLines
      ..textDirection = textDirection;
  }
}

/// The render object of [TextIndent].
class RenderTextIndent extends RenderProxyBox {
  /// Creates the indentation.
  RenderTextIndent({
    required this._firstLine,
    required this._otherLines,
    required this._textDirection,
  });

  CssLength _firstLine;
  set firstLine(CssLength value) {
    if (value == _firstLine) return;
    _firstLine = value;
    markNeedsLayout();
  }

  CssLength _otherLines;
  set otherLines(CssLength value) {
    if (value == _otherLines) return;
    _otherLines = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// The inset of the other lines at the current width.
  double _inset = 0;

  /// How far the first line moves from where the paragraph draws it, in
  /// the direction of the start edge (negative: towards the start).
  double _shift = 0;

  /// The bottom of the first line, in the paragraph's coordinates; null
  /// when the first line does not move.
  double? _firstLineBottom;

  double _insetFor(double width) =>
      math.max(0, resolveTextIndent(_otherLines, width));

  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
    }
    return null;
  }

  Offset get _childOffset =>
      Offset(_textDirection == TextDirection.ltr ? _inset : 0, 0);

  @override
  double computeMinIntrinsicWidth(double height) =>
      (child?.getMinIntrinsicWidth(height) ?? 0) + _insetFor(double.infinity);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(height) ?? 0) + _insetFor(double.infinity);

  BoxConstraints _childConstraints(BoxConstraints constraints, double inset) =>
      constraints.deflate(EdgeInsets.only(left: inset));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final inset = _insetFor(constraints.maxWidth);
    final size = child.getDryLayout(_childConstraints(constraints, inset));
    return constraints.constrain(Size(size.width + inset, size.height));
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(
    _childConstraints(constraints, _insetFor(constraints.maxWidth)),
    baseline,
  );

  @override
  void performLayout() {
    final child = this.child;
    _inset = _insetFor(constraints.maxWidth);
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_childConstraints(constraints, _inset), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width + _inset, child.size.height),
    );
    final first = resolveTextIndent(_firstLine, constraints.maxWidth);
    _shift = first - _inset;
    _firstLineBottom = null;
    final paragraph = _paragraph();
    // Drawing the paragraph twice is safe only without inline boxes, which
    // may be layers of their own.
    if (_shift == 0 || paragraph == null || paragraph.childCount > 0) {
      _shift = 0;
      return;
    }
    if (paragraph.text.toPlainText(includeSemanticsLabels: false).isEmpty) {
      _shift = 0;
      return;
    }
    const start = TextPosition(offset: 0);
    final top = paragraph.getOffsetForCaret(start, Rect.zero).dy;
    final height = paragraph.getFullHeightForCaret(start);
    _firstLineBottom = top + height;
  }

  double get _dx => _textDirection == TextDirection.ltr ? _shift : -_shift;

  /// Where the first line is drawn relative to the others, towards the
  /// end edge (negative: towards the start); 0 when it is not moved.
  @visibleForTesting
  double get debugFirstLineShift => _firstLineBottom == null ? 0 : _shift;

  /// Where the other lines start, from the start edge.
  @visibleForTesting
  double get debugOtherLinesInset => _inset;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = _childOffset;
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final origin = offset + _childOffset;
    final bottom = _firstLineBottom;
    if (bottom == null) {
      context.paintChild(child, origin);
      return;
    }
    // The first line, moved; then everything below it where it is.
    final wide = math.max(size.width, child.size.width) + _shift.abs() * 2;
    context.pushClipRect(
      needsCompositing,
      origin + Offset(_dx, 0),
      Rect.fromLTRB(-wide, -wide, wide * 2, bottom),
      (context, offset) => context.paintChild(child, offset),
    );
    context.pushClipRect(
      needsCompositing,
      origin,
      Rect.fromLTRB(-wide, bottom, wide * 2, child.size.height + wide),
      (context, offset) => context.paintChild(child, offset),
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // The moved first line may be drawn outside this box (a hanging
    // bullet in the margin): it is hit where it is drawn.
    final bottom = _firstLineBottom;
    if (bottom != null &&
        position.dy >= 0 &&
        position.dy < bottom &&
        !size.contains(position) &&
        hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return super.hitTest(result, position: position);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    var origin = _childOffset;
    final bottom = _firstLineBottom;
    if (bottom != null && position.dy - origin.dy < bottom) {
      origin += Offset(_dx, 0);
    }
    return result.addWithPaintOffset(
      offset: origin,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}

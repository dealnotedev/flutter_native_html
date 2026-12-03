import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/gestures.dart' show HitTestTarget;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../text_wrapping.dart';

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

/// The start of a line that a negative `text-indent` moves towards the
/// start edge: a zero-width character whose letter spacing [TextIndent]
/// sets to the (negative) distance, so the line's text and inline boxes
/// start that far before the paragraph's start edge and the line holds
/// that much more text, as in Chrome. Copied and read as nothing.
class TextIndentShiftSpan extends CopyAsTextSpan {
  /// The start of a moved line in a paragraph of [direction].
  const TextIndentShiftSpan(TextDirection direction, {super.style})
    : super(
        // A strong right-to-left mark sits at the right end of a line of
        // right-to-left text; a word joiner at the left end otherwise.
        text: direction == TextDirection.rtl ? _rtlMark : _wordJoiner,
        copyText: '',
        semanticsLabel: '',
      );

  static const _rtlMark = '‏';
  static const _wordJoiner = '⁠';

  /// The direction this span was made for.
  TextDirection get direction =>
      text == _rtlMark ? TextDirection.rtl : TextDirection.ltr;
}

/// A paragraph whose first line starts [firstLine] from the start edge
/// and whose other lines start [otherLines] from it: a negative
/// `text-indent` (the hanging bullet of an Outlook or Word list item,
/// `text-indent:-18pt`) or the `hanging` keyword.
///
/// The paragraph is laid out [otherLines] narrower. Its moved lines begin
/// with a [TextIndentShiftSpan] whose letter spacing this box sets, so the
/// text engine itself starts them [firstLine] minus [otherLines] from the
/// other lines and fills them that much wider; the paragraph is drawn
/// once, with its inline boxes and selection.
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

  /// How far the first line starts from the other lines, in the direction
  /// of the start edge (negative: towards the start).
  double _shift = 0;

  /// The bottom of the first line, in the paragraph's coordinates; null
  /// when the first line does not move.
  double? _firstLineBottom;

  double _insetFor(double width) =>
      math.max(0, resolveTextIndent(_otherLines, width));

  /// How far the first line starts from the other lines at [width]
  /// (never after them).
  double _shiftFor(double width) =>
      math.min(0, resolveTextIndent(_firstLine, width) - _insetFor(width));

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

  /// Where the first line starts relative to the other lines, towards the
  /// end edge (negative: towards the start); 0 when it is not moved.
  @visibleForTesting
  double get debugFirstLineShift => _firstLineBottom == null ? 0 : _shift;

  /// Where the other lines start, from the start edge.
  @visibleForTesting
  double get debugOtherLinesInset => _inset;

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

  /// The letter spacing that moves a line's start by [shift] in text of
  /// [direction]: the text engine puts a share of the spacing of a line's
  /// first cluster before it, measured once per direction.
  static double _spacingFor(double shift, TextDirection direction) {
    if (shift == 0) return 0;
    final factor = _spacingFactors[direction] ??= _measureFactor(direction);
    return shift / factor;
  }

  static final Map<TextDirection, double> _spacingFactors = {};

  static double _measureFactor(TextDirection direction) {
    const spacing = -10.0;
    const width = 100.0;
    final marker = TextIndentShiftSpan(direction);
    final painter = TextPainter(
      text: TextSpan(
        style: const TextStyle(fontSize: 10),
        children: [
          TextSpan(
            text: marker.text,
            style: const TextStyle(letterSpacing: spacing),
          ),
          TextSpan(text: direction == TextDirection.rtl ? 'א' : 'x'),
        ],
      ),
      textDirection: direction,
    )..layout(maxWidth: width);
    final boxes = painter.getBoxesForSelection(
      const TextSelection(baseOffset: 1, extentOffset: 2),
    );
    painter.dispose();
    if (boxes.isEmpty) return 1;
    // How far the letter moved past the start edge.
    final moved = direction == TextDirection.rtl
        ? boxes.first.right - width
        : -boxes.first.left;
    final factor = moved / -spacing;
    return factor.isFinite && factor > 0.1 ? factor : 1;
  }

  /// [span] with the letter spacing of each [TextIndentShiftSpan] set to
  /// [spacing]; [span] itself when nothing changes. Sets [found] when the
  /// paragraph has one.
  static InlineSpan _withSpacing(
    InlineSpan span,
    double spacing,
    List<bool> found, [
    int depth = 0,
  ]) {
    if (span is TextIndentShiftSpan) {
      found[0] = true;
      if (span.style?.letterSpacing == spacing) return span;
      return TextIndentShiftSpan(
        span.direction,
        style: (span.style ?? const TextStyle()).copyWith(
          letterSpacing: spacing,
        ),
      );
    }
    if (span is! TextSpan || depth > 64) return span;
    final children = span.children;
    if (children == null) return span;
    List<InlineSpan>? changed;
    for (var i = 0; i < children.length; i++) {
      final child = _withSpacing(children[i], spacing, found, depth + 1);
      if (!identical(child, children[i])) {
        (changed ??= List.of(children))[i] = child;
      }
    }
    if (changed == null) return span;
    return copyTextSpan(span, text: span.text, children: changed);
  }

  @override
  void performLayout() {
    final child = this.child;
    _inset = _insetFor(constraints.maxWidth);
    _firstLineBottom = null;
    _shift = 0;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final paragraph = _paragraph();
    if (paragraph != null) {
      final shift = _shiftFor(constraints.maxWidth);
      final found = [false];
      final text = _withSpacing(
        paragraph.text,
        _spacingFor(shift, _textDirection),
        found,
      );
      if (found[0]) {
        _shift = shift;
        if (!identical(text, paragraph.text)) {
          invokeLayoutCallback<BoxConstraints>((_) {
            paragraph.text = text;
          });
        }
      }
    }
    child.layout(_childConstraints(constraints, _inset), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width + _inset, child.size.height),
    );
    if (_shift == 0 || paragraph == null) return;
    final line = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 1),
      boxHeightStyle: BoxHeightStyle.max,
    );
    _firstLineBottom = line.isEmpty
        ? paragraph.getFullHeightForCaret(const TextPosition(offset: 0))
        : line.first.bottom;
  }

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
    if (child != null) context.paintChild(child, offset + _childOffset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // The moved first line may be drawn outside this box (a hanging
    // bullet in the margin): it is hit where it is drawn.
    final bottom = _firstLineBottom;
    final paragraph = bottom == null ? null : _paragraph();
    if (paragraph != null &&
        position.dy >= 0 &&
        position.dy < bottom! &&
        !size.contains(position)) {
      final hit = result.addWithPaintTransform(
        transform: paragraph.getTransformTo(this),
        position: position,
        hitTest: (result, transformed) =>
            _hitTestMovedLine(paragraph, result, transformed, bottom),
      );
      if (hit) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
    }
    return super.hitTest(result, position: position);
  }

  /// Hits what the first line of [paragraph] draws at [position], outside
  /// the paragraph's box: the text engine maps such a position to the
  /// line's start, so the characters are found by their boxes.
  static bool _hitTestMovedLine(
    RenderParagraph paragraph,
    BoxHitTestResult result,
    Offset position,
    double bottom,
  ) {
    // The inline boxes, last painted first (the paragraph's own inline
    // child hit test is protected).
    final children = <RenderBox>[];
    paragraph.visitChildren((child) => children.add(child as RenderBox));
    for (final child in children.reversed) {
      final offset = (child.parentData! as TextParentData).offset;
      if (offset == null) continue;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    final text = paragraph.text;
    final length = text.toPlainText(includeSemanticsLabels: false).length;
    for (var i = 0; i < length && i < 1024; i++) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
        boxHeightStyle: BoxHeightStyle.max,
      );
      if (boxes.isEmpty) continue;
      if (boxes.first.top >= bottom) break;
      if (!boxes.any((box) => box.toRect().contains(position))) continue;
      final span = text.getSpanForPosition(TextPosition(offset: i));
      if (span is! HitTestTarget) return false;
      result.add(HitTestEntry(span as HitTestTarget));
      return true;
    }
    return false;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: _childOffset,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}

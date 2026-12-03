import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import 'css_flex_box.dart';
import 'dry_baseline.dart';

/// How far CSS `vertical-align` raises an inline box's baseline above the
/// line's baseline, in px (negative lowers it), or null when the value is
/// not a baseline shift (`top`, `middle`, ...).
///
/// `super` and `sub` use Chrome's shifts: a third of the parent's font size
/// plus 1px up, a fifth plus 1px down. A length is the shift itself; a
/// percentage is of the element's own line height.
double? verticalAlignShift(
  String? verticalAlign,
  HtmlStyle style, {
  required double parentFontSize,
  required double rootFontSize,
}) {
  switch (verticalAlign) {
    case null || 'baseline':
      return 0;
    case 'super':
      return parentFontSize / 3 + 1;
    case 'sub':
      return -(parentFontSize / 5 + 1);
    case 'top' || 'text-top' || 'bottom' || 'text-bottom' || 'middle':
      return null;
  }
  final length = CssValues.lengthOf(verticalAlign);
  if (length == null) return 0;
  final fontSize = style.resolvedFontSize;
  final lineHeight =
      style.lineHeightPx ??
      (style.lineHeight != null ? style.lineHeight! * fontSize : null) ??
      fontSize * 1.2;
  final px = length.resolve(
    fontSize: fontSize,
    rootFontSize: rootFontSize,
    percentBase: lineHeight,
    fallback: 0,
  );
  return px != null && px.isFinite ? px : 0;
}

/// [child], an atomic inline box (an inline-block, a boxed span, `<sub>`),
/// as a [WidgetSpan] aligned by CSS `vertical-align`:
/// - `baseline` (the default): the box's baseline, the baseline of its
///   last line box (or its bottom margin edge when it has none or
///   [clipsOverflow]), on the line's baseline;
/// - `super`, `sub`, a length or a percentage: the same, raised or lowered
///   by [shift] (see [verticalAlignShift]);
/// - `top` and `bottom`: the box's top (bottom) edge on the top (bottom)
///   of the line box, which [CssLineRelativeBoxes] around the paragraph
///   measures;
/// - `text-top`, `text-bottom` and `middle`: Flutter's top, bottom and
///   middle placeholder alignments.
WidgetSpan alignedInlineBox(
  Widget child, {
  String? verticalAlign,
  double shift = 0,
  bool clipsOverflow = false,
  double? dryDescent,
}) {
  final alignment = switch (verticalAlign) {
    'text-top' => PlaceholderAlignment.top,
    'text-bottom' => PlaceholderAlignment.bottom,
    'middle' => PlaceholderAlignment.middle,
    _ => PlaceholderAlignment.baseline,
  };
  if (alignment != PlaceholderAlignment.baseline) {
    return WidgetSpan(alignment: alignment, child: child);
  }
  return WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    child: CssInlineBlockBaseline(
      shift: shift,
      clipsOverflow: clipsOverflow,
      dryDescent: dryDescent,
      lineAlign: switch (verticalAlign) {
        'top' => CssLineAlign.top,
        'bottom' => CssLineAlign.bottom,
        _ => null,
      },
      child: child,
    ),
  );
}

/// The line-relative `vertical-align` values: the box is aligned with the
/// line box, not with the text.
enum CssLineAlign {
  /// `top`: the box's top edge on the line box's top.
  top,

  /// `bottom`: the box's bottom edge on the line box's bottom.
  bottom,
}

/// The child of a baseline-aligned inline box: its baseline is its last
/// line box's baseline (CSS 2.1 §10.8.1 for inline-blocks), or its bottom
/// edge when it has no line box or [clipsOverflow], raised by [shift].
///
/// Like [CssInlineBaseline], it always reports a baseline, so the
/// paragraph's dry and intrinsic layouts work for any content. The dry
/// baseline is [dryDescent] above the box's dry bottom edge (its bottom
/// edge without one): asking the content for a dry baseline would measure
/// nested inline boxes again at every level.
class CssInlineBlockBaseline extends SingleChildRenderObjectWidget {
  /// Wraps [child].
  const CssInlineBlockBaseline({
    super.key,
    this.shift = 0,
    this.clipsOverflow = false,
    this.dryDescent,
    this.lineAlign,
    required super.child,
  });

  /// How far the baseline is raised, in px (negative lowers it).
  final double shift;

  /// `vertical-align: top` or `bottom`: the box is aligned with its line
  /// box, which [CssLineRelativeBoxes] around the paragraph measures.
  final CssLineAlign? lineAlign;

  /// Whether the box clips its overflow (`overflow` other than visible):
  /// its baseline is then its bottom edge.
  final bool clipsOverflow;

  /// How far above its bottom edge the box's baseline is expected to be
  /// (its bottom padding, border and margin and the descent of its font),
  /// for dry layout; null for the bottom edge.
  final double? dryDescent;

  @override
  RenderCssInlineBlockBaseline createRenderObject(BuildContext context) =>
      RenderCssInlineBlockBaseline(
        shift: shift,
        clipsOverflow: clipsOverflow,
        dryDescent: dryDescent,
        lineAlign: lineAlign,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssInlineBlockBaseline renderObject,
  ) {
    renderObject
      ..shift = shift
      ..clipsOverflow = clipsOverflow
      ..dryDescent = dryDescent
      ..lineAlign = lineAlign;
  }
}

/// The render object of [CssInlineBlockBaseline].
class RenderCssInlineBlockBaseline extends RenderProxyBox {
  /// Creates the baseline of an inline box.
  RenderCssInlineBlockBaseline({
    required this._shift,
    required this._clipsOverflow,
    this._dryDescent,
    this._lineAlign,
  });

  CssLineAlign? _lineAlign;

  /// `vertical-align: top` or `bottom` (see [CssLineRelativeBoxes]).
  CssLineAlign? get lineAlign => _lineAlign;
  set lineAlign(CssLineAlign? value) {
    if (value == _lineAlign) return;
    _lineAlign = value;
    _lineBaseline = null;
    markNeedsLayout();
  }

  /// Whether the box takes no height in its line, to measure the line
  /// without it ([CssLineRelativeBoxes]).
  bool _probe = false;

  /// The baseline that puts a line-relative box on its line's top or
  /// bottom, as [CssLineRelativeBoxes] measured it.
  double? _lineBaseline;

  /// Lays the box out without height, its baseline at its top: the line
  /// it is in is then as tall as the rest of its content.
  void _measureLine() {
    _probe = true;
    _lineBaseline = null;
    markNeedsLayout();
  }

  /// Puts the box's baseline [baseline] below its top, which aligns it
  /// with its line box.
  void _alignWithLine(double? baseline) {
    _probe = false;
    _lineBaseline = baseline;
    markNeedsLayout();
  }

  /// The height of the box, also while it is measured without one.
  double _boxHeight = 0;

  @override
  void performLayout() {
    super.performLayout();
    _boxHeight = size.height;
    if (_probe) size = Size(size.width, 0);
  }

  double? _dryDescent;
  set dryDescent(double? value) {
    if (value == _dryDescent) return;
    _dryDescent = value;
    markNeedsLayout();
  }

  double _shift;
  set shift(double value) {
    if (value == _shift) return;
    _shift = value;
    markNeedsLayout();
  }

  bool _clipsOverflow;
  set clipsOverflow(bool value) {
    if (value == _clipsOverflow) return;
    _clipsOverflow = value;
    markNeedsLayout();
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final child = this.child;
    if (child == null) return null;
    final result = _baselineOf(child, baseline);
    // Both kinds of baseline, so that a dry query of the other kind at
    // these constraints gets the line boxes' too, not the estimate.
    final other = baseline == TextBaseline.alphabetic
        ? TextBaseline.ideographic
        : TextBaseline.alphabetic;
    _laidOutBaseline = (
      constraints,
      baseline == TextBaseline.alphabetic ? result : _baselineOf(child, other),
      baseline == TextBaseline.ideographic ? result : _baselineOf(child, other),
    );
    return result;
  }

  /// The baseline of the laid-out box: the baseline of its last line box
  /// (or its bottom), shifted, or the one that aligns it with its line.
  double _baselineOf(RenderBox child, TextBaseline baseline) {
    if (_probe) return 0;
    if (_lineBaseline case final line?) return line;
    final last = _clipsOverflow ? null : _lastBaseline(child, baseline, 0);
    return (last ?? child.size.height) + _shift;
  }

  /// The alphabetic and ideographic baselines of the current layout, at its
  /// constraints, once [computeDistanceToActualBaseline] gave one. Flutter
  /// keeps dry and real baselines in one cache and expects them to agree at
  /// the same constraints.
  (BoxConstraints, double, double)? _laidOutBaseline;

  @override
  void markNeedsLayout() {
    _laidOutBaseline = null;
    super.markNeedsLayout();
  }

  /// The baseline of the last line box in [box], [depth] levels down, from
  /// [box]'s top; null without one.
  static double? _lastBaseline(
    RenderBox box,
    TextBaseline baseline,
    int depth, {
    bool outsideBaseline = false,
  }) {
    if (depth > 64) return null;
    // Asked outside a baseline computation (by a flex container laying
    // out its items), a box's own baseline is asked with the public call.
    double? baselineOf(RenderBox box) => outsideBaseline
        ? box.getDistanceToBaseline(baseline, onlyReal: true)
        : box.getDistanceToActualBaseline(baseline);
    if (box is RenderParagraph) {
      return _lastLineBaseline(box, baseline, baselineOf(box));
    }
    // A flex container has a baseline of its own, its first line's: an
    // inline-flex box sits on the line by its first item (CSS Flexbox
    // §8.5).
    if (box is RenderCssFlexBox) return baselineOf(box);
    // A clipping or absolutely sized descendant still has its line boxes;
    // the last one in paint order wins.
    double? result;
    box.visitChildren((child) {
      if (child is! RenderBox) return;
      final inner = _lastBaseline(
        child,
        baseline,
        depth + 1,
        outsideBaseline: outsideBaseline,
      );
      if (inner == null) return;
      final data = child.parentData;
      final dy = data is BoxParentData ? data.offset.dy : 0.0;
      result = inner + dy;
    });
    return result;
  }

  /// The baseline of [paragraph]'s last line.
  ///
  /// The paragraph reports its first line's baseline; the last line's is
  /// the same distance above that line's bottom as the first line's is
  /// above its bottom (lines of one paragraph share the block's font and
  /// strut; a taller inline box raises a line's ascent, not its descent).
  /// The line boxes come from the text engine's line heights, not from
  /// caret metrics, which follow a glyph's or an inline box's own height.
  static double? _lastLineBaseline(
    RenderParagraph paragraph,
    TextBaseline baseline,
    double? first,
  ) {
    if (first == null) return null;
    final length = paragraph.text
        .toPlainText(includeSemanticsLabels: false)
        .length;
    if (length == 0) return first;
    final firstLine = _lineBox(paragraph, 0, length, 1);
    final lastLine = _lineBox(paragraph, length - 1, -1, -1);
    if (firstLine == null || lastLine == null) return first;
    // The engine rounds line heights and draws the glyphs of a line from
    // its rounded top, which the reported baseline leaves out: the baseline
    // the glyphs sit on is that far lower.
    final drawn = first + firstLine.top;
    // One line (or the last box is still on the first line).
    if (lastLine.top < firstLine.bottom - 0.5) return drawn;
    return lastLine.bottom - (firstLine.bottom - drawn);
  }

  /// The line box (top and bottom of the whole line) holding the first
  /// character from [from] towards [to] (exclusive) in [step]s that has a
  /// box, or null when none has one. Only a few characters are tried: a
  /// line ends or starts with at most a few boxless ones (a line break, a
  /// collapsed space).
  static TextBox? _lineBox(
    RenderParagraph paragraph,
    int from,
    int to,
    int step,
  ) {
    for (var i = from, tries = 0; i != to && tries < 8; i += step, tries++) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
        boxHeightStyle: BoxHeightStyle.max,
      );
      if (boxes.isNotEmpty) return step > 0 ? boxes.first : boxes.last;
    }
    return null;
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return cssDryMemo(
      this,
      #dryLayout,
      constraints,
      () => child.getDryLayout(constraints),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    if (child == null) return null;
    if (_laidOutBaseline case (
      final at,
      final alphabetic,
      final ideographic,
    ) when at == constraints) {
      return baseline == TextBaseline.alphabetic ? alphabetic : ideographic;
    }
    final height = computeDryLayout(constraints).height;
    final descent = _clipsOverflow ? null : _dryDescent;
    return (descent == null ? height : (height - descent).clamp(0, height)) +
        _shift;
  }
}

/// The baseline of the last line box in the laid-out [box], from its top,
/// or null without one (a flex container's is its first line's).
double? cssLastLineBaseline(RenderBox box, TextBaseline baseline) {
  // The descendants' baselines are read outside a baseline computation;
  // debug builds allow that only while intrinsics are checked.
  var outermost = false;
  assert(() {
    outermost = !RenderObject.debugCheckingIntrinsics;
    RenderObject.debugCheckingIntrinsics = true;
    return true;
  }());
  try {
    return RenderCssInlineBlockBaseline._lastBaseline(
      box,
      baseline,
      0,
      outsideBaseline: true,
    );
  } finally {
    assert(() {
      if (outermost) RenderObject.debugCheckingIntrinsics = false;
      return true;
    }());
  }
}

/// Whether [style] clips the overflow of its box, which makes an
/// inline-block's baseline its bottom margin edge.
bool clipsInlineOverflow(HtmlStyle style) => style.overflowHidden == true;

/// The `vertical-align` lengths that [verticalAlignShift] reads, as the
/// mapper stores them (`'5px'`, `'-0.3em'`, `'10%'`).
CssLength? verticalAlignLength(String? verticalAlign) =>
    verticalAlign == null ? null : CssValues.lengthOf(verticalAlign);

/// A paragraph holding boxes with `vertical-align: top` or `bottom`
/// ([CssLineAlign]): the text engine only aligns boxes with the text, so
/// the paragraph is laid out once with those boxes taking no height, which
/// gives each line box from the rest of its content, and again with each
/// box's baseline set so that its top (bottom) edge is on its line box's
/// top (bottom), as CSS 2.1 §10.8 places them. A box taller than its line
/// grows the line downwards (upwards).
class CssLineRelativeBoxes extends SingleChildRenderObjectWidget {
  /// Aligns the line-relative boxes of the paragraph [child].
  const CssLineRelativeBoxes({super.key, required super.child});

  @override
  RenderCssLineRelativeBoxes createRenderObject(BuildContext context) =>
      RenderCssLineRelativeBoxes();
}

/// The render object of [CssLineRelativeBoxes].
class RenderCssLineRelativeBoxes extends RenderProxyBox {
  /// The paragraph below the child, through single-child wrappers.
  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
    }
    return null;
  }

  /// The line-relative boxes placed in [paragraph]'s own lines (not those
  /// of nested inline boxes).
  static List<RenderCssInlineBlockBaseline> _boxesOf(
    RenderParagraph paragraph,
  ) {
    final boxes = <RenderCssInlineBlockBaseline>[];
    paragraph.visitChildren((child) {
      RenderObject? node = child;
      for (var depth = 0; node != null && depth < 8; depth++) {
        if (node is RenderCssInlineBlockBaseline) {
          if (node.lineAlign != null) boxes.add(node);
          return;
        }
        if (node is! RenderObjectWithChildMixin) return;
        node = node.child;
      }
    });
    return boxes;
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final paragraph = _paragraph();
    final boxes = paragraph == null
        ? const <RenderCssInlineBlockBaseline>[]
        : _boxesOf(paragraph);
    if (boxes.isEmpty) {
      child.layout(constraints, parentUsesSize: true);
      size = child.size;
      return;
    }
    invokeLayoutCallback<BoxConstraints>((_) {
      for (final box in boxes) {
        box._measureLine();
      }
    });
    child.layout(constraints, parentUsesSize: true);
    final length = paragraph!.text
        .toPlainText(includeSemanticsLabels: false)
        .length;
    final lines = length == 0
        ? const <TextBox>[]
        : paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: length),
            boxHeightStyle: BoxHeightStyle.max,
          );
    final baselines = <double?>[];
    for (final box in boxes) {
      // Without height, the box's top is on its line's baseline.
      final y = box.localToGlobal(Offset.zero, ancestor: paragraph).dy;
      TextBox? line;
      for (final candidate in lines) {
        if (candidate.top <= y + 0.01 && y - 0.01 <= candidate.bottom) {
          line = candidate;
          break;
        }
      }
      if (line == null) {
        baselines.add(null);
        continue;
      }
      final height = box._boxHeight;
      baselines.add(
        box.lineAlign == CssLineAlign.top
            ? y - line.top
            : height - (line.bottom - y),
      );
    }
    invokeLayoutCallback<BoxConstraints>((_) {
      for (var i = 0; i < boxes.length; i++) {
        boxes[i]._alignWithLine(baselines[i]);
      }
    });
    child.layout(constraints, parentUsesSize: true);
    size = child.size;
  }
}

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
/// - `top`/`text-top`, `bottom`/`text-bottom` and `middle`: Flutter's
///   top, bottom and middle placeholder alignments.
WidgetSpan alignedInlineBox(
  Widget child, {
  String? verticalAlign,
  double shift = 0,
  bool clipsOverflow = false,
  double? dryDescent,
}) {
  final alignment = switch (verticalAlign) {
    'top' || 'text-top' => PlaceholderAlignment.top,
    'bottom' || 'text-bottom' => PlaceholderAlignment.bottom,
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
      child: child,
    ),
  );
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
    required super.child,
  });

  /// How far the baseline is raised, in px (negative lowers it).
  final double shift;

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
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderCssInlineBlockBaseline renderObject,
  ) {
    renderObject
      ..shift = shift
      ..clipsOverflow = clipsOverflow
      ..dryDescent = dryDescent;
  }
}

/// The render object of [CssInlineBlockBaseline].
class RenderCssInlineBlockBaseline extends RenderProxyBox {
  /// Creates the baseline of an inline box.
  RenderCssInlineBlockBaseline({
    required this._shift,
    required this._clipsOverflow,
    this._dryDescent,
  });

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
    final last = _clipsOverflow ? null : _lastBaseline(child, baseline, 0);
    final result = (last ?? child.size.height) + _shift;
    _laidOutBaseline = (constraints, baseline, result);
    return result;
  }

  /// The baseline [computeDistanceToActualBaseline] gave at the constraints
  /// of the current layout. Flutter keeps dry and real baselines in one
  /// cache and expects them to agree at the same constraints.
  (BoxConstraints, TextBaseline, double)? _laidOutBaseline;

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
    int depth,
  ) {
    if (depth > 64) return null;
    if (box is RenderParagraph) return _lastLineBaseline(box, baseline);
    // A flex container has a baseline of its own, its first line's: an
    // inline-flex box sits on the line by its first item (CSS Flexbox
    // §8.5).
    if (box is RenderCssFlexBox) {
      return box.getDistanceToActualBaseline(baseline);
    }
    // A clipping or absolutely sized descendant still has its line boxes;
    // the last one in paint order wins.
    double? result;
    box.visitChildren((child) {
      if (child is! RenderBox) return;
      final inner = _lastBaseline(child, baseline, depth + 1);
      if (inner == null) return;
      final data = child.parentData;
      final dy = data is BoxParentData ? data.offset.dy : 0.0;
      result = inner + dy;
    });
    return result;
  }

  /// The baseline of [paragraph]'s last line. The first line's descent is
  /// taken for the last line's too (lines of one paragraph share the
  /// block's font; a taller inline box raises a line's ascent).
  static double? _lastLineBaseline(
    RenderParagraph paragraph,
    TextBaseline baseline,
  ) {
    final first = paragraph.getDistanceToActualBaseline(baseline);
    if (first == null) return null;
    final length = paragraph.text
        .toPlainText(includeSemanticsLabels: false)
        .length;
    if (length == 0) return first;
    const start = TextPosition(offset: 0);
    final firstHeight = paragraph.getFullHeightForCaret(start);
    final end = TextPosition(offset: length, affinity: TextAffinity.upstream);
    final lastTop = paragraph.getOffsetForCaret(end, Rect.zero).dy;
    final lastHeight = paragraph.getFullHeightForCaret(end);
    final descent = firstHeight - first;
    return lastTop + lastHeight - descent;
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
      final kind,
      final value,
    ) when at == constraints && kind == baseline) {
      return value;
    }
    final height = computeDryLayout(constraints).height;
    final descent = _clipsOverflow ? null : _dryDescent;
    return (descent == null ? height : (height - descent).clamp(0, height)) +
        _shift;
  }
}

/// Whether [style] clips the overflow of its box, which makes an
/// inline-block's baseline its bottom margin edge.
bool clipsInlineOverflow(HtmlStyle style) => style.overflowHidden == true;

/// The `vertical-align` lengths that [verticalAlignShift] reads, as the
/// mapper stores them (`'5px'`, `'-0.3em'`, `'10%'`).
CssLength? verticalAlignLength(String? verticalAlign) =>
    verticalAlign == null ? null : CssValues.lengthOf(verticalAlign);

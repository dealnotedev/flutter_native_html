import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/css_values.dart';
import '../../css/html_style.dart';
import '../link_gestures.dart';
import '../text_wrapping.dart';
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
    this.textFragment = false,
    required super.child,
  });

  /// How far the baseline is raised, in px (negative lowers it).
  final double shift;

  /// Whether the box holds a piece of an inline element's text rather than
  /// being an atomic inline box: a word of a span's text that
  /// `vertical-align` shifts ([splitIntoWords]), or a `white-space:nowrap`
  /// run kept unbreakable. The line it is in keeps the even leading of text
  /// ([isTextFragmentBox]).
  final bool textFragment;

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
    _probe = false;
    _lineBaseline = null;
    _lineConstraints = null;
    markNeedsLayout();
  }

  /// The baseline that puts a line-relative box on its line's top or
  /// bottom, as [CssLineRelativeBoxes] measured it, and the box's
  /// constraints it holds for (its dry baseline under them too).
  double? _lineBaseline;
  BoxConstraints? _lineConstraints;

  /// Whether the box takes no height in its line, to measure the line
  /// without it ([CssLineRelativeBoxes]); its dry layout agrees.
  bool _probe = false;

  /// Lays the box out without height, its baseline at its top: the line
  /// it is in is then as tall as the rest of its content.
  void _measureLine() {
    if (_probe) return;
    _probe = true;
    markNeedsLayout();
  }

  /// Puts the box's baseline [baseline] below its top under the
  /// constraints it was measured with, which aligns it with its line box;
  /// null [baseline] for its own.
  void _alignWithLine(double? baseline) {
    if (!_probe &&
        baseline == _lineBaseline &&
        constraints == _lineConstraints) {
      return;
    }
    _probe = false;
    _lineBaseline = baseline;
    _lineConstraints = constraints;
    markNeedsLayout();
  }

  /// The height of the box, also while it is measured without one.
  double _boxHeight = 0;

  /// The dry height of the box under [constraints], also while it is
  /// measured without one.
  double _dryHeight(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return 0;
    return cssDryMemo(
      this,
      #dryLayout,
      constraints,
      () => child.getDryLayout(constraints),
    ).height;
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      _boxHeight = size.height;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    _boxHeight = child.size.height;
    // Set once: the size is checked against the dry layout when set.
    size = _probe
        ? constraints.constrain(Size(child.size.width, 0))
        : child.size;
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
    if (_lineBaseline case final line? when lineAlign != null) return line;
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
    final dry = cssDryMemo(
      this,
      #dryLayout,
      constraints,
      () => child.getDryLayout(constraints),
    );
    // Measured without height, as the probe lays it out.
    return _probe ? constraints.constrain(Size(dry.width, 0)) : dry;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    if (child == null) return null;
    if (_probe) return 0;
    // The baseline the paragraph's line-relative layout set for these
    // constraints, as the real layout uses it.
    if (_lineBaseline case final line?
        when lineAlign != null && constraints == _lineConstraints) {
      return line;
    }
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

/// One piece of a span's inline content split by [splitIntoWords]: a word
/// (the spans to lay out together as one inline box) or the collapsible
/// space after one ([isSpace], a text span for the enclosing paragraph).
typedef ShiftedTextPiece = ({InlineSpan span, bool isSpace});

/// The line height of the spaces between the words of a shifted span, as
/// a multiple of their font size: small enough that the space adds nothing
/// to its line box (the words' boxes give the span's extent), not zero
/// (which the text engine reads as no line height).
const double _spaceLineHeight = 0.01;

/// [span], the inline content of an element that `vertical-align:
/// text-top | middle | text-bottom` moves off its parent's baseline, split
/// into words at its break opportunities, so each word can be an inline box
/// on the shifted baseline and the span's text still wraps with its line
/// (Flutter's text engine cannot shift the baseline of a text run).
///
/// A word is the text between break opportunities (spaces, and the
/// opportunity after a hyphen, a slash, a zero-width space or a CJK or
/// Hangul letter) with the styling of the elements it is in; an image or
/// another inline box is a word of its own. The space after a word is a
/// text span with the word's font, so it takes the same width, but with
/// almost no line height and no decoration: it is laid out (and copied,
/// and hangs at the end of a line) as the paragraph's own space, while the
/// words' boxes give the line its height. Screen readers skip it.
///
/// Returns null when [span] holds content that cannot be split this way:
/// decorated or copy-as text, preserved white space, forced line breaks,
/// right-to-left text, semantics labels or links.
List<ShiftedTextPiece>? splitIntoWords(InlineSpan span) {
  final pieces = <ShiftedTextPiece>[];
  var word = <InlineSpan>[];
  void endWord() {
    if (word.isEmpty) return;
    pieces.add((
      span: word.length == 1 ? word.single : TextSpan(children: word),
      isSpace: false,
    ));
    word = [];
  }

  // The spans from [span] down to the one being visited (exclusive).
  final ancestors = <TextSpan>[];
  InlineSpan nested(InlineSpan leaf) {
    var result = leaf;
    for (var i = ancestors.length - 1; i >= 0; i--) {
      result = copyTextSpan(ancestors[i], text: '', children: [result]);
    }
    return result;
  }

  InlineSpan space(TextSpan owner) {
    TextStyle? style;
    for (final span in [...ancestors, owner]) {
      final own = span.style;
      if (own != null) style = style == null ? own : style.merge(own);
    }
    // Silent: screen readers read the words' text from one box (see the
    // builder), not a space between each pair of words.
    return CopyAsTextSpan(
      copyText: ' ',
      silent: true,
      text: ' ',
      style: (style ?? const TextStyle()).copyWith(
        height: _spaceLineHeight,
        leadingDistribution: TextLeadingDistribution.proportional,
        decoration: TextDecoration.none,
      ),
    );
  }

  bool visit(InlineSpan span) {
    if (span is PlaceholderSpan) {
      endWord();
      word.add(nested(span));
      endWord();
      return true;
    }
    if (span is! TextSpan || !_splittable(span)) return false;
    final text = span.text;
    if (text != null && text.isNotEmpty) {
      var start = 0;
      void take(int end) {
        if (end > start) {
          word.add(
            nested(
              copyTextSpan(
                span,
                text: text.substring(start, end),
                children: const [],
              ),
            ),
          );
        }
        start = end;
      }

      for (var i = 0; i < text.length; i++) {
        final unit = text.codeUnitAt(i);
        if (unit == 0x20) {
          take(i);
          endWord();
          pieces.add((span: space(span), isSpace: true));
          start = i + 1;
        } else if (_breaksAfter(text, i)) {
          take(i + 1);
          endWord();
        }
      }
      take(text.length);
    }
    final children = span.children;
    if (children != null && children.isNotEmpty) {
      ancestors.add(span);
      for (final child in children) {
        if (!visit(child)) return false;
      }
      ancestors.removeLast();
    }
    return true;
  }

  if (!visit(span)) return null;
  endWord();
  return pieces;
}

/// Whether [span] can be split into words by [splitIntoWords]: a plain
/// text span or a wrapping one, without a semantics label or a gesture (a
/// link stays one link: one node for screen readers, not one per word),
/// and without forced line breaks or right-to-left text (whose words the
/// paragraph would order as neutral boxes).
bool _splittable(TextSpan span) {
  if (span.semanticsLabel != null || span.recognizer != null) return false;
  if (span.text case final text? when _hasLineBreakOrRtl(text)) return false;
  if (span is WrappingTextSpan) {
    return span.runtimeType == WrappingTextSpan && !span.preserveWhitespace;
  }
  return span.runtimeType == TextSpan;
}

/// Whether [text] holds a forced line break or a right-to-left letter
/// (Hebrew, Arabic, Syriac, Thaana, N'Ko and their presentation forms).
bool _hasLineBreakOrRtl(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit == 0x0a || unit == 0x0d) return true;
    if (unit < 0x0590) continue;
    if (unit <= 0x08ff ||
        (unit >= 0xfb1d && unit <= 0xfdff) ||
        (unit >= 0xfe70 && unit <= 0xfeff)) {
      return true;
    }
  }
  return false;
}

/// Whether a line may break after the character at [index] of [text] in
/// text without spaces: a hyphen or dash, a slash, `?`, `!`, closing
/// brackets, `|`, a soft hyphen, a zero-width space, or a CJK, kana or
/// Hangul letter. The first half of a surrogate pair never breaks.
bool _breaksAfter(String text, int index) {
  var rune = text.codeUnitAt(index);
  if (rune < 0x80) {
    return switch (rune) {
      0x2d || 0x2f || 0x3f || 0x21 || 0x29 || 0x5d || 0x7d || 0x7c => true,
      _ => false,
    };
  }
  if (rune >= 0xd800 && rune <= 0xdbff) {
    // The pair's second half decides; a lone first half does not break.
    return false;
  }
  if (rune >= 0xdc00 && rune <= 0xdfff) {
    if (index == 0) return false;
    final high = text.codeUnitAt(index - 1);
    if (high < 0xd800 || high > 0xdbff) return false;
    rune = 0x10000 + ((high - 0xd800) << 10) + (rune - 0xdc00);
  }
  return rune == 0x200b ||
      (rune >= 0x2010 && rune <= 0x2015) ||
      rune == 0x00ad ||
      (rune >= 0x1100 && rune <= 0x11ff) ||
      (rune >= 0x3000 && rune <= 0x30ff) ||
      (rune >= 0x3130 && rune <= 0x318f) ||
      (rune >= 0x3400 && rune <= 0x9fff) ||
      (rune >= 0xac00 && rune <= 0xd7ff) ||
      (rune >= 0xf900 && rune <= 0xfaff) ||
      (rune >= 0xff00 && rune <= 0xffef) ||
      rune >= 0x20000;
}

/// Whether [span] is a box of text ([CssInlineBlockBaseline.textFragment]:
/// a word of a shifted span, see [splitIntoWords], or an unbreakable
/// `white-space:nowrap` run), through the link box and single-child
/// wrappers around it.
bool isTextFragmentBox(InlineSpan span) {
  if (span is! WidgetSpan) return false;
  Widget? widget = span.child;
  for (var depth = 0; widget != null && depth < 4; depth++) {
    if (widget is CssInlineBlockBaseline) return widget.textFragment;
    widget = switch (widget) {
      HtmlLinkBox(:final child) => child,
      SingleChildRenderObjectWidget(:final child) => child,
      ProxyWidget(:final child) => child,
      _ => null,
    };
  }
  return false;
}

/// The `vertical-align` lengths that [verticalAlignShift] reads, as the
/// mapper stores them (`'5px'`, `'-0.3em'`, `'10%'`).
CssLength? verticalAlignLength(String? verticalAlign) =>
    verticalAlign == null ? null : CssValues.lengthOf(verticalAlign);

/// A paragraph holding boxes with `vertical-align: top` or `bottom`
/// ([CssLineAlign]): the text engine only aligns boxes with the text, so
/// the paragraph's lines are first measured with those boxes taking no
/// height, which gives each line box from the rest of its content, and the
/// paragraph is then laid out with each box's baseline set so that its top
/// (bottom) edge is on its line box's top (bottom), as CSS 2.1 §10.8 places
/// them. A box taller than its line grows the line downwards (upwards).
///
/// The measuring pass is dry (a text painter with the children's dry
/// sizes), so no box is ever laid out at a size its dry layout disagrees
/// with, and the dry layout and intrinsic heights of the paragraph are
/// those of its real layout.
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

  /// For each inline child of [paragraph] in order, the line-relative box
  /// it is or holds through single-child wrappers (not those of nested
  /// inline boxes), or null.
  static List<RenderCssInlineBlockBaseline?> _boxesOf(
    RenderParagraph paragraph,
  ) {
    final boxes = <RenderCssInlineBlockBaseline?>[];
    paragraph.visitChildren((child) {
      RenderObject? node = child;
      RenderCssInlineBlockBaseline? found;
      for (var depth = 0; node != null && depth < 8; depth++) {
        if (node is RenderCssInlineBlockBaseline) {
          if (node.lineAlign != null) found = node;
          break;
        }
        if (node is! RenderObjectWithChildMixin) break;
        node = node.child;
      }
      boxes.add(found);
    });
    return boxes;
  }

  /// The dry size of [box] under [constraints]; content without a dry
  /// layout counts as empty instead of throwing.
  static Size _drySize(RenderBox box, BoxConstraints constraints) {
    var outermost = false;
    assert(() {
      if (!RenderObject.debugCheckingIntrinsics) {
        RenderObject.debugCheckingIntrinsics = true;
        outermost = true;
      }
      return true;
    }());
    try {
      return cssDryMemo(
        box,
        #dryLayout,
        constraints,
        () => box.getDryLayout(constraints),
      );
    } finally {
      assert(() {
        if (outermost) RenderObject.debugCheckingIntrinsics = false;
        return true;
      }());
    }
  }

  /// A text painter with [paragraph]'s text and settings, its inline
  /// children measured dry under [childConstraints] and the line-relative
  /// [boxes] on the baselines [baselines] (without height in the line while
  /// [baselines] is null), laid out under [constraints] as the paragraph
  /// lays its text out.
  static TextPainter _painter(
    RenderParagraph paragraph,
    List<RenderCssInlineBlockBaseline?> boxes,
    BoxConstraints constraints,
    BoxConstraints childConstraints, {
    List<double?>? baselines,
  }) {
    final painter = TextPainter(
      text: paragraph.text,
      textAlign: paragraph.textAlign,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      maxLines: paragraph.maxLines,
      locale: paragraph.locale,
      strutStyle: paragraph.strutStyle,
      textWidthBasis: paragraph.textWidthBasis,
      textHeightBehavior: paragraph.textHeightBehavior,
      ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '…' : null,
    );
    final dimensions = <PlaceholderDimensions>[];
    var index = 0;
    for (
      var child = paragraph.firstChild;
      child != null;
      child = paragraph.childAfter(child), index++
    ) {
      final span = (child.parentData! as TextParentData).span;
      if (span == null) {
        dimensions.add(PlaceholderDimensions.empty);
        continue;
      }
      final size = _drySize(child, childConstraints);
      final lineRelative = index < boxes.length && boxes[index] != null;
      final measuring = lineRelative && baselines == null;
      double? baselineOffset;
      if (span.alignment == PlaceholderAlignment.baseline) {
        baselineOffset = measuring
            ? 0
            : lineRelative
            ? baselines![index]
            : null;
        baselineOffset ??=
            cssDryBaselineOf(child, childConstraints, span.baseline!) ??
            size.height;
      }
      dimensions.add(
        PlaceholderDimensions(
          size: measuring ? Size(size.width, 0) : size,
          alignment: span.alignment,
          baseline: span.baseline,
          baselineOffset: baselineOffset,
        ),
      );
    }
    painter
      ..setPlaceholderDimensions(dimensions)
      ..layout(
        minWidth: constraints.minWidth,
        maxWidth:
            paragraph.softWrap || paragraph.overflow == TextOverflow.ellipsis
            ? constraints.maxWidth
            : double.infinity,
      );
    return painter;
  }

  /// The baseline that aligns each line-relative box of [boxes] (indexed
  /// like [paragraph]'s inline children) with its line box when
  /// [paragraph] is laid out under [constraints]; null for the other
  /// children and for a box whose line was not found (ellipsized).
  static List<double?> _lineBaselines(
    RenderParagraph paragraph,
    List<RenderCssInlineBlockBaseline?> boxes,
    BoxConstraints constraints,
    BoxConstraints childConstraints,
  ) {
    final painter = _painter(paragraph, boxes, constraints, childConstraints);
    try {
      final length = paragraph.text
          .toPlainText(includeSemanticsLabels: false)
          .length;
      final lines = length == 0
          ? const <TextBox>[]
          : painter.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: length),
              boxHeightStyle: BoxHeightStyle.max,
            );
      final placed = painter.inlinePlaceholderBoxes ?? const <TextBox>[];
      return [
        for (var i = 0; i < boxes.length; i++)
          switch (boxes[i]) {
            final box? when i < placed.length => _lineBaseline(
              box,
              placed[i].top,
              box._dryHeight(childConstraints),
              lines,
            ),
            _ => null,
          },
      ];
    } finally {
      painter.dispose();
    }
  }

  /// The baseline of [box], [height] px tall and measured without height
  /// at [y] (its line's baseline), that puts its top (bottom) on the top
  /// (bottom) of the line among [lines] holding [y].
  static double? _lineBaseline(
    RenderCssInlineBlockBaseline box,
    double y,
    double height,
    List<TextBox> lines,
  ) {
    for (final line in lines) {
      if (line.top <= y + 0.01 && y - 0.01 <= line.bottom) {
        return box.lineAlign == CssLineAlign.top
            ? y - line.top
            : height - (line.bottom - y);
      }
    }
    return null;
  }

  /// The constraints the paragraph lays its inline children out with.
  static BoxConstraints _childConstraints(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final paragraph = _paragraph();
    final boxes = [
      if (paragraph != null)
        for (final box in _boxesOf(paragraph)) ?box,
    ];
    if (boxes.isEmpty) {
      child.layout(constraints, parentUsesSize: true);
      size = child.size;
      return;
    }
    // The real boxes, measured without height: the text engine gives each
    // line box from the rest of its content. Their dry layouts agree.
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
    final baselines = [
      for (final box in boxes)
        // Without height, the box's top is on its line's baseline.
        _lineBaseline(
          box,
          box.localToGlobal(Offset.zero, ancestor: paragraph).dy,
          box._boxHeight,
          lines,
        ),
    ];
    invokeLayoutCallback<BoxConstraints>((_) {
      for (var i = 0; i < boxes.length; i++) {
        boxes[i]._alignWithLine(baselines[i]);
      }
    });
    child.layout(constraints, parentUsesSize: true);
    size = child.size;
  }

  /// The size and first baseline of the paragraph laid out under
  /// [constraints], without laying it out; null without line-relative
  /// boxes (the child's own dry layout is then right).
  ({Size size, double baseline})? _dry(BoxConstraints constraints) {
    final paragraph = _paragraph();
    if (paragraph == null) return null;
    final boxes = _boxesOf(paragraph);
    if (!boxes.any((box) => box != null)) return null;
    return cssDryMemo(this, #lineRelative, constraints, () {
      final childConstraints = _childConstraints(constraints);
      final baselines = _lineBaselines(
        paragraph,
        boxes,
        constraints,
        childConstraints,
      );
      final painter = _painter(
        paragraph,
        boxes,
        constraints,
        childConstraints,
        baselines: baselines,
      );
      try {
        return (
          size: constraints.constrain(painter.size),
          baseline: painter.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          ),
        );
      } finally {
        painter.dispose();
      }
    });
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _dry(constraints)?.size ?? super.computeDryLayout(constraints);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) =>
      _dry(constraints)?.baseline ??
      super.computeDryBaseline(constraints, baseline);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _dry(BoxConstraints(maxWidth: width))?.size.height ??
      super.computeMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _dry(BoxConstraints(maxWidth: width))?.size.height ??
      super.computeMaxIntrinsicHeight(width);
}

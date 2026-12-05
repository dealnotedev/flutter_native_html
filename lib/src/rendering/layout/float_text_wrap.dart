import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart' show IterableProperty, listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../accessibility/paragraph_semantics.dart';
import '../text_wrapping.dart' show copyTextSpan;
import 'dry_baseline.dart';
import 'final_line_break_trim.dart';
import 'float_flow.dart';
import 'inline_box_fragments.dart' show InlineBoxSpan;
import 'inline_selection.dart' show SelectionRun;
import 'inline_vertical_align.dart' show isTextFragmentBox;

/// A paragraph whose line boxes are shortened next to the floats beside it
/// and take the full width below them (CSS 2.1 §9.5), line by line.
///
/// Outside a [FloatFlow], or with no float beside it, it is [paragraph]
/// itself. In a flow with floats ([CssFloatParticipant.floatExclusions]),
/// it splits the text of [text] (the [Text] in [paragraph]) at the line
/// breaks where the space beside the floats changes and lays each run of
/// lines out at the width of its band: the lines beside a left float start
/// at the float's right edge, the lines below it at the paragraph's left
/// edge. A line too narrow for the word that starts it moves below the
/// floats, as in a browser. Each run is a separate [Text] ([wrapSegment]
/// wraps it), so links, styles and selection carry over.
class FloatWrapText extends RenderObjectWidget {
  /// Wraps [paragraph], whose text is [text].
  const FloatWrapText({
    super.key,
    required this.paragraph,
    required this.text,
    this.wrapSegment,
    this.trimsFinalBreak = false,
  });

  /// The paragraph as laid out when nothing floats beside it.
  final Widget paragraph;

  /// The paragraph's text, split into runs of lines beside floats.
  final Text text;

  /// Wraps each run of lines (selection helpers of [paragraph]).
  final Widget Function(Widget segment)? wrapSegment;

  /// Whether the run that ends with the text's final forced break ends
  /// with its last line of text ([wrapSegment] trims it), as [paragraph]
  /// does.
  final bool trimsFinalBreak;

  /// The span of [text], as a [RenderParagraph] counts its offsets.
  InlineSpan get _span => text.textSpan ?? TextSpan(text: text.data);

  Widget _build(List<FloatTextRun>? plan) {
    if (plan == null) return paragraph;
    final span = _span;
    return _FloatTextRuns(
      runs: plan,
      children: [
        for (var i = 0; i < plan.length; i++)
          // A selection copies the runs as one paragraph.
          SelectionRun(
            paragraph: plan,
            index: i,
            // The forced break that ended the run before is not in either.
            breakBefore: i > 0 && plan[i].start > plan[i - 1].end,
            child: _segment(_runSpan(span, plan[i])),
          ),
      ],
    );
  }

  /// The text of [run]: its part of [span], the last line of a justified
  /// run spread over the run's width.
  InlineSpan _runSpan(InlineSpan span, FloatTextRun run) {
    final lastLine = run.lastLineStart;
    if (lastLine == null || lastLine <= run.start || lastLine >= run.end) {
      return sliceInlineSpan(span, run.start, run.end);
    }
    final text = span.toPlainText(includeSemanticsLabels: false);
    var end = run.end;
    while (end > lastLine && text.codeUnitAt(end - 1) == 0x20) {
      end--;
    }
    var spaces = 0;
    for (var i = lastLine; i < end; i++) {
      if (text.codeUnitAt(i) == 0x20) spaces++;
    }
    if (spaces == 0) return sliceInlineSpan(span, run.start, run.end);
    return TextSpan(
      children: [
        sliceInlineSpan(span, run.start, lastLine),
        TextSpan(
          style: TextStyle(wordSpacing: run.lastLineSpace / spaces),
          children: [sliceInlineSpan(span, lastLine, run.end)],
        ),
      ],
    );
  }

  Widget _segment(InlineSpan span) {
    final text = this.text;
    final Widget segment = Text.rich(
      span,
      style: text.style,
      strutStyle: text.strutStyle,
      textAlign: text.textAlign,
      textDirection: text.textDirection,
      locale: text.locale,
      softWrap: text.softWrap,
      overflow: text.overflow,
      textScaler: text.textScaler,
      maxLines: text.maxLines,
      textWidthBasis: text.textWidthBasis,
      textHeightBehavior: text.textHeightBehavior,
      selectionColor: text.selectionColor,
    );
    final accessible = HtmlParagraphSemantics.wrap(span, segment);
    return wrapSegment?.call(accessible) ?? accessible;
  }

  @override
  RenderObjectElement createElement() => _FloatWrapTextElement(this);

  @override
  RenderFloatWrapText createRenderObject(BuildContext context) =>
      RenderFloatWrapText();
}

/// A run of a [FloatWrapText]'s lines laid out at one width: the text from
/// [start] to [end] (UTF-16 offsets), [width] px wide at [left], [skip] px
/// below the run before it (lines moved below a float).
@immutable
class FloatTextRun {
  /// Creates the run.
  const FloatTextRun(
    this.start,
    this.end,
    this.left,
    this.width,
    this.skip, {
    this.lastLineStart,
    this.lastLineSpace = 0,
  });

  /// In justified text, the first offset of the run's last line, which a
  /// line break of the paragraph follows: it is justified too (by
  /// [lastLineSpace] more space between its words), not left as the last
  /// line of a paragraph. Null otherwise.
  final int? lastLineStart;

  /// The space the words of the last line spread over (see
  /// [lastLineStart]).
  final double lastLineSpace;

  /// The first offset of the run's text.
  final int start;

  /// The offset after the run's text.
  final int end;

  /// The run's left edge in the paragraph.
  final double left;

  /// The width the run's lines are laid out at.
  final double width;

  /// The space above the run.
  final double skip;

  @override
  bool operator ==(Object other) =>
      other is FloatTextRun &&
      other.start == start &&
      other.end == end &&
      other.left == left &&
      other.width == width &&
      other.skip == skip &&
      other.lastLineStart == lastLineStart &&
      other.lastLineSpace == lastLineSpace;

  @override
  int get hashCode =>
      Object.hash(start, end, left, width, skip, lastLineStart, lastLineSpace);

  @override
  String toString() => 'FloatTextRun($start-$end, $left+$width, skip $skip)';
}

/// The part of [span] between the UTF-16 offsets [start] and [end], with
/// the styles, recognizers and placeholders of that part (a placeholder
/// counts as one code unit, as in a paragraph).
InlineSpan sliceInlineSpan(InlineSpan span, int start, int end) {
  var position = 0;
  InlineSpan? visit(InlineSpan node) {
    if (node is TextSpan) {
      final from = position;
      final text = node.text;
      String? kept;
      if (text != null) {
        position += text.length;
        final a = math.max(from, start);
        final b = math.min(position, end);
        if (b > a) {
          kept = a == from && b == position
              ? text
              : text.substring(a - from, b - from);
        }
      }
      final children = node.children;
      List<InlineSpan>? keptChildren;
      var same = identical(kept, text);
      if (children != null) {
        for (final child in children) {
          final sliced = visit(child);
          if (!identical(sliced, child)) same = false;
          if (sliced != null) (keptChildren ??= []).add(sliced);
        }
      }
      if (same) return node;
      if (kept == null && keptChildren == null) return null;
      if (node is InlineBoxSpan) {
        // A piece of an inline box: the edges cut off are not drawn
        // (`box-decoration-break: slice`).
        return node.copy(
          box: node.box.withEdges(start: start <= from, end: end >= position),
          text: kept ?? '',
          children: keptChildren ?? const [],
        );
      }
      return copyTextSpan(
        node,
        text: kept ?? '',
        children: keptChildren ?? const [],
      );
    }
    final length = node is PlaceholderSpan
        ? 1
        : node.toPlainText(includeSemanticsLabels: false).length;
    final from = position;
    position += length;
    return from >= start && from < end ? node : null;
  }

  return visit(span) ?? const TextSpan(text: '');
}

class _FloatWrapTextElement extends RenderObjectElement {
  _FloatWrapTextElement(FloatWrapText super.widget);

  @override
  RenderFloatWrapText get renderObject =>
      super.renderObject as RenderFloatWrapText;

  Element? _child;

  // The plan the child was built for (null: the whole paragraph).
  List<FloatTextRun>? _builtPlan;

  // The runs are rebuilt during layout, as LayoutBuilder rebuilds: dirty
  // descendants rebuild there too, so the child is never stale when the
  // plan is measured.
  @override
  BuildScope get buildScope => _buildScope;

  late final BuildScope _buildScope = BuildScope(
    scheduleRebuild: _scheduleRebuild,
  );

  bool _deferredCallbackScheduled = false;
  void _scheduleRebuild() {
    if (_deferredCallbackScheduled) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      // Dirtied while the tree builds or lays out: the layout callback
      // rebuilds them.
      renderObject.scheduleLayoutCallback();
      return;
    }
    _deferredCallbackScheduled = true;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      SchedulerBinding.instance.scheduleFrameCallback(_frameCallback);
    } else {
      // Before this frame's build: still in this frame.
      scheduleMicrotask(() => _frameCallback(Duration.zero));
    }
  }

  void _frameCallback(Duration timestamp) {
    _deferredCallbackScheduled = false;
    if (!mounted) return;
    // Dirty descendants (an image that has loaded) rebuild before layout:
    // an ancestor that measures this paragraph's intrinsic size before
    // laying it out (a table sizing its columns) then measures them as
    // they are. Rebuilt during this box's layout, they would change its
    // size after the ancestor has used it.
    owner!.buildScope(this);
    renderObject.scheduleLayoutCallback();
  }

  @override
  void visitChildren(ElementVisitor visitor) {
    if (_child != null) visitor(_child!);
  }

  @override
  void forgetChild(Element child) {
    assert(child == _child);
    _child = null;
    super.forgetChild(child);
  }

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    renderObject._element = this;
    // Built now, not at layout: an ancestor may ask for intrinsic sizes
    // before the first layout (a table measuring its cells).
    _builtPlan = null;
    _child = updateChild(_child, (widget as FloatWrapText)._build(null), null);
  }

  @override
  void update(FloatWrapText newWidget) {
    super.update(newWidget);
    // New text: the whole paragraph again; layout plans it anew.
    renderObject._resetPlan();
    _builtPlan = null;
    _child = updateChild(_child, newWidget._build(null), null);
  }

  @override
  void performRebuild() {
    renderObject.scheduleLayoutCallback();
    super.performRebuild();
  }

  @override
  void unmount() {
    renderObject._element = null;
    super.unmount();
  }

  /// Rebuilds the child for the render object's current plan, and any
  /// dirty descendant (during layout).
  void _layoutCallback() {
    final plan = renderObject._plan;
    void build() {
      _builtPlan = plan;
      _child = updateChild(
        _child,
        (widget as FloatWrapText)._build(plan),
        null,
      );
    }

    owner!.buildScope(this, listEquals(plan, _builtPlan) ? null : build);
  }

  @override
  void insertRenderObjectChild(RenderObject child, Object? slot) {
    assert(slot == null);
    renderObject.child = child as RenderBox;
  }

  @override
  void moveRenderObjectChild(
    RenderObject child,
    Object? oldSlot,
    Object? newSlot,
  ) {
    assert(false);
  }

  @override
  void removeRenderObjectChild(RenderObject child, Object? slot) {
    assert(renderObject.child == child);
    renderObject.child = null;
  }
}

/// The render object of a [FloatWrapText].
class RenderFloatWrapText extends RenderBox
    with
        RenderObjectWithChildMixin<RenderBox>,
        RenderObjectWithLayoutCallbackMixin,
        CssFloatParticipant,
        CssFloatAnchorHost {
  _FloatWrapTextElement? _element;

  @override
  double get firstLineStart => _plan?.first.left ?? 0;

  @override
  List<CssFloatAnchorLine?> get floatAnchors {
    final element = _element;
    final child = this.child;
    if (element == null || child == null || !child.hasSize) return const [];
    final anchors = <CssFloatAnchorLine?>[];
    // The marks copy as nothing, so their plain text is a selection filler:
    // they are found in the spans.
    var offset = 0;
    (element.widget as FloatWrapText)._span.visitChildren((span) {
      if (span is TextSpan) {
        final text = span.text;
        if (text == floatAnchorMark) anchors.add(_anchorLine(offset));
        offset += text?.length ?? 0;
      } else if (span is PlaceholderSpan) {
        offset += 1;
      }
      return true;
    });
    return anchors;
  }

  /// The line holding the text offset [index], in this box's coordinates.
  CssFloatAnchorLine? _anchorLine(int index) {
    final child = this.child;
    RenderParagraph? paragraph;
    var local = index;
    final plan = _plan;
    if (plan == null) {
      paragraph = _paragraphIn(child);
    } else if (child is _RenderFloatTextRuns) {
      var run = 0;
      for (
        var box = child.firstChild;
        box != null;
        box = child.childAfter(box)
      ) {
        if (run >= plan.length) break;
        final range = plan[run++];
        if (index >= range.start &&
            (index < range.end || identical(box, child.lastChild))) {
          paragraph = _paragraphIn(box);
          local = index - range.start;
          break;
        }
      }
    }
    if (paragraph == null || !paragraph.hasSize) return null;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: local, extentOffset: local + 1),
      boxHeightStyle: BoxHeightStyle.max,
    );
    if (boxes.isEmpty) return null;
    final box = boxes.first;
    // The caret at the start of the line: its left end, or its right end
    // in right-to-left text.
    final rtl = box.direction == TextDirection.rtl;
    // This is a descendant queried during the flow's layout. Its width
    // constraint reaches the line's visual edge without reading its size.
    var edge = 0.0;
    if (rtl) {
      final constraints = paragraph.constraints;
      edge = constraints.hasBoundedWidth
          ? constraints.maxWidth
          : paragraph.getMaxIntrinsicWidth(double.infinity);
    }
    final lineStart = paragraph.getPositionForOffset(
      Offset(edge, (box.top + box.bottom) / 2),
    );
    final startX = paragraph.getOffsetForCaret(lineStart, Rect.zero).dx;
    final before = rtl ? startX - box.right : box.left - startX;
    final origin = _offsetInThis(paragraph);
    return (
      top: origin.dy + box.top,
      bottom: origin.dy + box.bottom,
      before: math.max(0.0, before),
    );
  }

  /// The offset of [node], a laid-out descendant, in this box.
  Offset _offsetInThis(RenderObject node) {
    var offset = Offset.zero;
    RenderObject? current = node;
    while (current != null && !identical(current, this)) {
      final data = current.parentData;
      if (data is BoxParentData) offset += data.offset;
      current = current.parent;
    }
    return offset;
  }

  /// The paragraph [node] is or holds through single-child boxes.
  static RenderParagraph? _paragraphIn(RenderObject? node) {
    for (var depth = 0; node != null && depth < 16; depth++) {
      if (node is RenderParagraph) return node;
      if (node is RenderObjectWithChildMixin<RenderBox>) {
        node = node.child;
      } else {
        return null;
      }
    }
    return null;
  }

  // The runs the child is laid out as; null for the whole paragraph.
  List<FloatTextRun>? _plan;

  /// The runs of lines at the last layout; null when the paragraph was laid
  /// out whole.
  List<FloatTextRun>? get debugRuns => _plan;

  /// How many times the runs were rebuilt during layout (tests).
  @visibleForTesting
  int debugPlanBuilds = 0;

  void _resetPlan() {
    if (_plan == null) return;
    _plan = null;
    markNeedsLayout();
  }

  @override
  void layoutCallback() => _element?._layoutCallback();

  void _usePlan(List<FloatTextRun>? plan) {
    if (listEquals(plan, _plan)) return;
    _plan = plan;
    debugPlanBuilds++;
    runLayoutCallback();
  }

  @override
  void performLayout() {
    runLayoutCallback();
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final width = constraints.maxWidth;
    final floats = floatExclusions;
    final element = _element;
    List<FloatTextRun>? plan;
    if (floats != null &&
        floats.isNotEmpty &&
        width.isFinite &&
        element != null) {
      final span = (element.widget as FloatWrapText)._span;
      plan = _planRuns(
        floats,
        width,
        span.toPlainText(includeSemanticsLabels: false),
      );
    }
    _usePlan(plan);
    this.child!.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(this.child!.size);
  }

  /// The space beside the floats next to a line from [y] to [y] +
  /// [height]: the band's edges, and where it ends (the next float edge
  /// below; infinite when nothing floats there or below).
  static ({double left, double right, double end}) _band(
    List<CssFloatArea> floats,
    double y,
    double width, {
    double height = 0,
  }) {
    const epsilon = 1e-6;
    var left = 0.0;
    var right = width;
    var end = double.infinity;
    for (final float in floats) {
      final rect = float.rect;
      if (rect.width <= 0 || rect.height <= 0) continue;
      if (rect.top <= y + math.max(epsilon, height - epsilon) &&
          rect.bottom > y + epsilon) {
        if (float.side == 'left') {
          left = math.max(left, rect.right);
        } else {
          right = math.min(right, rect.left);
        }
        end = math.min(end, rect.bottom);
      } else if (rect.top > y + epsilon) {
        end = math.min(end, math.max(rect.top, y + height));
      }
    }
    return (
      left: left.clamp(0.0, width),
      right: right.clamp(0.0, width),
      end: end,
    );
  }

  /// The runs of lines of a paragraph of [text] (its plain text), [width]
  /// px wide, next to [floats]; null when it is laid out whole.
  /// The last plan: the floats, width and text it was made for, its runs
  /// that ended at a line break, and for each of them where its lines end
  /// and the text offset the next run starts at.
  ({
    List<CssFloatArea> floats,
    double width,
    String text,
    InlineSpan span,
    List<FloatTextRun> runs,
    List<double> bottoms,
    List<int> nexts,
  })?
  _planned;

  /// With [dry], the paragraph laid out whole (not laid out yet, or for a
  /// dry layout), the runs are measured from its text and the dry sizes of
  /// its inline boxes instead of laying the child out, and the last plan
  /// is neither reused nor kept.
  List<FloatTextRun>? _planRuns(
    List<CssFloatArea> floats,
    double width,
    String text, {
    RenderParagraph? dry,
  }) {
    final length = text.length;
    var runs = <FloatTextRun>[];
    var bottoms = <double>[];
    var nexts = <int>[];
    var start = 0;
    var y = 0.0;
    // Floats added below the runs of the last plan (a float placed on a
    // later line of this paragraph) leave those runs as they were: the
    // plan goes on from the first run they may change.
    final last = dry == null ? _planned : null;
    final span = (_element!.widget as FloatWrapText)._span;
    if (last != null &&
        last.width == width &&
        identical(last.span, span) &&
        last.text == text &&
        floats.length > last.floats.length) {
      var same = true;
      for (var i = 0; i < last.floats.length && same; i++) {
        same = floats[i] == last.floats[i];
      }
      if (same) {
        var from = double.infinity;
        for (final float in floats.skip(last.floats.length)) {
          from = math.min(from, float.rect.top);
        }
        var keep = 0;
        while (keep < last.runs.length && last.bottoms[keep] <= from + 1e-6) {
          keep++;
        }
        if (keep > 0) {
          runs = last.runs.sublist(0, keep);
          bottoms = last.bottoms.sublist(0, keep);
          nexts = last.nexts.sublist(0, keep);
          start = nexts.last;
          y = bottoms.last;
        }
      }
    }
    var skip = 0.0;
    // The height of the first line of the rest, once measured: a float
    // that starts beside it shortens it too.
    var lineHeight = 0.0;
    var remeasuredAt = double.nan;
    for (var guard = 0; guard < 256 && start < length; guard++) {
      final band = _band(floats, y, width, height: lineHeight);
      final available = band.right - band.left;
      if (band.end == double.infinity) {
        runs.add(FloatTextRun(start, length, band.left, available, skip));
        start = length;
        break;
      }
      if (available < 1) {
        // No room beside the floats: the lines move below them.
        skip += band.end - y;
        y = band.end;
        lineHeight = 0;
        continue;
      }
      final rest = FloatTextRun(start, length, band.left, available, skip);
      final measured = dry != null
          ? _dryLinesOf(dry, start, available, until: band.end - y)
          : _measureRest([...runs, rest], width, available, band.end - y);
      if (measured == null) {
        // Content this box cannot split: the whole rest in this band.
        runs.add(rest);
        start = length;
        break;
      }
      final (:lines, :total) = measured;
      if (y != remeasuredAt &&
          lines.first.height > lineHeight + 1e-6 &&
          _band(floats, y, width, height: lines.first.height) != band) {
        // A float starts beside the first line: measure it again.
        lineHeight = lines.first.height;
        remeasuredAt = y;
        continue;
      }
      lineHeight = 0;
      var inBand = 0;
      while (inBand < lines.length && y + lines[inBand].top < band.end - 1e-6) {
        inBand++;
      }
      // A line whose word does not fit beside the floats (the paragraph
      // broke inside it) moves below them with the lines after it, as does
      // a line wider than the band: content the text engine cannot break
      // (a `white-space:nowrap` run) overflows it.
      var tooNarrow = -1;
      if (available < width - 0.5) {
        for (var i = 0; i < inBand; i++) {
          if (lines[i].brokenWord || lines[i].width > available + 0.5) {
            tooNarrow = i;
            break;
          }
        }
      }
      if (tooNarrow == 0) {
        skip += band.end - y;
        y = band.end;
        continue;
      }
      if (tooNarrow < 0 && inBand >= total) {
        runs.add(rest);
        start = length;
        break;
      }
      final next = tooNarrow > 0 ? tooNarrow : inBand;
      final split = start + lines[next].start;
      if (split <= start) {
        runs.add(rest);
        start = length;
        break;
      }
      // A forced break ends the run; kept, it would start an empty line.
      final forced = text.codeUnitAt(split - 1) == 0x0A;
      final end = forced ? split - 1 : split;
      // Justified text: the run's last line goes on in the next run, so it
      // is justified like the paragraph's other lines.
      final lastLine = lines[next - 1];
      final justify =
          !forced &&
          next > 0 &&
          (dry ?? _lastRunParagraph())?.textAlign == TextAlign.justify &&
          available - lastLine.width > 0.5;
      runs.add(
        FloatTextRun(
          start,
          end,
          band.left,
          available,
          skip,
          lastLineStart: justify ? start + lastLine.start : null,
          lastLineSpace: justify ? available - lastLine.width - 0.5 : 0,
        ),
      );
      skip = 0;
      y += lines[next].top;
      start = split;
      bottoms.add(y);
      nexts.add(split);
      if (tooNarrow > 0) {
        skip = band.end - y;
        y = band.end;
      }
    }
    if (dry == null) {
      _planned = (
        floats: floats,
        width: width,
        text: text,
        span: span,
        runs: List.unmodifiable(runs.sublist(0, bottoms.length)),
        bottoms: List.unmodifiable(bottoms),
        nexts: List.unmodifiable(nexts),
      );
    }
    if (start < length) {
      runs.add(FloatTextRun(start, length, 0, width, skip));
    }
    if (runs.length == 1 &&
        runs.single.left == 0 &&
        runs.single.width == width &&
        runs.single.skip == 0) {
      return null;
    }
    return runs;
  }

  /// The paragraph of the last run of the laid-out child.
  RenderParagraph? _lastRunParagraph() {
    RenderObject? node = child;
    if (node is _RenderFloatTextRuns) node = node.lastChild;
    for (var depth = 0; node != null && depth < 16; depth++) {
      if (node is RenderParagraph) return node;
      if (node is RenderObjectWithChildMixin<RenderBox>) {
        node = node.child;
      } else {
        return null;
      }
    }
    return null;
  }

  /// The lines of [paragraph] laid out [width] px wide, as far as the
  /// first line that starts at or below [until] (the lines beside a band
  /// of floats and the one after them): each line's top, its first offset,
  /// and whether it ends inside a word; and how many lines it has in all.
  ///
  /// Only those lines are measured: past a narrow band the rest of a long
  /// paragraph has hundreds of lines, and measuring each of them for every
  /// band made wrapping quadratic in the paragraph's length.
  static ({
    List<
      ({double top, double height, int start, bool brokenWord, double width})
    >
    lines,
    int total,
  })?
  _linesOf(
    RenderParagraph? paragraph,
    double width, {
    double until = double.infinity,
  }) {
    if (paragraph == null || !paragraph.hasSize) return null;
    final dimensions = <PlaceholderDimensions>[];
    for (
      var box = paragraph.firstChild;
      box != null;
      box = paragraph.childAfter(box)
    ) {
      final span = (box.parentData! as TextParentData).span;
      if (span == null || !box.hasSize) {
        dimensions.add(PlaceholderDimensions.empty);
        continue;
      }
      // Only the paragraph may read its children's sizes: their dry
      // layout is the same.
      dimensions.add(_placeholder(box, span, box.constraints));
    }
    return _linesFrom(paragraph, paragraph.text, dimensions, width, until);
  }

  /// The lines of the text of [paragraph] from the offset [start] on, as
  /// a run of it laid out [width] px wide would have them (see
  /// [_linesOf]), from its text and the dry sizes of its inline boxes: the
  /// paragraph need not be laid out.
  static ({
    List<
      ({double top, double height, int start, bool brokenWord, double width})
    >
    lines,
    int total,
  })?
  _dryLinesOf(
    RenderParagraph paragraph,
    int start,
    double width, {
    double until = double.infinity,
  }) {
    final (:text, :dimensions) = _drySlice(
      paragraph,
      start,
      null,
      BoxConstraints(maxWidth: width),
    );
    return _linesFrom(paragraph, text, dimensions, width, until);
  }

  /// The part of [paragraph]'s text from [start] to [end] (the rest when
  /// null), and the dry sizes under [constraints] of the inline boxes in
  /// it.
  static ({InlineSpan text, List<PlaceholderDimensions> dimensions}) _drySlice(
    RenderParagraph paragraph,
    int start,
    int? end,
    BoxConstraints constraints,
  ) {
    final span = paragraph.text;
    final last = end ?? span.toPlainText(includeSemanticsLabels: false).length;
    // The text offset of each inline box, in child order.
    final offsets = <int>[];
    var offset = 0;
    span.visitChildren((child) {
      if (child is PlaceholderSpan) {
        offsets.add(offset);
        offset += 1;
      } else if (child is TextSpan) {
        offset += child.text?.length ?? 0;
      }
      return true;
    });
    final dimensions = <PlaceholderDimensions>[];
    var index = 0;
    for (
      var box = paragraph.firstChild;
      box != null;
      box = paragraph.childAfter(box), index++
    ) {
      if (index >= offsets.length) break;
      final at = offsets[index];
      if (at < start || at >= last) continue;
      final placeholder = (box.parentData! as TextParentData).span;
      dimensions.add(
        placeholder == null
            ? PlaceholderDimensions.empty
            : _placeholder(box, placeholder, constraints),
      );
    }
    return (text: sliceInlineSpan(span, start, last), dimensions: dimensions);
  }

  /// The dimensions of [box], the inline box of [span] in a paragraph,
  /// from its dry layout under [constraints].
  static PlaceholderDimensions _placeholder(
    RenderBox box,
    PlaceholderSpan span,
    BoxConstraints constraints,
  ) {
    var size = _drySize(box, constraints);
    // A box of text the engine may not break (a `white-space:nowrap` run)
    // overflows a line narrower than it: measured at its own width, its
    // line is wider than a band beside floats, which moves it below them.
    if (constraints.hasBoundedWidth &&
        size.width >= constraints.maxWidth - 0.5 &&
        isTextFragmentBox(span)) {
      final natural = _drySize(
        box,
        BoxConstraints(maxHeight: constraints.maxHeight),
      );
      if (natural.width > size.width) size = natural;
    }
    double? baselineOffset;
    if (span.alignment == PlaceholderAlignment.baseline) {
      baselineOffset =
          cssDryBaselineOf(box, constraints, span.baseline!) ?? size.height;
    }
    return PlaceholderDimensions(
      size: size,
      alignment: span.alignment,
      baseline: span.baseline,
      baselineOffset: baselineOffset,
    );
  }

  /// A text painter for [text] with the settings of [paragraph]; justified
  /// lines measure at their natural width (the breaks are the same
  /// whatever the alignment).
  static TextPainter _painterFor(RenderParagraph paragraph, InlineSpan text) =>
      TextPainter(
        text: text,
        textAlign: paragraph.textAlign == TextAlign.justify
            ? TextAlign.start
            : paragraph.textAlign,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        maxLines: paragraph.maxLines,
        locale: paragraph.locale,
        strutStyle: paragraph.strutStyle,
        textWidthBasis: paragraph.textWidthBasis,
        textHeightBehavior: paragraph.textHeightBehavior,
        ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '…' : null,
      );

  /// The width [paragraph] lays its lines out at in a box [width] px wide.
  static double _lineWidth(RenderParagraph paragraph, double width) =>
      paragraph.softWrap || paragraph.overflow == TextOverflow.ellipsis
      ? width
      : double.infinity;

  /// The lines of [span] laid out [width] px wide with the settings of
  /// [paragraph] and the inline box [dimensions] (see [_linesOf]).
  static ({
    List<
      ({double top, double height, int start, bool brokenWord, double width})
    >
    lines,
    int total,
  })
  _linesFrom(
    RenderParagraph paragraph,
    InlineSpan span,
    List<PlaceholderDimensions> dimensions,
    double width,
    double until,
  ) {
    final painter = _painterFor(paragraph, span);
    try {
      painter.setPlaceholderDimensions(dimensions);
      painter.layout(maxWidth: _lineWidth(paragraph, width));
      final metrics = painter.computeLineMetrics();
      final text = span.toPlainText(includeSemanticsLabels: false);
      final lines =
          <
            ({
              double top,
              double height,
              int start,
              bool brokenWord,
              double width,
            })
          >[];
      var top = 0.0;
      for (var i = 0; i < metrics.length; i++) {
        // The first line at or below [until] is the last one needed.
        if (i > 0 && lines.last.top >= until - 1e-6) break;
        final line = metrics[i];
        final int start;
        if (i == 0) {
          start = 0;
        } else {
          final position = painter.getPositionForOffset(
            Offset(line.left + line.width / 2, top + line.height / 2),
          );
          start = painter.getLineBoundary(position).start;
        }
        lines.add((
          top: top,
          height: line.height,
          start: start,
          brokenWord: false,
          width: line.width,
        ));
        top += line.height;
      }
      // A line that ends inside a word was broken because the word does
      // not fit: a browser moves such a line below the floats instead.
      for (var i = 0; i + 1 < lines.length; i++) {
        final end = lines[i + 1].start;
        if (end > 0 &&
            end < text.length &&
            !_breakable(text.codeUnitAt(end - 1)) &&
            !_breakable(text.codeUnitAt(end)) &&
            painter.getWordBoundary(TextPosition(offset: end - 1)).end > end) {
          final line = lines[i];
          lines[i] = (
            top: line.top,
            height: line.height,
            start: line.start,
            brokenWord: true,
            width: line.width,
          );
        }
      }
      return (lines: lines, total: metrics.length);
    } finally {
      painter.dispose();
    }
  }

  /// The dry size of [box], an inline child of a paragraph, under
  /// [constraints].
  static Size _drySize(RenderBox box, BoxConstraints constraints) {
    var outermost = false;
    assert(() {
      // Content without a dry layout counts as empty instead of throwing.
      if (!RenderObject.debugCheckingIntrinsics) {
        RenderObject.debugCheckingIntrinsics = true;
        outermost = true;
      }
      return true;
    }());
    try {
      return box.getDryLayout(constraints);
    } finally {
      assert(() {
        if (outermost) RenderObject.debugCheckingIntrinsics = false;
        return true;
      }());
    }
  }

  /// Lays the child out as [runs], the last of them the rest of the text
  /// [available] px wide, and gives that rest's lines as far as [until]
  /// (see [_linesOf]).
  ({
    List<
      ({double top, double height, int start, bool brokenWord, double width})
    >
    lines,
    int total,
  })?
  _measureRest(
    List<FloatTextRun> runs,
    double width,
    double available,
    double until,
  ) {
    _usePlan(runs);
    child!.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    return _linesOf(_lastRunParagraph(), available, until: until);
  }

  @override
  double? dryHeightBeside(
    BoxConstraints constraints,
    List<CssFloatArea> floats,
  ) {
    // The paragraph laid out whole (before a layout beside floats) is
    // measured; a box laid out as runs is not.
    final paragraph = _plan == null ? _paragraphIn(child) : null;
    final element = _element;
    if (paragraph == null || element == null) return null;
    final width = constraints.maxWidth;
    if (floats.isEmpty || !width.isFinite) {
      return getDryLayout(constraints).height;
    }
    final widget = element.widget as FloatWrapText;
    final text = widget._span.toPlainText(includeSemanticsLabels: false);
    final runs = _planRuns(floats, width, text, dry: paragraph);
    if (runs == null) return getDryLayout(constraints).height;
    final trimsFinalBreak = widget.trimsFinalBreak;
    // Each run is a paragraph of its part of the text at its width, as
    // the layout builds it.
    var height = 0.0;
    for (final run in runs) {
      final (:text, :dimensions) = _drySlice(
        paragraph,
        run.start,
        run.end,
        BoxConstraints(maxWidth: run.width),
      );
      final painter = _painterFor(paragraph, text);
      try {
        painter
          ..setPlaceholderDimensions(dimensions)
          ..layout(maxWidth: _lineWidth(paragraph, run.width));
        var runHeight = painter.height;
        final plain = text.toPlainText(includeSemanticsLabels: false);
        if (trimsFinalBreak &&
            plain.endsWith('\n') &&
            !painter.didExceedMaxLines) {
          runHeight = heightBeforeFinalBreak(painter);
        }
        height += run.skip + runHeight;
      } finally {
        painter.dispose();
      }
    }
    return constraints.constrainHeight(height);
  }

  // White space, a hyphen or a zero-width break opportunity.
  static bool _breakable(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x2D ||
      unit == 0x200B ||
      unit == 0xFFFC;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      child?.getDryLayout(constraints) ?? constraints.smallest;

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    return cssDryBaselineOf(child, constraints, baseline);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline);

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
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child != null) context.paintChild(child, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      child?.hitTest(result, position: position) ?? false;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IterableProperty<FloatTextRun>('runs', _plan));
  }
}

/// The runs of a [FloatWrapText] beside floats, top to bottom.
class _FloatTextRuns extends MultiChildRenderObjectWidget {
  const _FloatTextRuns({required this.runs, required super.children});

  final List<FloatTextRun> runs;

  @override
  _RenderFloatTextRuns createRenderObject(BuildContext context) =>
      _RenderFloatTextRuns(runs);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFloatTextRuns renderObject,
  ) {
    renderObject.runs = runs;
  }
}

class _RunParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFloatTextRuns extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RunParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RunParentData> {
  _RenderFloatTextRuns(this._runs);

  List<FloatTextRun> _runs;
  set runs(List<FloatTextRun> value) {
    if (listEquals(value, _runs)) return;
    _runs = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RunParentData) {
      child.parentData = _RunParentData();
    }
  }

  // Each child with its run, and the run's constraints in a box [width]
  // px wide.
  Iterable<(RenderBox, FloatTextRun, BoxConstraints)> _children(
    double width,
  ) sync* {
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (index >= _runs.length) return;
      final run = _runs[index++];
      final runWidth = width.isFinite ? math.min(run.width, width) : run.width;
      yield (
        child,
        run,
        BoxConstraints.tightFor(width: math.max(0.0, runWidth)),
      );
    }
  }

  double _stack(double width, double Function(RenderBox, BoxConstraints) h) {
    var y = 0.0;
    for (final (child, run, constraints) in _children(width)) {
      y += run.skip + h(child, constraints);
    }
    return y;
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    var y = 0.0;
    for (final (child, run, childConstraints) in _children(width)) {
      y += run.skip;
      child.layout(childConstraints, parentUsesSize: true);
      (child.parentData! as _RunParentData).offset = Offset(run.left, y);
      y += child.size.height;
    }
    size = constraints.constrain(
      Size(width.isFinite ? width : computeMaxIntrinsicWidth(0), y),
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final height = _stack(
      width,
      (child, childConstraints) => child.getDryLayout(childConstraints).height,
    );
    return constraints.constrain(
      Size(width.isFinite ? width : computeMaxIntrinsicWidth(0), height),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    for (final (child, run, childConstraints) in _children(
      constraints.maxWidth,
    )) {
      final result = cssDryBaselineOf(child, childConstraints, baseline);
      return result == null ? null : result + run.skip;
    }
    return null;
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  double computeMinIntrinsicWidth(double height) {
    var widest = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      widest = math.max(widest, child.getMinIntrinsicWidth(height));
    }
    return widest;
  }

  // The runs on one line: about the whole paragraph's longest line.
  @override
  double computeMaxIntrinsicWidth(double height) {
    var sum = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      sum += child.getMaxIntrinsicWidth(height);
    }
    return sum;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _stack(width, (child, c) => child.getMinIntrinsicHeight(c.maxWidth));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _stack(width, (child, c) => child.getMaxIntrinsicHeight(c.maxWidth));

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

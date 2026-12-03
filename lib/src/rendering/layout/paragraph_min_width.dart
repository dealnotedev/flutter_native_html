import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../text_wrapping.dart';
import 'inline_advances.dart';

/// Measures alternate break opportunities for min-content only. Inline boxes
/// keep their own intrinsic widths and the visible paragraph uses the engine's
/// normal fallback breaking for overflow-wrap:anywhere.
class ParagraphMinWidth extends SingleChildRenderObjectWidget {
  const ParagraphMinWidth({
    super.key,
    this.breaks = const [],
    bool? wraps,
    super.child,
  }) : wraps = wraps ?? breaks.length > 0;

  /// The extra break opportunities.
  final List<int> breaks;

  /// Whether the paragraph wraps; its min-content width is then measured
  /// without a line limit (a `-webkit-line-clamp:1` paragraph, for which
  /// the text engine reports its whole line). A paragraph that does not
  /// wrap is as wide as its longest line.
  final bool wraps;

  /// How many text layouts min-content measurements made (for tests that
  /// bound the work: one per measured paragraph).
  @visibleForTesting
  static int debugLayoutCount = 0;

  /// The length of the text the last min-content measurement laid out
  /// (for tests: the isolated segments are not part of it).
  @visibleForTesting
  static int debugLastMeasuredLength = 0;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderParagraphMinWidth(breaks, wraps);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderParagraphMinWidth)
      ..breaks = breaks
      ..wraps = wraps;
  }
}

class _RenderParagraphMinWidth extends RenderProxyBox {
  _RenderParagraphMinWidth(this._breaks, this._wraps);

  List<int> _breaks;
  set breaks(List<int> value) {
    if (identical(_breaks, value)) return;
    _breaks = value;
    markNeedsLayout();
  }

  bool _wraps;
  set wraps(bool value) {
    if (value == _wraps) return;
    _wraps = value;
    markNeedsLayout();
  }

  // The paragraph's baseline or none (RenderProxyBox treats none as
  // unsupported in debug builds).
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(constraints, baseline);

  @override
  double computeMinIntrinsicWidth(double height) {
    if (!_wraps) return super.computeMaxIntrinsicWidth(height);

    // Text.rich adds a mouse region under a SelectionArea.
    RenderBox? paragraph = child;
    while (paragraph is RenderProxyBox) {
      paragraph = paragraph.child;
    }
    if (paragraph is! RenderParagraph || paragraph.text is! TextSpan) {
      return super.computeMinIntrinsicWidth(height);
    }
    final dimensions = <PlaceholderDimensions>[];
    paragraph.visitChildren((child) {
      final box = child as RenderBox;
      final span = (box.parentData! as TextParentData).span!;
      dimensions.add(
        PlaceholderDimensions(
          size: Size(box.getMinIntrinsicWidth(double.infinity), 0),
          alignment: span.alignment,
          baseline: span.baseline,
          baselineOffset: 0,
        ),
      );
    });
    // The engine uses zero-width spaces for line layout but may still
    // include the whole word in minIntrinsicWidth. The segments the
    // opted-in breaks isolate are measured here from cluster advances and
    // blanked out; the engine measures the rest with all its other break
    // rules intact, in one layout of the paragraph's lines.
    final segments = isolatedSegments(
      paragraph.text as TextSpan,
      _breaks,
      ClusterAdvances.of(paragraph.textScaler),
    );
    assert(() {
      ParagraphMinWidth.debugLayoutCount++;
      ParagraphMinWidth.debugLastMeasuredLength = segments.blanked
          .toPlainText(includeSemanticsLabels: false)
          .length;
      return true;
    }());
    final painter = TextPainter(
      text: segments.blanked,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      locale: paragraph.locale,
    );
    try {
      painter
        ..setPlaceholderDimensions(dimensions)
        ..layout();
      return math.max(painter.minIntrinsicWidth, segments.widest);
    } finally {
      painter.dispose();
    }
  }
}

/// The segments of [text] that the break [offsets] isolate (between two
/// break opportunities, one of them in [offsets]): the widest one's width
/// from [advances], and [text] with each of them replaced by spaces, so a
/// text layout of it no longer counts them in its min-content width.
///
/// Offsets count code units with one unit per [WidgetSpan], the scheme of
/// [ParagraphWrap.minContentBreaks]. White space, inline boxes and the text
/// edges are break opportunities; every other boundary of a segment is a
/// break of [offsets].
({TextSpan blanked, double widest}) isolatedSegments(
  TextSpan text,
  List<int> offsets,
  ClusterAdvances advances,
) {
  var offset = 0;
  var next = 0; // The index in [offsets] of the next break to reach.
  var widest = 0.0;
  // The open segment: its start, width and whether a break of [offsets]
  // opened it.
  var start = 0;
  var width = 0.0;
  var opened = false;
  var empty = true;
  final blank = <int>[]; // Start and end of each blanked range.

  void close(int end, {required bool byBreak}) {
    if (!empty && (opened || byBreak)) {
      if (width > widest) widest = width;
      if (blank.isNotEmpty && blank.last == start) {
        // Adjacent isolated segments blank as one range.
        blank.last = end;
      } else {
        blank
          ..add(start)
          ..add(end);
      }
    }
    empty = true;
    width = 0;
  }

  void visit(InlineSpan span, TextStyle inherited) {
    if (span is! TextSpan) {
      close(offset, byBreak: false);
      offset++;
      opened = false;
      return;
    }
    final style = span.style == null ? inherited : inherited.merge(span.style);
    final run = span.text;
    if (run != null && run.isNotEmpty) {
      final measure = advances.forStyle(style);
      final base = offset;
      measure.forEachCluster(run, (clusterStart, clusterEnd, advance) {
        final position = base + clusterStart;
        while (next < offsets.length && offsets[next] < position) {
          next++;
        }
        if (next < offsets.length && offsets[next] == position) {
          close(position, byBreak: true);
          start = position;
          opened = true;
        }
        final unit = run.codeUnitAt(clusterStart);
        if (clusterEnd - clusterStart == 1 &&
            (unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d)) {
          // White space: a break opportunity of its own, in no segment.
          close(position, byBreak: false);
          opened = false;
          start = position + 1;
          return;
        }
        if (empty) {
          start = position;
          empty = false;
        }
        width += advance;
      });
      offset += run.length;
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  visit(text, const TextStyle());
  close(offset, byBreak: false);
  if (blank.isEmpty) return (blanked: text, widest: widest);
  return (blanked: _blank(text, blank), widest: widest);
}

/// [root] with each range of [ranges] (start and end pairs, in order)
/// replaced by one space. The text gets shorter: only its min-content
/// width is measured, which does not depend on offsets.
TextSpan _blank(TextSpan root, List<int> ranges) {
  var offset = 0;
  var index = 0;
  InlineSpan visit(InlineSpan span) {
    if (index >= ranges.length) return span;
    if (span is! TextSpan) {
      offset++;
      return span;
    }
    final text = span.text;
    String? replacement;
    if (text != null && text.isNotEmpty) {
      final end = offset + text.length;
      if (ranges[index] < end) {
        final buffer = StringBuffer();
        var from = 0;
        while (index < ranges.length && ranges[index] < end) {
          final rangeStart = math.max(ranges[index], offset) - offset;
          final rangeEnd = math.min(ranges[index + 1], end) - offset;
          buffer
            ..write(text.substring(from, rangeStart))
            ..write(' ');
          from = rangeEnd;
          // A range that goes on in the next span is finished there.
          if (ranges[index + 1] > end) break;
          index += 2;
        }
        buffer.write(text.substring(from));
        replacement = buffer.toString();
      }
      offset = end;
    }
    final children = span.children?.map(visit).toList(growable: false);
    if (replacement == null && children == null) return span;
    return copyTextSpan(span, text: replacement, children: children);
  }

  return visit(root) as TextSpan;
}

/// Tokens at least this long that look like links are breakable for the
/// fit-to-width measurement (see [longTokenBreaks]).
const longTokenMinLength = 20;

final _token = RegExp('[^\\s\\u00a0]{$longTokenMinLength,}');
final _linkLike = RegExp(r'://|^www\.|[/?=&#%]');

/// Min-content break offsets inside long link-like tokens of [text] (URLs,
/// tracking links, long query strings): every cluster boundary of such a
/// token, as `overflow-wrap: break-word` measures it.
///
/// Offsets count code units with one unit per [WidgetSpan], the scheme of
/// [ParagraphWrap.minContentBreaks].
List<int> longTokenBreaks(TextSpan text) {
  final plain = text.toPlainText(
    includeSemanticsLabels: false,
    includePlaceholders: true,
  );
  if (plain.length < longTokenMinLength) return const [];
  final breaks = <int>[];
  for (final match in _token.allMatches(plain)) {
    final token = match.group(0)!;
    if (!_linkLike.hasMatch(token)) continue;
    var offset = match.start;
    var first = true;
    for (final cluster in token.characters) {
      if (!first) breaks.add(offset);
      first = false;
      offset += cluster.length;
    }
  }
  return breaks;
}

/// The sorted union of two sorted break lists.
List<int> mergeBreaks(List<int> a, List<int> b) {
  if (b.isEmpty) return a;
  if (a.isEmpty) return b;
  return {...a, ...b}.toList()..sort();
}

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../css/html_style.dart';
import '../text_wrapping.dart';
import 'inline_advances.dart';

/// A preserved tab character (`white-space: pre`, `pre-wrap`) of a
/// paragraph laid out by [TabStops].
///
/// It is plain text: [TabStops] widens the tab to the next tab stop by
/// giving it extra letter spacing, so the paragraph keeps one text run per
/// line and a selection of the paragraph copies the tab. Any `\t` in the
/// paragraph's text is a tab stop, in a [TabStopSpan] or not; the span only
/// marks one explicitly.
class TabStopSpan extends TextSpan {
  /// A tab of the paragraph's text, drawn with [style].
  const TabStopSpan({super.style}) : super(text: '\t');
}

/// Lays out the tabs of the paragraph below it at CSS tab stops: each tab
/// advances to the next multiple of [tabSize] (spaces of [style]'s font, or
/// a length) from the start of its line, measured after everything before
/// it on the line, inline boxes and images included (CSS Text 3 §4.2). A
/// stop closer than half a space is skipped.
///
/// The positions come from one pass over the paragraph's text: the advance
/// of each grapheme cluster (measured once per style and cluster) is summed
/// from the start of each line, so the work is linear in the length of the
/// text however many tabs it holds. Each tab then gets the letter spacing
/// that takes it to its stop, and the paragraph is laid out once with
/// them. The positions do not depend on the paragraph's width, so a
/// relayout at a new width lays the text out once more and nothing else.
///
/// In `pre-wrap` text, tabs after a soft wrap measure from the start of
/// the wrapped line: the paragraph is laid out again with the wraps of the
/// last layout until they stay put. Kerning across a tab is not modelled.
class TabStops extends SingleChildRenderObjectWidget {
  /// Creates the tab stops of the paragraph in [child].
  const TabStops({
    super.key,
    required this.tabSize,
    required this.style,
    required super.child,
  });

  /// The distance between tab stops; null for 8 spaces.
  final CssTabSize? tabSize;

  /// The block's text style: its space sets the tab stops.
  final TextStyle style;

  @override
  RenderTabStops createRenderObject(BuildContext context) => RenderTabStops(
    tabSize: tabSize,
    style: style,
    textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling,
  );

  @override
  void updateRenderObject(BuildContext context, RenderTabStops renderObject) {
    renderObject
      ..tabSize = tabSize
      ..style = style
      ..textScaler =
          MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
  }
}

/// The render object of [TabStops].
class RenderTabStops extends RenderProxyBox {
  /// Creates the tab stops.
  RenderTabStops({
    required this._tabSize,
    required this._style,
    required this._textScaler,
  });

  CssTabSize? _tabSize;
  set tabSize(CssTabSize? value) {
    if (value == _tabSize) return;
    _tabSize = value;
    _invalidate();
  }

  TextStyle _style;
  set style(TextStyle value) {
    if (value == _style) return;
    _style = value;
    _invalidate();
  }

  TextScaler _textScaler;
  set textScaler(TextScaler value) {
    if (value == _textScaler) return;
    _textScaler = value;
    _invalidate();
  }

  void _invalidate() {
    _space = null;
    _adjusted = null;
    markNeedsLayout();
  }

  ClusterAdvances get _advances => ClusterAdvances.of(_textScaler);

  double? _space;

  /// The advance of a space in the block's font, letter spacing included.
  double get _spaceAdvance => _space ??= _advances.forStyle(_style).of(' ');

  /// The distance between two tab stops.
  double get _interval {
    final length = _tabSize?.length;
    if (length != null) {
      final fontSize = _textScaler.scale(_style.fontSize ?? 14);
      final px = length.resolve(
        fontSize: fontSize,
        rootFontSize: fontSize,
        fallback: 0,
      );
      return px != null && px.isFinite ? math.max(0, px) : 0;
    }
    return (_tabSize?.spaces ?? 8) * _spaceAdvance;
  }

  RenderParagraph? _paragraph() {
    RenderObject? node = child;
    for (var depth = 0; node != null && depth < 8; depth++) {
      if (node is RenderParagraph) return node;
      if (node is! RenderObjectWithChildMixin) return null;
      node = node.child;
    }
    return null;
  }

  /// The text the paragraph's widget gave it, before the tab widths.
  TextSpan? _source;

  /// [_source] with every tab widened to its stop.
  TextSpan? _adjusted;

  /// The inline box widths [_adjusted] was made for.
  List<double> _adjustedFor = const [];

  /// The soft wraps [_adjusted] was made for.
  List<int> _adjustedWraps = const [];

  /// The paragraph's own text: [_source] while the paragraph shows
  /// [_adjusted], otherwise whatever its widget gave it last.
  TextSpan? _sourceOf(RenderParagraph paragraph) {
    final text = paragraph.text;
    if (_adjusted != null && identical(text, _adjusted)) return _source;
    return text is TextSpan ? text : null;
  }

  /// [source] with each tab as wide as the space to its stop, given the
  /// widths of the paragraph's inline boxes in text order. Cached: the
  /// result is the same at every paragraph width.
  TextSpan _adjust(
    TextSpan source,
    List<double> boxWidths, {
    List<int> wrapStarts = const [],
  }) {
    if (_adjusted != null &&
        identical(_source, source) &&
        _sameWidths(_adjustedFor, boxWidths) &&
        _sameOffsets(_adjustedWraps, wrapStarts)) {
      return _adjusted!;
    }
    // The next soft wrap: the text offset where a wrapped line starts.
    var wrap = 0;
    int nextWrap() => wrap < wrapStarts.length ? wrapStarts[wrap] : -1;
    final interval = _interval;
    final space = _spaceAdvance;
    final cache = _advances;
    var x = 0.0;
    // The text offset (one unit per inline box).
    var offset = 0;
    // At the start of a line.
    var fresh = true;
    // Only inline boxes since the start of the line.
    var afterBox = false;
    final checks = <_TabCheck>[];
    void advance(StyleAdvances advances, String text) {
      if (text.isEmpty) return;
      // A line that wrapped inside [text] starts from the start edge.
      final end = offset + text.length;
      var from = -1;
      while (nextWrap() >= 0 && nextWrap() < end) {
        if (nextWrap() >= offset) from = nextWrap() - offset;
        wrap++;
      }
      x = from < 0
          ? advances.advance(text, x)
          : advances.advance(text.substring(from), 0);
      offset = end;
      fresh = text.endsWith('\n');
      afterBox = false;
    }

    var box = 0;
    final spacings = <double, TextStyle>{};
    // Each tab with its own letter spacing is a text run of its own, which
    // the engine shapes separately: past a few dozen tabs, whole spaces.
    final fill = _countTabs(source) > maxExactTabs;

    double tabWidth() {
      // A tab that starts a wrapped line.
      while (nextWrap() >= 0 && nextWrap() <= offset) {
        if (nextWrap() == offset) {
          x = 0;
          fresh = true;
        }
        wrap++;
      }
      if (interval <= 0) return 0;
      var stop = ((x + 1e-6) / interval).floor() * interval + interval;
      if (stop - x < space / 2) stop += interval;
      return stop - x;
    }

    InlineSpan visit(InlineSpan span, TextStyle inherited) {
      if (span is PlaceholderSpan) {
        x += box < boxWidths.length ? boxWidths[box] : 0;
        afterBox = fresh || afterBox;
        fresh = false;
        offset++;
        box++;
        return span;
      }
      if (span is! TextSpan) return span;
      final style = span.style == null
          ? inherited
          : inherited.merge(span.style);
      final advances = cache.forStyle(style);
      final text = span.text;
      List<InlineSpan>? pieces;
      String? head;
      if (text != null && text.isNotEmpty) {
        if (!text.contains('\t')) {
          advance(advances, text);
        } else {
          final parts = text.split('\t');
          head = parts.first;
          advance(advances, head);
          pieces = [];
          final tabAdvance = advances.of('\t');
          final spaceAdvance = advances.of(' ');
          final own = style.letterSpacing ?? 0;
          for (var i = 1; i < parts.length; i++) {
            final width = tabWidth();
            // The pieces are children of [span]: they inherit its style.
            if (fill && spaceAdvance > 0) {
              // Whole spaces, which keep the line one text run; copied
              // as the tab.
              final count = math.max(1, (width / spaceAdvance).round());
              x += count * spaceAdvance;
              offset += count;
              fresh = false;
              afterBox = false;
              pieces.add(_TabFill(span, count));
            } else {
              // A tab only adds its letter spacing. At the start of a line
              // and after an inline box the engine also puts half of the
              // first cluster's spacing before it: the tab then takes 1.5
              // times its spacing.
              final extra = width - (tabAdvance - own);
              final corrected = _corrections[offset];
              final spacing = corrected ?? (fresh ? extra * 2 / 3 : extra);
              // After some inline boxes the engine adds the same shift; a
              // layout tells (see performLayout).
              if (afterBox && corrected == null) {
                checks.add(_TabCheck(offset, x, extra, tabAdvance - own));
              }
              x += width;
              offset++;
              fresh = false;
              afterBox = false;
              pieces.add(
                _piece(
                  span,
                  '\t',
                  spacings[spacing] ??= TextStyle(letterSpacing: spacing),
                ),
              );
            }
            if (parts[i].isNotEmpty) {
              advance(advances, parts[i]);
              pieces.add(_piece(span, parts[i], null));
            }
          }
        }
      }
      List<InlineSpan>? children;
      if (span.children case final original?) {
        for (var i = 0; i < original.length; i++) {
          final child = visit(original[i], style);
          if (!identical(child, original[i])) {
            (children ??= List.of(original))[i] = child;
          }
        }
      }
      if (pieces == null && children == null) return span;
      return copyTextSpan(
        span,
        text: head,
        children: [...?pieces, ...?(children ?? span.children)],
      );
    }

    final adjusted = visit(source, const TextStyle()) as TextSpan;
    _source = source;
    _adjusted = adjusted;
    _adjustedFor = boxWidths;
    _adjustedWraps = wrapStarts;
    _checks = checks;
    return adjusted;
  }

  /// Letter spacings measured for tabs right after an inline box, by text
  /// offset, for [_source].
  Map<int, double> _corrections = {};

  /// The tabs after an inline box in [_adjusted] whose spacing the next
  /// layout checks.
  List<_TabCheck> _checks = const [];

  /// Measures the tabs of [_checks] in [paragraph]: when the engine moved
  /// one (by a share of its spacing), stores the spacing that takes it to
  /// its stop. Returns whether anything changed.
  bool _measureChecks(RenderParagraph paragraph) {
    var changed = false;
    // Positions measure from the line's start only in left-aligned text.
    final leftAligned = switch (paragraph.textAlign) {
      TextAlign.left || TextAlign.justify => true,
      TextAlign.start => paragraph.textDirection == TextDirection.ltr,
      _ => false,
    };
    for (final check in _checks) {
      final tab = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: check.offset, extentOffset: check.offset + 1),
      );
      final before = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: check.offset - 1, extentOffset: check.offset),
      );
      if (tab.isEmpty || before.isEmpty || check.spacing <= 0 || !leftAligned) {
        _corrections[check.offset] = check.spacing;
        continue;
      }
      // The engine may move a line that starts with inline boxes by a
      // share of the first text run's letter spacing: what the tab's right
      // edge says beyond its start, glyph and spacing.
      final share =
          (tab.first.right - check.x - check.glyph - check.spacing) /
          check.spacing;
      _corrections[check.offset] = share.abs() < 1e-3
          ? check.spacing
          : check.spacing / (1 + share);
      changed |= share.abs() >= 1e-3;
    }
    _checks = const [];
    return changed;
  }

  /// A child of [span] with [span]'s link, [text] and [style].
  static TextSpan _piece(TextSpan span, String text, TextStyle? style) =>
      WrappingTextSpan(
        wrapping: span is WrappingTextSpan ? span.wrapping : null,
        preserveWhitespace: preservesWhitespace(span),
        text: text,
        style: style,
        recognizer: span.recognizer,
        mouseCursor: span.mouseCursor,
        onEnter: span.onEnter,
        onExit: span.onExit,
        locale: span.locale,
        spellOut: span.spellOut,
      );

  static bool _sameOffsets(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// The text offsets where [paragraph]'s lines start after a soft wrap,
  /// in order: the tabs on such a line measure from its start (CSS Text 3
  /// §4.2 measures tab stops from the line box's start edge).
  static List<int> _softWraps(RenderParagraph paragraph, String text) {
    if (!paragraph.softWrap || text.isEmpty) return const [];
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    // Rows of boxes: a new row starts below the previous one.
    final rows = <(double, double)>[];
    for (final box in boxes) {
      final mid = (box.top + box.bottom) / 2;
      if (rows.isEmpty || mid > rows.last.$2) rows.add((box.top, box.bottom));
    }
    final lineFeeds = '\n'.allMatches(text).length;
    if (rows.length <= lineFeeds + 1) return const [];
    final starts = <int>[];
    final rtl = paragraph.textDirection == TextDirection.rtl;
    for (final (top, bottom) in rows.skip(1)) {
      final position = paragraph.getPositionForOffset(
        Offset(rtl ? paragraph.size.width : 0, (top + bottom) / 2),
      );
      final offset = position.offset;
      if (offset <= 0 || offset > text.length) continue;
      if (text.codeUnitAt(offset - 1) == 0x0a) continue;
      if (starts.isEmpty || offset > starts.last) starts.add(offset);
    }
    return starts;
  }

  static bool _sameWidths(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-6) return false;
    }
    return true;
  }

  /// The most tabs of a paragraph that reach their stops exactly. A
  /// paragraph with more fills each tab with whole spaces of its font, the
  /// nearest to the stop: exact in a monospace font, within half a space
  /// otherwise.
  static const maxExactTabs = 64;

  static int _countTabs(InlineSpan span) {
    var count = 0;
    span.visitChildren((child) {
      if (child is TextSpan) {
        final text = child.text;
        if (text != null) {
          for (
            var i = text.indexOf('\t');
            i >= 0;
            i = text.indexOf('\t', i + 1)
          ) {
            count++;
          }
        }
      }
      return true;
    });
    return count;
  }

  static bool _hasTab(InlineSpan span) {
    var found = false;
    span.visitChildren((child) {
      if (child is TextSpan && (child.text?.contains('\t') ?? false)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  /// The widths of [paragraph]'s inline boxes in a dry layout.
  static List<double> _dryBoxWidths(
    RenderParagraph paragraph,
    BoxConstraints constraints,
  ) {
    final widths = <double>[];
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    paragraph.visitChildren((child) {
      widths.add((child as RenderBox).getDryLayout(childConstraints).width);
    });
    return widths;
  }

  @override
  void performLayout() {
    final paragraph = _paragraph();
    final child = this.child;
    final source = paragraph == null ? null : _sourceOf(paragraph);
    if (child == null ||
        paragraph == null ||
        source == null ||
        !_hasTab(source)) {
      super.performLayout();
      return;
    }
    // The inline boxes take part in the column count.
    final boxes = paragraph.childCount > 0
        ? _dryBoxWidths(paragraph, constraints)
        : const <double>[];
    if (!identical(_source, source)) _corrections = {};
    final adjusted = _adjust(source, boxes);
    if (!identical(paragraph.text, adjusted)) {
      invokeLayoutCallback<BoxConstraints>((_) {
        paragraph.text = adjusted;
      });
    }
    child.layout(constraints, parentUsesSize: true);
    if (_checks.isNotEmpty && _measureChecks(paragraph)) {
      _adjusted = null;
      final corrected = _adjust(source, boxes);
      invokeLayoutCallback<BoxConstraints>((_) {
        paragraph.text = corrected;
      });
      child.layout(constraints, parentUsesSize: true);
    }
    // Tabs after a soft wrap (`pre-wrap`) measure from the wrapped line's
    // start: lay out again with the wraps until they stay put.
    if (paragraph.softWrap) {
      final plain = source.toPlainText(includeSemanticsLabels: false);
      var wraps = _softWraps(paragraph, plain);
      for (
        var pass = 0;
        pass < 4 && !_sameOffsets(wraps, _adjustedWraps);
        pass++
      ) {
        final rewrapped = _adjust(source, boxes, wrapStarts: wraps);
        invokeLayoutCallback<BoxConstraints>((_) {
          paragraph.text = rewrapped;
        });
        child.layout(constraints, parentUsesSize: true);
        wraps = _softWraps(paragraph, plain);
      }
    }
    size = child.size;
  }

  /// The paragraph laid out at [constraints] with its tab stops, without
  /// changing it. Null without tabs.
  TextPainter? _dryPainter(BoxConstraints constraints) {
    final paragraph = _paragraph();
    if (paragraph == null) return null;
    final source = _sourceOf(paragraph);
    if (source == null || !_hasTab(source)) return null;
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    final boxes = paragraph.childCount > 0
        ? _dryBoxWidths(paragraph, constraints)
        : const <double>[];
    final text = _adjust(source, boxes);
    final dimensions = <PlaceholderDimensions>[];
    paragraph.visitChildren((object) {
      final child = object as RenderBox;
      final span = (child.parentData! as TextParentData).span;
      final size = child.getDryLayout(childConstraints);
      final alignment = span?.alignment ?? PlaceholderAlignment.bottom;
      final baseline = span?.baseline;
      dimensions.add(
        PlaceholderDimensions(
          size: size,
          alignment: alignment,
          baseline: baseline,
          baselineOffset:
              alignment == PlaceholderAlignment.baseline && baseline != null
              ? child.getDryBaseline(childConstraints, baseline)
              : null,
        ),
      );
    });
    final painter = TextPainter(
      text: text,
      textAlign: paragraph.textAlign,
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      maxLines: paragraph.maxLines,
      ellipsis: paragraph.overflow == TextOverflow.ellipsis ? '\u2026' : null,
      locale: paragraph.locale,
      strutStyle: paragraph.strutStyle,
      textWidthBasis: paragraph.textWidthBasis,
      textHeightBehavior: paragraph.textHeightBehavior,
    );
    final maxWidth =
        paragraph.softWrap || paragraph.overflow == TextOverflow.ellipsis
        ? constraints.maxWidth
        : double.infinity;
    painter
      ..setPlaceholderDimensions(dimensions)
      ..layout(minWidth: constraints.minWidth, maxWidth: maxWidth);
    return painter;
  }

  /// [measure] of the paragraph laid out at [constraints] with its tab
  /// stops, or null without tabs.
  double? _measureDry(
    BoxConstraints constraints,
    double Function(TextPainter painter) measure,
  ) {
    final painter = _dryPainter(constraints);
    if (painter == null) return null;
    final result = measure(painter);
    painter.dispose();
    return result;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _measureDry(const BoxConstraints(), (p) => p.minIntrinsicWidth) ??
      super.computeMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _measureDry(const BoxConstraints(), (p) => p.maxIntrinsicWidth) ??
      super.computeMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _measureDry(BoxConstraints(maxWidth: width), (p) => p.height) ??
      super.computeMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _measureDry(BoxConstraints(maxWidth: width), (p) => p.height) ??
      super.computeMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final painter = _dryPainter(constraints);
    if (painter == null) return super.computeDryLayout(constraints);
    final size = constraints.constrain(painter.size);
    painter.dispose();
    return size;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final painter = _dryPainter(constraints);
    if (painter == null) {
      return super.computeDryBaseline(constraints, baseline);
    }
    // Like RenderParagraph: every baseline is the alphabetic one.
    final result = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    painter.dispose();
    return result;
  }
}

/// A tab drawn as [count] spaces, which copies as the tab.
class _TabFill extends CopyAsTextSpan {
  _TabFill(TextSpan span, int count)
    : super(
        copyText: '\t',
        text: ' ' * count,
        wrapping: span is WrappingTextSpan ? span.wrapping : null,
        preserveWhitespace: true,
        recognizer: span.recognizer,
        mouseCursor: span.mouseCursor,
        onEnter: span.onEnter,
        onExit: span.onExit,
      );
}

/// A tab after only inline boxes on its line: its text offset, where it
/// starts, the letter spacing it was laid out with and its glyph's advance.
class _TabCheck {
  const _TabCheck(this.offset, this.x, this.spacing, this.glyph);

  final int offset;
  final double x;
  final double spacing;
  final double glyph;
}

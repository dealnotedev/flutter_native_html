import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../text_wrapping.dart';

/// Measures alternate break opportunities for min-content only. Inline boxes
/// keep their own intrinsic widths and the visible paragraph uses the engine's
/// normal fallback breaking for overflow-wrap:anywhere.
class ParagraphMinWidth extends SingleChildRenderObjectWidget {
  const ParagraphMinWidth({super.key, this.breaks = const [], super.child});

  /// An empty list means the paragraph is non-wrapping.
  final List<int> breaks;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderParagraphMinWidth(breaks);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderParagraphMinWidth).breaks = breaks;
  }
}

class _RenderParagraphMinWidth extends RenderProxyBox {
  _RenderParagraphMinWidth(this._breaks);

  List<int> _breaks;
  set breaks(List<int> value) {
    if (identical(_breaks, value)) return;
    _breaks = value;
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
    if (_breaks.isEmpty) return super.computeMaxIntrinsicWidth(height);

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
    final painter = TextPainter(
      // The engine uses zero-width spaces for line layout but may still
      // include the whole word in minIntrinsicWidth. Measure the opted-in
      // segments as separate lines, with all other break rules intact.
      text: insertSoftBreaks(
        paragraph.text as TextSpan,
        _breaks,
        separator: '\n',
      ),
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      locale: paragraph.locale,
    );
    try {
      painter
        ..setPlaceholderDimensions(dimensions)
        ..layout();
      return painter.minIntrinsicWidth;
    } finally {
      painter.dispose();
    }
  }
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

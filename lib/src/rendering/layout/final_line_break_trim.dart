import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays out a paragraph whose text ends with a forced line break without
/// the empty line that break starts: the box ends with the last line of
/// text (one empty line for a lone break), as a browser lays out a block
/// that ends with a `<br>` or a preserved line feed. The text (and so the
/// copied text) keeps the break. Internal.
@internal
class FinalLineBreakTrim extends SingleChildRenderObjectWidget {
  /// Trims the final empty line of [child], a paragraph.
  const FinalLineBreakTrim({super.key, super.child});

  @override
  RenderFinalLineBreakTrim createRenderObject(BuildContext context) =>
      RenderFinalLineBreakTrim();
}

/// The render object of [FinalLineBreakTrim]. Internal.
@internal
class RenderFinalLineBreakTrim extends RenderProxyBox {
  /// The height of the final empty line in the last layout.
  double _laidOutTrim = 0;

  /// The paragraph, below the proxies `Text` puts around it.
  static RenderParagraph? _paragraphOf(RenderBox child) {
    RenderObject? node = child;
    for (var depth = 0; node is RenderProxyBox && depth < 8; depth++) {
      node = node.child;
    }
    return node is RenderParagraph ? node : null;
  }

  /// The height of [child]'s final empty line as laid out, when it is a
  /// paragraph of more than one line.
  static double _laidOutFinalLineOf(RenderBox child) {
    final node = _paragraphOf(child);
    if (node == null) return 0;
    final text = node.text.toPlainText(includeSemanticsLabels: false);
    if (!text.endsWith('\n')) return 0;
    final length = text.length;
    // The caret after the break sits at the top of the empty line (the
    // proxies above the paragraph share its size).
    final top = node
        .getOffsetForCaret(TextPosition(offset: length), Rect.zero)
        .dy;
    final height = child.size.height;
    return top > 0 && top < height ? height - top : 0;
  }

  /// The height of the last line of the same paragraph laid out at this
  /// width. Null when an explicit line limit may hide the final break.
  double? _finalLineOf(RenderParagraph paragraph, BoxConstraints constraints) {
    if (paragraph.maxLines != null ||
        paragraph.overflow == TextOverflow.ellipsis) {
      return null;
    }
    final width = paragraph.softWrap ? constraints.maxWidth : double.infinity;
    final key = (
      paragraph.text,
      paragraph.textDirection,
      paragraph.textAlign,
      paragraph.textScaler,
      paragraph.locale,
      paragraph.strutStyle,
      paragraph.textHeightBehavior,
      paragraph.textWidthBasis,
      constraints.minWidth,
      width,
    );
    final cached = _cached;
    if (cached != null &&
        paragraph.childCount == 0 &&
        identical(cached.key.$1, key.$1) &&
        cached.key == key) {
      return cached.trim;
    }
    final trim = _measureFinalLineOf(paragraph, constraints, width);
    if (paragraph.childCount == 0) _cached = (key: key, trim: trim);
    return trim;
  }

  ({
    (
      InlineSpan,
      TextDirection,
      TextAlign,
      TextScaler,
      Locale?,
      StrutStyle?,
      TextHeightBehavior?,
      TextWidthBasis,
      double,
      double,
    )
    key,
    double trim,
  })?
  _cached;

  static double _measureFinalLineOf(
    RenderParagraph paragraph,
    BoxConstraints constraints,
    double width, {
    bool laidOut = false,
  }) {
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    if (!text.endsWith('\n')) return 0;
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: paragraph.textDirection,
      textAlign: paragraph.textAlign,
      textScaler: paragraph.textScaler,
      locale: paragraph.locale,
      strutStyle: paragraph.strutStyle,
      textHeightBehavior: paragraph.textHeightBehavior,
      textWidthBasis: paragraph.textWidthBasis,
    );
    try {
      if (paragraph.childCount != 0) {
        final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
        painter.setPlaceholderDimensions([
          for (
            var box = paragraph.firstChild;
            box != null;
            box = paragraph.childAfter(box)
          )
            _dimensionsOf(box, childConstraints, laidOut: laidOut),
        ]);
      }
      painter.layout(minWidth: constraints.minWidth, maxWidth: width);
      return math.max(0, painter.height - heightBeforeFinalBreak(painter));
    } finally {
      painter.dispose();
    }
  }

  static PlaceholderDimensions _dimensionsOf(
    RenderBox box,
    BoxConstraints constraints, {
    required bool laidOut,
  }) {
    final span = (box.parentData! as TextParentData).span!;
    final baseline = span.baseline;
    return PlaceholderDimensions(
      size: laidOut ? box.size : box.getDryLayout(constraints),
      alignment: span.alignment,
      baseline: baseline,
      baselineOffset: span.alignment != PlaceholderAlignment.baseline
          ? null
          : laidOut
          ? box.getDistanceToBaseline(baseline!)
          : box.getDryBaseline(constraints, baseline!),
    );
  }

  /// The height of [child]'s final empty line known before layout (see
  /// [_finalLineOf]), or null.
  double? _knownTrimOf(RenderBox child, BoxConstraints constraints) {
    final paragraph = _paragraphOf(child);
    return paragraph == null ? 0 : _finalLineOf(paragraph, constraints);
  }

  /// [constraints] for the child, whose empty final line reaches [trim]
  /// past this box: a bounded height bounds the text above that line.
  static BoxConstraints _childConstraints(
    BoxConstraints constraints,
    double trim,
  ) => trim <= 0 || !constraints.hasBoundedHeight
      ? constraints
      : constraints.copyWith(maxHeight: constraints.maxHeight + trim);

  Size _trimmed(BoxConstraints constraints, Size size, double trim) =>
      constraints.constrain(Size(size.width, math.max(0, size.height - trim)));

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final known = _knownTrimOf(child, constraints);
    if (known != null) {
      child.layout(_childConstraints(constraints, known), parentUsesSize: true);
      _laidOutTrim = known;
      final paragraph = _paragraphOf(child);
      if (paragraph != null && paragraph.childCount != 0) {
        final used = paragraph.constraints;
        final width = paragraph.softWrap ? used.maxWidth : double.infinity;
        _laidOutTrim = _measureFinalLineOf(
          paragraph,
          used,
          width,
          laidOut: true,
        );
      }
    } else {
      child.layout(constraints, parentUsesSize: true);
      _laidOutTrim = _laidOutFinalLineOf(child);
    }
    size = _trimmed(constraints, child.size, _laidOutTrim);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final known = _knownTrimOf(child, constraints);
    final trim = known ?? _laidOutTrim;
    final size = child.getDryLayout(
      known == null ? constraints : _childConstraints(constraints, trim),
    );
    return _trimmed(constraints, size, trim);
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final child = this.child;
    if (child == null) return 0;
    final trim =
        _knownTrimOf(child, BoxConstraints(maxWidth: width)) ?? _laidOutTrim;
    return math.max(0, super.computeMinIntrinsicHeight(width) - trim);
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final child = this.child;
    if (child == null) return 0;
    final trim =
        _knownTrimOf(child, BoxConstraints(maxWidth: width)) ?? _laidOutTrim;
    return math.max(0, super.computeMaxIntrinsicHeight(width) - trim);
  }
}

/// The bottom of the line that ends with the final forced break in
/// [painter], leaving out the empty line that follows it.
@internal
double heightBeforeFinalBreak(TextPainter painter) {
  final lines = painter.computeLineMetrics();
  if (lines.length < 2) return painter.height;
  final lastContent = lines[lines.length - 2];
  return lastContent.baseline + lastContent.descent;
}

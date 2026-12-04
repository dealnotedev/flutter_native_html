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

  /// The height of the empty line after [paragraph]'s final break, known
  /// without laying the paragraph out: an empty line takes its height from
  /// the style of the break and the paragraph's strut alone, whatever the
  /// width and the lines before it. Null when the paragraph's lines are
  /// limited, so the last layout must tell whether that line exists; 0
  /// when the text does not end with a forced break (a run of a paragraph
  /// beside floats that ends before it).
  double? _finalLineOf(RenderParagraph paragraph) {
    final key = (
      paragraph.text,
      paragraph.maxLines,
      paragraph.textDirection,
      paragraph.textScaler,
      paragraph.locale,
      paragraph.strutStyle,
      paragraph.textHeightBehavior,
    );
    final cached = _cached;
    if (cached != null &&
        identical(cached.key.$1, key.$1) &&
        cached.key == key) {
      return cached.trim;
    }
    final trim = _measureFinalLineOf(paragraph);
    _cached = (key: key, trim: trim);
    return trim;
  }

  ({
    (
      InlineSpan,
      int?,
      TextDirection,
      TextScaler,
      Locale?,
      StrutStyle?,
      TextHeightBehavior?,
    )
    key,
    double? trim,
  })?
  _cached;

  static double? _measureFinalLineOf(RenderParagraph paragraph) {
    if (paragraph.maxLines != null) return null;
    final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
    if (!text.endsWith('\n')) return 0;
    final painter = TextPainter(
      text: TextSpan(text: '\n', style: _endStyleOf(paragraph.text)),
      textDirection: paragraph.textDirection,
      textScaler: paragraph.textScaler,
      locale: paragraph.locale,
      strutStyle: paragraph.strutStyle,
      textHeightBehavior: paragraph.textHeightBehavior,
    );
    try {
      painter.layout();
      final top = painter
          .getOffsetForCaret(const TextPosition(offset: 1), Rect.zero)
          .dy;
      return math.max(0, painter.height - top);
    } finally {
      painter.dispose();
    }
  }

  /// The style of the last character of [root]: the styles of the spans
  /// around the last text, merged.
  static TextStyle? _endStyleOf(InlineSpan root) {
    TextStyle? result;
    var found = false;
    void visit(InlineSpan span, TextStyle? inherited) {
      final own = span.style;
      final style = own == null
          ? inherited
          : inherited == null
          ? own
          : inherited.merge(own);
      if (span is PlaceholderSpan) {
        result = style;
        found = true;
        return;
      }
      if (span is! TextSpan) return;
      final children = span.children;
      if (children != null) {
        for (var i = children.length - 1; i >= 0 && !found; i--) {
          visit(children[i], style);
        }
      }
      if (!found && (span.text?.isNotEmpty ?? false)) {
        result = style;
        found = true;
      }
    }

    visit(root, null);
    return result;
  }

  /// The height of [child]'s final empty line known before layout (see
  /// [_finalLineOf]), or null.
  double? _knownTrimOf(RenderBox child) {
    final paragraph = _paragraphOf(child);
    return paragraph == null ? 0 : _finalLineOf(paragraph);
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
    final known = _knownTrimOf(child);
    if (known != null) {
      child.layout(_childConstraints(constraints, known), parentUsesSize: true);
      _laidOutTrim = known;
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
    final known = _knownTrimOf(child);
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
    final trim = _knownTrimOf(child) ?? _laidOutTrim;
    return math.max(0, super.computeMinIntrinsicHeight(width) - trim);
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final child = this.child;
    if (child == null) return 0;
    final trim = _knownTrimOf(child) ?? _laidOutTrim;
    return math.max(0, super.computeMaxIntrinsicHeight(width) - trim);
  }
}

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
  double _trim = 0;

  /// The height of [child]'s final empty line, when it is a paragraph of
  /// more than one line.
  static double _finalLineOf(RenderBox child) {
    // The paragraph, below the proxies `Text` puts around it.
    RenderObject? node = child;
    for (var depth = 0; node is RenderProxyBox && depth < 8; depth++) {
      node = node.child;
    }
    if (node is! RenderParagraph) return 0;
    final length = node.text.toPlainText(includeSemanticsLabels: false).length;
    // The caret after the break sits at the top of the empty line (the
    // proxies above the paragraph share its size).
    final top = node
        .getOffsetForCaret(TextPosition(offset: length), Rect.zero)
        .dy;
    final height = child.size.height;
    return top > 0 && top < height ? height - top : 0;
  }

  Size _trimmed(BoxConstraints constraints, Size size) =>
      constraints.constrain(Size(size.width, math.max(0, size.height - _trim)));

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    _trim = _finalLineOf(child);
    size = _trimmed(constraints, child.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _trimmed(constraints, child.getDryLayout(constraints));
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      math.max(0, super.computeMinIntrinsicHeight(width) - _trim);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      math.max(0, super.computeMaxIntrinsicHeight(width) - _trim);
}

/// Pure predicates and length helpers shared by the tree builder's modules.
///
/// Each question about a style, a span or a DOM node is answered here once,
/// so the modules cannot drift apart in what they consider, for example, a
/// normal-flow block or collapsible white space.
library;

import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../html_build_result.dart';
import '../layout/percent_boxes.dart';

/// Whether the UTF-16 code unit [unit] is collapsible white space: space,
/// tab, line feed or carriage return (CSS Text 3 \u00A74.1), plus form feed and
/// vertical tab (see `whitespace.dart`). No other Unicode space collapses.
bool isCollapsibleSpace(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0a ||
    unit == 0x0d ||
    unit == 0x0c ||
    unit == 0x0b;

/// Whether [text] consists only of collapsible white space (or is empty).
bool isCollapsibleWhitespaceOnly(String text) {
  for (var i = 0; i < text.length; i++) {
    if (!isCollapsibleSpace(text.codeUnitAt(i))) return false;
  }
  return true;
}

/// A box that only groups its children: nothing of its own to draw or size.
bool isBareBox(HtmlStyle style) {
  bool zero(CssLength? length) => length == null || length.value == 0;
  final padding = style.padding;
  final borders = style.borders;
  bool noBorder(CssBorderSide? side) =>
      side == null || side.width <= 0 || side.style.isNone;
  return (padding == null ||
          zero(padding.top) &&
              zero(padding.right) &&
              zero(padding.bottom) &&
              zero(padding.left)) &&
      (borders == null ||
          noBorder(borders.top) &&
              noBorder(borders.right) &&
              noBorder(borders.bottom) &&
              noBorder(borders.left)) &&
      style.backgroundColor == null &&
      style.backgroundImage == null &&
      (style.boxShadows?.isEmpty ?? true) &&
      !(style.outline?.isVisible ?? false) &&
      (style.width == null || style.width!.isAuto) &&
      style.minWidth == null &&
      style.maxWidth == null &&
      (style.margin == null ||
          zero(style.margin!.top) &&
              zero(style.margin!.right) &&
              zero(style.margin!.bottom) &&
              zero(style.margin!.left)) &&
      style.height == null &&
      style.minHeight == null &&
      style.overflowHidden != true &&
      // `opacity` is not inherited: dropping the wrapper would show what
      // it hides (`<div style="opacity:0">` around a float).
      (style.opacity == null || style.opacity! >= 1);
}

/// The summed width of the horizontal (left + right) or vertical (top +
/// bottom) border sides; invalid or negative widths count as zero.
double borderExtent(CssBorders? borders, bool horizontal) {
  if (borders == null) return 0;
  double width(CssBorderSide? side) =>
      side == null || !side.width.isFinite || side.width <= 0 ? 0 : side.width;
  return horizontal
      ? width(borders.left) + width(borders.right)
      : width(borders.top) + width(borders.bottom);
}

/// Whether [span] contributes text or replaced/boxed inline content.
///
/// A nested tree made solely from empty [TextSpan]s is just formatting
/// structure and must not create a CSS line box. Any [PlaceholderSpan]
/// represents real inline layout (for example an image or inline-block), and
/// non-empty text includes significant whitespace such as `&nbsp;`.
bool hasInlineContent(InlineSpan span) {
  if (span is PlaceholderSpan) return true;
  if (span is! TextSpan) return true;
  if (span.text?.isNotEmpty ?? false) return true;
  return span.children?.any(hasInlineContent) ?? false;
}

/// Whether [span] holds an inline widget that has a height of its own (an
/// image or inline-block, not a horizontal [InlineSpacerSpan]).
bool hasInlineWidgetWithHeight(InlineSpan span) =>
    (span is WidgetSpan && span is! InlineSpacerSpan) ||
    (span is TextSpan &&
        (span.children?.any(hasInlineWidgetWithHeight) ?? false));

/// [insets] with every negative side raised to zero.
EdgeInsets? clampNonNegative(EdgeInsets? insets) {
  if (insets == null || insets.isNonNegative) return insets;
  return EdgeInsets.only(
    left: insets.left < 0 ? 0 : insets.left,
    top: insets.top < 0 ? 0 : insets.top,
    right: insets.right < 0 ? 0 : insets.right,
    bottom: insets.bottom < 0 ? 0 : insets.bottom,
  );
}

/// Resolves a length to logical px, ignoring `auto`/`%` (which need a base
/// the block layout doesn't have here).
double? resolveAbsoluteLength(
  CssLength? length,
  double fontSize,
  double rootFontSize,
) {
  if (length == null || length.isAuto || length.unit == CssLengthUnit.percent) {
    return null;
  }
  return length.resolve(fontSize: fontSize, rootFontSize: rootFontSize);
}

/// The percentage sides of [edges] as fractions of the containing width
/// (the percentage part of a linear `calc()` side included).
EdgeInsets percentPadding(CssEdges? edges, {bool negative = false}) {
  double f(CssLength? v) => v?.unit == CssLengthUnit.percent
      ? negative
            ? v!.value / 100
            : (v!.value / 100).clamp(0.0, double.infinity)
      : v?.expression?.linear?.fraction ?? 0;
  return EdgeInsets.fromLTRB(
    f(edges?.left),
    f(edges?.top),
    f(edges?.right),
    f(edges?.bottom),
  );
}

/// The sides of [edges] given by a math function with a percentage that is
/// not linear in it (`max(10px, 5%)`, `clamp(10px, 10%, 30px)`), which
/// layout resolves against the containing block ([PercentPadding]).
PercentMathSides percentMathSides(
  CssEdges? edges, {
  required double fontSize,
  required double rootFontSize,
}) {
  CssLength? f(CssLength? v) =>
      v != null &&
          v.unit == CssLengthUnit.calc &&
          v.hasPercentage &&
          v.expression?.linear == null
      ? v
      : null;
  return PercentMathSides(
    left: f(edges?.left),
    top: f(edges?.top),
    right: f(edges?.right),
    bottom: f(edges?.bottom),
    fontSize: fontSize,
    rootFontSize: rootFontSize,
  );
}

/// The fixed px part of the `calc()` sides of [edges] that also have a
/// percentage (`10px` of `calc(5% + 10px)`); the rest of [percentPadding].
EdgeInsets percentPaddingOffsets(CssEdges? edges) {
  double f(CssLength? v) => v?.expression?.linear?.offset ?? 0;
  return EdgeInsets.fromLTRB(
    f(edges?.left),
    f(edges?.top),
    f(edges?.right),
    f(edges?.bottom),
  );
}

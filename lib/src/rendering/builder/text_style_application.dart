/// Applies computed styles to Flutter text: the paragraph's base
/// [TextStyle], its [StrutStyle] line-height floor, `text-transform`, and
/// the metrics of an empty line.
library;

import 'package:flutter/painting.dart';

import '../../css/html_style.dart';

/// The base [TextStyle] of a paragraph laid out in a block with
/// [containerStyle].
///
/// `font-size:0` collapses the line so a box hugs its inline content — the
/// trick for a round icon button (a 12px icon must not sit in a ~20px line
/// from the default 14px font metrics). Setting the rich-text base font to a
/// ~1px line shrinks the empty-line metrics to nothing; an inline placeholder
/// (the icon) still grows the line to its own height. (A literal 0 would make
/// the inline-widget scaler divide by zero and lay out with NaN.)
///
/// The base style has no background colour: the block's background is
/// painted once by its box. The text engine hands a run's unset style
/// fields down from the base style, so a background here would be painted
/// again behind every line, doubling a translucent colour.
TextStyle paragraphBaseStyle(HtmlStyle containerStyle) =>
    containerStyle.resolvedFontSize <= 0
    ? const TextStyle(fontSize: 1, height: 1)
    : containerStyle.backgroundColor == null
    ? containerStyle.toTextStyle()
    : containerStyle
          .merge(const HtmlStyle(resets: {'background-color'}))
          .toTextStyle();

/// The container's line-height as a [StrutStyle] floor for a [TextSpan]
/// paragraph, so an inline child with a smaller line-height can't collapse
/// the line box (matches CSS: the line box is at least the block's
/// line-height, the "strut"). For `line-height: normal` the floor is the
/// height of the block's font from its metrics.
StrutStyle? strutFor(HtmlStyle style, TextLeadingDistribution distribution) {
  final fontSize = style.resolvedFontSize;
  if (fontSize <= 0) return null;
  final double? height;
  if (style.lineHeightPx != null) {
    height = style.lineHeightPx! / fontSize;
  } else if (style.lineHeight != null) {
    height = style.lineHeight;
  } else {
    // `normal`: the font's own ascent, descent and line gap.
    height = null;
  }
  final font = style.toTextStyle();
  return StrutStyle(
    fontFamily: font.fontFamily,
    fontFamilyFallback: font.fontFamilyFallback,
    fontWeight: font.fontWeight,
    fontStyle: font.fontStyle,
    fontSize: fontSize,
    height: height,
    leadingDistribution: distribution,
    forceStrutHeight: false, // floor only; taller inline content can exceed
  );
}

/// The height of one empty line in a block with [containerStyle] (the
/// height a `<br>`-only line takes).
double emptyLineHeight(
  HtmlStyle containerStyle,
  TextStyle baseStyle, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  if ((containerStyle.lineHeightPx ?? containerStyle.lineHeight) == 0) {
    return 0;
  }
  final probe = TextPainter(
    text: TextSpan(text: ' ', style: baseStyle),
    textDirection: containerStyle.textDirection ?? TextDirection.ltr,
    textScaler: textScaler,
    strutStyle: strutFor(containerStyle, TextLeadingDistribution.even),
    textHeightBehavior: const TextHeightBehavior(
      leadingDistribution: TextLeadingDistribution.even,
    ),
  )..layout();
  final height = probe.height;
  probe.dispose();
  return height;
}

/// Whether every run in [span] has the font metrics of [base] (so the
/// paragraph needs no separate strut).
bool hasUniformTextMetrics(
  InlineSpan span,
  TextStyle inherited,
  TextStyle base,
) {
  if (span is! TextSpan) return false;
  final style = inherited.merge(span.style);
  if (style.fontSize != base.fontSize ||
      style.height != base.height ||
      style.fontFamily != base.fontFamily ||
      (style.fontWeight ?? FontWeight.normal) !=
          (base.fontWeight ?? FontWeight.normal) ||
      (style.fontStyle ?? FontStyle.normal) !=
          (base.fontStyle ?? FontStyle.normal) ||
      style.fontFamilyFallback?.join('\u0000') !=
          base.fontFamilyFallback?.join('\u0000')) {
    return false;
  }
  return span.children?.every(
        (child) => hasUniformTextMetrics(child, style, base),
      ) ??
      true;
}

final RegExp _wordStart = RegExp(r'\b\w');

/// Applies CSS `text-transform` to [text].
String transformText(String text, CssTextTransform? transform) {
  switch (transform) {
    case CssTextTransform.uppercase:
      return text.toUpperCase();
    case CssTextTransform.lowercase:
      return text.toLowerCase();
    case CssTextTransform.capitalize:
      return text.replaceAllMapped(
        _wordStart,
        (m) => m.group(0)!.toUpperCase(),
      );
    case CssTextTransform.none:
    case null:
      return text;
  }
}

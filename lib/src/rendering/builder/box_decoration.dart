import 'package:flutter/widgets.dart';

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../css_background.dart';
import '../css_border_decoration.dart';
import '../css_border_radius.dart';
import '../layout/negative_margin.dart';
import '../layout/percent_boxes.dart';
import 'build_session.dart';
import 'predicates.dart';

/// Applies a box's CSS decoration to its content: margin, padding, border,
/// background, border radius, sizing, overflow clipping and opacity.
class BoxDecorator {
  BoxDecorator(this.session);

  final BuildSession session;

  /// Wraps [content] with margin/padding/background/border/width from [style].
  ///
  /// When [inline] is true the result is meant to sit inside a `WidgetSpan`
  /// (inline-block), so the fixed-width Align wrapper — which exists only to
  /// resist the block flow's `stretch` — is skipped.
  ///
  /// Past the box budget (`BuildSession.canNestBox` is false) the content is
  /// returned unchanged: deeply nested boxes render flat instead of
  /// overflowing the stack.
  ///
  /// With [verticalMargins] false the top and bottom margins are left out:
  /// the caller reports them to the block flow, which collapses them
  /// (`BlockResult.collapsible`).
  Widget decorate(
    Widget content,
    HtmlStyle style, {
    bool inline = false,
    bool verticalMargins = true,
  }) => session.canNestBox
      ? decorateBox(
          content,
          style,
          inline: inline,
          verticalMargins: verticalMargins,
        )
      : content;

  /// [decorate] without the box budget check. A [percentagePlaceholder] box
  /// keeps its percentage width even with a `max-width` (the inline-block
  /// placeholder of a percent column).
  Widget decorateBox(
    Widget content,
    HtmlStyle style, {
    required bool inline,
    bool percentagePlaceholder = false,
    bool verticalMargins = true,
  }) {
    final fontSize = style.resolvedFontSize;
    final rootFontSize = session.rootStyle.resolvedFontSize;

    // Container accepts only non-negative insets. Apply negative horizontal
    // margins outside it, where they can also affect the available line width.
    var resolvedMargin = style.margin?.resolve(
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    if (!verticalMargins && resolvedMargin != null) {
      resolvedMargin = resolvedMargin.left == 0 && resolvedMargin.right == 0
          ? null
          : EdgeInsets.only(
              left: resolvedMargin.left,
              right: resolvedMargin.right,
            );
    }
    final margin = clampNonNegative(resolvedMargin);
    final fixedPadding = clampNonNegative(
      style.padding?.resolve(fontSize: fontSize, rootFontSize: rootFontSize),
    );
    final percentInsets = percentPadding(style.padding);
    final percentOffsets = percentPaddingOffsets(style.padding);
    final percentFunctions = percentMathSides(
      style.padding,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    // Margins with a percentage (`10%`, `calc(50% - 100px)`,
    // `max(16px, 5%)`) resolve against the containing block's width during
    // layout, outside the box like the fixed margins. Vertical ones that the
    // block flow collapses ([verticalMargins] false) are left to it.
    final marginFunctions = percentMathSides(
      style.margin,
      fontSize: fontSize,
      rootFontSize: rootFontSize,
    );
    var marginFractions = percentPadding(style.margin, negative: true);
    var marginOffsets = percentPaddingOffsets(style.margin);
    var marginSides = marginFunctions;
    if (!verticalMargins) {
      EdgeInsets horizontal(EdgeInsets insets) =>
          EdgeInsets.only(left: insets.left, right: insets.right);
      marginFractions = horizontal(marginFractions);
      marginOffsets = horizontal(marginOffsets);
      marginSides = PercentMathSides(
        left: marginFunctions.left,
        right: marginFunctions.right,
        fontSize: fontSize,
        rootFontSize: rootFontSize,
      );
    }
    // A flex item's percentages refer to the flex container's width.
    final fromContainingBlock = identical(style, session.flexItemStyle);
    final hasPercentMargin =
        marginFractions != EdgeInsets.zero ||
        marginOffsets != EdgeInsets.zero ||
        !marginSides.isEmpty;
    final hidden = style.visibilityHidden == true;
    final border = style.borders?.toBorder();
    final background = hidden ? null : style.backgroundColor;

    // A CSS background-image (e.g. a social-icon sprite or an image bullet) is
    // drawn behind the content, offset by background-position. The background
    // sits at the padding-box edge, so when there's both a background image and
    // padding, pad the CONTENT (inside the background stack) rather than the
    // outer box — otherwise the padding would shift the image too (e.g. a star
    // bullet would slide right onto the text instead of staying at the left).
    var containerPadding = fixedPadding;
    var applyPercentInside =
        percentInsets != EdgeInsets.zero ||
        percentOffsets != EdgeInsets.zero ||
        !percentFunctions.isEmpty;
    if (style.backgroundImage != null &&
        (fixedPadding != null || applyPercentInside)) {
      if (applyPercentInside) {
        content = PercentPadding(
          fractions: percentInsets,
          offsets: percentOffsets,
          functions: percentFunctions,
          fromContainingBlock: fromContainingBlock,
          child: content,
        );
      }
      if (fixedPadding != null) {
        content = Padding(padding: fixedPadding, child: content);
      }
      containerPadding = null;
      applyPercentInside = false;
    }
    if (!hidden) {
      content = paintCssBackground(
        content,
        style,
        imageResolver: session.imageResolver,
        allowDataUriImages: session.allowDataUriImages,
        pauseOffscreenAnimations: session.config.pauseOffscreenImageAnimations,
      );
    }

    final requestedRadius = cssBorderRadius(style);
    final patternedBorder = style.borders == null
        ? null
        : CssBorderDecoration(
            borders: style.borders!,
            borderRadius: requestedRadius,
          );
    final hasPatternedBorder =
        patternedBorder?.hasVisiblePatternedSide ?? false;
    // Dashed/dotted/double sides are painted in the foreground, outside
    // BoxDecoration, so reserve their width like a solid border's.
    double patternedWidth(CssBorderSide? side) =>
        side == null ||
            side.width <= 0 ||
            !side.width.isFinite ||
            side.style.isNone ||
            side.style.paintsSolid
        ? 0
        : side.width;
    final patternedInsets = style.borders == null
        ? EdgeInsets.zero
        : EdgeInsets.only(
            top: patternedWidth(style.borders!.top),
            right: patternedWidth(style.borders!.right),
            bottom: patternedWidth(style.borders!.bottom),
            left: patternedWidth(style.borders!.left),
          );
    if (patternedInsets != EdgeInsets.zero) {
      containerPadding =
          (containerPadding ?? EdgeInsets.zero) + patternedInsets;
    }
    final hasDecoration =
        background != null ||
        border != null ||
        hasPatternedBorder ||
        (requestedRadius != null && style.overflowHidden == true);
    // Flutter can round nonuniform solid borders when all visible sides share
    // a color and have a nonzero width. Other borders still need separate clips.
    final clipNonuniformBorder =
        requestedRadius != null &&
        border != null &&
        !border.isUniform &&
        !_canRoundBorder(border);
    final BorderRadius? radius = clipNonuniformBorder ? null : requestedRadius;
    final horizontalBoxExtra = style.boxSizing == CssBoxSizing.borderBox
        ? 0.0
        : (fixedPadding?.horizontal ?? 0) + borderExtent(style.borders, true);
    final verticalBoxExtra = style.boxSizing == CssBoxSizing.borderBox
        ? 0.0
        : (fixedPadding?.vertical ?? 0) + borderExtent(style.borders, false);
    // A table cell's `width` is a column hint the table distributes, not a
    // self-applied box width (real `<td>` cells are sized by the column too).
    // So a `display:table-cell` div must not size itself — its anonymous-table
    // parent (CssTableLayout) reads the width and lays the columns.
    final isTableCell = style.display == CssDisplay.tableCell;
    // A math function with a percentage (`calc(100% - 40px)`) in any of the
    // widths: CssWidthBox resolves all three against the containing block.
    final calcSizing =
        !isTableCell &&
        (style.width?.isCalc == true ||
            style.minWidth?.isCalc == true ||
            style.maxWidth?.isCalc == true);
    final percentWidth =
        !isTableCell &&
            !calcSizing &&
            style.width?.unit == CssLengthUnit.percent
        ? style.width!.value / 100.0
        : null;
    final declaredWidth = isTableCell || calcSizing
        ? null
        : resolveAbsoluteLength(style.width, fontSize, rootFontSize);
    final width = declaredWidth == null
        ? null
        : declaredWidth + horizontalBoxExtra;
    session.noteFixedWidth(width);
    final declaredMaxWidth = calcSizing
        ? null
        : resolveAbsoluteLength(style.maxWidth, fontSize, rootFontSize);
    final maxWidth = declaredMaxWidth == null
        ? null
        : declaredMaxWidth + horizontalBoxExtra;
    final declaredMinWidth = calcSizing
        ? null
        : resolveAbsoluteLength(style.minWidth, fontSize, rootFontSize);
    final minWidth = declaredMinWidth == null
        ? null
        : declaredMinWidth + horizontalBoxExtra;
    final declaredHeight = resolveAbsoluteLength(
      style.height,
      fontSize,
      rootFontSize,
    );
    final height = declaredHeight == null
        ? null
        : declaredHeight + verticalBoxExtra;
    // min/max-height are content-box measurements like width/height: under the
    // default content-box, the padding/border add on top (so `min-height:40px;
    // padding:12px 0` reserves ≥64px), matching the width path above.
    final minHeightRaw = resolveAbsoluteLength(
      style.minHeight,
      fontSize,
      rootFontSize,
    );
    final minHeight = minHeightRaw == null
        ? null
        : minHeightRaw + verticalBoxExtra;
    final maxHeightRaw = resolveAbsoluteLength(
      style.maxHeight,
      fontSize,
      rootFontSize,
    );
    final maxHeight = maxHeightRaw == null
        ? null
        : maxHeightRaw + verticalBoxExtra;

    if (margin == null &&
        !hasPercentMargin &&
        fixedPadding == null &&
        !applyPercentInside &&
        !hasDecoration &&
        width == null &&
        percentWidth == null &&
        !calcSizing &&
        minWidth == null &&
        maxWidth == null &&
        height == null &&
        minHeight == null &&
        maxHeight == null &&
        style.opacity == null &&
        style.overflowHidden != true &&
        style.visibilityHidden != true) {
      return content;
    }

    Widget result = Container(
      margin: clipNonuniformBorder ? null : margin,
      padding: containerPadding,
      width: width,
      height: height,
      decoration: hasDecoration
          ? BoxDecoration(
              color: background,
              border: hidden ? _invisibleBorder(border) : border,
              borderRadius: radius,
            )
          : null,
      foregroundDecoration: hasPatternedBorder && !hidden
          ? patternedBorder
          : null,
      clipBehavior: radius != null && hasDecoration
          ? Clip.antiAlias
          : Clip.none,
      child: applyPercentInside
          ? PercentPadding(
              fractions: percentInsets,
              offsets: percentOffsets,
              functions: percentFunctions,
              fromContainingBlock: fromContainingBlock,
              child: content,
            )
          : content,
    );
    if (clipNonuniformBorder) {
      result = ClipRRect(borderRadius: requestedRadius, child: result);
      if (margin != null) result = Padding(padding: margin, child: result);
    }
    if (hasPercentMargin) {
      // A negative percentage margin on the left or right widens the box
      // and moves it out, like a fixed one (NegativeHorizontalMargin).
      result = PercentPadding(
        fractions: marginFractions,
        offsets: marginOffsets,
        functions: marginSides,
        negativeSides: true,
        fromContainingBlock: fromContainingBlock,
        child: result,
      );
    }

    if (percentWidth != null && percentWidth >= 0) {
      result = maxWidth == null && !percentagePlaceholder
          // Like FractionallySizedBox, but safe without a width bound
          // (a horizontal scroll host); tables lane.
          ? FractionalWidthBox(
              widthFactor: percentWidth,
              // HTML cell align positions this box even when its own CSS
              // text-align is left. Ordinary inherited CSS text-align must
              // not move block boxes such as percentage progress fills.
              alignment: inline
                  ? Alignment.topLeft
                  : blockAlignment(style, useTextAlign: false),
              child: result,
            )
          : PercentMaxWidthBox(
              widthFactor: percentWidth,
              maxWidth:
                  (maxWidth ?? double.infinity) + (margin?.horizontal ?? 0),
              child: result,
            );
    }

    if (calcSizing) {
      result = CssWidthBox(
        width: style.width,
        minWidth: style.minWidth,
        maxWidth: style.maxWidth,
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        extra: horizontalBoxExtra + (margin?.horizontal ?? 0),
        shrinkWrap: inline,
        alignment: inline
            ? Alignment.topLeft
            : blockAlignment(style, useTextAlign: false),
        child: result,
      );
    }

    if (maxWidth != null && percentWidth == null) {
      // A block with only `max-width` fills its container up to that width (CSS
      // block-level sizing) rather than shrinking to its content — e.g. a
      // `<div style="max-width:600px">&nbsp;</div>` spacer bar must span the
      // column, not collapse to the nbsp's width. An explicit `width` already
      // sizes the box; an inline-block sizes to content.
      if (inline && width == null) {
        result = ShrinkableMaxWidthBox(
          maxWidth: maxWidth + (margin?.horizontal ?? 0),
          child: result,
        );
      } else {
        final fill = width == null && !inline;
        result = ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth + (margin?.horizontal ?? 0),
          ),
          child: fill
              ? SizedBox(width: double.infinity, child: result)
              : result,
        );
      }
    }

    if (minWidth != null || minHeight != null || maxHeight != null) {
      result = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: minWidth ?? 0,
          minHeight: minHeight ?? 0,
          maxHeight: maxHeight == null
              ? double.infinity
              : maxHeight < (minHeight ?? 0)
              ? (minHeight ?? 0)
              : maxHeight,
        ),
        child: result,
      );
    }

    if (style.overflowHidden == true) {
      result = ClipRect(child: result);
    }
    final opacity = style.opacity;
    if (opacity != null && opacity < 1) {
      result = Opacity(opacity: opacity, child: result);
    }

    // A block with a constrained width must not be stretched to full width by
    // the parent flow's `CrossAxisAlignment.stretch`. Wrap it so it keeps its
    // width, centered for `margin:0 auto` / `text-align:center` / `max-width`
    // (the common centered-container idiom), otherwise left-aligned.
    if ((width != null || maxWidth != null) && !inline) {
      result = Align(
        alignment: blockAlignment(
          style,
          useTextAlign: percentWidth == null,
          centerByMaxWidth:
              maxWidth != null && width == null && percentWidth == null,
        ),
        heightFactor: 1.0,
        child: result,
      );
    }
    if ((resolvedMargin?.left ?? 0) < 0 || (resolvedMargin?.right ?? 0) < 0) {
      result = NegativeHorizontalMargin(
        left: (resolvedMargin?.left ?? 0).clamp(double.negativeInfinity, 0),
        right: (resolvedMargin?.right ?? 0).clamp(double.negativeInfinity, 0),
        child: result,
      );
    }
    return result;
  }

  static bool _canRoundBorder(Border border) {
    final sides = [
      border.top,
      border.right,
      border.bottom,
      border.left,
    ].where((side) => side.style == BorderStyle.solid);
    return sides.every((side) => side.width > 0) &&
        sides.map((side) => side.color).toSet().length == 1;
  }

  static Border? _invisibleBorder(Border? border) {
    if (border == null) return null;
    BorderSide invisible(BorderSide side) =>
        side.copyWith(color: const Color(0x00000000));
    return Border(
      top: invisible(border.top),
      right: invisible(border.right),
      bottom: invisible(border.bottom),
      left: invisible(border.left),
    );
  }

  /// Where a block narrower than its container sits: floats and auto
  /// margins first, then the HTML/CSS alignment hints.
  static Alignment blockAlignment(
    HtmlStyle style, {
    bool useTextAlign = true,
    bool centerByMaxWidth = false,
  }) {
    final leftAuto = style.margin?.left?.isAuto ?? false;
    final rightAuto = style.margin?.right?.isAuto ?? false;
    // Floats and auto margins position the box before HTML alignment hints.
    if (style.float == 'left') return Alignment.topLeft;
    if (style.float == 'right') return Alignment.topRight;
    if (leftAuto && rightAuto) return Alignment.topCenter;
    if (rightAuto) return Alignment.topLeft;
    if (leftAuto) return Alignment.topRight;
    final align = style.blockAlign ?? (useTextAlign ? style.textAlign : null);
    if (align == TextAlign.center) return Alignment.topCenter;
    if (align == TextAlign.right) return Alignment.topRight;
    return centerByMaxWidth ? Alignment.topCenter : Alignment.topLeft;
  }
}

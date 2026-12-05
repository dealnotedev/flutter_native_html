import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../config/html_image_request.dart';
import '../../config/html_image_resolver.dart';
import '../../css/css_background_values.dart';
import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../../widget/controller/image_consent.dart';
import '../css_background.dart';
import '../css_border_decoration.dart';
import '../css_border_radius.dart';
import '../link_gestures.dart' show CssBorderBox;
import '../layout/negative_margin.dart';
import '../layout/intrinsic_sizing.dart';
import '../layout/fieldset_content.dart';
import '../layout/percent_boxes.dart';
import '../layout/positioned_box.dart'
    show CssOutlineLayer, CssPositionedBorderBox;
import '../paint/box_geometry.dart';
import '../paint/css_box_decoration.dart';
import 'build_session.dart';
import 'predicates.dart';

/// Applies a box's CSS decoration to its content: margin, padding, border,
/// background, border radius, sizing, overflow clipping and opacity.
class BoxDecorator {
  BoxDecorator(this.session);

  final BuildSession session;

  /// Resolves a height using the nearest containing block, when definite.
  double? resolveHeight(CssLength? value, HtmlStyle style) => value?.resolve(
    fontSize: style.resolvedFontSize,
    rootFontSize: session.rootStyle.resolvedFontSize,
    percentBase: session.containingBlockHeight,
  );

  /// A block's definite content height, to be used by its children.
  double? contentHeight(HtmlStyle style) {
    final height = resolveHeight(style.height, style);
    if (height == null) return null;
    final min = resolveHeight(style.minHeight, style) ?? 0;
    final max = math.max(
      min,
      resolveHeight(style.maxHeight, style) ?? double.infinity,
    );
    final clamped = height.clamp(min, max);
    if (style.boxSizing != CssBoxSizing.borderBox) return clamped;
    double padding(CssLength? length) {
      if (length == null) return 0;
      return math.max(
        0,
        length.resolve(
              fontSize: style.resolvedFontSize,
              rootFontSize: session.rootStyle.resolvedFontSize,
              percentBase: length.unit == CssLengthUnit.percent || length.isCalc
                  ? session.availableWidth
                  : null,
            ) ??
            0,
      );
    }

    return math.max(
      0,
      clamped -
          padding(style.padding?.top) -
          padding(style.padding?.bottom) -
          borderExtent(style.borders, false),
    );
  }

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
    CssLegendGap? legendGap,
  }) => session.canNestBox
      ? decorateBox(
          content,
          style,
          inline: inline,
          verticalMargins: verticalMargins,
          legendGap: legendGap,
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
    CssLegendGap? legendGap,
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
    var containerPadding = fixedPadding;
    final applyPercentInside =
        percentInsets != EdgeInsets.zero ||
        percentOffsets != EdgeInsets.zero ||
        !percentFunctions.isEmpty;

    final requestedRadius = cssBorderRadius(style);
    // The provider each image URL gets once the reader agrees to load the
    // message's remote images (in place, see [_consentDecoration]).
    final consentProviders = <String, ImageProvider?>{};
    var consentLayers = false;
    // Everything a plain BoxDecoration cannot paint goes through the CSS
    // decoration: background layers (gradients, images), box shadows,
    // borders other than solid, a background colour clipped to an inner
    // box, and rounded borders Flutter cannot round.
    final paintLayers = hidden
        ? const <CssPaintLayer>[]
        : cssPaintLayers(
            style,
            resolveUrl: (url) {
              // The request the dark-mode probe made for the element.
              final source = session.sourceStyleOf(style);
              final resolution = session.resolveCssImageRequest(
                url,
                element: session.elementOfStyle(source),
                style: source,
              );
              final consenting = _consentingBackground(url, source, resolution);
              consentProviders[url] = resolution.provider ?? consenting;
              if (consenting != null) consentLayers = true;
              return resolution.provider;
            },
          );
    final shadows = hidden
        ? const <CssBoxShadow>[]
        : style.boxShadows ?? const <CssBoxShadow>[];
    final colorClip = cssColorClip(style);
    final outline = hidden || !(style.outline?.isVisible ?? false)
        ? null
        : style.outline;
    final cssPainted =
        legendGap != null ||
        !hidden &&
            (paintLayers.isNotEmpty ||
                shadows.isNotEmpty ||
                colorClip != CssBackgroundBox.borderBox ||
                cssBordersNeedPainter(style.borders, radius: requestedRadius));
    if (!cssPainted) {
      // A hidden box keeps the room of its non-solid sides; a plain
      // BoxDecoration only reserves the solid ones.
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
    }
    // Outer shadows and the outline paint outside the box: an overflow
    // clip must clip the content inside the box, not them.
    final paintsOutside =
        outline != null || shadows.any((shadow) => !shadow.inset);
    final clipContentInside = style.overflowHidden == true && paintsOutside;
    final hasDecoration =
        cssPainted ||
        background != null ||
        border != null ||
        // A blocked background the reader may load in place needs a
        // decoration to switch, even when nothing else paints yet.
        consentLayers ||
        (requestedRadius != null && style.overflowHidden == true) ||
        clipContentInside;
    // Flutter can round nonuniform solid borders when all visible sides share
    // a color and have a nonzero width; the others are CSS-painted (a hidden
    // box still clips them).
    final clipNonuniformBorder =
        !cssPainted &&
        requestedRadius != null &&
        border != null &&
        !border.isUniform &&
        !_canRoundBorder(border);
    final BorderRadius? radius = clipNonuniformBorder ? null : requestedRadius;
    final backgroundBox =
        session.imageScope != null &&
            consentProviders.values.any((image) => image != null)
        ? CssBackgroundBoxPosition()
        : null;
    final Decoration? decoration = !hasDecoration
        ? null
        : cssPainted
        ? CssBoxDecoration(
            color: background,
            border: border,
            borderRadius: requestedRadius,
            cssBorders: style.borders,
            layers: paintLayers,
            colorClip: colorClip,
            shadows: shadows,
            contentInsets: fixedPadding ?? EdgeInsets.zero,
            pauseHiddenAnimations: session.config.pauseOffscreenImageAnimations,
            imageScope: session.imageScope,
            backgroundBox: backgroundBox,
            legendGap: legendGap,
          )
        : BoxDecoration(
            color: background,
            border: hidden ? _invisibleBorder(border) : border,
            borderRadius: radius,
          );
    // A blocked remote background is painted in place once the reader
    // agrees: the decoration switches to the one with its image.
    final consentDecoration = consentLayers
        ? _consentDecoration(
            decoration,
            CssBoxDecoration(
              color: background,
              border: border,
              borderRadius: requestedRadius,
              cssBorders: style.borders,
              layers: cssPaintLayers(
                style,
                resolveUrl: (url) => consentProviders[url],
              ),
              colorClip: colorClip,
              shadows: shadows,
              contentInsets: fixedPadding ?? EdgeInsets.zero,
              pauseHiddenAnimations:
                  session.config.pauseOffscreenImageAnimations,
              imageScope: session.imageScope,
              backgroundBox: backgroundBox,
              legendGap: legendGap,
            ),
            consentProviders.values,
          )
        : null;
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
    final declaredHeight = resolveHeight(style.height, style);
    final height = declaredHeight == null
        ? null
        : declaredHeight + verticalBoxExtra;
    // min/max-height are content-box measurements like width/height: under the
    // default content-box, the padding/border add on top (so `min-height:40px;
    // padding:12px 0` reserves ≥64px), matching the width path above.
    final minHeightRaw = resolveHeight(style.minHeight, style);
    final minHeight = minHeightRaw == null
        ? null
        : minHeightRaw + verticalBoxExtra;
    final maxHeightRaw = resolveHeight(style.maxHeight, style);
    final maxHeight = maxHeightRaw == null
        ? null
        : maxHeightRaw + verticalBoxExtra;

    final reference = session.positions.referenceFor(style);
    final marksLinkBox = session.marksBorderBoxes;
    final marks = marksLinkBox || reference != null;
    Widget markBorderBox(Widget box) {
      if (reference != null) {
        box = CssPositionedBorderBox(reference: reference, child: box);
      }
      return marksLinkBox ? CssBorderBox(child: box) : box;
    }

    if (margin == null &&
        !hasPercentMargin &&
        fixedPadding == null &&
        !applyPercentInside &&
        !hasDecoration &&
        outline == null &&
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
      // Inside a link every box is marked, so the outermost marker under a
      // link box is the link's own.
      return markBorderBox(content);
    }

    Widget child = applyPercentInside
        ? PercentPadding(
            fractions: percentInsets,
            offsets: percentOffsets,
            functions: percentFunctions,
            fromContainingBlock: fromContainingBlock,
            child: content,
          )
        : content;
    if (!isTableCell &&
        !style.isFlexContainer &&
        content is! Table &&
        (height != null || minHeight != null || maxHeight != null)) {
      child = CssLooseBlockHeight(child: child);
    }
    // `overflow` other than visible clips the content at the padding box
    // (inside the border, with the radii the border leaves), not at the
    // margin or at the outer border edge.
    final clipsOverflow = style.overflowHidden == true && !clipNonuniformBorder;
    if (clipsOverflow) {
      child = _paddingBoxClip(
        child,
        padding: fixedPadding ?? EdgeInsets.zero,
        radius: requestedRadius,
        borders: style.borders,
      );
    }
    if (backgroundBox != null) child = backgroundBox.track(child);
    // Inside a link the border box is marked for the link's hit area; the
    // margin then moves to a Padding outside the marker (what Container
    // builds for a margin anyway).
    Widget result = Container(
      margin: clipNonuniformBorder || marks ? null : margin,
      padding: containerPadding,
      width: width,
      height: height,
      decoration: consentDecoration ?? decoration,
      foregroundDecoration: outline == null
          ? null
          : CssOutlineDecoration(
              outline: outline,
              borderRadius: requestedRadius,
            ),
      clipBehavior: clipsOverflow
          ? Clip.none
          : radius != null && hasDecoration
          ? Clip.antiAlias
          : clipContentInside
          ? Clip.hardEdge
          : Clip.none,
      child: child,
    );
    if (clipNonuniformBorder) {
      result = ClipRRect(borderRadius: requestedRadius, child: result);
      if (marks) result = markBorderBox(result);
      if (margin != null) result = Padding(padding: margin, child: result);
    } else if (marks) {
      result = markBorderBox(result);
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

    // An inline box keeps its min-width in a narrower line (a hybrid
    // column with `min-width:200px` in a 150px container overflows it).
    final overflowingMinWidth = inline && minWidth != null && minWidth > 0;
    if (overflowingMinWidth) {
      result = InlineMinWidthBox(minWidth: minWidth, child: result);
    }
    if ((minWidth != null && !overflowingMinWidth) ||
        minHeight != null ||
        maxHeight != null) {
      result = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: overflowingMinWidth ? 0 : minWidth ?? 0,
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

    if (style.overflowHidden == true && !clipsOverflow && !clipContentInside) {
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
    // Its flow paints a box with an outline after the boxes around it.
    if (outline != null && !inline) result = CssOutlineLayer(child: result);
    return result;
  }

  /// The provider a blocked remote background [url] of the box styled
  /// [source] gets once the reader agrees to load the message's remote
  /// images; null when [resolution] is not such a block or the view offers
  /// no consent. Resolving decides policy only: nothing is loaded.
  ImageProvider? _consentingBackground(
    String url,
    HtmlStyle source,
    HtmlImageResolution resolution,
  ) {
    if (!resolution.blockedRemote ||
        resolution.blockReason == HtmlImageBlockReason.tracker) {
      return null;
    }
    final consent = HtmlImageConsentScope.peek(session.buildContext);
    if (consent == null || consent.granted) return null;
    return consent
        .consentingResolution(
          session.cssImageRequest(
            url,
            element: session.elementOfStyle(source),
            style: source,
          ),
        )
        ?.provider;
  }

  /// [blocked] switching to [loaded] when the reader agrees to load the
  /// message's remote images; null (consent then rebuilds the message)
  /// when the box has no decoration to switch.
  Decoration? _consentDecoration(
    Decoration? blocked,
    Decoration loaded,
    Iterable<ImageProvider?> providers,
  ) {
    final consent = HtmlImageConsentScope.peek(session.buildContext);
    if (consent == null) return null;
    if (blocked == null) {
      consent.needsRebuild = true;
      return null;
    }
    consent.deferredBackgrounds++;
    consent.deferred.addAll(providers.whereType<ImageProvider>());
    return HtmlConsentDecoration(
      blocked: blocked,
      loaded: loaded,
      consent: consent,
    );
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

/// [child], the content of a box that clips its overflow, clipped at the
/// box's padding box: [padding] outside the content, rounded with the
/// inner radii that [radius] leaves inside [borders].
Widget _paddingBoxClip(
  Widget child, {
  required EdgeInsets padding,
  required BorderRadius? radius,
  required CssBorders? borders,
}) {
  double width(CssBorderSide? side) =>
      side == null || side.style.isNone || !side.width.isFinite
      ? 0
      : side.width.clamp(0.0, double.infinity);
  final border = EdgeInsets.fromLTRB(
    width(borders?.left),
    width(borders?.top),
    width(borders?.right),
    width(borders?.bottom),
  );
  return radius == null || radius == BorderRadius.zero
      ? ClipRect(clipper: _PaddingBoxRectClipper(padding), child: child)
      : ClipRRect(
          clipper: _PaddingBoxClipper(padding, border, radius),
          child: child,
        );
}

class _PaddingBoxRectClipper extends CustomClipper<Rect> {
  const _PaddingBoxRectClipper(this.padding);

  final EdgeInsets padding;

  @override
  Rect getClip(Size size) => padding.inflateRect(Offset.zero & size);

  @override
  bool shouldReclip(_PaddingBoxRectClipper oldClipper) =>
      oldClipper.padding != padding;
}

/// The padding box of a rounded box around content of a given size: its
/// border box's rounded rectangle (percentage radii of that box) inside
/// the border.
class _PaddingBoxClipper extends CustomClipper<RRect> {
  const _PaddingBoxClipper(this.padding, this.border, this.radius);

  final EdgeInsets padding;
  final EdgeInsets border;
  final BorderRadius radius;

  @override
  RRect getClip(Size size) {
    final borderBox = (padding + border).inflateRect(Offset.zero & size);
    return deflateRRect(cssOuterRRect(borderBox, radius), border);
  }

  @override
  bool shouldReclip(_PaddingBoxClipper oldClipper) =>
      oldClipper.padding != padding ||
      oldClipper.border != border ||
      oldClipper.radius != radius;
}

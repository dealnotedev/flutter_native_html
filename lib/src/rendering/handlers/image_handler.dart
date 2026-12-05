import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/aria.dart';
import '../../config/html_email_localizations.dart';
import '../../analysis/html_tracker_heuristics.dart';
import '../../config/html_image_info.dart';
import '../../config/html_render_config.dart' show HtmlRenderConfig;
import '../../parsing/html_sanitizer.dart' show HtmlSanitizer;
import '../../config/html_image_providers.dart';
import '../../config/html_image_request.dart';
import '../../config/html_image_resolver.dart';
import '../../css/css_length.dart';
import '../../css/css_media_query.dart';
import '../../css/html_style.dart';
import '../../images/image_map.dart';
import '../../images/srcset.dart';
import '../../images/image_view_scope.dart';
import '../../widget/controller/image_consent.dart';
import '../../widget/fit_to_width.dart';
import '../../widget/html_image.dart';
import '../../widget/html_image_placeholder.dart';
import '../builder/margin_collapse.dart' show marginOf;
import '../builder/predicates.dart' show clampNonNegative;
import '../css_border_radius.dart';
import '../element_handler.dart';
import '../builder/float_layout.dart' show FloatColumnResult;
import '../html_build_result.dart';
import '../html_link_info.dart';
import '../html_render_context.dart';
import '../layout/float_flow.dart';
import '../layout/inline_vertical_align.dart';
import '../layout/percent_boxes.dart' show PercentMathSides;
import '../layout/positioned_box.dart' show CssPositionedBorderBox;
import 'handler_utils.dart';

/// Renders `<img>` as an inline widget.
///
/// Uses the configured [HtmlImageResolver] to obtain (or block) the image:
/// `data:`/`cid:` images show inline; remote images are replaced by a
/// "blocked" placeholder unless the resolver allows them. Sizing honors the
/// element's CSS/attribute width & height, clamped by config limits.
class ImageHandler extends HtmlElementHandler {
  const ImageHandler();

  /// Layout width assumed for images without a declared width when choosing
  /// their decode size: the classic email column, or the viewport if wider.
  static const double _typicalEmailWidth = 640;

  @override
  Set<String> get tags => const {'img'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    // The source the image loads: a `<picture>` source or a `srcset`
    // candidate when it has them, else its `src`. Only it is requested.
    final chosen = _chooseSource(element, context);
    final src = chosen?.url ?? element.attributes['src'] ?? '';
    final density = chosen?.density ?? 1.0;
    final alt = element.attributes['alt'];
    final attrs = attributesOf(element);
    final config = context.config;
    final style = context.style;

    final padding = _nonNegative(
      style.padding?.resolve(
            fontSize: style.resolvedFontSize,
            rootFontSize: config.baseFontSize,
          ) ??
          EdgeInsets.zero,
    );
    final borders = _imageBorders(element, context);
    final box = padding + _borderInsets(borders);
    final borderBox = style.boxSizing == CssBoxSizing.borderBox;

    // Prefer a fixed CSS width; otherwise fall back to the width/height
    // attribute (emails often set `style="width:100%"` to fill a sized wrapper
    // while the real pixel size lives in the width="N" attribute). An explicit
    // CSS `auto` beats the attribute, as in browsers.
    final widthAuto = style.width?.isAuto ?? false;
    final heightAuto = style.height?.isAuto ?? false;
    final attrWidth = _attrDimension(element, 'width');
    final attrHeight = _attrDimension(element, 'height');
    final declaredWidth = widthAuto
        ? null
        : _dimension(context, style.width) ?? attrWidth;
    final declaredHeight = heightAuto
        ? null
        : _dimension(context, style.height) ?? attrHeight;
    double? contentSize(double? declared, double extra) => declared == null
        ? null
        : math.max(0.0, declared - (borderBox ? extra : 0));
    var width = contentSize(declaredWidth, box.horizontal);
    var height = contentSize(declaredHeight, box.vertical);
    double? widthFactor = style.width?.unit == CssLengthUnit.percent
        ? (style.width!.value / 100).clamp(0.0, double.infinity)
        : null;

    // CSS `aspect-ratio` sizes the missing dimension. Its `auto <ratio>` form,
    // like the ratio of the width/height attributes behind a CSS `auto` size,
    // only holds space until the bitmap's own ratio is known.
    final aspect = _aspectRatio(
      context.builder.computedDeclarationsFor(element)['aspect-ratio'],
    );
    double? fixedRatio = aspect != null && !aspect.auto ? aspect.ratio : null;
    var pendingRatio = aspect != null && aspect.auto ? aspect.ratio : null;
    if ((widthAuto || heightAuto) &&
        attrWidth != null &&
        attrHeight != null &&
        attrWidth > 0 &&
        attrHeight > 0) {
      pendingRatio ??= attrWidth / attrHeight;
    }
    if (fixedRatio != null && widthFactor == null) {
      if (width != null && height == null) {
        height = width / fixedRatio;
      } else if (height != null && width == null) {
        width = height * fixedRatio;
      }
    }

    final session = context.builder.session;
    final hidden = style.visibilityHidden == true || (style.opacity ?? 1) <= 0;
    final request = HtmlImageRequest(
      src: htmlImageSourceForLoading(src),
      tag: 'img',
      attributes: attrs,
      declaredWidth: width,
      declaredHeight: height,
      isHidden: hidden,
      documentBaseUri: session.baseUri,
      relativeSize: declaresRelativeImageSize(
        element,
        style.width,
        style.height,
      ),
    );
    final resolution =
        src.trim().isEmpty || _svgWithoutBuilder(element, src, config)
        ? const HtmlImageResolution.unavailable()
        : context.imageResolver.resolveRequest(request);
    final scope = session.imageScope;
    if (src.trim().isNotEmpty) {
      session.imageRecorder?.record(element, request, resolution);
      // Every allowed image starts loading when the message opens.
      if (resolution.provider case final provider?) scope?.prefetch(provider);
    }
    final anchor = _linkAnchor(element);
    // Described as the renderer describes the anchor itself: resolved
    // against the document base, with its fragment target.
    final link = anchor == null
        ? null
        : context.linkInfo(
            anchor.attributes['href']!,
            // The text the anchor's own callbacks report.
            text: session.linkTextOf(anchor, session.linkStyleOf(anchor)),
            attributes: attributesOf(anchor),
          );
    final resolver = session.resolver;
    final info = HtmlImageInfo(
      src: request.src,
      alt: alt,
      attributes: attrs,
      width: width,
      height: height,
      linkHref: link?.url,
      backdropColor: resolver.backdropOf(element),
      textColor: style.color,
      provider: resolution.provider,
      isBlocked: resolution.blockedRemote,
      blockReason: resolution.blockReason,
      link: link,
      documentBaseUri: session.baseUri,
    );
    final facts = _ImageFacts(
      src: src,
      density: density,
      alt: alt,
      attributes: attrs,
      padding: padding,
      borders: borders,
      box: box,
      borderBox: borderBox,
      declaredWidth: declaredWidth,
      declaredHeight: declaredHeight,
      width: width,
      height: height,
      widthFactor: widthFactor,
      fixedRatio: fixedRatio,
      pendingRatio: pendingRatio,
      scope: scope,
      link: link,
    );
    final results = _imageBox(element, context, facts, resolution, info);
    return _withConsent(
      element,
      context,
      facts,
      request,
      resolution,
      info,
      results,
    );
  }

  /// The boxes of the image [element] (described by [facts]) as
  /// [resolution] shows it: the loaded image, a placeholder, the box of a
  /// tracking pixel or the alt text, with its sizing, decoration, link and
  /// tap wrappers and its place in the flow.
  List<HtmlBuildResult> _imageBox(
    dom.Element element,
    HtmlRenderContext context,
    _ImageFacts facts,
    HtmlImageResolution resolution,
    HtmlImageInfo info,
  ) {
    final src = facts.src;
    final density = facts.density;
    final alt = facts.alt;
    final imageSemantics = htmlImageName(
      element,
      context.builder.session.documentOrder(element),
    );
    final attrs = facts.attributes;
    final padding = facts.padding;
    final borders = facts.borders;
    final box = facts.box;
    final borderBox = facts.borderBox;
    final declaredWidth = facts.declaredWidth;
    final declaredHeight = facts.declaredHeight;
    final scope = facts.scope;
    final link = facts.link;
    var width = facts.width;
    var height = facts.height;
    var widthFactor = facts.widthFactor;
    var fixedRatio = facts.fixedRatio;
    var pendingRatio = facts.pendingRatio;
    final config = context.config;
    final style = context.style;
    final resolver = context.builder.session.resolver;
    final margin = style.margin;
    final leftAuto = margin?.left?.isAuto ?? false;
    final rightAuto = margin?.right?.isAuto ?? false;
    double resolveMargin(CssLength? length) =>
        (length?.resolve(
                  fontSize: style.resolvedFontSize,
                  rootFontSize: config.baseFontSize,
                  fallback: 0,
                ) ??
                0)
            .clamp(0.0, double.infinity);
    final ml = leftAuto ? 0.0 : resolveMargin(margin?.left);
    final mr = rightAuto ? 0.0 : resolveMargin(margin?.right);
    final minWidth = _dimension(context, style.minWidth);
    final minHeight = _dimension(context, style.minHeight);
    final cssMaxHeight = _dimension(context, style.maxHeight);

    final runtime = HtmlImageRuntime();

    Widget child;
    var pending = false;
    // Image maps apply to images and to placeholders that keep the box.
    var mapped = false;
    if (_svgWithoutBuilder(element, src, config)) {
      // An inline `<svg>` (converted by the sanitizer) cannot be drawn
      // without the host's svgBuilder: it keeps its declared box and
      // paints nothing, with no error and no broken-image tile, as a
      // browser that draws it keeps its box. Without a declared width and
      // height it takes no room.
      if ((width == null && widthFactor == null) || height == null) {
        return const [];
      }
      child = const SizedBox.shrink();
    } else if (resolution.hasImage) {
      var provider = resolution.provider!;
      // A 2x candidate lays out at half its pixel size, as in browsers.
      if (provider is HtmlBoundedImage && density != 1) {
        provider = provider.withScale(density);
      }
      final decodeScale = _decodeScale(context);
      if (provider is HtmlBoundedImage) {
        provider = provider.withTargetWidth(
          _decodeWidth(
            context,
            width: width,
            widthFactor: widthFactor,
            decodeScale: decodeScale,
          ),
        );
      }
      final errorBuilder = config.imageErrorBuilder;
      final scale = provider is HtmlBoundedImage ? provider.scale : 1.0;
      final hint = resolution.intrinsicSize;
      // In an adapted dark build: a plate behind images on darkened
      // surfaces, dimmed photos (HtmlDarkImageTreatment).
      final dark = resolver.darkImageFor(
        element,
        config.darkImageTreatment,
        photo: _isPhoto(src),
      );
      child = buildHtmlImage(
        backplateColor: dark?.backplate,
        backplateRadius: config.darkImageTreatment.backplateRadius,
        dimming: dark?.dimming ?? 0,
        pauseOffscreenAnimations: config.pauseOffscreenImageAnimations,
        image: provider,
        width: width,
        height: height,
        // CSS `object-fit` defaults to `fill`: a box with another aspect ratio
        // than the bitmap stretches it.
        fit: style.objectFit ?? BoxFit.fill,
        semanticLabel: imageSemantics.name,
        semanticTooltip: imageSemantics.tooltip,
        animation: config.accessibility.imageAnimation,
        prefersReducedMotion: config.mediaFeatures?.prefersReducedMotion,
        excludeFromSemantics: imageSemantics.name == null,
        animate: style.visibilityHidden != true,
        // Built from plain values, so the image keeps no builder state.
        errorBuilder: _errorBuilder(
          errorBuilder,
          info,
          style,
          context.buildContext,
          alt,
          imageSemantics,
          width: width,
          height: height,
          widthFactor: widthFactor,
        ),
        options: HtmlImageSlotOptions(
          info: info,
          scope: scope,
          reservesBox:
              width != null ||
              height != null ||
              widthFactor != null ||
              fixedRatio != null,
          intrinsicHint: hint == null ? null : hint / scale,
          loadingBuilder: config.imageLoadingBuilder,
          onError: config.onImageError,
          svgBuilder: config.svgBuilder,
          decodeScale: decodeScale,
          runtime: runtime,
        ),
      );
      pending = true;
      mapped = true;
    } else if (resolution.blockReason == HtmlImageBlockReason.tracker) {
      // A skipped tracking pixel lays out exactly like the loaded image
      // (its declared box) and paints nothing, whatever the placeholder
      // mode: the page looks as it does with images loaded. A hidden image
      // without a declared box has no box to keep.
      if (width == null && height == null && widthFactor == null) {
        return const [];
      }
      child = const SizedBox.shrink();
    } else if (resolution.blockedRemote) {
      final emoji = _gmailEmojiGlyph(attrs, src, alt);
      if (emoji != null) {
        return [
          InlineResult(TextSpan(text: emoji, style: style.toTextStyle())),
        ];
      }
      final blocked = _blockedPlaceholder(
        context,
        info,
        imageSemantics,
        declaredWidth: declaredWidth,
        declaredHeight: declaredHeight,
        widthFactor: widthFactor,
      );
      if (blocked == null) return const [];
      child = blocked.child;
      mapped =
          !blocked.compact &&
          config.blockedImagePlaceholder ==
              HtmlBlockedImagePlaceholder.declaredBox;
      if (blocked.compact) {
        width = null;
        height = null;
        widthFactor = null;
        fixedRatio = null;
        pendingRatio = null;
      }
      // A scale-down placeholder can shrink to any width, so its alt text
      // must not make fit-to-width shrink the whole message.
      if (config.fitToWidth) child = FitToWidthMinContentExempt(child: child);
    } else {
      child = _fallbackOf(style, alt);
    }

    // Rounded images (e.g. avatars with border-radius:50%).
    child = _clip(child, style);
    if (padding != EdgeInsets.zero) {
      child = Padding(padding: padding, child: child);
    }
    CssLength? relativeSide(CssLength? length) =>
        length?.hasPercentage == true ? length : null;
    final relativeSides = PercentMathSides(
      left: relativeSide(style.padding?.left),
      top: relativeSide(style.padding?.top),
      right: relativeSide(style.padding?.right),
      bottom: relativeSide(style.padding?.bottom),
      fontSize: style.resolvedFontSize,
      rootFontSize: config.baseFontSize,
    );
    final flowMargins =
        style.float != null &&
            (!relativeSides.isEmpty ||
                style.maxWidth?.unit == CssLengthUnit.percent ||
                [
                  margin?.left,
                  margin?.top,
                  margin?.right,
                  margin?.bottom,
                ].any((side) => side?.hasPercentage ?? false))
        ? PercentMathSides(
            left: margin?.left,
            top: margin?.top,
            right: margin?.right,
            bottom: margin?.bottom,
            fontSize: style.resolvedFontSize,
            rootFontSize: config.baseFontSize,
          )
        : null;
    final borderInsets = box - padding;
    double? insideBorder(double? limit, double border, double padding) =>
        limit == null
        ? null
        : math.max(0.0, limit + (borderBox ? -border : padding));
    final relativePadding = relativeSides.isEmpty && flowMargins == null
        ? null
        : (
            sides: relativeSides,
            border: borderInsets,
            borderBox: borderBox,
            marginWidth: flowMargins == null ? ml + mr : 0.0,
            flowMargins: flowMargins,
            minWidth: insideBorder(
              minWidth,
              borderInsets.horizontal,
              padding.horizontal,
            ),
            minHeight: insideBorder(
              minHeight,
              borderInsets.vertical,
              padding.vertical,
            ),
            maxHeight: insideBorder(
              cssMaxHeight,
              borderInsets.vertical,
              padding.vertical,
            ),
            hardWidthCap: config.maxImageWidth,
            hardHeightCap: config.maxImageHeight,
          );
    // Size and offset the content inside its decoration for relative
    // padding, so the background and border surround the padded image.
    final sizingInsets = relativePadding == null ? box : padding;
    // Border, background and opacity of the image box. The radius rounds the
    // border; the image itself is already clipped above.
    Widget decorate(Widget content) => context.builder.decorate(
      content,
      HtmlStyle(
        borders: borders,
        backgroundColor: style.backgroundColor,
        borderRadius: style.borderRadius,
        borderRadiusPercent: style.borderRadiusPercent,
        borderRadiusGeometry: style.borderRadiusGeometry,
        opacity: style.opacity,
        // Shadows and the outline are drawn around the image's border box.
        boxShadows: style.boxShadows,
        outline: style.outline,
      ),
      inline: true,
    );
    final map = mapped ? htmlImageMapFor(element) : null;
    Widget mapImage(Widget content, EdgeInsets insets) => HtmlImageMapLayer(
      areas: _mapAreas(context, element, map!),
      insets: insets,
      cssSize: width != null && height != null ? Size(width, height) : null,
      runtime: runtime,
      child: content,
    );
    if (relativePadding == null) {
      child = decorate(child);
    } else if (map != null) {
      child = mapImage(child, padding);
    }

    // Emulate the near-universal email `img { max-width: 100% }`: an image never
    // overflows its container — it scales down to the available width, keeping
    // its aspect ratio (`height: auto`). A desktop-width logo (e.g. 615px) thus
    // shrinks to fit a narrow column/viewport instead of spilling past it. (A
    // bare browser doesn't constrain images, but every email client does and
    // authors rely on it.) Also applies when only a percent width is given
    // (`width:100%`/`width="100%"` with no pixel size) so the image fills its
    // container instead of sitting at its natural bitmap width.
    final fixedAnchorOverflow =
        relativePadding == null &&
        width != null &&
        widthFactor == null &&
        style.maxWidth == null &&
        _hasSmallerFixedInlineAnchor(element, context, width);
    final maxWidthFactor = style.maxWidth?.unit == CssLengthUnit.percent
        ? math.max(0.0, style.maxWidth!.value / 100)
        : null;
    double? smaller(double? first, double? second) => first == null
        ? second
        : second == null || first < second
        ? first
        : second;
    final cssMaxWidth = _dimension(context, style.maxWidth);
    final maxWidth = smaller(
      config.maxImageWidth,
      cssMaxWidth == null
          ? null
          : cssMaxWidth +
                (widthFactor != null && !borderBox ? box.horizontal : 0),
    );
    // Resolve a percentage against the containing width before applying any
    // absolute cap. Narrowing the incoming constraints would change its basis.
    final sizeWidthCap = relativePadding != null
        ? insideBorder(cssMaxWidth, borderInsets.horizontal, padding.horizontal)
        : widthFactor == null
        ? null
        : maxWidth;
    if (fixedAnchorOverflow) {
      child = OverflowBox(
        alignment: Alignment.topLeft,
        fit: OverflowBoxFit.deferToChild,
        minWidth: width + box.horizontal,
        maxWidth: width + box.horizontal,
        child: child,
      );
    } else if (relativePadding != null ||
        width != null ||
        widthFactor != null ||
        maxWidthFactor != null ||
        (fixedRatio != null && height == null)) {
      child = _MaxWidthFull(
        naturalWidth: width == null ? null : width + sizingInsets.horizontal,
        naturalHeight: height == null ? null : height + sizingInsets.vertical,
        // For a float with no relative spacing, the slot is already its
        // share of the line. Other floats receive the whole containing width.
        widthFactor:
            widthFactor != null && style.float != null && flowMargins == null
            ? 1
            : widthFactor,
        maxWidth: sizeWidthCap,
        maxWidthFactor: maxWidthFactor,
        maxWidthExtra: borderBox ? 0 : sizingInsets.horizontal,
        relativePadding: relativePadding,
        aspectRatio: height == null ? fixedRatio : null,
        pendingRatio: pendingRatio,
        reservePendingHeight: pending,
        child: child,
      );
    } else if (resolution.hasImage) {
      child = _NaturalWidthIntrinsics(child: child);
    }

    if (relativePadding != null) {
      child = decorate(child);
    } else if (map != null) {
      child = mapImage(child, box);
    }

    // `min-width` / `min-height` are content-box sizes unless border-box.
    if (relativePadding == null &&
        ((minWidth ?? 0) > 0 || (minHeight ?? 0) > 0)) {
      child = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: minWidth == null
              ? 0
              : (minWidth + (borderBox ? 0 : box.horizontal)).clamp(
                  0.0,
                  sizeWidthCap ?? double.infinity,
                ),
          minHeight: minHeight == null
              ? 0
              : math.max(0.0, minHeight + (borderBox ? 0 : box.vertical)),
        ),
        child: child,
      );
    }

    final outerMaxWidth = widthFactor == null && relativePadding == null
        ? maxWidth
        : null;
    final maxHeight = relativePadding == null
        ? smaller(config.maxImageHeight, cssMaxHeight)
        : null;
    if (outerMaxWidth != null || maxHeight != null) {
      child = ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: outerMaxWidth ?? double.infinity,
          maxHeight: maxHeight ?? double.infinity,
        ),
        child: child,
      );
    }

    // A replaced element builds its own border box before the block's
    // alignment and margins, which do not belong to its transform reference.
    final reference = context.builder.session.positions.referenceFor(style);
    if (reference != null) {
      child = CssPositionedBorderBox(reference: reference, child: child);
    }

    // A linked image (`<a href><img></a>`) must navigate the link, not fire the
    // image callback. Nested tap recognizers resolve to the innermost, so skip
    // the image tap wrapper when an anchor ancestor will handle the tap —
    // otherwise the link is dead (browsers always navigate).
    final onInfoTap = config.onImageInfoTap;
    // ignore: deprecated_member_use_from_same_package
    final onTap = config.onImageTap;
    final tap =
        (onInfoTap != null || onTap != null) && src.isNotEmpty && link == null
        ? onInfoTap ?? (_) => onTap!(src, attrs)
        : null;
    // A long press or a secondary click on an image (linked or not, blocked
    // or not) reports the image, and inside a link wins over the link's own
    // handlers by being the innermost recognizer.
    final longPress = src.isNotEmpty ? config.onImageLongPress : null;
    final secondaryTap = src.isNotEmpty ? config.onImageSecondaryTap : null;
    if (tap != null || longPress != null || secondaryTap != null) {
      child = _ImageTapTarget(
        info: info,
        runtime: runtime,
        onTap: tap,
        onLongPress: longPress,
        onSecondaryTap: secondaryTap,
        child: child,
      );
    }

    if (style.visibilityHidden ?? false) {
      child = IgnorePointer(
        child: ExcludeSemantics(child: Opacity(opacity: 0, child: child)),
      );
    }

    // Replaced elements include all four margins in their box. A logo's
    // vertical margins must reserve space just like an icon's right margin
    // before a button label.
    // A `display:block` image with an `auto` horizontal margin is a block box
    // positioned by that margin: `margin:0 auto` centres it (the common
    // centred-logo idiom) at its declared or intrinsic width, and a single
    // auto side pushes it to the opposite side.
    if (style.display == CssDisplay.block &&
        style.float == null &&
        (leftAuto || rightAuto)) {
      if (ml > 0 || mr > 0) {
        child = Padding(
          padding: EdgeInsets.only(left: ml, right: mr),
          child: child,
        );
      }
      // The vertical margins (`margin:0 auto 10px`) collapse with the
      // blocks around the image.
      return [
        BlockResult.collapsible(
          Align(
            alignment: leftAuto && rightAuto
                ? Alignment.topCenter
                : leftAuto
                ? Alignment.topRight
                : Alignment.topLeft,
            heightFactor: 1.0,
            child: child,
          ),
          margins: _blockMargins(margin, style, config.baseFontSize),
        ),
      ];
    }

    // A block image's vertical margins collapse with the blocks around it.
    final collapses = style.display == CssDisplay.block && style.float == null;
    final mt = collapses ? 0.0 : resolveMargin(margin?.top);
    final mb = collapses ? 0.0 : resolveMargin(margin?.bottom);
    if (flowMargins == null && (ml > 0 || mr > 0 || mt > 0 || mb > 0)) {
      child = Padding(
        padding: EdgeInsets.fromLTRB(ml, mt, mr, mb),
        child: child,
      );
    }

    if (style.float case final side?) {
      // A float: the content after it wraps around its margin box.
      return [
        context.builder.session.floats.floatedImage(
          child,
          side,
          width: width == null || widthFactor != null
              ? null
              : width + box.horizontal + ml + mr,
          // `width:50%`: half of the line, beside which the text wraps.
          widthFactor: widthFactor,
          extraWidth: widthFactor == null ? 0 : box.horizontal + ml + mr,
          flowMargins: flowMargins,
        ),
      ];
    }

    if (style.display == CssDisplay.block) {
      Widget block = Align(
        alignment: _blockAlignment(style),
        heightFactor: 1,
        child: child,
      );
      if (collapses) {
        // A block-level replaced element does not overlap floats: beside
        // one only when it fits.
        block = FloatAvoider(
          width: width == null || widthFactor != null
              ? null
              : width + box.horizontal + ml + mr,
          fraction: widthFactor,
          child: block,
        );
      }
      return [
        collapses
            ? BlockResult.collapsible(
                block,
                margins: _blockMargins(margin, style, config.baseFontSize),
              )
            : BlockResult(block),
      ];
    }

    // A baseline shift (`super`, `sub`, a length or a percentage) or a
    // line-relative `top`/`bottom`: the image's bottom margin edge is its
    // baseline, raised or lowered, or its box is aligned with the line box.
    final verticalAlign = style.verticalAlign;
    final shift = switch (verticalAlign) {
      null || 'baseline' || 'middle' || 'text-top' || 'text-bottom' => null,
      'top' || 'bottom' => 0.0,
      _ => verticalAlignShift(
        verticalAlign,
        style,
        parentFontSize: context.builder.session.resolver.parentFontSizeOf(
          element,
        ),
        rootFontSize: context.builder.session.rootStyle.resolvedFontSize,
        textScaler:
            MediaQuery.maybeTextScalerOf(context.buildContext) ??
            TextScaler.noScaling,
      ),
    };
    if (shift != null &&
        (shift != 0 || verticalAlign == 'top' || verticalAlign == 'bottom')) {
      final aligned = alignedInlineBox(
        child,
        verticalAlign: verticalAlign,
        shift: shift,
        clipsOverflow: true,
        dryDescent: 0,
      );
      return [
        InlineResult(
          WidgetSpan(
            alignment: aligned.alignment,
            baseline: aligned.baseline,
            style: const TextStyle(decoration: TextDecoration.none),
            child: aligned.child,
          ),
        ),
      ];
    }

    final alignment = switch (verticalAlign) {
      'middle' => PlaceholderAlignment.middle,
      'top' || 'text-top' => PlaceholderAlignment.top,
      'bottom' || 'text-bottom' => PlaceholderAlignment.bottom,
      // Replaced elements use their bottom margin edge as the baseline.
      // aboveBaseline expresses that directly and does not ask RenderImage
      // for a text baseline during intrinsic table measurement.
      _ =>
        style.resolvedFontSize <= 0
            ? PlaceholderAlignment.bottom
            : PlaceholderAlignment.aboveBaseline,
    };

    return [
      InlineResult(
        WidgetSpan(
          alignment: alignment,
          baseline: TextBaseline.alphabetic,
          // An image is replaced content. A link's text decoration must not
          // turn into a line across the image's rectangular placeholder.
          style: const TextStyle(decoration: TextDecoration.none),
          child: child,
        ),
      ),
    ];
  }

  /// Puts a consent slot next to a blocked remote image: what a build with
  /// the consenting resolver shows ([HtmlImageConsentSlot]), switched in
  /// when the reader agrees (`HtmlEmailController.loadRemoteImages`).
  /// Tracking pixels are noted for the trackers consent. Without a view's
  /// consent, or once it is granted, [results] are returned unchanged.
  List<HtmlBuildResult> _withConsent(
    dom.Element element,
    HtmlRenderContext context,
    _ImageFacts facts,
    HtmlImageRequest request,
    HtmlImageResolution resolution,
    HtmlImageInfo info,
    List<HtmlBuildResult> results,
  ) {
    final consent = HtmlImageConsentScope.peek(context.buildContext);
    if (consent == null || facts.src.trim().isEmpty) return results;
    if (resolution.blockReason == HtmlImageBlockReason.tracker) {
      consent.noteTracker(request);
      return results;
    }
    if (!resolution.blockedRemote || consent.granted) return results;
    // A Gmail emoji shown as text keeps showing as text until the message
    // is built again.
    if (results.length == 1 &&
        results.single is InlineResult &&
        (results.single as InlineResult).span is! WidgetSpan) {
      return results;
    }
    final allowed = consent.consentingResolution(request);
    final provider = allowed?.provider;
    if (allowed == null || provider == null) return results;
    final loaded = _imageBox(
      element,
      context,
      facts,
      allowed,
      HtmlImageInfo(
        src: info.src,
        alt: info.alt,
        attributes: info.attributes,
        width: info.width,
        height: info.height,
        linkHref: info.linkHref,
        backdropColor: info.backdropColor,
        textColor: info.textColor,
        provider: provider,
        link: info.link,
        documentBaseUri: info.documentBaseUri,
      ),
    );
    final slotted = _slotted(results, loaded);
    if (slotted == null) {
      // No box to switch in place (a hidden placeholder): consent rebuilds.
      consent.needsRebuild = true;
      return results;
    }
    consent.deferred.add(provider);
    return slotted;
  }

  /// [blocked] with its image box switching to [loaded]'s once the reader
  /// agrees; null when they do not have the same place in the flow.
  static List<HtmlBuildResult>? _slotted(
    List<HtmlBuildResult> blocked,
    List<HtmlBuildResult> loaded,
  ) {
    if (blocked.length != 1 || loaded.length != 1) return null;
    Widget slot(Widget a, Widget b) =>
        HtmlImageConsentSlot(blocked: a, loaded: b);
    switch ((blocked.single, loaded.single)) {
      case (
        InlineResult(span: final WidgetSpan a),
        InlineResult(span: final WidgetSpan b),
      ):
        return [
          InlineResult(
            WidgetSpan(
              alignment: a.alignment,
              baseline: a.baseline,
              style: a.style,
              child: slot(a.child, b.child),
            ),
          ),
        ];
      case (final FloatColumnResult a, final FloatColumnResult b):
        return [a.withWidget(slot(a.widget, b.widget))];
      case (final BlockResult a, final BlockResult b):
        if (identical(a.box, a.widget) && a.margins == HtmlBlockMargins.none) {
          return [
            BlockResult(
              slot(a.widget, b.widget),
              clears: a.clears,
              clearSide: a.clearSide,
            ),
          ];
        }
        return [
          BlockResult.collapsible(
            slot(a.box, b.box),
            margins: a.margins,
            clears: a.clears,
            clearSide: a.clearSide,
          ),
        ];
      default:
        return null;
    }
  }

  /// The error builder of a loaded image: the host's `imageErrorBuilder`
  /// output, else what a browser shows for a broken image. A static method
  /// that captures only plain values, so the image keeps no builder state.
  static ImageErrorWidgetBuilder _errorBuilder(
    HtmlImageErrorBuilder? errorBuilder,
    HtmlImageInfo info,
    HtmlStyle style,
    BuildContext buildContext,
    String? alt,
    HtmlImageSemantics imageSemantics, {
    required double? width,
    required double? height,
    required double? widthFactor,
  }) =>
      (context, error, _) =>
          errorBuilder?.call(context, info, error) ??
          _failureOf(
            style,
            buildContext,
            alt,
            imageSemantics,
            width: width,
            height: height,
            widthFactor: widthFactor,
          );

  /// The vertical margins of a block image: negative ones pull the boxes
  /// together and percentages resolve against the containing block's width,
  /// as for any block.
  static HtmlBlockMargins _blockMargins(
    CssEdges? margin,
    HtmlStyle style,
    double rootFontSize,
  ) => HtmlBlockMargins(
    top: marginOf(margin?.top, style, rootFontSize),
    bottom: marginOf(margin?.bottom, style, rootFontSize),
  );

  /// Placement of a block-level image. CSS `text-align` aligns inline content
  /// only, so it does not move a `display:block` image; the legacy HTML
  /// alignment hints (`<center>`, `align="center"`) do, as in browsers
  /// (`text-align: -webkit-center`).
  static Alignment _blockAlignment(HtmlStyle style) {
    final align =
        style.blockAlign ??
        (style.legacyTextAlign == true ? style.textAlign : null);
    return switch (align) {
      TextAlign.center => Alignment.topCenter,
      TextAlign.right || TextAlign.end => Alignment.topRight,
      _ => Alignment.topLeft,
    };
  }

  /// Whether [src] names a JPEG image: a photo without transparency.
  static bool _isPhoto(String src) {
    final value = src.trim().toLowerCase();
    if (value.startsWith('data:')) {
      return value.startsWith('data:image/jpeg') ||
          value.startsWith('data:image/jpg');
    }
    var path = value;
    final end = path.indexOf(RegExp(r'[?#]'));
    if (end >= 0) path = path.substring(0, end);
    return path.endsWith('.jpg') || path.endsWith('.jpeg');
  }

  /// The stand-in for a remote image blocked for privacy, or null when the
  /// image takes no space at all.
  ({Widget child, bool compact})? _blockedPlaceholder(
    HtmlRenderContext context,
    HtmlImageInfo info,
    HtmlImageSemantics imageSemantics, {
    required double? declaredWidth,
    required double? declaredHeight,
    required double? widthFactor,
  }) {
    final config = context.config;
    final style = context.style;
    final mode = config.blockedImagePlaceholder;
    bool tiny(double? size) =>
        size != null && size <= HtmlTrackerHeuristics.maxTrackerSide;

    // Tracking pixels and spacers (at most 2 px on a side) never show a
    // placeholder. A spacer that is larger along its other side keeps that
    // box, as the loaded transparent image would.
    if (tiny(declaredWidth) || tiny(declaredHeight)) {
      final keepsBox =
          (declaredWidth != null && !tiny(declaredWidth)) ||
          (declaredHeight != null && !tiny(declaredHeight)) ||
          widthFactor != null;
      return keepsBox && mode == HtmlBlockedImagePlaceholder.declaredBox
          ? (child: const SizedBox.shrink(), compact: false)
          : null;
    }
    final hasBox =
        declaredWidth != null || declaredHeight != null || widthFactor != null;
    final invisible =
        (style.opacity ?? 1) <= 0 || style.visibilityHidden == true;
    // `alt=""` marks a decorative image: without a declared box there is
    // nothing to tell the reader.
    final decorative =
        imageSemantics.name == null && info.alt?.trim().isEmpty == true;
    if (!hasBox && (invisible || decorative)) return null;

    final buildContext = context.buildContext;
    final custom =
        config.blockedImageInfoBuilder?.call(buildContext, info) ??
        // ignore: deprecated_member_use_from_same_package
        config.blockedImageBuilder?.call(
          buildContext,
          info.attributes['src'] ?? '',
          info.attributes,
        );
    if (custom != null) {
      // A custom placeholder can land in a slot narrower than its intrinsic
      // size — a tiny inline icon (a 12px arrow) or a squeezed table column.
      // Scale it down to fit instead of throwing a RenderFlex overflow.
      return (
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: custom,
        ),
        compact: false,
      );
    }
    if (mode == HtmlBlockedImagePlaceholder.hidden) return null;
    if (invisible) {
      // Keeps the declared box, like the loaded image would, and paints
      // nothing.
      return mode == HtmlBlockedImagePlaceholder.declaredBox
          ? (child: const SizedBox.shrink(), compact: false)
          : null;
    }

    // The tile derives its colours from the text colour at the image, so it
    // follows the light or dark scheme and local backdrops.
    final textStyle = style.toTextStyle();
    final foreground =
        style.color ??
        textStyle.color ??
        DefaultTextStyle.of(buildContext).style.color ??
        const Color(0xFF000000);
    final font = TextStyle(
      fontFamily: textStyle.fontFamily,
      fontFamilyFallback: textStyle.fontFamilyFallback,
    );
    if (mode == HtmlBlockedImagePlaceholder.compact) {
      return (
        child: HtmlImagePlaceholder(
          alt: info.alt,
          imageSemantics: imageSemantics,
          foreground: foreground,
          maxAltLines: 1,
          maxContentWidth: 160,
          textStyle: font,
        ),
        compact: true,
      );
    }
    return (
      child: HtmlImagePlaceholder(
        alt: info.alt,
        imageSemantics: imageSemantics,
        foreground: foreground,
        // Without a width the box is not fixed by the sizing wrapper.
        fixedHeight: info.width == null && widthFactor == null
            ? info.height
            : null,
        textStyle: font,
      ),
      compact: false,
    );
  }

  /// The areas of [map] in tree order: links for areas with `href` (labelled
  /// with their alt text, which also decides whether they look deceptive),
  /// regions that swallow taps for the others. Invalid areas are left out.
  static List<HtmlImageMapArea> _mapAreas(
    HtmlRenderContext context,
    dom.Element image,
    dom.Element map,
  ) => [
    for (final (index, area) in map.querySelectorAll('area').indexed)
      if (HtmlAreaShape.parse(
            area.attributes['shape'],
            area.attributes['coords'],
          )
          case final shape?)
        HtmlImageMapArea(shape, switch (area.attributes['href']) {
          null => const HtmlInertArea(),
          final href => _linkedArea(context, image, area, href, index),
        }),
  ];

  static Widget _linkedArea(
    HtmlRenderContext context,
    dom.Element image,
    dom.Element area,
    String href,
    int index,
  ) {
    final alt = area.attributes['alt']?.trim();
    final info = context.linkInfo(
      href,
      text: alt ?? '',
      attributes: attributesOf(area),
    );
    final order = context.builder.session.documentOrder(image);
    final name = alt == null || alt.isEmpty
        ? HtmlAria.of(area).name(order)
        : alt;
    return context.linkBoxAt(
      info,
      const SizedBox.expand(),
      order.position(image, index),
      htmlLinkName(info, ariaName: name),
    );
  }

  /// MIME types of `<picture>` sources the platform decodes.

  /// The source chosen from the image's `<picture>` sources or `srcset`, or
  /// null when it has neither. A choice that read the layout width (a `w`
  /// descriptor, a width condition) makes the build width-dependent, so a
  /// resize chooses again.
  static HtmlChosenSource? _chooseSource(
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final inPicture =
        (element.parent?.localName ?? '').toLowerCase() == 'picture';
    if (!inPicture && (element.attributes['srcset']?.trim() ?? '').isEmpty) {
      return null;
    }
    final session = context.builder.session;
    final media = session.resolver.mediaEnvironment;
    final svg = context.config.svgBuilder != null;
    final chosen = htmlChooseImageSource(
      element,
      HtmlSourceEnvironment(
        devicePixelRatio:
            MediaQuery.maybeDevicePixelRatioOf(context.buildContext) ?? 1.0,
        viewportWidth: media.width.isFinite && media.width > 0
            ? media.width
            : _typicalEmailWidth,
        fontSize: context.style.resolvedFontSize,
        rootFontSize: session.rootStyle.resolvedFontSize,
        mediaMatches: (text) {
          final query = CssMediaQuery.parse(text);
          return (
            matches: query.matches(media),
            readsSize: query.dependencies & CssMediaDependency.size != 0,
          );
        },
        supportsType: (type) => htmlSupportsSourceType(type, svg: svg),
      ),
    );
    if (chosen != null && chosen.readsLayoutWidth) {
      // Reading the width marks the build as width-dependent.
      context.builder.availableWidth;
    }
    return chosen;
  }

  /// Device pixels per laid-out logical pixel: the pixel ratio times the

  /// zoom limit (pinch zoom magnifies the bitmap; it stays sharp up to the
  /// limit).
  static double _decodeScale(HtmlRenderContext context) {
    final pixelRatio =
        MediaQuery.maybeDevicePixelRatioOf(context.buildContext) ?? 1.0;
    final zoom = math.max(1.0, context.config.zoom?.maxScale ?? 1.0);
    return pixelRatio * zoom;
  }

  /// The initial decode width (device pixels) for an image laid out at most
  /// [width] (or [widthFactor] of the view) logical pixels wide, rounded up
  /// to a coarse bucket so small layout changes keep the image cache key.
  ///
  /// It does not read the layout width, so a resize never rebuilds the
  /// message for its images: the view's width (the window's) stands in, and
  /// an image laid out wider than its decode upgrades it after layout.
  static int _decodeWidth(
    HtmlRenderContext context, {
    required double? width,
    required double? widthFactor,
    required double decodeScale,
  }) {
    final config = context.config;
    final view = View.maybeOf(context.buildContext);
    final viewWidth = view == null || view.devicePixelRatio <= 0
        ? 0.0
        : view.physicalSize.width / view.devicePixelRatio;
    final viewport = viewWidth.isFinite && viewWidth > 0
        ? viewWidth
        : _typicalEmailWidth;
    var logical = widthFactor != null
        ? viewport * widthFactor
        : width ?? math.max(viewport, _typicalEmailWidth);
    final maxWidth = config.maxImageWidth;
    if (maxWidth != null && maxWidth < logical) logical = maxWidth;
    return htmlDecodeWidthBucket(logical * decodeScale);
  }

  /// The emoji a Gmail emoji image stands for, shown as text while remote
  /// images are blocked. Gmail marks them with `data-emoji` (or the older
  /// `goomoji`) and serves them from `fonts.gstatic.com/.../notoemoji/` or
  /// `mail.google.com/mail/e/`; the emoji itself is the alt text.
  static String? _gmailEmojiGlyph(
    Map<String, String> attributes,
    String src,
    String? alt,
  ) {
    final glyph = (alt ?? attributes['data-emoji'] ?? '').trim();
    if (glyph.isEmpty || glyph.length > 32 || _asciiLetter.hasMatch(glyph)) {
      return null;
    }
    if (attributes.containsKey('data-emoji') ||
        attributes.containsKey('goomoji') ||
        attributes.containsKey('data-goomoji')) {
      return glyph;
    }
    final uri = Uri.tryParse(htmlImageSourceForLoading(src));
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    return (host == 'fonts.gstatic.com' && uri.path.contains('/notoemoji/')) ||
            (host == 'mail.google.com' && uri.path.startsWith('/mail/e/'))
        ? glyph
        : null;
  }

  static final _asciiLetter = RegExp('[A-Za-z]');
  static final _autoKeyword = RegExp(r'(^|\s)auto(\s|$)');
  static final _aspectRatioValue = RegExp(
    r'^(\d*\.?\d+)\s*(?:/\s*(\d*\.?\d+))?$',
  );
  static final _pxSuffix = RegExp(r'px$', caseSensitive: false);

  /// Parses CSS `aspect-ratio` (`16/9`, `1.5`, `auto 4/3`). Null for `auto`,
  /// degenerate ratios and invalid values.
  static ({double ratio, bool auto})? _aspectRatio(String? raw) {
    if (raw == null) return null;
    final value = raw.trim().toLowerCase();
    final auto = _autoKeyword.hasMatch(value);
    final rest = value.replaceAll(_autoKeyword, ' ').trim();
    final match = _aspectRatioValue.firstMatch(rest);
    if (match == null) return null;
    final width = double.parse(match.group(1)!);
    final height = match.group(2) == null ? 1.0 : double.parse(match.group(2)!);
    if (!(width > 0) || !(height > 0) || !width.isFinite || !height.isFinite) {
      return null;
    }
    return (ratio: width / height, auto: auto);
  }

  /// The nearest enclosing link (`<a href>`), or null outside links.
  static dom.Element? _linkAnchor(dom.Element element) {
    for (var parent = element.parent; parent != null; parent = parent.parent) {
      if ((parent.localName ?? '').toLowerCase() == 'a' &&
          parent.attributes['href'] != null) {
        return parent;
      }
    }
    return null;
  }

  /// The image's borders. The `border` attribute sets a solid width whose
  /// colour is the element's `currentColor` (a linked image's border takes
  /// the link colour), unless the author's CSS styles the border itself.
  static CssBorders? _imageBorders(
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final borders = context.style.borders;
    final color = context.style.color;
    if (borders == null ||
        color == null ||
        !element.attributes.containsKey('border')) {
      return borders;
    }
    bool authored(String property) =>
        property.startsWith('border') &&
        !property.endsWith('radius') &&
        property != 'border-collapse' &&
        property != 'border-spacing';
    if (context.builder.computedDeclarationsFor(element).keys.any(authored)) {
      return borders;
    }
    CssBorderSide? recolor(CssBorderSide? side) => side == null
        ? null
        : CssBorderSide(
            width: side.width,
            color: color,
            style: side.style,
            hairline: side.hairline,
          );
    return CssBorders(
      top: recolor(borders.top),
      right: recolor(borders.right),
      bottom: recolor(borders.bottom),
      left: recolor(borders.left),
    );
  }

  /// Space the box decoration reserves for [borders].
  static EdgeInsets _borderInsets(CssBorders? borders) {
    if (borders == null) return EdgeInsets.zero;
    double width(CssBorderSide? side) =>
        side == null ||
            side.style.isNone ||
            side.hairline ||
            !side.width.isFinite ||
            side.width <= 0
        ? 0
        : side.width;
    return EdgeInsets.fromLTRB(
      width(borders.left),
      width(borders.top),
      width(borders.right),
      width(borders.bottom),
    );
  }

  static EdgeInsets _nonNegative(EdgeInsets insets) => insets.isNonNegative
      ? insets
      : EdgeInsets.fromLTRB(
          math.max(0, insets.left),
          math.max(0, insets.top),
          math.max(0, insets.right),
          math.max(0, insets.bottom),
        );

  bool _hasSmallerFixedInlineAnchor(
    dom.Element element,
    HtmlRenderContext context,
    double imageWidth,
  ) {
    var parent = element.parent;
    while (parent != null) {
      final parentContext = context.builder.contextFor(
        parent,
        context.childInherited,
      );
      final style = parentContext.style;
      if (parent.localName == 'a' && style.display == CssDisplay.inlineBlock) {
        final width = _dimension(parentContext, style.width);
        return width != null && width < imageWidth;
      }
      if (style.display != CssDisplay.inline) return false;
      parent = parent.parent;
    }
    return false;
  }

  Widget _clip(Widget child, HtmlStyle style) {
    final corners = style.borderRadiusGeometry;
    if (corners != null) {
      return ClipRRect(borderRadius: corners, child: child);
    }
    // A percent radius >= 50% means a full circle/ellipse.
    final percent = style.borderRadiusPercent;
    if (percent != null) {
      if (percent >= 50) return ClipOval(child: child);
      return ClipRRect(borderRadius: cssBorderRadius(style)!, child: child);
    }
    final px = style.borderRadius;
    if (px != null && px > 0) {
      return ClipRRect(borderRadius: BorderRadius.circular(px), child: child);
    }
    return child;
  }

  double? _dimension(HtmlRenderContext context, CssLength? length) {
    if (length == null ||
        length.isAuto ||
        length.unit == CssLengthUnit.percent) {
      return null;
    }
    return length.resolve(
      fontSize: context.style.resolvedFontSize,
      rootFontSize: context.config.baseFontSize,
    );
  }

  double? _attrDimension(dom.Element element, String attr) {
    final raw = element.attributes[attr]?.trim();
    if (raw == null || raw.isEmpty || raw.endsWith('%')) return null;
    final value = double.tryParse(raw.replaceAll(_pxSuffix, ''));
    return value == null || !value.isFinite || value < 0 || value > 1000000
        ? null
        : value;
  }

  static Widget _fallbackOf(HtmlStyle style, String? alt) {
    if (alt == null || alt.trim().isEmpty) return const SizedBox.shrink();
    return Text(alt, style: style.toTextStyle());
  }

  /// What a failed image shows without an `imageErrorBuilder`, as browsers
  /// show it: an image with a declared box (a height, or both sides) shows a
  /// broken-image tile with its alt text inside that box, an empty box for
  /// `alt=""`, and nothing at 2 px or less; an image without one shows its
  /// alt text inline (nothing without alt).
  static Widget _failureOf(
    HtmlStyle style,
    BuildContext buildContext,
    String? alt,
    HtmlImageSemantics imageSemantics, {
    required double? width,
    required double? height,
    required double? widthFactor,
  }) {
    if (height == null) {
      final fallback = _fallbackOf(style, alt);
      return Builder(
        builder: (context) => Semantics(
          image: imageSemantics.name != null,
          label: imageSemantics.name,
          hint: imageSemantics.name == null
              ? null
              : HtmlEmailLocalizations.of(context).imageNotLoaded,
          tooltip: imageSemantics.tooltip,
          excludeSemantics: true,
          child: fallback,
        ),
      );
    }
    bool tiny(double? size) =>
        size != null && size <= HtmlTrackerHeuristics.maxTrackerSide;
    if (tiny(width) || tiny(height)) return const SizedBox.shrink();
    if (imageSemantics.name == null && alt?.trim().isEmpty == true) {
      return const SizedBox.shrink();
    }
    final textStyle = style.toTextStyle();
    final foreground =
        style.color ??
        textStyle.color ??
        DefaultTextStyle.of(buildContext).style.color ??
        const Color(0xFF000000);
    return HtmlImagePlaceholder(
      alt: alt,
      foreground: foreground,
      glyph: HtmlImagePlaceholderGlyph.broken,
      imageSemantics: imageSemantics,
      fixedHeight: width == null && widthFactor == null ? height : null,
      textStyle: TextStyle(
        fontFamily: textStyle.fontFamily,
        fontFamilyFallback: textStyle.fontFamilyFallback,
      ),
    );
  }
}

/// Reports taps, long presses and secondary clicks on an image with its
/// on-screen bounds.
///
/// Its recognizers are the innermost ones, so inside a link the image's long
/// press joins the gesture arena first and wins, and its secondary click
/// claims the pointer at once (before the link's own claim).
class _ImageTapTarget extends StatelessWidget {
  const _ImageTapTarget({
    required this.info,
    required this.runtime,
    required this.onTap,
    required this.onLongPress,
    required this.onSecondaryTap,
    required this.child,
  });

  final HtmlImageInfo info;
  final HtmlImageRuntime runtime;
  final ValueChanged<HtmlImageInfo>? onTap;
  final ValueChanged<HtmlImageInfo>? onLongPress;
  final ValueChanged<HtmlImageInfo>? onSecondaryTap;
  final Widget child;

  HtmlImageInfo _info(BuildContext context) {
    final box = context.findRenderObject();
    final rect = box is RenderBox && box.hasSize && box.attached
        ? MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          )
        : null;
    return info.withNaturalSize(runtime.naturalSize).withGlobalRect(rect);
  }

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final longPress = onLongPress;
    final secondaryTap = onSecondaryTap;
    Widget result = RawGestureDetector(
      gestures: {
        if (tap != null)
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                () => TapGestureRecognizer(debugOwner: this),
                (recognizer) => recognizer.onTap = () => tap(_info(context)),
              ),
        if (longPress != null)
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(debugOwner: this),
                (recognizer) =>
                    recognizer.onLongPress = () => longPress(_info(context)),
              ),
        if (secondaryTap != null)
          _ImageSecondaryTapRecognizer:
              GestureRecognizerFactoryWithHandlers<
                _ImageSecondaryTapRecognizer
              >(
                () => _ImageSecondaryTapRecognizer(debugOwner: this),
                (recognizer) =>
                    recognizer.onSecondaryTap = () =>
                        secondaryTap(_info(context)),
              ),
      },
      child: child,
    );
    // The image node itself announces the long press.
    if (longPress != null) result = MergeSemantics(child: result);
    return result;
  }
}

/// A secondary click on an image: claims the pointer as soon as it goes
/// down, so a link or the text selection around the image does not handle
/// it as well.
class _ImageSecondaryTapRecognizer extends TapGestureRecognizer {
  _ImageSecondaryTapRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (event.buttons == kSecondaryButton && onSecondaryTap != null) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
    }
  }
}

/// Answers an unsized image's intrinsic heights for the width it takes.
///
/// An image without a declared width lays out at its natural size, scaled
/// down to a narrower container. [RenderImage] reports its intrinsic height
/// for a given width as if it were stretched to that width, so a row sized
/// by intrinsics (IntrinsicHeight around a row of flexible table cells) was
/// as tall as the image scaled up to the cell, with the image centred in it.
/// This box asks for the height at the narrower of the offered width and the
/// natural width.
class _NaturalWidthIntrinsics extends SingleChildRenderObjectWidget {
  const _NaturalWidthIntrinsics({required Widget child}) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNaturalWidthIntrinsics();
}

class _RenderNaturalWidthIntrinsics extends RenderProxyBox {
  double _usedWidth(double width) =>
      math.min(width, child?.getMaxIntrinsicWidth(double.infinity) ?? 0);

  @override
  double computeMinIntrinsicHeight(double width) =>
      child?.getMinIntrinsicHeight(_usedWidth(width)) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      child?.getMaxIntrinsicHeight(_usedWidth(width)) ?? 0;

  // Like _RenderMaxWidthFull: a bitmap has no baseline and is not asked.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null || _RenderMaxWidthFull._endsWithoutBaseline(child)) {
      return null;
    }
    return child.getDryBaseline(constraints, baseline);
  }
}

typedef _RelativeImagePadding = ({
  PercentMathSides sides,
  EdgeInsets border,
  bool borderBox,
  double marginWidth,
  PercentMathSides? flowMargins,
  double? minWidth,
  double? minHeight,
  double? maxHeight,
  double? hardWidthCap,
  double? hardHeightCap,
});

/// Caps an image at its container width (`max-width: 100%; height: auto`).
/// It prefers the image's natural width but can shrink all the way down (its
/// min-intrinsic width is 0, so a table column or a narrow line lets it shrink),
/// and its height tracks the width to keep the aspect ratio. Where the container
/// is wide enough (or its width is unbounded, e.g. a bare inline run) the image
/// keeps its natural size. Implemented as a render object — unlike LayoutBuilder
/// it answers intrinsic-dimension queries, so it works inside table cells.
class _MaxWidthFull extends SingleChildRenderObjectWidget {
  const _MaxWidthFull({
    required this.naturalWidth,
    required this.naturalHeight,
    this.widthFactor,
    this.maxWidth,
    this.aspectRatio,
    this.pendingRatio,
    this.maxWidthFactor,
    this.maxWidthExtra = 0,
    this.relativePadding,
    required this.reservePendingHeight,
    required Widget child,
  }) : super(child: child);

  /// The image's pixel width, or null when only a percent width is known (the
  /// child's own intrinsic width is used as the natural size then).
  final double? naturalWidth;
  final double? naturalHeight;
  final double? widthFactor;
  final double? maxWidth;
  final double? maxWidthFactor;
  final double maxWidthExtra;
  final _RelativeImagePadding? relativePadding;

  /// A CSS `aspect-ratio` (width / height) that fixes the height from the
  /// width, overriding the natural size's ratio.
  final double? aspectRatio;

  /// The ratio (width / height) reserved while the image is pending, when the
  /// height is not otherwise known. Null reserves a square.
  final double? pendingRatio;

  /// A resolved provider may still decode later. An unavailable image has no
  /// future intrinsic dimensions and must retain the fallback's actual height.
  final bool reservePendingHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMaxWidthFull(
    naturalWidth,
    naturalHeight,
    widthFactor,
    maxWidth,
    maxWidthFactor,
    maxWidthExtra,
    relativePadding,
    aspectRatio,
    pendingRatio,
    reservePendingHeight,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMaxWidthFull renderObject,
  ) {
    renderObject
      ..naturalWidth = naturalWidth
      ..naturalHeight = naturalHeight
      ..widthFactor = widthFactor
      ..maxWidth = maxWidth
      ..maxWidthFactor = maxWidthFactor
      ..maxWidthExtra = maxWidthExtra
      ..relativePadding = relativePadding
      ..aspectRatio = aspectRatio
      ..pendingRatio = pendingRatio
      ..reservePendingHeight = reservePendingHeight;
  }
}

class _RenderMaxWidthFull extends RenderShiftedBox {
  _RenderMaxWidthFull(
    this._naturalWidth,
    this._naturalHeight,
    this._widthFactor,
    this._maxWidth,
    this._maxWidthFactor,
    this._maxWidthExtra,
    this._relativePadding,
    this._aspectRatio,
    this._pendingRatio,
    this._reservePendingHeight,
  ) : super(null);

  double? _naturalWidth;
  double? _naturalHeight;
  double? _widthFactor;
  double? _maxWidth;
  double? _maxWidthFactor;
  double _maxWidthExtra;
  _RelativeImagePadding? _relativePadding;
  double? _aspectRatio;
  double? _pendingRatio;
  bool _reservePendingHeight;

  set reservePendingHeight(bool value) {
    if (value == _reservePendingHeight) return;
    _reservePendingHeight = value;
    markNeedsLayout();
  }

  set naturalWidth(double? value) {
    if (value == _naturalWidth) return;
    _naturalWidth = value;
    markNeedsLayout();
  }

  set naturalHeight(double? value) {
    if (value == _naturalHeight) return;
    _naturalHeight = value;
    markNeedsLayout();
  }

  set widthFactor(double? value) {
    if (value == _widthFactor) return;
    _widthFactor = value;
    markNeedsLayout();
  }

  set maxWidth(double? value) {
    if (value == _maxWidth) return;
    _maxWidth = value;
    markNeedsLayout();
  }

  set maxWidthFactor(double? value) {
    if (value == _maxWidthFactor) return;
    _maxWidthFactor = value;
    markNeedsLayout();
  }

  set maxWidthExtra(double value) {
    if (value == _maxWidthExtra) return;
    _maxWidthExtra = value;
    markNeedsLayout();
  }

  set relativePadding(_RelativeImagePadding? value) {
    if (value == _relativePadding) return;
    _relativePadding = value;
    markNeedsLayout();
  }

  set aspectRatio(double? value) {
    if (value == _aspectRatio) return;
    _aspectRatio = value;
    markNeedsLayout();
  }

  set pendingRatio(double? value) {
    if (value == _pendingRatio) return;
    _pendingRatio = value;
    markNeedsLayout();
  }

  // Aspect ratio (w/h), or 0 when the height is unknown (height stays intrinsic).
  double _ratio(EdgeInsets insets) {
    final fixed = _aspectRatio;
    if (fixed != null && fixed > 0 && fixed.isFinite) return fixed;
    final width = _contentLength(_naturalWidth, insets.horizontal);
    final height = _contentLength(_naturalHeight, insets.vertical);
    return width != null && height != null && height > 0 ? width / height : 0;
  }

  double? _contentLength(double? length, double padding) =>
      length == null || _relativePadding?.borderBox != true
      ? length
      : math.max(0.0, length - padding);

  // Outer margins and borders have already deflated the constraints.
  double _percentBase(double width) {
    final relative = _relativePadding;
    return relative == null
        ? width
        : width + relative.marginWidth + relative.border.horizontal;
  }

  EdgeInsets _insetsFor(double percentBase) =>
      clampNonNegative(_relativePadding?.sides.resolve(percentBase)) ??
      EdgeInsets.zero;

  BoxConstraints _innerConstraints(BoxConstraints outer, EdgeInsets insets) {
    final inner = insets == EdgeInsets.zero ? outer : outer.deflate(insets);
    final relative = _relativePadding;
    if (relative == null) return inner;
    final maxWidth = inner.constrainWidth(
      math.max(0.0, _hardWidthCap - insets.horizontal),
    );
    final cssMinWidth = _contentLength(relative.minWidth, insets.horizontal);
    final cssMinHeight = _contentLength(relative.minHeight, insets.vertical);
    final cssMaxHeight = _contentLength(relative.maxHeight, insets.vertical);
    final maxHeight = inner.constrainHeight(
      math.min(
        math.max(0.0, _hardHeightCap - insets.vertical),
        math.max(cssMaxHeight ?? double.infinity, cssMinHeight ?? 0),
      ),
    );
    return inner.copyWith(
      minWidth: math.min(inner.constrainWidth(cssMinWidth ?? 0), maxWidth),
      maxWidth: maxWidth,
      minHeight: math.min(inner.constrainHeight(cssMinHeight ?? 0), maxHeight),
      maxHeight: maxHeight,
    );
  }

  double get _hardWidthCap => math.max(
    0.0,
    (_relativePadding?.hardWidthCap ?? double.infinity) -
        (_relativePadding?.border.horizontal ?? 0),
  );

  double get _hardHeightCap => math.max(
    0.0,
    (_relativePadding?.hardHeightCap ?? double.infinity) -
        (_relativePadding?.border.vertical ?? 0),
  );

  /// Whether to hold space for an image that has not decoded yet. A failed
  /// image holds none: like a browser, it keeps only its declared box.
  bool get _pending =>
      _reservePendingHeight && !RenderHtmlImageFailure.showsFailure(child);

  /// The provisional height of a pending image [width] wide.
  double _pendingHeight(double width) {
    final ratio = _pendingRatio;
    return ratio != null && ratio > 0 && ratio.isFinite ? width / ratio : width;
  }

  double _resolveWidth(
    BoxConstraints constraints,
    EdgeInsets insets,
    double percentBase,
  ) {
    // Natural width: the pixel width if known, else the child's own intrinsic
    // (bitmap) width.
    final natural =
        _contentLength(_naturalWidth, insets.horizontal) ??
        child?.getMaxIntrinsicWidth(double.infinity) ??
        0;
    final relative = _relativePadding;
    final widthExtra = relative == null
        ? 0.0
        : relative.borderBox
        ? -relative.border.horizontal - insets.horizontal
        : _maxWidthExtra;
    var width = _widthFactor != null && percentBase.isFinite
        ? percentBase * _widthFactor! + widthExtra
        : natural;
    final cap = _contentLength(_maxWidth, insets.horizontal);
    if (cap != null) width = math.min(width, cap);
    if (_maxWidthFactor case final fraction? when percentBase.isFinite) {
      width = math.min(
        width,
        percentBase * fraction +
            (relative == null ? _maxWidthExtra : widthExtra),
      );
    }
    if (constraints.maxWidth.isFinite && width > constraints.maxWidth) {
      width = constraints.maxWidth;
    }
    // A height cap must shrink the width too, preserving the image's aspect.
    final ratio = _ratio(insets);
    if (ratio > 0 &&
        constraints.maxHeight.isFinite &&
        width / ratio > constraints.maxHeight) {
      width = constraints.maxHeight * ratio;
    }
    // A `min-width` enlarges the image; its height follows the ratio.
    if (width < constraints.minWidth) width = constraints.minWidth;
    return width;
  }

  Size _sizeFor(BoxConstraints constraints, EdgeInsets insets, double width) {
    final ratio = _ratio(insets);
    var height = ratio > 0
        ? width / ratio
        : (_contentLength(_naturalHeight, insets.vertical) ??
              child?.getMaxIntrinsicHeight(width) ??
              0);
    if (_naturalHeight == null && height <= 0 && width > 0 && _pending) {
      // Before an image provider reports its intrinsic size, RenderImage can
      // answer 0 for intrinsic height. Keep percent/fixed-width images visible
      // instead of collapsing the whole email row to zero.
      height = _pendingHeight(width);
    }
    return constraints.constrain(Size(width, height));
  }

  // Min-intrinsic width 0: the image may shrink to fit (CSS max-width:100%).
  @override
  double computeMinIntrinsicWidth(double height) {
    final insets = _insetsFor(double.infinity);
    final minWidth = _contentLength(
      _relativePadding?.minWidth,
      insets.horizontal,
    );
    return math.min(_hardWidthCap, (minWidth ?? 0) + insets.horizontal);
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    // For intrinsic widths a percentage has no definite containing block.
    // Absolute terms in calc() still contribute to the measured width.
    final insets = _insetsFor(double.infinity);
    final width =
        _contentLength(_naturalWidth, insets.horizontal) ??
        child?.getMaxIntrinsicWidth(height) ??
        0;
    final cap = _contentLength(_maxWidth, insets.horizontal);
    final preferred =
        math.min(width, cap ?? double.infinity) + insets.horizontal;
    return math.min(
      _hardWidthCap,
      math.max(preferred, computeMinIntrinsicWidth(height)),
    );
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    if (_relativePadding != null) {
      return computeDryLayout(BoxConstraints(maxWidth: width)).height;
    }
    final ratio = _ratio(EdgeInsets.zero);
    if ((_widthFactor != null || _maxWidthFactor != null) && width.isFinite) {
      // A percentage width can enlarge the bitmap. RenderImage's intrinsic
      // height alone never upscales it, but actual layout fixes the width and
      // does. Use its natural aspect ratio so enclosing tables reserve the
      // same height instead of clipping the enlarged image and following rows.
      if (_naturalWidth == null && _naturalHeight != null) {
        return _naturalHeight!;
      }
      final resolvedWidth = _resolveWidth(
        BoxConstraints(maxWidth: width),
        EdgeInsets.zero,
        width,
      );
      if (ratio > 0) return resolvedWidth / ratio;
      final height = child
          ?.getDryLayout(BoxConstraints.tightFor(width: resolvedWidth))
          .height;
      if (height != null && height > 0) return height;
      if (_pending) return _pendingHeight(resolvedWidth);
    }
    final natural = _naturalWidth;
    final w = (natural != null && width > natural) ? natural : width;
    if (ratio > 0) {
      // Without a declared width the bitmap's own width is the natural one.
      final intrinsic =
          natural ?? child?.getMaxIntrinsicWidth(double.infinity) ?? 0;
      return math.min(width, intrinsic) / ratio;
    }
    final height = child?.getMinIntrinsicHeight(w) ?? 0;
    // Fixed-width pending images reserve space during actual layout too.
    // An enclosing IntrinsicHeight/Table must include the same provisional
    // height, otherwise it constrains the real image row to zero until decode.
    if (_naturalHeight == null &&
        height <= 0 &&
        w.isFinite &&
        w > 0 &&
        _pending) {
      return _pendingHeight(w);
    }
    return height;
  }

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final (inner, insets, width) = _layoutInputs(constraints);
    return _withPadding(constraints, _sizeFor(inner, insets, width), insets);
  }

  (BoxConstraints, EdgeInsets, double) _layoutInputs(BoxConstraints outer) {
    final percentBase = _percentBase(outer.maxWidth);
    final marginWidth =
        _relativePadding?.flowMargins?.resolve(percentBase).horizontal ?? 0;
    // The float's margins take space in the line, after all percentages have
    // been based on the containing block's width.
    final available = marginWidth > 0
        ? outer.deflate(EdgeInsets.only(right: marginWidth))
        : outer;
    final insets = _insetsFor(percentBase);
    final inner = _innerConstraints(available, insets);
    return (inner, insets, _resolveWidth(inner, insets, percentBase));
  }

  Size _withPadding(
    BoxConstraints constraints,
    Size content,
    EdgeInsets insets,
  ) => constraints.constrain(
    Size(
      math.min(content.width + insets.horizontal, _hardWidthCap),
      math.min(content.height + insets.vertical, _hardHeightCap),
    ),
  );

  /// The constraints [performLayout] gives the child under [constraints].
  BoxConstraints _childConstraints(
    BoxConstraints constraints,
    EdgeInsets insets,
    double width,
  ) {
    if (_ratio(insets) > 0 || _naturalHeight != null) {
      return BoxConstraints.tight(_sizeFor(constraints, insets, width));
    }
    final child = this.child;
    if (child != null && _pending) {
      var height = child.getMaxIntrinsicHeight(width);
      if (height <= 0 && width > 0) height = _pendingHeight(width);
      return BoxConstraints.tight(constraints.constrain(Size(width, height)));
    }
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: constraints.maxHeight,
    );
  }

  /// Whether the single-child chain below this box ends in a bitmap or a
  /// blocked-image placeholder, neither of which has a baseline. (A failed
  /// image shows a host widget, which may.)
  static bool _endsWithoutBaseline(RenderObject? node) {
    while (node != null) {
      if (node is RenderImage ||
          node is RenderHtmlImagePlaceholder ||
          node is RenderHtmlPendingImage) {
        return true;
      }

      if (node is RenderHtmlImageFailure ||
          node is! RenderObjectWithChildMixin) {
        return false;
      }
      node = node.child;
    }
    return true;
  }

  // The child's baseline, like the actual one. A bitmap has none; it is not
  // asked, because RenderImage does not implement dry baselines and would
  // fail a debug check where release builds answer null.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null || _endsWithoutBaseline(child)) return null;
    final (inner, insets, width) = _layoutInputs(constraints);
    final distance = child.getDryBaseline(
      _childConstraints(inner, insets, width),
      baseline,
    );
    return distance == null ? null : distance + insets.top;
  }

  @override
  void performLayout() {
    final (inner, insets, width) = _layoutInputs(constraints);
    final childConstraints = _childConstraints(inner, insets, width);
    final child = this.child;
    child?.layout(childConstraints, parentUsesSize: true);
    if (child != null) {
      (child.parentData! as BoxParentData).offset = insets.topLeft;
    }
    final content = childConstraints.constrain(
      Size(width, child?.size.height ?? 0),
    );
    size = _withPadding(constraints, content, insets);
  }
}

/// What the boxes of one `<img>` are built from, whichever way the image
/// resolves: plain values computed once per element.
/// Whether [image] is an inline `<svg>` the sanitizer converted (an SVG
/// data URI [src]) that [config] cannot draw (it has no `svgBuilder`). An
/// authored `<img>` with an SVG source keeps its alt text and error.
bool _svgWithoutBuilder(
  dom.Element image,
  String src,
  HtmlRenderConfig config,
) {
  if (config.svgBuilder != null) return false;
  if (!image.attributes.containsKey(HtmlSanitizer.inlineSvgAttribute)) {
    return false;
  }
  final value = src.trimLeft();
  return value.length >= 18 &&
      value.substring(0, 18).toLowerCase() == 'data:image/svg+xml';
}

class _ImageFacts {
  const _ImageFacts({
    required this.src,
    required this.density,
    required this.alt,
    required this.attributes,
    required this.padding,
    required this.borders,
    required this.box,
    required this.borderBox,
    required this.declaredWidth,
    required this.declaredHeight,
    required this.width,
    required this.height,
    required this.widthFactor,
    required this.fixedRatio,
    required this.pendingRatio,
    required this.scope,
    required this.link,
  });

  final String src;
  final double density;
  final String? alt;
  final Map<String, String> attributes;
  final EdgeInsets padding;
  final CssBorders? borders;
  final EdgeInsets box;
  final bool borderBox;
  final double? declaredWidth;
  final double? declaredHeight;
  final double? width;
  final double? height;
  final double? widthFactor;
  final double? fixedRatio;
  final double? pendingRatio;
  final HtmlImageViewScope? scope;
  final HtmlLinkInfo? link;
}

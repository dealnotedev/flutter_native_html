import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/aria.dart';
import '../../config/html_image_request.dart';
import '../../config/html_image_resolver.dart';

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../../css/list_counter_styles.dart';
import '../builder/predicates.dart';
import '../builder/text_style_application.dart';
import '../builder/whitespace.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/dry_baseline.dart';
import '../layout/list_item.dart';
import '../text_wrapping.dart';
import 'list_item_ordinals.dart';
import '../../widget/controller/find_exclusion.dart';
import '../../widget/controller/image_consent.dart';

/// Renders lists (`<ul>`, `<ol>`, `<menu>`, `<dir>`) and list items: `<li>`
/// and any element of `display: list-item`.
///
/// A list is laid out by its computed `display` like any element (a block
/// by default); it adds the list semantics ([CssListSemantics]).
///
/// An item of `display: list-item` is a block of the normal flow with a
/// marker, chosen by value from its computed `list-style-type` (inherited:
/// `<ul>` is `disc`, then `circle` and `square` when nested, `<ol>` is
/// `decimal`), or its `list-style-image`:
/// - outside (the default), the marker hangs before the content's first
///   line, on its baseline, at the inline start ([CssListItemBox]); an
///   empty item keeps the marker's line;
/// - with `list-style-position: inside` it is the first inline box of the
///   item's first line.
///
/// Numbers come from the item's list ([ListItemOrdinals]: `start`,
/// `reversed`, `value`). An `<li>` of another `display` (`inline`,
/// `inline-block`, `block`, `flex`, ...) is laid out like any element of
/// that display, without a marker. A floated item is a float with its
/// outside marker hanging beside it (an inside marker is not drawn).
///
/// A marker is not copied with the text (Chrome copies neither bullets nor
/// numbers); screen readers read a number with the item's text.
class ListHandler extends HtmlElementHandler {
  /// Creates the handler.
  const ListHandler();

  @override
  Set<String> get tags => const {'ul', 'ol', 'menu', 'dir', 'li'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final tag = (element.localName ?? '').toLowerCase();
    if (tag == 'li') return buildListItem(element, context);
    return _buildList(element, context);
  }

  /// A list: laid out by its display, with the list semantics around a
  /// block.
  static List<HtmlBuildResult> _buildList(
    dom.Element element,
    HtmlRenderContext context,
  ) {
    final results = context.builder.session.walk.buildGeneric(element, context);
    if (results.length != 1 || HtmlAria.of(element).presentation) {
      return results;
    }
    final result = results.single;
    if (result is! BlockResult) return results;
    return [
      BlockResult.collapsible(
        CssListSemantics(child: result.box),
        margins: result.margins,
        clears: result.clears,
        clearSide: result.clearSide,
      ),
    ];
  }

  /// Builds [element] (computed style in [ctx]) as a list item when its
  /// display is `list-item`, or by its display otherwise.
  static List<HtmlBuildResult> buildListItem(
    dom.Element element,
    HtmlRenderContext ctx,
  ) {
    final session = ctx.builder.session;
    final style = ctx.style;
    if (style.display != CssDisplay.listItem) {
      // Only `display: list-item` has a marker.
      return session.walk.buildGeneric(element, ctx);
    }
    final marker = _ItemMarker.of(element, ctx);
    if (style.float != null) {
      // A float: an outside marker hangs beside its content, an inside
      // marker is the first inline box of its first line.
      final inside = style.listStylePosition == CssListStylePosition.inside;
      return session.floats.buildFloatElement(
        element,
        ctx,
        wrapContent: marker == null || inside
            ? null
            : (content) => _OutsideMarkerItem(
                style: style,
                baseFontSize: ctx.config.baseFontSize,
                marker: marker,
                content: content,
                blockEdges: null,
              ),
        children: marker == null || !inside
            ? null
            : (results) => _withInsideMarker(results, marker, style),
      );
    }
    if (marker == null) {
      // `list-style: none`: a block like any other.
      return session.blocks.buildBlockElement(element, ctx);
    }
    final results = session.walk.buildBoxChildren(
      element,
      ctx,
      boxed: !isBareBox(style),
    );
    final (:clears, :clearSide) = session.blocks.clearanceOf(element, style);
    if (style.listStylePosition == CssListStylePosition.inside) {
      return [
        session.blocks.flowBlock(
          element,
          style,
          _withInsideMarker(results, marker, style),
          formattingRoot: ctx.formattingRoot,
          clears: clears,
          clearSide: clearSide,
        ),
      ];
    }
    return [
      session.blocks.flowBlock(
        element,
        style,
        results,
        formattingRoot: ctx.formattingRoot,
        clears: clears,
        clearSide: clearSide,
        keepsEmptyLine: true,
        wrapContent: (content) => _OutsideMarkerItem(
          style: style,
          baseFontSize: ctx.config.baseFontSize,
          marker: marker,
          content: content,
          // Beside blocks, the marker's line extends the border box.
          blockEdges: results.any((result) => result is! InlineResult)
              ? _verticalEdges(style)
              : 0,
        ),
      ),
    ];
  }

  /// [results] after an inside marker: the marker starts the first line,
  /// and the collapsible white space at the start of the item's text
  /// collapses away after it, as in Chrome.
  static List<HtmlBuildResult> _withInsideMarker(
    List<HtmlBuildResult> results,
    _ItemMarker marker,
    HtmlStyle style,
  ) {
    final out = [...results];
    if (!style.preservesWhitespace) {
      while (out.isNotEmpty &&
          out.first is InlineResult &&
          (out.first as InlineResult).isWhitespaceOnly) {
        out.removeAt(0);
      }
      if (out.firstOrNull case final InlineResult first) {
        out[0] = InlineResult(
          trimSpanWhitespace(
            first.span,
            start: true,
            preserveNewlines: style.preservesNewlines,
          ),
        );
      }
    }
    return [InlineResult(marker.insideSpan(style)), ...out];
  }
}

/// What an item's marker shows: its `list-style-type` marker ([kind]), or
/// its `list-style-image` ([image]) with [kind] as the fallback when the
/// image fails.
class _ItemMarker {
  const _ItemMarker(this.kind, this.image, {this.consentImage});

  final CssListMarkerKind? kind;
  final ImageProvider? image;

  /// The marker image a blocked remote `list-style-image` shows once the
  /// reader agrees to load the message's remote images (a consent slot
  /// switches to it in place).
  final ImageProvider? consentImage;

  /// Chrome's gap between a marker image and the content.
  static const _imageGap = 7.0;

  /// The marker of the list item [element], or null when it has none.
  static _ItemMarker? of(dom.Element element, HtmlRenderContext ctx) {
    final style = ctx.style;
    final type = style.listStyleType ?? 'disc';
    final url = style.listStyleImage;
    // A blocked image falls back to the type's marker.
    final resolution = url == null || url == 'none'
        ? null
        : ctx.builder.session.resolveCssImageRequest(
            url,
            kind: HtmlImageKind.listMarker,
            element: element,
            style: style,
          );
    final image = resolution?.provider;
    final kind = CssCounterStyles.markerFor(
      type,
      CssCounterStyles.isOrdinal(type)
          ? ListItemOrdinals.of(ctx.builder).ordinalOf(element)
          : 0,
    );
    if (kind == null && image == null) return null;
    final consentImage = resolution != null && url != null
        ? _consentImage(url, element, ctx, resolution)
        : null;
    return _ItemMarker(kind, image, consentImage: consentImage);
  }

  /// The image a blocked remote marker image shows after the reader's
  /// consent; null without one. An inside text marker is part of its line
  /// and has no box to switch: consent rebuilds the message instead.
  static ImageProvider? _consentImage(
    String url,
    dom.Element element,
    HtmlRenderContext ctx,
    HtmlImageResolution resolution,
  ) {
    if (!resolution.blockedRemote ||
        resolution.blockReason == HtmlImageBlockReason.tracker) {
      return null;
    }
    final consent = HtmlImageConsentScope.peek(ctx.buildContext);
    if (consent == null || consent.granted) return null;
    final provider = consent
        .consentingResolution(
          ctx.builder.session.cssImageRequest(
            url,
            kind: HtmlImageKind.listMarker,
            element: element,
            style: ctx.style,
          ),
        )
        ?.provider;
    if (provider == null) return null;
    if (ctx.style.listStylePosition == CssListStylePosition.inside) {
      consent.needsRebuild = true;
      return null;
    }
    consent.deferred.add(provider);
    return provider;
  }

  /// The marker as the first inline box of an inside marker's line.
  InlineSpan insideSpan(HtmlStyle style) {
    final kind = this.kind;
    if (image == null && kind is CssTextMarker) {
      // Drawn but never copied (Chrome copies no marker).
      return CopyAsTextSpan(
        text: kind.text,
        copyText: '',
        preserveWhitespace: true,
        style: _markerTextStyle(style),
      );
    }
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: CssInlineBaseline(child: widget(style, inside: true)),
    );
  }

  /// The marker as a widget: outside, its width includes the space
  /// between it and the content; inside, the space after it.
  Widget widget(HtmlStyle style, {required bool inside}) {
    final kind = this.kind;
    final rtl = style.textDirection == TextDirection.rtl;
    final Widget fallback = switch (kind) {
      null => const SizedBox.shrink(),
      // Neither copied nor found: the marker is not the message's text.
      CssTextMarker(:final text) => SelectionContainer.disabled(
        child: HtmlFindExclusion(
          child: Text(
            text,
            style: _markerTextStyle(style),
            strutStyle: strutFor(style, TextLeadingDistribution.even),
            textHeightBehavior: const TextHeightBehavior(
              leadingDistribution: TextLeadingDistribution.even,
            ),
            textDirection: style.textDirection ?? TextDirection.ltr,
            softWrap: false,
            maxLines: 1,
          ),
        ),
      ),
      CssSymbolMarker(:final symbol) => _SymbolMarker(
        style: style,
        symbol: symbol,
        inside: inside,
      ),
    };
    final image = this.image;
    if (image == null) {
      final consentImage = this.consentImage;
      return consentImage == null
          ? fallback
          : HtmlImageConsentSlot(
              blocked: fallback,
              loaded: _imageMarker(consentImage, fallback, rtl: rtl),
            );
    }
    return _imageMarker(image, fallback, rtl: rtl);
  }

  /// A marker image, [fallback] when it fails.
  static Widget _imageMarker(
    ImageProvider image,
    Widget fallback, {
    required bool rtl,
  }) {
    final gap = rtl
        ? const EdgeInsets.only(left: _imageGap)
        : const EdgeInsets.only(right: _imageGap);
    return Image(
      image: image,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, synchronous) =>
          Padding(padding: gap, child: child),
      errorBuilder: (context, error, stack) => fallback,
    );
  }
}

/// The text style of a text marker: the item's font and colour, without
/// its text decoration (an outside marker is not part of the line it
/// decorates).
TextStyle _markerTextStyle(HtmlStyle style) =>
    paragraphBaseStyle(style).copyWith(decoration: TextDecoration.none);

/// An item's content beside its outside marker.
class _OutsideMarkerItem extends StatelessWidget {
  const _OutsideMarkerItem({
    required this.style,
    required this.baseFontSize,
    required this.marker,
    required this.content,
    required this.blockEdges,
  });

  final HtmlStyle style;
  final double baseFontSize;
  final _ItemMarker marker;
  final Widget content;

  /// See [CssListItemBox.blockEdges]; null when the content is laid out
  /// without the item's padding (a floated item).
  final double? blockEdges;

  @override
  Widget build(BuildContext context) {
    final line = _lineMetrics(
      style,
      MediaQuery.textScalerOf(context),
      baseFontSize,
    );
    return CssListItemBox(
      textDirection: style.textDirection ?? TextDirection.ltr,
      emptyLineHeight: line.height,
      emptyLineBaseline: line.baseline,
      markerHasOwnHeight: marker.image != null,
      markerInset: _startInset(style),
      blockEdges: blockEdges ?? 0,
      // A marker of font size 0 draws nothing, but keeps its line.
      marker: style.resolvedFontSize > 0
          ? marker.widget(style, inside: false)
          : null,
      content: content,
    );
  }
}

/// The padding and borders of an item with [style] at its top and bottom,
/// in px (a percentage padding counts as none).
double _verticalEdges(HtmlStyle style) {
  double padding(CssLength? length) {
    if (length == null || length.isAuto || length.hasPercentage) return 0;
    final px = length.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: style.resolvedFontSize,
    );
    return px != null && px.isFinite && px > 0 ? px : 0;
  }

  double border(CssBorderSide? side) =>
      side == null ||
          side.style.isNone ||
          !side.width.isFinite ||
          side.width <= 0
      ? 0
      : side.width;
  return padding(style.padding?.top) +
      padding(style.padding?.bottom) +
      border(style.borders?.top) +
      border(style.borders?.bottom);
}

/// The padding and border of an item with [style] at its inline start, in
/// px (a percentage padding counts as none).
double _startInset(HtmlStyle style) {
  final rtl = style.textDirection == TextDirection.rtl;
  final padding = rtl ? style.padding?.right : style.padding?.left;
  final border = rtl ? style.borders?.right : style.borders?.left;
  var inset = 0.0;
  if (padding != null && !padding.isAuto && !padding.hasPercentage) {
    final px = padding.resolve(
      fontSize: style.resolvedFontSize,
      rootFontSize: style.resolvedFontSize,
    );
    if (px != null && px.isFinite && px > 0) inset += px;
  }
  if (border != null &&
      !border.style.isNone &&
      border.width.isFinite &&
      border.width > 0) {
    inset += border.width;
  }
  return inset;
}

/// A bullet sized from the font's ascent, as Chrome draws it.
class _SymbolMarker extends StatelessWidget {
  const _SymbolMarker({
    required this.style,
    required this.symbol,
    required this.inside,
  });

  final HtmlStyle style;
  final CssMarkerSymbol symbol;
  final bool inside;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final ascent = _ascent(style, scaler);
    // Chrome (ListMarker): from the rounded ascent a, the bullet is
    // (a * 2 / 3 + 1) / 2 px square, its top 3 * (a - a * 2 / 3) / 2 px
    // below the top of the ascent (integer arithmetic).
    final a = ascent.round();
    final twoThirds = a * 2 ~/ 3;
    final size = ((twoThirds + 1) ~/ 2).toDouble();
    final top = (3 * (a - twoThirds) ~/ 2).toDouble();
    // Outside, the bullet starts two thirds of the ascent plus 5.5px
    // before the content (Chrome 156: 15px at 16px Arial). Inside, a
    // margin of 1em follows it.
    final fontSize = scaler.scale(style.resolvedFontSize);
    final advance = inside ? size + fontSize : ascent * 2 / 3 + 5.5;
    return CssListMarkerSymbol(
      symbol: symbol,
      color: paragraphBaseStyle(style).color ?? const Color(0xff000000),
      size: size,
      ascent: ascent,
      top: top,
      advance: advance,
      textDirection: style.textDirection ?? TextDirection.ltr,
    );
  }
}

/// The ascent of the item's font, in logical pixels.
double _ascent(HtmlStyle style, TextScaler scaler) {
  final base = paragraphBaseStyle(style);
  final key = (base, scaler);
  final known = _ascents[key];
  if (known != null) return known;
  // The font's own metrics: no line-height.
  final font = TextStyle(
    fontFamily: base.fontFamily,
    fontFamilyFallback: base.fontFamilyFallback,
    fontSize: base.fontSize,
    fontWeight: base.fontWeight,
    fontStyle: base.fontStyle,
  );
  final probe = TextPainter(
    text: TextSpan(text: ' ', style: font),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  final metrics = probe.computeLineMetrics();
  final ascent = metrics.isEmpty
      ? probe.computeDistanceToActualBaseline(TextBaseline.alphabetic)
      : metrics.first.ascent;
  probe.dispose();
  if (_ascents.length > 256) _ascents.clear();
  return _ascents[key] = ascent;
}

final Map<(TextStyle, TextScaler), double> _ascents = {};

/// The height of one line of an item's text, and the distance from its top
/// to its baseline: the line an empty item keeps for its marker.
({double height, double baseline}) _lineMetrics(
  HtmlStyle style,
  TextScaler scaler,
  double baseFontSize,
) {
  if (style.resolvedFontSize <= 0) {
    // A zero font size: only a fixed line-height gives the line a height.
    final height =
        (style.lineHeightPx ?? 0) * scaler.scale(baseFontSize) / baseFontSize;
    return (height: height, baseline: height / 2);
  }
  if ((style.lineHeightPx ?? style.lineHeight) == 0) {
    return (height: 0, baseline: 0);
  }
  final base = paragraphBaseStyle(style);
  final strut = strutFor(style, TextLeadingDistribution.even);
  final direction = style.textDirection ?? TextDirection.ltr;
  final key = (base, strut, direction, scaler);
  final known = _lines[key];
  if (known != null) return known;
  final probe = TextPainter(
    text: TextSpan(text: ' ', style: base),
    textDirection: direction,
    textScaler: scaler,
    strutStyle: strut,
    textHeightBehavior: const TextHeightBehavior(
      leadingDistribution: TextLeadingDistribution.even,
    ),
  )..layout();
  final metrics = (
    height: probe.height,
    baseline: probe.computeDistanceToActualBaseline(TextBaseline.alphabetic),
  );
  probe.dispose();
  if (_lines.length > 256) _lines.clear();
  return _lines[key] = metrics;
}

final Map<
  (TextStyle, StrutStyle?, TextDirection, TextScaler),
  ({double height, double baseline})
>
_lines = {};

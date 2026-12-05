import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/aria.dart';
import '../../accessibility/document_order.dart';
import '../../config/html_render_config.dart';
import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_link_info.dart';
import '../text_wrapping.dart';
import '../builder/inline_flow.dart' show InlineWrap;
import '../html_render_context.dart';
import '../layout/percent_boxes.dart';
import '../fragment_targets.dart';
import '../link_gestures.dart';
import 'handler_utils.dart';

/// Renders `<a href>`. Never navigates itself — gestures are reported through
/// `HtmlRenderConfig.links` (or the deprecated `onLinkTap`) with an
/// [HtmlLinkInfo] whose target is normalized like a browser would. Works for
/// both inline links (the common case) and links wrapping block content (e.g.
/// a linked image or button cell). Each link is one semantics node.
class AnchorHandler extends HtmlElementHandler {
  const AnchorHandler();

  @override
  Set<String> get tags => const {'a'};

  static final _fullWidthStyle = RegExp(
    r'(^|;)\s*width\s*:\s*100\s*%(\s*;|$)',
    caseSensitive: false,
  );

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final href = element.attributes['href'];
    final interactive =
        href != null &&
        context.style.visibilityHidden != true &&
        context.style.pointerEventsNone != true;
    // While an interactive link is built, its box and the boxes inside it
    // mark their border boxes, which bound the link's hit area (its
    // margins and alignment space are not the link). Without link
    // callbacks nothing is marked.
    final session = context.builder.session;
    if (interactive && HtmlLinkTarget.hasHandlers(context.config)) {
      return session.withOpenLink(
        element,
        context.style,
        () => session.withLinkHitArea(
          () => _build(element, context, href, interactive: true),
        ),
      );
    }
    return session.withOpenLink(
      element,
      context.style,
      () => _build(element, context, href, interactive: interactive),
    );
  }

  List<HtmlBuildResult> _build(
    dom.Element element,
    HtmlRenderContext context,
    String? href, {
    required bool interactive,
  }) {
    final session = context.builder.session;

    // A floated link (a button floated beside the text) is a float like any
    // other element, its whole box tappable.
    if (context.style.float != null &&
        context.style.display != CssDisplay.listItem) {
      final link = interactive ? _linkTarget(context, href!, element) : null;
      return session.floats.buildFloatElement(
        element,
        context,
        wrapBox: link == null ? null : _linkBox(link),
      );
    }

    // An inline link is an inline element (padding, borders, a background
    // and blocks inside it included: it wraps with its text and is split
    // around its blocks), with the link on its text and boxes.
    final display = context.style.display;
    if (display == null || display == CssDisplay.inline) {
      return session.inline.buildInlineElement(
        element,
        context,
        wrap: _LinkWrap(context, element, interactive ? href : null),
      );
    }

    // The link's colour (the user-agent link colour, `HtmlRenderConfig
    // .linkColor`, below the author's) is inherited like any colour: a
    // `<font color>` or an author colour inside the link wins, as in a
    // browser.
    final children = context.buildChildren(element);

    final link = interactive ? _linkTarget(context, href!, element) : null;

    final hasBlock = children.any((r) => r is! InlineResult);
    final isInlineBlock = display == CssDisplay.inlineBlock;
    final hasInlineBoxStyling = _linkNeedsInlineBox(context.style);
    final plainInlineBlockText =
        isInlineBlock && !hasInlineBoxStyling && _isPlainInlineText(children);
    // A percent width (e.g. width:100%) makes an inline-block button fill its
    // container; otherwise inline-block sizes to its content.
    final fillsWidth = context.style.width?.unit == CssLengthUnit.percent;
    final wrapsFullWidthTable =
        isInlineBlock && _wrapsSingleFullWidthTable(element);

    // Full-width block box: an explicit block, an inline-block CTA that wants
    // 100% width (a button filling a cell), an email-card link that wraps a
    // single full-width table, or inline content that wraps a block (e.g. a
    // linked block image).
    final asBlock =
        display == CssDisplay.block ||
        // A list-item link is a block box: its whole border box is the
        // link, not only its text.
        display == CssDisplay.listItem ||
        (isInlineBlock && fillsWidth) ||
        wrapsFullWidthTable ||
        (hasBlock && !isInlineBlock);
    // Content-sized inline box: an inline-block button (padding/bg/radius) that
    // flows in line and is sized to its content — even when its children are
    // block-level (e.g. a `<span style="display:block">` button label).
    final asInlineBox =
        !asBlock &&
        (hasInlineBoxStyling || (isInlineBlock && !plainInlineBlockText));

    if (asBlock && !isInlineBlock) {
      // A block link, or an inline link split around the blocks it wraps:
      // its blocks' margins collapse with those around it (an inline link's
      // own vertical margins do not apply), and only its box is tappable.
      return [
        context.builder.session.blocks.flowBlock(
          element,
          context.style,
          children,
          ownMargins: display == CssDisplay.block || display == CssDisplay.flex,
          formattingRoot: context.formattingRoot,
          wrap: link == null ? null : _linkBox(link),
        ),
      ];
    }
    if (asBlock) {
      // A full-width inline-block: a box in the line, margins included.
      var widget = context.builder.flow(children, context.style);
      widget = context.builder.decorate(widget, context.style);
      if (link != null) {
        widget = HtmlLinkBox(target: link, ownBox: true, child: widget);
      }
      return [
        InlineResult(
          WidgetSpan(
            alignment: context.style.resolvedFontSize <= 0
                ? PlaceholderAlignment.bottom
                : PlaceholderAlignment.aboveBaseline,
            baseline: TextBaseline.alphabetic,
            child: PercentMaxWidthBox(
              widthFactor: 1,
              maxWidth: context.builder.availableWidth,
              child: widget,
            ),
          ),
        ),
      ];
    }

    if (asInlineBox) {
      Widget content;
      final soleWidget = _soleWidget(children);
      final hasFixedWidth =
          context.style.width != null &&
          !context.style.width!.isAuto &&
          context.style.width!.unit != CssLengthUnit.percent;
      if (soleWidget != null) {
        final image =
            element.children.length == 1 &&
                element.children.single.localName == 'img'
            ? element.children.single
            : null;
        final inlineImage =
            image != null &&
            context.builder
                    .contextFor(image, context.childInherited)
                    .style
                    .display !=
                CssDisplay.block;
        // An icon-only button (a single <img> in an inline-block <a>). Lay the
        // image out directly instead of through a text run — a WidgetSpan in a
        // Text.rich inflates the line box (middle alignment + strut), so a
        // square button would render as a tall pill. Centre it only inside a
        // fixed-width box (e.g. a round 38px button); a width-less app-store
        // badge must keep its own size, not fill the line (which would push the
        // sibling badge onto a second row).
        content = inlineImage
            ? context.builder.flow(children, context.style)
            : hasFixedWidth
            ? Align(
                alignment: Alignment.center,
                heightFactor: 1.0,
                child: soleWidget,
              )
            : soleWidget;
      } else if (hasBlock) {
        // A block child (especially an email button table) already has its own
        // shrink/fixed sizing rules. Wrapping it in IntrinsicWidth can trigger
        // a zero-width intrinsic probe in Flutter's Table layout, collapsing
        // the button text into a vertical line on narrow screens.
        content = context.builder.flow(children, context.style);
      } else {
        // A pill button (icon + label). Shrink the run to its content so the
        // icon and label stay on one line instead of wrapping (icon over label)
        // when the cell is narrow.
        content = IntrinsicWidth(
          child: context.builder.flow(children, context.style),
        );
      }
      // Width and height apply to inline-block links. A decorated inline link
      // still gets its dimensions from the line box.
      final boxStyle = isInlineBlock
          ? context.style
          : context.style.merge(
              const HtmlStyle(
                width: CssLength.auto,
                minWidth: CssLength.auto,
                maxWidth: CssLength.auto,
                height: CssLength.auto,
                minHeight: CssLength.auto,
                maxHeight: CssLength.auto,
              ),
            );
      var box = context.builder.decorate(content, boxStyle, inline: true);
      if (link != null) {
        box = HtmlLinkBox(target: link, ownBox: true, child: box);
      }
      // Placed in the line by its `vertical-align`, like any inline-block:
      // the baseline of its last line on the line's baseline by default.
      return [session.inline.inlineBlockOf(box, element, context.style)];
    }

    // Plain inline link. Drop whitespace-only spans at the link's edges (e.g.
    // the newlines around an `<img>` in the source): a link's decoration would
    // otherwise underline them, drawing stray dashes beside the image.
    final inlines = [
      for (final r in children)
        if (r is InlineResult) r,
    ];
    var start = 0;
    var end = inlines.length;
    while (start < end && inlines[start].isWhitespaceOnly) {
      start++;
    }
    while (end > start && inlines[end - 1].isWhitespaceOnly) {
      end--;
    }
    final content = inlines.sublist(start, end);
    // The recognizer is only created when text will carry it: a link made
    // only of inline images reports its gestures through their link boxes.
    final recognizer = link == null || !content.any((r) => _carriesText(r.span))
        ? null
        : context.builder.linkRecognizer(link);
    final spans = [
      for (final r in content)
        link == null ? r.span : _attachLink(r.span, link, recognizer),
    ];
    final ariaLabel = element.attributes['aria-label']?.trim();
    final linkSpan = recognizer == null
        ? TextSpan(children: spans)
        : HtmlLinkGroupSpan(
            linkRecognizer: recognizer,
            label: ariaLabel == null || ariaLabel.isEmpty ? null : ariaLabel,
            children: spans,
          );
    final inlineLink = InlineResult(linkSpan);

    // Horizontal margins apply to inline boxes too (e.g. icon links with
    // `margin-right` between them). Emit them as inline spacers.
    final margin = context.style.margin;
    final fontSize = context.style.resolvedFontSize;
    final rootFontSize = context.config.baseFontSize;
    final ml = _px(margin?.left, fontSize, rootFontSize);
    final mr = _px(margin?.right, fontSize, rootFontSize);
    if (ml <= 0 && mr <= 0) return [inlineLink];
    return [
      if (ml > 0) InlineResult(_spacer(ml)),
      inlineLink,
      if (mr > 0) InlineResult(_spacer(mr)),
    ];
  }

  static double _px(CssLength? length, double fontSize, double rootFontSize) =>
      length?.resolve(
        fontSize: fontSize,
        rootFontSize: rootFontSize,
        fallback: 0,
      ) ??
      0;

  /// The target of the link [element] points to. Static on purpose: the
  /// description closure is kept for as long as the link is on screen, so it
  /// must capture only the link's own data — a closure created inside
  /// [build] would share its context with closures capturing the render
  /// context, and keep the whole tree builder (and its style caches) alive.
  static HtmlLinkTarget? _linkTarget(
    HtmlRenderContext context,
    String href,
    dom.Element element,
  ) => _target(
    context.config,
    context.builder.session.linkScope,
    href,
    element,
    () => context.builder.session.linkTextOf(element, context.style),
    accessibleText: () =>
        context.builder.session.linkSemanticsTextOf(element, context.style),
  );

  /// The target of [_linkTarget], whose closure captures only its
  /// arguments: the link's data and the immutable link [scope] (base URL,
  /// fragment targets). The link's [text] is read now, while the build's
  /// styles are at hand, and only when the host handles links.
  static HtmlLinkTarget? _target(
    HtmlRenderConfig config,
    HtmlLinkScope scope,
    String href,
    dom.Element element,
    String Function() text, {
    String Function()? accessibleText,
  }) {
    if (!HtmlLinkTarget.hasHandlers(config)) return null;
    final attributes = attributesOf(element);
    final visible = text();
    final order = HtmlDocumentOrder.forNode(element);
    final info = scope.describe(href, text: visible, attributes: attributes);
    final aria = HtmlAria.of(element);
    final content =
        accessibleText?.call() ??
        [
          for (final image in element.getElementsByTagName('img'))
            ?htmlImageName(image, order).name,
          visible,
        ].where((part) => part.isNotEmpty).join(' ');
    return _createTarget(
      config,
      info,
      order.position(element),
      htmlLinkName(info, ariaName: aria.name(order), content: content),
    );
  }

  static HtmlLinkTarget? _createTarget(
    HtmlRenderConfig config,
    HtmlLinkInfo info,
    HtmlDocumentPosition? order,
    HtmlLinkSemantics semantics,
  ) => HtmlLinkTarget.maybeCreate(
    config,
    () => info,
    order: order,
    semantics: semantics,
  );

  /// The tap target the link [element] (with [config]) puts around a box,
  /// or null when it is not an active link: for the boxes a
  /// `display:contents` link leaves in a flex container. [scope] resolves
  /// the link like the message's other links.
  static Widget Function(Widget box)? linkBoxOf(
    dom.Element element,
    HtmlStyle style,
    HtmlRenderConfig config, {
    HtmlLinkScope scope = HtmlLinkScope.none,
    required String Function() text,
  }) {
    final href = element.attributes['href'];
    if (href == null ||
        style.visibilityHidden == true ||
        style.pointerEventsNone == true) {
      return null;
    }
    final link = _target(config, scope, href, element, text);
    return link == null ? null : _linkBox(link);
  }

  /// Wraps a block link's box in its tap target. Static for the same reason
  /// as [_linkTarget]: the closure captures only [link].
  static Widget Function(Widget box) _linkBox(HtmlLinkTarget link) =>
      (box) => HtmlLinkBox(target: link, ownBox: true, child: box);

  /// Whether [span] has a text-bearing [TextSpan] a recognizer would go on.
  static bool _carriesText(InlineSpan span) =>
      span is TextSpan &&
      (span.text != null || (span.children?.any(_carriesText) ?? false));

  static bool _linkNeedsInlineBox(HtmlStyle style) {
    final width = style.width;
    final height = style.height;
    final padding = style.padding;
    final borders = style.borders;
    return (padding != null &&
            [
              padding.right,
              padding.left,
              // Vertical padding alone does not change a plain inline link's
              // line box. Button boxes still honor their vertical padding.
              if (style.display == CssDisplay.inlineBlock) ...[
                padding.top,
                padding.bottom,
              ],
            ].any((edge) => edge != null && edge.value > 0)) ||
        (borders != null &&
            [borders.top, borders.right, borders.bottom, borders.left].any(
              (side) =>
                  side != null &&
                  !side.style.isNone &&
                  (side.width > 0 || side.hairline),
            )) ||
        style.backgroundColor != null ||
        style.backgroundImage != null ||
        (style.borderRadius != null && style.borderRadius! > 0) ||
        style.borderRadiusGeometry != null ||
        (style.display == CssDisplay.inlineBlock &&
            ((width != null && !width.isAuto) ||
                (height != null && !height.isAuto)));
  }

  static bool _isPlainInlineText(List<HtmlBuildResult> children) {
    var hasText = false;
    for (final child in children) {
      if (child is! InlineResult) return false;
      if (_spanHasWidget(child.span)) return false;
      if (!child.isWhitespaceOnly) hasText = true;
    }
    return hasText;
  }

  static bool _spanHasWidget(InlineSpan span) {
    if (span is WidgetSpan) return true;
    if (span is! TextSpan) return false;
    final children = span.children;
    if (children == null) return false;
    return children.any(_spanHasWidget);
  }

  /// Returns the single non-text widget (e.g. an icon image) an inline-block
  /// link wraps, or null if it has text or multiple/block children. Used to
  /// lay an icon button out directly so its line box doesn't inflate.
  static Widget? _soleWidget(List<HtmlBuildResult> children) {
    Widget? widget;
    var count = 0;
    for (final child in children) {
      if (child is! InlineResult) return null;
      if (child.isWhitespaceOnly) continue;
      final span = child.span;
      if (span is! WidgetSpan) return null; // has text
      widget = span.child;
      count++;
    }
    return count == 1 ? widget : null;
  }

  /// Email templates often wrap an entire card in
  /// `<a style="display:inline-block"><table width="100%">...`.
  ///
  /// Treat that shape as a block-level linked card so the table keeps the
  /// available width. Width-less inline-block button links are intentionally
  /// left alone because they should shrink to their label/badge.
  static bool _wrapsSingleFullWidthTable(dom.Element element) {
    final childElement = _singleMeaningfulElement(element);
    if ((childElement?.localName ?? '').toLowerCase() != 'table') {
      return false;
    }

    final table = childElement!;
    final attrWidth = table.attributes['width']?.trim();
    if (attrWidth == '100' || attrWidth == '100%') return true;

    final inlineStyle = table.attributes['style'] ?? '';
    return _fullWidthStyle.hasMatch(inlineStyle);
  }

  static dom.Element? _singleMeaningfulElement(dom.Element element) {
    dom.Element? childElement;
    for (final node in element.nodes) {
      if (node is dom.Text && node.text.trim().isEmpty) continue;
      if (node is! dom.Element) return null;
      if (childElement != null) return null;
      childElement = node;
    }
    return childElement;
  }

  static WidgetSpan _spacer(double width) => InlineSpacerSpan(
    alignment: PlaceholderAlignment.middle,
    child: SizedBox(width: width),
  );

  /// Attaches [recognizer] (and hover reporting) to every text-bearing leaf
  /// span. A recognizer set on a parent span with only children is ignored by
  /// Flutter's hit-testing, so it must be applied to the spans that actually
  /// carry text. An inline image (a [WidgetSpan], e.g. a linked social icon)
  /// becomes an [HtmlLinkBox] instead, since a recognizer can't attach to it.
  static InlineSpan _attachLink(
    InlineSpan span,
    HtmlLinkTarget link,
    HtmlLinkRecognizer? recognizer,
  ) {
    if (span is TextSpan) {
      final hasText = span.text != null;
      final children = span.children
          ?.map((child) => _attachLink(child, link, recognizer))
          .toList();
      if (!hasText) return copyTextSpan(span, children: children);
      final hover = link.hasHover
          ? linkHoverCallbacks(link, recognizer!)
          : null;
      return WrappingTextSpan(
        wrapping: span is WrappingTextSpan ? span.wrapping : null,
        preserveWhitespace: preservesWhitespace(span),
        text: span.text,
        children: children,
        style: span.style,
        recognizer: recognizer,
        // Hand cursor on hover for the tappable text, matching block links.
        mouseCursor: SystemMouseCursors.click,
        onEnter: hover?.onEnter ?? span.onEnter,
        onExit: hover?.onExit ?? span.onExit,
        semanticsLabel: span.semanticsLabel,
        locale: span.locale,
        spellOut: span.spellOut,
      );
    }
    if (span is WidgetSpan) {
      final child = HtmlLinkBox(target: link, child: span.child);
      if (span is InlineSpacerSpan) {
        return InlineSpacerSpan(alignment: span.alignment, child: child);
      }
      return WidgetSpan(
        alignment: span.alignment,
        baseline: span.baseline,
        child: child,
      );
    }
    return span;
  }
}

/// The link an inline `<a>` puts on what it builds to: a recognizer on its
/// text (one semantics group per fragment) and a link box around its
/// images, inline boxes and the blocks it is split around. Without an
/// [href] (no link, or one that cannot be activated) it only drops the
/// whitespace at the element's edges.
class _LinkWrap implements InlineWrap {
  _LinkWrap(this.context, this.element, this.href);

  final HtmlRenderContext context;
  final dom.Element element;
  final String? href;

  HtmlLinkTarget? _link;
  HtmlLinkRecognizer? _recognizer;

  @override
  List<HtmlBuildResult> children(List<HtmlBuildResult> children) {
    // Drop whitespace-only spans at the link's edges (e.g. the newlines
    // around an `<img>` in the source): a link's decoration would otherwise
    // underline them, drawing stray dashes beside the image.
    var start = 0;
    var end = children.length;
    bool blank(HtmlBuildResult result) =>
        result is InlineResult && result.isWhitespaceOnly;
    while (start < end && blank(children[start])) {
      start++;
    }
    while (end > start && blank(children[end - 1])) {
      end--;
    }
    final content = start == 0 && end == children.length
        ? children
        : children.sublist(start, end);
    final href = this.href;
    if (href != null) {
      _link = AnchorHandler._linkTarget(context, href, element);
    }
    return content;
  }

  @override
  InlineSpan span(InlineSpan span) {
    final link = _link;
    if (link == null) return span;
    // The recognizer is only created when text will carry it: a link made
    // only of inline images reports its gestures through their link boxes.
    if (!AnchorHandler._carriesText(span)) {
      return AnchorHandler._attachLink(span, link, null);
    }
    final recognizer = _recognizer ??= context.builder.linkRecognizer(link);
    final ariaLabel = element.attributes['aria-label']?.trim();
    return HtmlLinkGroupSpan(
      linkRecognizer: recognizer,
      label: ariaLabel == null || ariaLabel.isEmpty ? null : ariaLabel,
      children: [AnchorHandler._attachLink(span, link, recognizer)],
    );
  }

  @override
  Widget box(Widget box) {
    final link = _link;
    return link == null
        ? box
        : HtmlLinkBox(target: link, ownBox: true, child: box);
  }

  // A block inside an inline link sits in an anonymous block box as wide
  // as the line, which belongs to the link: Chrome follows the link in the
  // block's margins and in the alignment space beside it (Blink maps the
  // block-in-inline wrapper to the enclosing `<a>`).
  @override
  Widget block(Widget block) {
    final link = _link;
    return link == null
        ? block
        : HtmlLinkBox(target: link, ownBox: false, child: block);
  }
}

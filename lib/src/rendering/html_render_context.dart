import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../accessibility/aria.dart';
import '../accessibility/document_order.dart';
import '../config/html_image_resolver.dart';
import '../config/html_render_config.dart';
import '../css/html_style.dart';
import 'builder/subtree_facts.dart';
import 'element_handler.dart';
import 'html_build_result.dart';
import 'html_link_info.dart';
import 'html_tree_builder.dart';
import 'link_gestures.dart';

/// Everything an element handler needs to render itself and recurse into its
/// children. Created fresh per element by the [HtmlTreeBuilder].
///
/// This is the extension surface of a custom [HtmlElementHandler]:
/// - build the element's content: [buildChildren], [buildInline],
///   [buildBlock]; or the element as it renders without the handler:
///   [buildDefault];
/// - lay results out and draw the element's CSS box: [flow], [decorate],
///   and for a block in normal flow [flowBlock] or [decorateBlock], whose
///   vertical margins collapse with the blocks around it;
/// - read styles: [style], [childInherited], [contextFor], [styleFor],
///   [authoredValue];
/// - read the layout width: [availableWidth];
/// - make a link: [linkInfo] describes one (resolved against [baseUri]),
///   [linkRecognizer] makes text a link, [linkBox] a widget, and
///   [decorate] or [decorateBlock] with `link:` a CSS box whose border box
///   is the link.
///
/// A context describes one element's place in the build; nothing about it
/// depends on what was built before it.
///
/// Wrapping the default rendering (here, collapsing a quote behind a host
/// widget) keeps the element's float, flex or table layout and its margin
/// collapsing:
///
/// ```dart
/// @override
/// List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) => [
///   for (final result in context.buildDefault(element))
///     result is BlockResult
///         ? result.mapBox((box) => CollapsedQuote(child: box))
///         : result,
/// ];
/// ```
class HtmlRenderContext {
  /// Creates a context. Internal: the builder creates one for each element.
  @internal
  HtmlRenderContext({
    required this.builder,
    required this.buildContext,
    required this.style,
    required this.childInherited,
    this.element,
    this.formattingRoot = false,
    this.handler,
    this.parentLaysOut = false,
  });

  /// Whether the element establishes a formatting context of its own
  /// whatever its `display` (a flex item): the margins of its content stay
  /// inside it ([flowBlock]).
  @internal
  final bool formattingRoot;

  /// The handler this context was handed to, if any: [buildDefault] builds
  /// the element as it renders without it.
  @internal
  final HtmlElementHandler? handler;

  /// Whether the element's box is laid out by its parent (a table cell, row
  /// or caption): the default rendering of a host handler is then the
  /// element's content. A flex or grid item's default rendering is the
  /// whole element, box included: its container leaves a handled item's
  /// box to the handler.
  @internal
  final bool parentLaysOut;

  /// This context handed to [handler]. Internal.
  @internal
  HtmlRenderContext forHandler(
    HtmlElementHandler? handler, {
    bool? parentLaysOut,
  }) => HtmlRenderContext(
    builder: builder,
    buildContext: buildContext,
    style: style,
    childInherited: childInherited,
    element: element,
    formattingRoot: formattingRoot,
    handler: handler,
    parentLaysOut: parentLaysOut ?? this.parentLaysOut,
  );

  /// The builder of the current build (box budget, author declarations,
  /// lower-level building blocks).
  final HtmlTreeBuilder builder;

  /// The element being handled, if any.
  final dom.Element? element;

  /// The Flutter context (for `Theme`, `MediaQuery`, etc.).
  final BuildContext buildContext;

  /// The fully-resolved style of the element being handled.
  final HtmlStyle style;

  /// Inherited-only style to hand down to this element's children.
  final HtmlStyle childInherited;

  /// The configuration of the build.
  HtmlRenderConfig get config => builder.config;

  /// The document-scoped image resolver.
  HtmlImageResolver get imageResolver => builder.imageResolver;

  /// The logical px width the message is laid out at (the width `@media`
  /// rules are matched against).
  ///
  /// Reading it marks the build as depending on the exact width, so the
  /// view rebuilds the message when that width changes instead of reusing
  /// the build across the same `@media` interval. Read it only when the
  /// output depends on it.
  double get availableWidth => builder.availableWidth;

  /// The document's base URL, which authored links resolve against: the
  /// message's `<base href>` resolved against `HtmlRenderConfig.baseUri`,
  /// or that alone. Only absolute `http` and `https` URLs count; null when
  /// the message has no base.
  Uri? get baseUri => builder.session.baseUri;

  /// Builds the element's children into a flat result list (inline + block).
  ///
  /// The children of a flex container (`display: flex` on a link, say)
  /// come back as one block that lays them out as flex items.
  List<HtmlBuildResult> buildChildren(dom.Element element) =>
      (identical(element, this.element)
          ? builder.session.flex.buildFlexChildren(element, this)
          : null) ??
      builder.buildChildNodes(
        element,
        childInherited,
        parentStyle: identical(element, this.element) ? style : null,
      );

  /// Builds [element], which must be this context's own element, as it
  /// renders without the calling handler: by the next custom handler in
  /// `HtmlRenderConfig.handlers` that matches it, else by the built-in
  /// handler of its tag, else by the rendering of its `display` (floats,
  /// flex, tables and lists included).
  ///
  /// `position: relative` and `absolute` are applied once, around the
  /// outermost handler, not again here. An element whose box its parent
  /// lays out (a table cell, row or caption, a flex item) gets its content
  /// ([buildChildren]) as its default rendering.
  ///
  /// Throws an [ArgumentError] for any other element: build descendants
  /// with [buildChildren] or [builder].
  List<HtmlBuildResult> buildDefault(dom.Element element) {
    if (!identical(element, this.element)) {
      throw ArgumentError.value(
        element,
        'element',
        "buildDefault builds only the context's own element",
      );
    }
    return builder.session.walk.buildDefault(element, this);
  }

  /// Flows the element's children into a single block widget, applying this
  /// element's box decoration (margin/padding/background/border/alignment).
  Widget buildBlock(dom.Element element) => builder.buildBlock(element, this);

  /// Attempts to render the element purely inline; returns `null` if it
  /// contains block content (caller should fall back to a block widget).
  InlineSpan? buildInline(dom.Element element) =>
      builder.buildInline(element, this);

  /// Assembles inline and block results using this element's style. The
  /// margins of the first and last blocks stay inside the returned widget.
  Widget flow(List<HtmlBuildResult> results) => builder.flow(results, style);

  /// Applies this element's CSS box to a widget.
  ///
  /// With a [link], the box is that link: its border box (content, padding
  /// and border, not its margins) and whatever [content] draws report the
  /// link's gestures to the host. Without link callbacks the box is
  /// returned as without [link].
  Widget decorate(Widget content, {bool inline = false, HtmlLinkInfo? link}) {
    final target = link == null ? null : _linkTarget(config, link);
    if (target == null) {
      return builder.decorate(content, style, inline: inline);
    }
    final box = builder.session.withLinkHitArea(
      () => builder.decorate(content, style, inline: inline),
    );
    return HtmlLinkBox(target: target, ownBox: true, child: box);
  }

  /// Applies a CSS box to [content] like [decorate], except its vertical
  /// margins: the returned block reports them to the block flow, which
  /// collapses them with the margins of adjacent blocks (CSS 2.1 §8.3.1),
  /// so `<p>` text followed by this block is one margin apart, not two.
  ///
  /// [box] is the style whose box is applied; this element's [style] when
  /// omitted. With a [link], the box is that link, as in [decorate].
  BlockResult decorateBlock(
    Widget content, {
    HtmlStyle? box,
    HtmlLinkInfo? link,
  }) {
    final target = link == null ? null : _linkTarget(config, link);
    if (target == null) {
      return builder.session.blocks.decorateBlock(content, box ?? style);
    }
    return builder.session
        .withLinkHitArea(
          () => builder.session.blocks.decorateBlock(content, box ?? style),
        )
        .mapBox(
          (decorated) =>
              HtmlLinkBox(target: target, ownBox: true, child: decorated),
        );
  }

  /// Flows [results] (usually [buildChildren]) into this element's box,
  /// like [flow] followed by [decorate], as a block whose vertical margins
  /// collapse with adjoining margins.
  ///
  /// When the box has no border or padding on a side, the margin of its
  /// first (or last) child block collapses with its own, the way a browser
  /// collapses parent and child margins; an empty box is a single margin.
  BlockResult flowBlock(List<HtmlBuildResult> results) => builder.session.blocks
      .flowBlock(element, style, results, formattingRoot: formattingRoot);

  /// Resolves a descendant, retaining inheritance through its ancestors.
  HtmlRenderContext contextFor(dom.Element descendant) =>
      builder.contextForDescendant(descendant, this);

  /// The computed style of [descendant] (this element's descendant, or the
  /// element itself), inheriting through the elements between them.
  HtmlStyle styleFor(dom.Element descendant) => contextFor(descendant).style;

  /// The value the author's CSS (stylesheet or inline style) gives
  /// [property] on [of] (this element when omitted) after the cascade,
  /// trimmed and lower-cased; null when unset. Reads properties that
  /// [HtmlStyle] does not model.
  String? authoredValue(String property, {dom.Element? of}) {
    final target = of ?? element;
    return target == null ? null : builder.authoredValueFor(target, property);
  }

  /// Describes a link to [href] whose visible text is [text], the way the
  /// renderer describes the message's own links: resolved against
  /// [baseUri], with its fragment ([HtmlLinkInfo.fragment]) and whether the
  /// message has its target ([HtmlLinkInfo.hasFragmentTarget]). Hand the
  /// result to [linkRecognizer], [linkBox], [decorate] or [decorateBlock].
  HtmlLinkInfo linkInfo(
    String href, {
    required String text,
    Map<String, String> attributes = const {},
  }) => builder.session.linkScope.describe(
    href,
    text: text,
    attributes: attributes,
  );

  /// A recognizer that reports gestures on text to the host's link
  /// callbacks ([HtmlRenderConfig.links]) as [link], for a [TextSpan] of
  /// link text; null when the host has no link callback.
  ///
  /// The view owns and disposes it. The recognizer keeps only [link], not
  /// this context or the builder.
  GestureRecognizer? linkRecognizer(HtmlLinkInfo link) {
    final target = _linkTarget(config, link);
    return target == null ? null : builder.linkRecognizer(target);
  }

  /// [child] as a link: a click cursor, the host's link callbacks
  /// ([HtmlRenderConfig.links]) reporting [link], and one link semantics
  /// node. The whole of [child] is the link, margins included; use
  /// [decorate] or [decorateBlock] with `link:` for a CSS box whose margins
  /// are not. Returns [child] unchanged when the host has no link callback.
  Widget linkBox(HtmlLinkInfo link, Widget child) {
    final target = _linkTarget(config, link);
    return target == null ? child : HtmlLinkBox(target: target, child: child);
  }

  /// Static so that the description closure, kept while the link is on
  /// screen, captures only [link].
  HtmlLinkTarget? _linkTarget(
    HtmlRenderConfig config,
    HtmlLinkInfo link, {
    HtmlDocumentPosition? order,
    HtmlLinkSemantics? semantics,
  }) {
    final node = element;
    return _newLinkTarget(
      config,
      link,
      order ??
          (node == null
              ? null
              : builder.session.documentOrder(node).position(node)),
      semantics,
    );
  }

  static HtmlLinkTarget? _newLinkTarget(
    HtmlRenderConfig config,
    HtmlLinkInfo link,
    HtmlDocumentPosition? order,
    HtmlLinkSemantics? semantics,
  ) => HtmlLinkTarget.maybeCreate(
    config,
    () => link,
    order: order,
    semantics: semantics,
  );

  @internal
  Widget linkBoxAt(
    HtmlLinkInfo link,
    Widget child,
    HtmlDocumentPosition? position,
    HtmlLinkSemantics semantics,
  ) {
    final target = _linkTarget(
      config,
      link,
      order: position,
      semantics: semantics,
    );
    return target == null ? child : HtmlLinkBox(target: target, child: child);
  }

  /// What this context's element's subtree contains (text, images, tables,
  /// floats, block children...), computed once per element for the whole
  /// build. Handlers use it instead of walking the subtree again.
  ///
  /// Internal to the renderer. Requires an [element].
  @internal
  ElementFacts get subtreeFacts => builder.session.facts.of(element!, style);
}

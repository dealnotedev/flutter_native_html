import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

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
///   [buildBlock];
/// - lay results out and draw the element's CSS box: [flow], [decorate],
///   and for a block in normal flow [flowBlock] or [decorateBlock], whose
///   vertical margins collapse with the blocks around it;
/// - read styles: [style], [childInherited], [contextFor], [styleFor],
///   [authoredValue];
/// - read the layout width: [availableWidth];
/// - make a link: [linkRecognizer] for text, [linkBox] for a widget.
///
/// A context describes one element's place in the build; nothing about it
/// depends on what was built before it.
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
  });

  /// Whether the element establishes a formatting context of its own
  /// whatever its `display` (a flex item): the margins of its content stay
  /// inside it ([flowBlock]).
  @internal
  final bool formattingRoot;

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

  /// Builds the element's children into a flat result list (inline + block).
  ///
  /// The children of a flex container (`display: flex` on a link, say)
  /// come back as one block that lays them out as flex items.
  List<HtmlBuildResult> buildChildren(dom.Element element) =>
      (identical(element, this.element)
          ? builder.session.flex.buildFlexChildren(element, this)
          : null) ??
      builder.buildChildNodes(element, childInherited);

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
  Widget decorate(Widget content, {bool inline = false}) =>
      builder.decorate(content, style, inline: inline);

  /// Applies a CSS box to [content] like [decorate], except its vertical
  /// margins: the returned block reports them to the block flow, which
  /// collapses them with the margins of adjacent blocks (CSS 2.1 §8.3.1),
  /// so `<p>` text followed by this block is one margin apart, not two.
  ///
  /// [box] is the style whose box is applied; this element's [style] when
  /// omitted.
  BlockResult decorateBlock(Widget content, {HtmlStyle? box}) =>
      builder.session.blocks.decorateBlock(content, box ?? style);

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
  /// node. Returns [child] unchanged when the host has no link callback.
  Widget linkBox(HtmlLinkInfo link, Widget child) {
    final target = _linkTarget(config, link);
    return target == null ? child : HtmlLinkBox(target: target, child: child);
  }

  /// Static so that the description closure, kept while the link is on
  /// screen, captures only [link].
  static HtmlLinkTarget? _linkTarget(
    HtmlRenderConfig config,
    HtmlLinkInfo link,
  ) => HtmlLinkTarget.maybeCreate(config, () => link);

  /// What this context's element's subtree contains (text, images, tables,
  /// floats, block children...), computed once per element for the whole
  /// build. Handlers use it instead of walking the subtree again.
  ///
  /// Internal to the renderer. Requires an [element].
  @internal
  ElementFacts get subtreeFacts => builder.session.facts.of(element!, style);
}

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_image_resolver.dart';
import '../config/html_render_config.dart';
import '../css/html_style.dart';
import 'builder/subtree_facts.dart';
import 'html_build_result.dart';
import 'html_tree_builder.dart';

/// Everything an element handler needs to render itself and recurse into its
/// children. Created fresh per element by the [HtmlTreeBuilder].
class HtmlRenderContext {
  HtmlRenderContext({
    required this.builder,
    required this.buildContext,
    required this.style,
    required this.childInherited,
    this.element,
  });

  final HtmlTreeBuilder builder;
  final dom.Element? element;

  /// The Flutter context (for `Theme`, `MediaQuery`, etc.).
  final BuildContext buildContext;

  /// The fully-resolved style of the element being handled.
  final HtmlStyle style;

  /// Inherited-only style to hand down to this element's children.
  final HtmlStyle childInherited;

  HtmlRenderConfig get config => builder.config;
  HtmlImageResolver get imageResolver => builder.imageResolver;

  /// Builds the element's children into a flat result list (inline + block).
  List<HtmlBuildResult> buildChildren(dom.Element element) =>
      builder.buildChildNodes(element, childInherited);

  /// Flows the element's children into a single block widget, applying this
  /// element's box decoration (margin/padding/background/border/alignment).
  Widget buildBlock(dom.Element element) => builder.buildBlock(element, this);

  /// Attempts to render the element purely inline; returns `null` if it
  /// contains block content (caller should fall back to a block widget).
  InlineSpan? buildInline(dom.Element element) =>
      builder.buildInline(element, this);

  /// Assembles inline and block results using this element's style.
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
  BlockResult flowBlock(List<HtmlBuildResult> results) =>
      builder.session.blocks.flowBlock(element, style, results);

  /// Resolves a descendant, retaining inheritance through its ancestors.
  HtmlRenderContext contextFor(dom.Element descendant) =>
      builder.contextForDescendant(descendant, this);

  /// What this context's element's subtree contains (text, images, tables,
  /// floats, block children...), computed once per element for the whole
  /// build. Handlers use it instead of walking the subtree again.
  ///
  /// Internal to the renderer. Requires an [element].
  @internal
  ElementFacts get subtreeFacts => builder.session.facts.of(element!, style);
}

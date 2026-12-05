import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_image_resolver.dart';
import '../images/image_view_scope.dart';
import '../config/html_render_config.dart';
import '../css/css_values.dart';
import '../css/html_style.dart';
import '../css/style_resolver.dart';
import '../widget/quote_fold_scope.dart';
import 'builder/build_session.dart';
import 'builder/root_chunks.dart';
import 'element_handler.dart';
import 'html_build_result.dart';
import 'html_render_context.dart';
import 'link_gestures.dart';

/// Walks the sanitized DOM and produces the Flutter widget tree.
///
/// `HtmlEmailView` creates one builder per build of a message; hosts do not
/// create builders themselves. A custom [HtmlElementHandler] reaches the
/// builder of the current build through [HtmlRenderContext.builder], but
/// the context itself is the extension surface to use first: it builds
/// children ([HtmlRenderContext.buildChildren]), flows and decorates them
/// ([HtmlRenderContext.flow], [HtmlRenderContext.decorate],
/// [HtmlRenderContext.flowBlock], [HtmlRenderContext.decorateBlock]),
/// resolves descendants' styles ([HtmlRenderContext.contextFor],
/// [HtmlRenderContext.styleFor]), reads the layout width
/// ([HtmlRenderContext.availableWidth]) and makes link gestures
/// ([HtmlRenderContext.linkRecognizer], [HtmlRenderContext.linkBox]).
///
/// Members annotated `@internal` serve the view and the built-in handlers
/// and may change without notice.
///
/// This class is a thin facade. The work is done by the modules under
/// `src/rendering/builder/`, which share one [BuildSession]:
/// - `tree_walk.dart`: recursion over the DOM and dispatch to the element's
///   handler or its `display`;
/// - `block_flow.dart`: block boxes and the vertical flow of their content;
/// - `margin_collapse.dart`: vertical margin collapsing;
/// - `inline_flow.dart`, `whitespace.dart`, `paragraph_builder.dart`,
///   `text_style_application.dart`, `auto_links.dart`: text and inline
///   content;
/// - `box_decoration.dart`: margin/padding/border/background of a box;
/// - `flex_layout.dart`, `css_table_layout.dart`, `float_layout.dart`:
///   flex containers, anonymous CSS tables and floats;
/// - `subtree_facts.dart`: per-element facts computed once per build.
class HtmlTreeBuilder {
  /// Creates the builder of one build. Internal: the view creates it with
  /// the document's internal style resolver.
  @internal
  HtmlTreeBuilder({
    required HtmlRenderConfig config,
    required BuildContext buildContext,
    required HtmlStyle rootStyle,
    required StyleResolver resolver,
    bool lineHeightQuirk = false,
    bool? allowDataUriImages,
    @internal HtmlImageViewScope? imageScope,
    Uri? baseUri,
    Uri? documentUri,
    @internal this.quoteFolds,
  }) {
    _session = BuildSession(
      owner: this,
      config: config,
      buildContext: buildContext,
      rootStyle: rootStyle,
      resolver: resolver,
      lineHeightQuirk: lineHeightQuirk,
      allowDataUriImages:
          allowDataUriImages ?? config.sanitizer.allowDataUriImages,
      imageScope: imageScope,
      baseUri: baseUri,
      documentUri: documentUri,
    );
  }

  late final BuildSession _session;

  /// The view's fold host: what quoted sections fold behind toggles
  /// (`HtmlRenderConfig.quotedText`). Null outside a view.
  @internal
  final QuoteFoldHost? quoteFolds;

  /// The state and modules of this build.
  @internal
  BuildSession get session => _session;

  /// The configuration of this build.
  HtmlRenderConfig get config => _session.config;

  /// See [ParsedEmail.lineHeightQuirk].
  @internal
  bool get lineHeightQuirk => _session.lineHeightQuirk;

  /// The Flutter context the document is built in.
  BuildContext get buildContext => _session.buildContext;

  /// The document-scoped image resolver.
  HtmlImageResolver get imageResolver => _session.imageResolver;

  /// The logical px width the email is being laid out at (the media-query width).
  /// Used by table layout to clamp cell widths that exceed their container.
  ///
  /// Reading it marks the build as width-dependent ([readsAvailableWidth]).
  double get availableWidth => _session.availableWidth;

  /// Whether this build made a decision from [availableWidth]. A build that
  /// did not depends on the width only through `@media` rules, so the view
  /// can reuse it at any width inside the same media interval.
  @internal
  bool get readsAvailableWidth => _session.readsAvailableWidth;

  /// Authored display keyword after the cascade. Table layout uses this to
  /// distinguish header and footer ordering within [CssDisplay.tableRowGroup].
  /// A two-value `display` is given as its single keyword
  /// (`block table` is `table`).
  String? displayKeywordFor(dom.Element element) {
    final value = _session.resolver.computedDeclarationsFor(element)['display'];
    if (value == null) return null;
    return CssValues.displayKeyword(value) ?? value.trim().toLowerCase();
  }

  /// The value the author's CSS (stylesheet or inline) gives [property] on
  /// [element] after the cascade, trimmed and lower-cased; null when unset.
  String? authoredValueFor(dom.Element element, String property) => _session
      .resolver
      .computedDeclarationsFor(element)[property]
      ?.trim()
      .toLowerCase();

  /// The element's cascaded author declarations (stylesheet and inline style,
  /// variables substituted). Lets handlers read properties that [HtmlStyle]
  /// does not model, such as `aspect-ratio`.
  Map<String, String> computedDeclarationsFor(dom.Element element) =>
      _session.resolver.computedDeclarationsFor(element);

  /// Gesture recognizers created during this build (links). Disposed by the
  /// owning widget.
  @internal
  List<GestureRecognizer> get recognizers => _session.recognizers;

  /// The widest declared fixed-pixel width resolved after responsive CSS.
  /// This is only a hint: the fit-to-width wrapper combines it with the root
  /// render tree's minimum intrinsic width, which also catches side-by-side
  /// columns and unbreakable content wider than any one declaration.
  @internal
  double get maxDeclaredFixedWidth => _session.maxDeclaredFixedWidth;

  /// Overwrites the fit-to-width hint, which only [noteFixedWidth] should
  /// raise.
  @Deprecated('Report widths with noteFixedWidth; the hint only grows.')
  set maxDeclaredFixedWidth(double value) =>
      _session.maxDeclaredFixedWidth = value;

  /// Records a fixed width, in logical px, that content of this build was
  /// declared with (a `width="600"` table, a 640px image). The view uses
  /// the widest one as a hint when it scales an oversized message to fit
  /// ([HtmlOverflowStrategy.fitToWidth]).
  void noteFixedWidth(double? px) => _session.noteFixedWidth(px);

  // --- Box nesting budget ---

  /// How many widget-producing boxes enclose the content being built now.
  int get boxDepth => _session.boxDepth;

  /// Whether a box (an inline-block, a decorated, padded or `nowrap` inline
  /// span, `<sub>`/`<sup>`, a decorated block, a float or a flex row) may
  /// still be created at the current nesting, within
  /// [HtmlRenderConfig.maxBoxNesting].
  ///
  /// Every such level expands into several widget and render-object levels
  /// that Flutter builds and lays out recursively, so a few hundred nested
  /// boxes overflow the stack. Past the budget, content renders flat: a
  /// handler builds its children inline or in normal flow, and [decorate]
  /// returns content without the box's own decoration.
  bool get canNestBox => _session.canNestBox;

  /// Builds a box's content one box level deeper. Wrap the building of a
  /// box's children in it, after checking [canNestBox].
  T nestBox<T>(T Function() build) => _session.nestBox(build);

  /// Builds the full body element into a single block widget.
  @internal
  Widget buildRoot(dom.Element body) => _session.walk.buildRoot(body);

  /// Plans the body element as chunks that a sliver builds one at a time
  /// ([HtmlRootChunkBuilder]); a single-chunk plan is built with
  /// [buildRoot]. [budgetExhausted] says the cascade could not be
  /// completed within the selector budget.
  @internal
  HtmlRootChunkPlan buildRootChunks(
    dom.Element body, {
    bool budgetExhausted = false,
  }) =>
      HtmlRootChunkPlan.plan(_session, body, budgetExhausted: budgetExhausted);

  // --- Recursion ---

  /// Builds all child nodes of [element] into a flat result list. [inherited]
  /// is the inherited-only style children should start from.
  List<HtmlBuildResult> buildChildNodes(
    dom.Element element,
    HtmlStyle inherited, {
    HtmlStyle? parentStyle,
  }) => _session.walk.buildChildNodes(
    element,
    inherited,
    parentStyle: parentStyle,
  );

  /// Builds a run of existing DOM nodes without cloning or reparenting them.
  List<HtmlBuildResult> buildNodes(
    Iterable<dom.Node> nodes,
    HtmlStyle inherited,
  ) => _session.walk.buildNodes(nodes, inherited);

  /// Resolves [element]'s style against [inherited] and returns a fresh render
  /// context for it. Used by container handlers (lists, tables) that need to
  /// build specific descendant elements directly.
  HtmlRenderContext contextFor(dom.Element element, HtmlStyle inherited) =>
      _session.contexts.contextFor(element, inherited);

  /// The host handler that renders [element]: the first of
  /// [HtmlRenderConfig.handlers] that lists its tag (or `'*'`) and whose
  /// [HtmlElementHandler.matches] accepts it; null when none does.
  HtmlElementHandler? customHandlerFor(dom.Element element) =>
      _session.registry.customHandlerFor(element);

  /// Whether a host handler lists this element name (or `'*'`). A handler
  /// listing the tag may still decline elements through
  /// [HtmlElementHandler.matches]; see [customHandlerFor].
  bool hasCustomElementHandler(String tag) =>
      _session.walk.hasCustomElementHandler(tag);

  /// Invokes a host override for a child whose layout is owned by its parent.
  List<HtmlBuildResult>? buildCustomElement(
    dom.Element element,
    HtmlRenderContext context,
  ) => _session.walk.buildCustomElement(element, context);

  /// Resolves an actual DOM path, retaining styles on intermediate containers
  /// such as tbody. Direct table layout must not skip these ancestors.
  HtmlRenderContext contextForDescendant(
    dom.Element element,
    HtmlRenderContext ancestor,
  ) => _session.contexts.contextForDescendant(element, ancestor);

  // --- Inline / block assembly (used by handlers) ---

  /// Combines an element's children into a single [InlineSpan]. Returns `null`
  /// if any child is block-level (so the caller renders a block instead).
  InlineSpan? buildInline(dom.Element element, HtmlRenderContext ctx) =>
      _session.inline.buildInline(element, ctx);

  /// Flows an element's children into a block widget and applies its box
  /// decoration, margins included.
  Widget buildBlock(dom.Element element, HtmlRenderContext ctx) =>
      _session.blocks.buildBlock(element, ctx);

  /// Lays a result list out vertically: runs of inline spans become rich-text
  /// paragraphs; block results are emitted as siblings, their vertical
  /// margins collapsed. The margins of the first and last blocks stay
  /// inside the returned widget.
  ///
  /// A single inline run can use [TextWidthBasis.longestLine] to shrink during
  /// paragraph layout without an additional intrinsic-width parent.
  Widget flow(
    List<HtmlBuildResult> results,
    HtmlStyle containerStyle, {
    TextWidthBasis textWidthBasis = TextWidthBasis.parent,
  }) => _session.blocks.flow(
    results,
    containerStyle,
    textWidthBasis: textWidthBasis,
  );

  /// Wraps [content] with margin/padding/background/border/width from [style].
  ///
  /// When [inline] is true the result is meant to sit inside a `WidgetSpan`
  /// (inline-block), so the fixed-width Align wrapper — which exists only to
  /// resist the block flow's `stretch` — is skipped.
  ///
  /// Past the box budget ([canNestBox] is false) the content is returned
  /// unchanged: deeply nested boxes render flat instead of overflowing the
  /// stack.
  ///
  /// For a block in normal flow prefer [HtmlRenderContext.decorateBlock],
  /// whose vertical margins collapse with the blocks around it.
  Widget decorate(Widget content, HtmlStyle style, {bool inline = false}) =>
      _session.boxes.decorate(content, style, inline: inline);

  /// Creates (and keeps for disposal) the recognizer of a link drawn as text.
  ///
  /// Internal to the renderer: [HtmlLinkTarget] is not part of the public
  /// API. Handlers use [HtmlRenderContext.linkRecognizer].
  @internal
  HtmlLinkRecognizer linkRecognizer(HtmlLinkTarget link) =>
      _session.links.linkRecognizer(link);
}

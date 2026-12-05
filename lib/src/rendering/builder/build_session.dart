import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/aria.dart';
import '../../accessibility/document_order.dart';
import '../../accessibility/semantics_annotator.dart';
import '../../config/html_image_providers.dart';
import '../../config/html_image_request.dart';
import '../../config/html_image_resolver.dart';
import '../../css/css_length.dart';
import '../../images/image_report_recorder.dart';
import '../../images/image_view_scope.dart';
import '../handlers/handler_utils.dart';
import '../../config/html_render_config.dart';
import '../../css/html_style.dart';
import '../../css/style_resolver.dart';
import '../element_registry.dart';
import '../fragment_targets.dart';
import '../html_tree_builder.dart';
import '../link_text.dart';
import 'auto_links.dart';
import 'block_flow.dart';
import 'box_decoration.dart';
import 'context_factory.dart';
import 'css_table_layout.dart';
import 'flex_layout.dart';
import 'fragment_registry.dart';
import 'grid_layout.dart';
import 'float_layout.dart';
import 'inline_flow.dart';
import 'positioned_layout.dart';
import 'quote_folds.dart';
import 'subtree_facts.dart';
import 'tree_walk.dart';

/// The services and per-build state shared by the tree builder's modules.
///
/// One session exists per [HtmlTreeBuilder], that is per build of one
/// document at one width. The modules (tree walk, block flow, inline flow,
/// box decoration, flex, CSS tables, floats) are created lazily from it and
/// reach each other through it, so none of them keeps a reference to
/// another module's private state.
///
/// State that changes while the tree is built is limited to:
/// - outputs that only accumulate ([recognizers], [maxDeclaredFixedWidth],
///   [readsAvailableWidth]);
/// - memo tables whose entries never depend on build order (resolved
///   contexts, subtree and ancestor facts, author declarations);
/// - the scoped box-nesting counter, changed only through [nestBox], which
///   restores it when the nested build returns or throws.
///
/// What depends on an element's place in the tree travels down in its
/// `HtmlRenderContext` (computed style, inherited style, whether it is a
/// formatting root such as a flex item). Vertical margins are not state
/// either: each block reports them on its result and the block flow
/// collapses them in one pass (`margin_collapse.dart`).
class BuildSession {
  BuildSession({
    required this.owner,
    required this.config,
    required this.buildContext,
    required this.rootStyle,
    required this.resolver,
    required this.lineHeightQuirk,
    required this.allowDataUriImages,
    this.imageScope,
    this.baseUri,
    this.documentUri,
  });

  /// The public facade. It is also the key of the layout nesting budget
  /// (`layout_nesting.dart`), which handlers reach through
  /// `HtmlRenderContext.builder`.
  final HtmlTreeBuilder owner;

  /// The configuration of this build.
  final HtmlRenderConfig config;

  /// The Flutter context the document is built in.
  final BuildContext buildContext;

  /// The document's root (initial) style.
  final HtmlStyle rootStyle;

  /// Resolves computed styles; memoizes per element.
  final StyleResolver resolver;

  /// See `ParsedEmail.lineHeightQuirk`.
  final bool lineHeightQuirk;

  /// Whether `data:` image URIs may be loaded (backgrounds included).
  final bool allowDataUriImages;

  /// The document's base URL: the message's `<base href>` resolved against
  /// `HtmlRenderConfig.baseUri`, or that alone (absolute `http` or `https`
  /// only). Authored link hrefs resolve against it, and image requests
  /// carry it as `HtmlImageRequest.documentBaseUri`.
  final Uri? baseUri;

  /// The message's own URL (`HtmlRenderConfig.baseUri`): a link to it with
  /// a fragment points into the message.
  final Uri? documentUri;

  /// Built-in and host element handlers.
  late final ElementRegistry registry = ElementRegistry.forHandlers(
    config.handlers,
  );

  /// The root of the document being built (its `<body>`), set when the
  /// build starts; fragment links look their targets up under it.
  dom.Element? documentRoot;

  late final accessibility = HtmlSemanticsAnnotator(this);
  HtmlDocumentOrder? _documentOrder;

  HtmlDocumentOrder documentOrder(dom.Node node) =>
      _documentOrder ??= HtmlDocumentOrder.forNode(documentRoot ?? node);

  /// Records what the message's fragment targets (elements with an `id`,
  /// `<a name>`) are rendered as, for the view's fragment navigation; null
  /// when nothing is recorded. Set by the view before the build.
  HtmlFragmentRegistry? fragmentTargets;

  /// Whether `HtmlOverflowStrategy.scrollableBlocks` wraps the block boxes
  /// wider than their space in horizontal scrollers. Set by the view.
  bool scrollableBlocks = false;

  /// What the links of this build resolve against. Immutable, so a link's
  /// description closure may keep it.
  HtmlLinkScope get linkScope {
    final root = documentRoot;
    final cached = _linkScope;
    if (cached != null && identical(cached.fragments?.root, root)) {
      return cached;
    }
    return _linkScope = HtmlLinkScope(
      baseUri: baseUri,
      documentUri: documentUri,
      fragments: root == null ? null : HtmlFragmentIndex.of(root),
    );
  }

  HtmlLinkScope? _linkScope;

  // --- Link hit areas (a scoped counter) ---

  int _linkHitDepth = 0;

  /// Whether the box being decorated now is, or is inside, a link whose
  /// box reports gestures: its border box is then marked (`CssBorderBox`)
  /// so the link's hit area excludes its margins.
  bool get marksBorderBoxes => _linkHitDepth > 0;

  /// The links (`<a href>`) whose content is being built, innermost last,
  /// with their computed styles: an image inside one describes its link
  /// ([linkTextOf]) from the same style.
  final List<(dom.Element, HtmlStyle)> _openLinks = [];

  /// Runs [build], the build of the link [anchor] with [style], with the
  /// link open ([openLinkStyle]).
  T withOpenLink<T>(dom.Element anchor, HtmlStyle style, T Function() build) {
    _openLinks.add((anchor, style));
    try {
      return build();
    } finally {
      _openLinks.removeLast();
    }
  }

  /// The computed style of [anchor] while its content is built, or, for a
  /// link the anchor handler does not build (the boxes a
  /// `display:contents` link leaves in a flex container), resolved through
  /// its ancestors.
  HtmlStyle linkStyleOf(dom.Element anchor) {
    for (var i = _openLinks.length - 1; i >= 0; i--) {
      final (element, style) = _openLinks[i];
      if (identical(element, anchor)) return style;
    }
    final chain = <dom.Element>[];
    for (
      dom.Element? node = anchor;
      node != null && node.localName != 'html';
      node = node.parent
    ) {
      chain.add(node);
    }
    var style = rootStyle;
    for (final node in chain.reversed) {
      style = resolver.resolve(node, style.inheritedOnly());
    }
    return style;
  }

  final Expando<String> _linkTexts = Expando('link texts');
  final Expando<String> _linkNames = Expando('link semantics texts');

  String linkSemanticsTextOf(dom.Element anchor, HtmlStyle style) =>
      _linkNames[anchor] ??= htmlLinkText(
        anchor,
        style,
        (child, parent) => resolver.resolve(child, parent.inheritedOnly()),
        imageName: (image) => htmlImageName(image, documentOrder(image)).name,
      );

  /// The visible text of the link [anchor] with the computed [style]
  /// ([htmlLinkText]), once per build: what the link callbacks, the images
  /// inside it (`HtmlImageInfo.link`) and the message analysis report.
  String linkTextOf(dom.Element anchor, HtmlStyle style) =>
      _linkTexts[anchor] ??= htmlLinkText(
        anchor,
        style,
        (child, parent) => resolver.resolve(child, parent.inheritedOnly()),
      );

  /// Runs [build] with border boxes marked ([marksBorderBoxes]) and
  /// restores the previous state afterwards.
  T withLinkHitArea<T>(T Function() build) {
    _linkHitDepth++;
    try {
      return build();
    } finally {
      _linkHitDepth--;
    }
  }

  /// The document-scoped image resolver (it owns the inline image cache).
  HtmlImageResolver? imageResolverOverride;
  late final _documentImages = config.imageResolver.forDocument();
  HtmlImageResolver get imageResolver =>
      imageResolverOverride ?? _documentImages;

  /// The view's images: the image report of this build, the fetches the
  /// view retains and the visibility of its images. Null outside a view.
  final HtmlImageViewScope? imageScope;

  /// Records the image requests of this build for the view's
  /// `HtmlImageReport`. Null outside a view.
  HtmlImageReportRecorder? get imageRecorder => imageScope?.recorder;

  /// The provider of a CSS image [url] (a background layer, a list marker
  /// image) under the image policy, or null when it is blocked: a data URI
  /// when they are not allowed, a remote image when remote images are off.
  /// [kind] and the painting [element] describe the request to the
  /// resolver.
  ImageProvider? resolveCssImage(
    String url, {
    HtmlImageKind kind = HtmlImageKind.background,
    dom.Element? element,
  }) => resolveCssImageRequest(url, kind: kind, element: element).provider;

  /// The request a CSS image [url] painted by [element] (with the computed
  /// [style], whose fixed width and height are its declared size) makes.
  /// The dark-mode probe and the painter build it identically.
  HtmlImageRequest cssImageRequest(
    String url, {
    HtmlImageKind kind = HtmlImageKind.background,
    dom.Element? element,
    HtmlStyle? style,
  }) {
    double? fixed(CssLength? length) {
      if (style == null ||
          length == null ||
          length.isAuto ||
          length.unit == CssLengthUnit.percent) {
        return null;
      }
      final value = length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: rootStyle.resolvedFontSize,
      );
      return value != null && value.isFinite && value >= 0 ? value : null;
    }

    return HtmlImageRequest(
      src: htmlImageSourceForLoading(url),
      kind: kind,
      tag: element?.localName?.toLowerCase(),
      attributes: element == null ? const {} : attributesOf(element),
      declaredWidth: fixed(style?.width),
      declaredHeight: fixed(style?.height),
      documentBaseUri: baseUri,
    );
  }

  /// Resolves a CSS image [url] (see [cssImageRequest]). With [record], the
  /// request counts in the view's image report (the paint paths); the
  /// dark-mode probe passes false.
  HtmlImageResolution resolveCssImageRequest(
    String url, {
    HtmlImageKind kind = HtmlImageKind.background,
    dom.Element? element,
    HtmlStyle? style,
    bool record = true,
  }) {
    if (url.trimLeft().toLowerCase().startsWith('data:') &&
        !allowDataUriImages) {
      return const HtmlImageResolution.unavailable();
    }
    final request = cssImageRequest(
      url,
      kind: kind,
      element: element,
      style: style,
    );
    final resolution = imageResolver.resolveRequest(request);
    if (record) {
      imageRecorder?.record(element ?? style ?? request, request, resolution);
      // Every allowed image starts loading when the message opens.
      if (resolution.provider case final provider?) {
        imageScope?.prefetch(provider);
      }
    }
    return resolution;
  }

  final _styleElements = Expando<dom.Element>('image request elements');

  /// The element and computed style owning a background (the background's
  /// layers or legacy image, by identity); a background shared by several
  /// elements maps to [_sharedBackground].
  final _backgroundOwners = Map<Object, Object>.identity();
  static const _sharedBackground = Object();

  /// Notes that [element] was given the computed [style], so a box
  /// decorated with that style (or with a box style copied from it) can
  /// name its element in image requests.
  void noteStyleElement(HtmlStyle style, dom.Element element) {
    _styleElements[style] = element;
    final background = style.backgroundLayers ?? style.backgroundImage;
    if (background == null) return;
    final owner = _backgroundOwners[background];
    _backgroundOwners[background] =
        owner == null ||
            (owner is (dom.Element, HtmlStyle) && identical(owner.$1, element))
        ? (element, style)
        : _sharedBackground;
  }

  /// The element [style] was computed for, when known.
  dom.Element? elementOfStyle(HtmlStyle style) => _styleElements[style];

  /// The computed style a box [style] paints: [style] itself, or for a box
  /// style copied from an element's (a table's or a cell's decoration,
  /// sharing its background) that element's computed style. Image requests
  /// made for it then match the dark-mode probe's.
  HtmlStyle sourceStyleOf(HtmlStyle style) {
    if (_styleElements[style] != null) return style;
    final background = style.backgroundLayers ?? style.backgroundImage;
    final owner = background == null ? null : _backgroundOwners[background];
    return owner is (dom.Element, HtmlStyle) ? owner.$2 : style;
  }

  /// The locale of the surrounding [Localizations], used by link detection.
  late final Locale? locale = buildContext
      .findAncestorWidgetOfExactType<Localizations>()
      ?.locale;

  // --- Outputs ---

  /// Gesture recognizers created during this build (links). Disposed by the
  /// owning widget.
  final List<GestureRecognizer> recognizers = [];

  /// The widest declared fixed-pixel width resolved after responsive CSS.
  double maxDeclaredFixedWidth = 0;

  /// The style of the flex item being built: its box resolves percentage
  /// margins and padding against the flex container
  /// ([PercentPadding.fromContainingBlock]).
  HtmlStyle? flexItemStyle;

  /// Definite content height of the nearest containing block, if any.
  double? containingBlockHeight;

  /// The `-webkit-line-clamp` of the vertical `-webkit-box` whose items are
  /// being built: the text of a block item (a `<p>` in the box) is clamped
  /// like text directly in the box.
  int? lineClamp;

  /// Records a declared fixed width for the fit-to-width hint.
  void noteFixedWidth(double? px) {
    if (px != null && px.isFinite && px > maxDeclaredFixedWidth) {
      maxDeclaredFixedWidth = px;
    }
  }

  bool _readsAvailableWidth = false;

  /// Whether this build made a decision from [availableWidth].
  bool get readsAvailableWidth => _readsAvailableWidth;

  /// The logical px width the email is being laid out at. Reading it marks
  /// the build as width-dependent ([readsAvailableWidth]).
  double get availableWidth {
    _readsAvailableWidth = true;
    return resolver.availableWidth;
  }

  // --- Box nesting budget (a scoped counter) ---

  int _boxDepth = 0;

  /// How many widget-producing boxes enclose the content being built now.
  int get boxDepth => _boxDepth;

  /// Whether a box may still be created at the current nesting, within
  /// [HtmlRenderConfig.maxBoxNesting]. A refusal sets [boxNestingExceeded].
  bool get canNestBox {
    final allowed = _boxDepth < config.maxBoxNesting;
    if (!allowed) boxNestingExceeded = true;
    return allowed;
  }

  /// Whether [canNestBox] refused a box in this build: some boxes were
  /// rendered flat (`HtmlContentLimit.boxNesting`).
  bool boxNestingExceeded = false;

  /// Runs [build] one box level deeper and restores the level afterwards.
  T nestBox<T>(T Function() build) {
    _boxDepth++;
    try {
      return build();
    } finally {
      _boxDepth--;
    }
  }

  // --- Modules ---

  /// Recursion over the DOM and dispatch to handlers or display types.
  late final TreeWalk walk = TreeWalk(this);

  /// Render contexts for elements and their descendants.
  late final ContextFactory contexts = ContextFactory(this);

  /// Block boxes and the vertical flow of a block's children.
  late final BlockFlow blocks = BlockFlow(this);

  /// Text runs, inline elements and inline-blocks.
  late final InlineFlow inline = InlineFlow(this);

  /// Auto-detected links and link recognizers.
  late final AutoLinks links = AutoLinks(this);

  /// Box decoration (margin, padding, border, background, sizing).
  late final BoxDecorator boxes = BoxDecorator(this);

  /// `display:flex` containers.
  late final FlexLayout flex = FlexLayout(this);

  /// `display:grid` containers with explicit column tracks.
  late final GridLayout grids = GridLayout(this);

  /// Anonymous `display:table` / `table-cell` rows.
  late final CssTableLayout cssTables = CssTableLayout(this);

  /// Floats and percent/legacy float columns.
  late final FloatLayout floats = FloatLayout(this);

  /// Relatively and absolutely positioned boxes.
  late final PositionedLayout positions = PositionedLayout(this);

  /// Per-element facts about subtrees and ancestors, computed once.
  late final SubtreeFacts facts = SubtreeFacts(this);

  /// Quoted sections folded behind toggles (`HtmlRenderConfig.quotedText`);
  /// null when nothing folds (no view's fold host, or no `quotedText`).
  late final QuoteFolds? quotes =
      owner.quoteFolds == null || config.quotedText == null
      ? null
      : QuoteFolds(this);
}

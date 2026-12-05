/// Splitting a message into chunks a sliver builds one at a time.
///
/// The plan holds only DOM ranges and frame contexts, no widgets. A
/// *frame* is the body, or a block container in normal flow built by the
/// generic block path, whose box can be cut horizontally without changing
/// what it paints: a solid background, solid side borders and paddings that
/// wrap every chunk inside it, its top edge on its first chunk and its
/// bottom edge on its last. A frame's children are ignorable nodes,
/// block-level elements and runs of inline-level content; each run of
/// inline content and each block child is a *leaf*, and a block child that
/// is itself a frame with at least two significant children is expanded.
///
/// A chunk is built exactly as the whole message would build that leaf:
/// the same nodes, the same inherited style and box nesting, flowed with
/// the frame's style (a run after a block does not get the frame's
/// `text-indent`), inside its frames' boxes, after its leading gap: the
/// collapsed margins between it and the leaf before it, computed with the
/// margin rules of `block_flow.dart` and `margin_collapse.dart` from the
/// margins the neighbouring leaves report (building them as widgets only
/// when needed).
///
/// Messages with floats or positioned boxes, a selector budget that ran
/// out, an overflow strategy other than clip, fallback gutters, negative
/// margins, or a body that is not a frame are one chunk built by
/// `TreeWalk.buildRoot`.
library;

import 'package:flutter/foundation.dart' show internal, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../accessibility/semantics_annotator.dart';
import '../../config/html_image_request.dart' show HtmlImageKind;
import '../../config/html_image_resolver.dart' show HtmlImageResolver;
import '../../config/html_render_config.dart';
import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../../css/css_background_values.dart' show CssBackgroundBox;
import '../css_background.dart' show cssColorClip, cssPaintLayers;
import '../css_border_radius.dart' show cssBorderRadius;
import '../html_build_result.dart';
import '../html_render_context.dart';
import '../layout/block_column.dart';
import '../layout/chunk_fill.dart';
import 'build_session.dart';
import 'float_layout.dart' show FlowFloats;
import 'fragment_registry.dart';
import 'inline_flow.dart' show joinMixedInlineBlocks;
import 'margin_collapse.dart';
import 'paragraph_builder.dart' show ParagraphAssembler;
import 'predicates.dart';

/// Why a message is built as one chunk.
@internal
enum HtmlSingleChunkReason {
  /// The overflow strategy is not `clip`.
  overflow,

  /// The body (or the root element) is hidden or not a frame.
  notAFrame,

  /// A float switches the build to float flows.
  floats,

  /// A positioned box switches the build to float flows.
  positioned,

  /// A negative margin may move a box over the one before it.
  negativeMargin,

  /// The selector budget ran out while completing the cascade.
  selectorBudget,

  /// Fewer than two leaves.
  tooSmall,
}

/// A frame of a [HtmlRootChunkPlan]: the body or an expanded block
/// container. Internal.
@internal
final class HtmlChunkFrame {
  HtmlChunkFrame._(
    this.element,
    this.style,
    this.context,
    this.parent, {
    required this.isBody,
    required this.shares,
    required this.rootFontSize,
  }) : depth = parent == null ? 0 : parent.depth + 1,
       boxed = !isBareBox(style),
       own = ownMarginsOf(style, rootFontSize);

  /// The frame's element.
  final dom.Element element;

  /// Its computed style.
  final HtmlStyle style;

  /// Its render context (its children inherit `context.childInherited`).
  final HtmlRenderContext context;

  /// The frame around it; null for the body.
  final HtmlChunkFrame? parent;

  /// Whether this is the body (whose margins are drawn as `buildRoot` draws
  /// them).
  final bool isBody;

  /// Whether its content shares its formatting context (margins may pass
  /// its edges).
  final bool shares;

  /// The root font size, for margin percentages through its edges.
  final double rootFontSize;

  /// Frames around it.
  final int depth;

  /// Whether building its children nests a box level.
  final bool boxed;

  /// Its own vertical margins.
  final HtmlBlockMargins own;

  /// Its items: leaf indexes ([int]) and child frames, in order.
  final List<Object> items = [];

  /// The first and last chunk inside it.
  int firstChunk = -1;

  /// See [firstChunk].
  int lastChunk = -1;

  /// The frames from the body down to this one.
  late final List<HtmlChunkFrame> path = [...?parent?.path, this];

  bool get _passTop => shares && passesTopMargin(style);

  bool get _passBottomIfFilled => shares && passesBottomMargin(style);

  HtmlCollapsedMargin _out(HtmlCollapsedMargin margin) =>
      throughBox(margin, style, rootFontSize);
}

/// One chunk: a run of [nodes] (children of [frame]'s element) built and
/// flowed together. Internal.
@internal
final class HtmlChunkLeaf {
  HtmlChunkLeaf._(this.frame, this.nodes, {required this.afterContent});

  /// The deepest frame around the leaf.
  final HtmlChunkFrame frame;

  /// The DOM nodes of the leaf, in order.
  final List<dom.Node> nodes;

  /// Whether an item of [frame] comes before it (its paragraphs do not
  /// start the frame's first line).
  final bool afterContent;

  /// A rough size of the leaf's content, for extent estimates: characters
  /// of text, plus a few for each element.
  late final int weight = () {
    var weight = 0;
    final pending = <dom.Node>[...nodes];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node is dom.Text) {
        weight += node.data.trim().length;
      } else if (node is dom.Element) {
        weight += node.localName == 'img' ? 200 : 8;
        pending.addAll(node.nodes);
      }
    }
    return weight;
  }();
}

/// The chunks of one message in one build session. Internal.
@internal
final class HtmlRootChunkPlan {
  HtmlRootChunkPlan._(this.leaves, this.body, this.reason);

  /// A plan that builds the whole message as one chunk.
  HtmlRootChunkPlan.single(HtmlSingleChunkReason reason)
    : this._(const [], null, reason);

  /// The chunks; empty for a single-chunk plan.
  final List<HtmlChunkLeaf> leaves;

  /// The body frame; null for a single-chunk plan.
  final HtmlChunkFrame? body;

  /// Why the message is one chunk; null when it is split.
  final HtmlSingleChunkReason? reason;

  /// Whether the message is split.
  bool get chunked => reason == null;

  /// The number of chunks.
  int get length => chunked ? leaves.length : 1;

  /// The chunk that holds [node], or null when it is not rendered (hidden,
  /// outside the body).
  ///
  /// A frame's own element (or a node between its leaves) maps to the
  /// frame's first chunk.
  int? chunkIndexOf(dom.Node node) {
    if (!chunked) return 0;
    final chunks = _chunkByNode;
    for (dom.Node? current = node; current != null; current = current.parent) {
      final index = chunks[current];
      if (index != null) return index;
    }
    return null;
  }

  /// The leaves' top nodes and the frames' elements, with their chunks.
  late final Map<dom.Node, int> _chunkByNode = () {
    final chunks = Map<dom.Node, int>.identity();
    for (var i = 0; i < leaves.length; i++) {
      for (final node in leaves[i].nodes) {
        chunks[node] = i;
      }
    }
    final pending = <HtmlChunkFrame>[?body];
    while (pending.isNotEmpty) {
      final frame = pending.removeLast();
      if (frame.firstChunk >= 0) {
        chunks.putIfAbsent(frame.element, () => frame.firstChunk);
      }
      pending.addAll(frame.items.whereType<HtmlChunkFrame>());
    }
    return chunks;
  }();

  /// The deepest nesting of frames the planner expands.
  static const int maxFrameDepth = 16;

  /// Plans [body] in [session]. [budgetExhausted] says the cascade could
  /// not be completed within the selector budget.
  static HtmlRootChunkPlan plan(
    BuildSession session,
    dom.Element body, {
    bool budgetExhausted = false,
  }) {
    final config = session.config;
    if (budgetExhausted) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.selectorBudget);
    }
    final resolver = session.resolver;
    final parentStyle = resolver.documentParentStyle(body);
    if (parentStyle.display == CssDisplay.none) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.notAFrame);
    }
    final style = resolver.resolve(body, parentStyle.inheritedOnly());
    if (style.display == CssDisplay.none) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.notAFrame);
    }
    // Fragment links and quoted sections need a root even in a one-piece plan.
    session.documentRoot ??= body;
    session.quotes?.publishPlan();
    if (config.overflow != HtmlOverflowStrategy.clip) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.overflow);
    }
    final facts = session.facts.of(body, style);
    if (facts.hasFloat) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.floats);
    }
    if (facts.hasPositioned) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.positioned);
    }
    final planner = _Planner(session);
    if (planner.hasNegativeMargin(body, style)) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.negativeMargin);
    }
    if (!planner.isFrame(body, style, isBody: true)) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.notAFrame);
    }
    final frame = HtmlChunkFrame._(
      body,
      style,
      session.contexts.withStyle(body, style),
      null,
      isBody: true,
      shares: !session.blocks.establishesFormattingContext(body),
      rootFontSize: session.rootStyle.resolvedFontSize,
    );
    if (!planner.expand(frame)) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.notAFrame);
    }
    final leaves = <HtmlChunkLeaf>[];
    planner.number(frame, leaves);
    if (leaves.length < 2) {
      return HtmlRootChunkPlan.single(HtmlSingleChunkReason.tooSmall);
    }
    return HtmlRootChunkPlan._(leaves, frame, null);
  }
}

/// A frame child while planning: a run of nodes or a child frame.
sealed class _Item {}

class _Run extends _Item {
  _Run(this.nodes, {this.element, this.style, this.fold = false});
  final List<dom.Node> nodes;

  /// The block-level element of the run (with [style]); null for a run of
  /// inline content.
  final dom.Element? element;
  final HtmlStyle? style;
  final bool fold;

  bool get block => element != null;
}

class _Sub extends _Item {
  _Sub(this.frame);
  final HtmlChunkFrame frame;
}

class _Planner {
  _Planner(this.session);

  final BuildSession session;

  /// Whether a box of [element]'s rendered subtree (computed [style]) has a
  /// negative vertical margin.
  bool hasNegativeMargin(dom.Element element, HtmlStyle style) {
    final resolver = session.resolver;
    final rootFontSize = session.rootStyle.resolvedFontSize;
    bool negative(CssLength? length, HtmlStyle style) {
      if (length == null || length.isAuto) return false;
      if (length.hasPercentage) return length.value < 0;
      final px = length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: rootFontSize,
        fallback: 0,
      );
      return px != null && px < 0;
    }

    final pending = <(dom.Element, HtmlStyle)>[(element, style)];
    while (pending.isNotEmpty) {
      final (current, currentStyle) = pending.removeLast();
      if (currentStyle.display == CssDisplay.none) continue;
      final margin = currentStyle.margin;
      if (negative(margin?.top, currentStyle) ||
          negative(margin?.bottom, currentStyle)) {
        return true;
      }
      final inherited = currentStyle.inheritedOnly();
      for (final child in current.children) {
        pending.add((child, resolver.resolve(child, inherited)));
      }
    }
    return false;
  }

  /// Whether [element] (computed [style]) is a frame: a block container in
  /// normal flow, built by the generic block path, whose box can be cut
  /// between its children.
  bool isFrame(dom.Element element, HtmlStyle style, {bool isBody = false}) {
    final tag = (element.localName ?? '').toLowerCase();
    // The body is a block whatever its display (`TreeWalk.buildRoot`).
    final block =
        style.display == CssDisplay.block || (isBody && style.display == null);
    if (!block || style.float != null) return false;
    const headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
    if (headings.contains(tag)) return false;
    if (!isBody && htmlOwnSemanticsContainer(element, session.config)) {
      return false;
    }
    if (!isBody && session.registry.handlerFor(element) != null) return false;
    if (isBody && session.registry.customHandlerFor(element) != null) {
      return false;
    }
    final declarations = session.resolver.computedDeclarationsFor(element);
    final display = session.owner.displayKeywordFor(element);
    if (display != null && display != 'block' && display != 'flow-root') {
      return false;
    }
    if (session.blocks.establishesFormattingContext(element) &&
        display != 'flow-root') {
      return false;
    }
    bool visible(String property) {
      final value = declarations[property]?.trim().toLowerCase();
      return value == null || value == 'visible';
    }

    if (style.overflowHidden == true ||
        !visible('overflow') ||
        !visible('overflow-x') ||
        !visible('overflow-y')) {
      return false;
    }
    for (final property in const [
      'width',
      'min-width',
      'max-width',
      'height',
      'min-height',
      'max-height',
    ]) {
      if (declarations[property]?.toLowerCase().contains('content') ?? false) {
        return false;
      }
    }
    final opacity = style.opacity;
    if (opacity != null && opacity != 1) return false;
    bool autoLength(CssLength? length) =>
        length == null || length.isAuto || length.value == 0;
    if (!autoLength(style.height) ||
        !autoLength(style.minHeight) ||
        style.maxHeight != null && !style.maxHeight!.isAuto) {
      return false;
    }
    if ((style.borderRadius ?? 0) != 0 ||
        (style.borderRadiusPercent ?? 0) != 0 ||
        (style.borderRadiusGeometry != null &&
            style.borderRadiusGeometry != BorderRadius.zero)) {
      return false;
    }
    if (style.boxShadows?.isNotEmpty ?? false) return false;
    if (style.outline?.isVisible ?? false) return false;
    if (style.backgroundImage != null) return false;
    if (style.backgroundLayers?.images?.any((image) => image != null) ??
        false) {
      return false;
    }
    bool solid(CssBorderSide? side) =>
        side == null ||
        side.width <= 0 ||
        side.style.isNone ||
        side.style == CssBorderStyle.solid;
    final borders = style.borders;
    if (!solid(borders?.top) ||
        !solid(borders?.right) ||
        !solid(borders?.bottom) ||
        !solid(borders?.left)) {
      return false;
    }
    if (style.flexbox?.lineClamp != null) return false;
    if (style.isFlexContainer) return false;
    return true;
  }

  /// Fills [frame]'s items. Returns false when its children cannot be
  /// split (table parts or `display: contents` among them).
  bool expand(HtmlChunkFrame frame) {
    final resolver = session.resolver;
    final inherited = frame.context.childInherited;
    final items = <_Item>[];
    var inline = <dom.Node>[];
    var ignorable = <dom.Node>[];
    void closeInline() {
      if (inline.isEmpty) return;
      items.add(_Run(inline));
      inline = <dom.Node>[];
    }

    for (final node in frame.element.nodes) {
      final fold = session.quotes?.plannedMembersOf(node);
      if (fold != null) {
        if (identical(fold.first, node)) {
          closeInline();
          items.add(_Run([...ignorable, ...fold], fold: true));
          ignorable = <dom.Node>[];
        }
        continue;
      }
      if (node is dom.Element) {
        final style = resolver.resolve(node, inherited);
        final display = style.display;
        if (display == CssDisplay.none) {
          (inline.isEmpty ? ignorable : inline).add(node);
          continue;
        }
        switch (display) {
          case CssDisplay.contents ||
              CssDisplay.tableCell ||
              CssDisplay.tableRow ||
              CssDisplay.tableRowGroup:
            return false;
          case CssDisplay.block ||
              CssDisplay.listItem ||
              CssDisplay.table ||
              CssDisplay.flex:
            closeInline();
            items.add(_Run([...ignorable, node], element: node, style: style));
            ignorable = <dom.Node>[];
          default:
            if (inline.isEmpty) {
              inline.addAll(ignorable);
              ignorable = <dom.Node>[];
            }
            inline.add(node);
        }
      } else if (node is dom.Text && !isCollapsibleWhitespaceOnly(node.text)) {
        if (inline.isEmpty) {
          inline.addAll(ignorable);
          ignorable = <dom.Node>[];
        }
        inline.add(node);
      } else {
        (inline.isEmpty ? ignorable : inline).add(node);
      }
    }
    closeInline();
    if (ignorable.isNotEmpty) {
      if (items.isEmpty) return false;
      final last = items.last;
      if (last is _Run) last.nodes.addAll(ignorable);
    }
    if (items.isEmpty) return false;

    // Expand the block children that are frames themselves.
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! _Run || !item.block) continue;
      final element = item.element!;
      final style = item.style!;
      if (frame.depth + 1 >= HtmlRootChunkPlan.maxFrameDepth ||
          frame.depth + 2 >= session.config.maxBoxNesting ||
          !isFrame(element, style)) {
        continue;
      }
      final significant = element.nodes.where(_significant).length;
      if (significant < 2) continue;
      final child = HtmlChunkFrame._(
        element,
        style,
        session.contexts.withStyle(element, style),
        frame,
        isBody: false,
        shares: !session.blocks.establishesFormattingContext(element),
        rootFontSize: frame.rootFontSize,
      );
      if (!expand(child) || child.items.length < 2) continue;
      // The white space, comments and hidden elements around the frame
      // build nothing: they go to the run before it (or are left out).
      final around = [
        for (final node in item.nodes)
          if (!identical(node, element)) node,
      ];
      if (around.isNotEmpty && i > 0) {
        final previous = items[i - 1];
        if (previous is _Run) previous.nodes.addAll(around);
      }
      items[i] = _Sub(child);
    }
    _mergeUnsafeBoundaries(items);
    for (final item in items) {
      frame.items.add(switch (item) {
        _Run() => item,
        _Sub(:final frame) => frame,
      });
    }
    return true;
  }

  static bool _significant(dom.Node node) =>
      node is dom.Element ||
      (node is dom.Text && !isCollapsibleWhitespaceOnly(node.text));

  /// Merges the runs whose boundary is not safe: a box that paints outside
  /// itself (a shadow or an outline) or has a fixed height on either side.
  /// A child frame next to such a run is built as one leaf instead.
  void _mergeUnsafeBoundaries(List<_Item> items) {
    bool unsafe(_Item item) {
      if (item is! _Run || !item.block) return false;
      final style = item.style!;
      return (style.boxShadows?.isNotEmpty ?? false) ||
          (style.outline?.isVisible ?? false) ||
          (style.height != null &&
              !style.height!.isAuto &&
              style.height!.value != 0);
    }

    var i = 0;
    while (i + 1 < items.length) {
      final a = items[i];
      final b = items[i + 1];
      if ((a is _Run && a.fold) ||
          (b is _Run && b.fold) ||
          (!unsafe(a) && !unsafe(b))) {
        i++;
        continue;
      }
      List<dom.Node> nodesOf(_Item item) => switch (item) {
        _Run(:final nodes) => nodes,
        _Sub(:final frame) => [frame.element],
      };
      items[i] = _Run(
        [...nodesOf(a), ...nodesOf(b)],
        element: switch (b) {
          _Run(:final element) => element,
          _Sub(:final frame) => frame.element,
        },
        style: switch (b) {
          _Run(:final style) => style,
          _Sub(:final frame) => frame.style,
        },
      );
      items.removeAt(i + 1);
    }
  }

  /// Numbers the leaves of [frame] in document order.
  void number(HtmlChunkFrame frame, List<HtmlChunkLeaf> leaves) {
    frame.firstChunk = leaves.length;
    final items = List.of(frame.items);
    frame.items.clear();
    for (var k = 0; k < items.length; k++) {
      final item = items[k];
      if (item is HtmlChunkFrame) {
        number(item, leaves);
        frame.items.add(item);
      } else if (item is _Run) {
        frame.items.add(leaves.length);
        leaves.add(HtmlChunkLeaf._(frame, item.nodes, afterContent: k > 0));
      }
    }
    frame.lastChunk = leaves.length - 1;
  }
}

// --- Building chunks ---

/// The margins an item reports to the flow of its frame: one margin that
/// collapses through it, or a top and a bottom margin around its content.
typedef _ItemMargins = ({
  bool through,
  HtmlCollapsedMargin top,
  HtmlCollapsedMargin bottom,
});

/// What a leaf's build left: its widgets (null once released) and the
/// margins of its run, which survive the release.
final class _LeafState {
  List<Widget>? children;
  HtmlFragmentRegistry? fragments;
  List<GestureRecognizer> recognizers = const [];
  bool measured = false;
  bool empty = false;
  HtmlCollapsedMargin leading = HtmlCollapsedMargin.zero;
  HtmlCollapsedMargin trailing = HtmlCollapsedMargin.zero;
}

/// Builds the chunks of a [HtmlRootChunkPlan] in one build session, on
/// demand and in any order. Internal.
@internal
class HtmlRootChunkBuilder {
  /// A builder of [plan]'s chunks in [session].
  HtmlRootChunkBuilder(this.plan, this.session)
    : _leaves = List.generate(plan.leaves.length, (_) => _LeafState());

  /// The plan.
  final HtmlRootChunkPlan plan;

  /// The build session.
  final BuildSession session;

  final List<_LeafState> _leaves;

  /// Called after a leaf was built (its widgets made), with its index.
  void Function(int index)? onLeafBuilt;

  /// The leaves built so far (counting rebuilds after a release).
  int leafBuilds = 0;

  /// Whether leaf [index]'s widgets are held.
  bool isBuilt(int index) => _leaves[index].children != null;

  HtmlFragmentRegistry? fragmentsOf(int index) => _leaves[index].fragments;

  /// Releases leaf [index]'s widgets (keeping its margins) and returns its
  /// link recognizers, which the caller disposes.
  List<GestureRecognizer> release(int index) {
    final state = _leaves[index];
    final recognizers = state.recognizers;
    state
      ..children = null
      ..fragments = null
      ..recognizers = const [];
    return recognizers;
  }

  /// The link recognizers of every built leaf.
  Iterable<GestureRecognizer> get recognizers =>
      _leaves.expand((state) => state.recognizers);

  _LeafState _ensureLeaf(int index) {
    final state = _leaves[index];
    if (state.children != null) return state;
    final leaf = plan.leaves[index];
    final path = leaf.frame.path;
    final before = session.recognizers.length;
    List<HtmlBuildResult> nest(int level) {
      final frame = path[level];
      List<HtmlBuildResult> inner() => level == path.length - 1
          ? session.walk.buildNodes(leaf.nodes, frame.context.childInherited)
          : nest(level + 1);
      return frame.boxed && session.canNestBox
          ? session.nestBox(inner)
          : inner();
    }

    final documentFragments = session.fragmentTargets;
    final fragments = documentFragments?.forChunk();
    session.fragmentTargets = fragments;
    try {
      final flowed = _flow(
        nest(0),
        leaf.frame.style,
        afterContent: leaf.afterContent,
      );
      fragments?.finish(_column(flowed.children));
      state
        ..children = flowed.children
        ..fragments = fragments
        ..measured = true
        ..empty = flowed.run.isEmpty
        ..leading = flowed.run.leading
        ..trailing = flowed.run.trailing;
    } finally {
      session.fragmentTargets = documentFragments;
      // The recognizers belong to the leaf, not to the session's list.
      final created = session.recognizers.sublist(before);
      session.recognizers.removeRange(before, session.recognizers.length);
      state.recognizers = created;
    }
    leafBuilds++;
    onLeafBuilt?.call(index);
    return state;
  }

  /// `BlockFlow.flowContent` without floats, for a leaf: its paragraphs
  /// after a block of the frame do not start the frame's first line.
  ({List<Widget> children, MarginRun run}) _flow(
    List<HtmlBuildResult> results,
    HtmlStyle containerStyle, {
    required bool afterContent,
  }) {
    final out = FlowFloats(containerStyle);
    final paragraphs = ParagraphAssembler(
      session,
      containerStyle,
      textWidthBasis: TextWidthBasis.parent,
    );
    if (afterContent) paragraphs.noteBlock();
    final margins = MarginRun();
    final buffer = <InlineResult>[];

    void space(HtmlCollapsedMargin gap) {
      if (gap.dependsOnWidth || gap.size < 0) {
        out.add(CssMarginGap(gap));
      } else if (gap.size > 0) {
        out.add(SizedBox(height: gap.size));
      }
    }

    void placeContent() {
      space(margins.place());
      margins.after();
    }

    void placeBlock(BlockResult block) {
      final m = block.margins;
      if (m.collapsesThrough) {
        margins.through(m.top);
      } else {
        space(margins.place(m.top));
        margins.after(m.bottom);
      }
      out.add(block.box);
    }

    bool empty(InlineResult result) =>
        result.isWhitespaceOnly || !hasInlineContent(result.span);

    void flushInline() {
      final paragraph = paragraphs.build(buffer);
      if (paragraph != null) {
        placeContent();
        out.add(paragraph);
      }
      buffer.clear();
    }

    void flushColumns() {
      if (out.hasColumns) placeContent();
      out.flushColumns();
    }

    for (final result in joinMixedInlineBlocks(results)) {
      switch (result) {
        case InlineResult():
          if (empty(result) && out.hasColumns && buffer.isEmpty) break;
          flushColumns();
          buffer.add(result);
        case ColumnResult():
          flushInline();
          paragraphs.noteBlock();
          placeContent();
          out.addColumn(result);
        case FloatResult():
          break;
        case BlockResult():
          flushInline();
          flushColumns();
          paragraphs.noteBlock();
          placeBlock(result);
      }
    }
    flushInline();
    flushColumns();
    return (children: out.children, run: margins);
  }

  // --- Margins ---

  _ItemMargins _leafMargins(int index) {
    final state = _leaves[index].measured ? _leaves[index] : _ensureLeaf(index);
    return state.empty
        ? (through: true, top: state.leading, bottom: state.leading)
        : (through: false, top: state.leading, bottom: state.trailing);
  }

  _ItemMargins _margins(Object item) => switch (item) {
    final int index => _leafMargins(index),
    final HtmlChunkFrame frame => _frameMargins(frame),
    _ => throw StateError('not an item'),
  };

  /// The leading margin of [frame]'s run and whether the run is empty
  /// (every item collapses through).
  (HtmlCollapsedMargin, bool) _frameLeading(HtmlChunkFrame frame) {
    var acc = HtmlCollapsedMargin.zero;
    for (final item in frame.items) {
      final m = _margins(item);
      if (m.through) {
        acc = acc.collapseWith(m.top);
      } else {
        return (acc.collapseWith(m.top), false);
      }
    }
    return (acc, true);
  }

  /// The trailing margin of [frame]'s run, or null when the run is empty.
  HtmlCollapsedMargin? _frameTrailing(HtmlChunkFrame frame) {
    var acc = HtmlCollapsedMargin.zero;
    for (final item in frame.items.reversed) {
      final m = _margins(item);
      if (m.through) {
        acc = acc.collapseWith(m.bottom);
      } else {
        return m.bottom.collapseWith(acc);
      }
    }
    return null;
  }

  /// The margins [frame]'s block reports to its parent's flow, as
  /// `BlockFlow.flowBlock` computes them.
  _ItemMargins _frameMargins(HtmlChunkFrame frame) {
    final trailing = _frameTrailing(frame);
    final own = frame.own;
    if (trailing == null) {
      final (leading, _) = _frameLeading(frame);
      if (frame.shares && canCollapseThrough(frame.style)) {
        final margin = own.top
            .collapseWith(own.bottom)
            .collapseWith(frame._out(leading));
        return (through: true, top: margin, bottom: margin);
      }
      final passTop = frame._passTop;
      return (
        through: false,
        top: passTop ? own.top.collapseWith(frame._out(leading)) : own.top,
        bottom: own.bottom,
      );
    }
    final (leading, _) = _frameLeading(frame);
    return (
      through: false,
      top: frame._passTop ? own.top.collapseWith(frame._out(leading)) : own.top,
      bottom: frame._passBottomIfFilled
          ? own.bottom.collapseWith(frame._out(trailing))
          : own.bottom,
    );
  }

  /// The collapsed margin placed before chunk [index] in the flow of the
  /// deepest frame it shares with chunk `index - 1`; null when there is
  /// none (it is that frame's first placement, or it collapses through).
  HtmlCollapsedMargin? gapBefore(int index) {
    if (index == 0) return null;
    final path = plan.leaves[index].frame.path;
    final previous = plan.leaves[index - 1].frame.path;
    var c = 0;
    while (c + 1 < path.length &&
        c + 1 < previous.length &&
        identical(path[c + 1], previous[c + 1])) {
      c++;
    }
    final common = path[c];
    final Object y = c + 1 < path.length ? path[c + 1] : index;
    final my = _margins(y);
    if (my.through) return null;
    var acc = my.top;
    final at = common.items.indexOf(y);
    for (var k = at - 1; k >= 0; k--) {
      final m = _margins(common.items[k]);
      if (m.through) {
        acc = acc.collapseWith(m.top);
      } else {
        return m.bottom.collapseWith(acc);
      }
    }
    return null;
  }

  // --- Widgets ---

  static Widget _column(List<Widget> children) {
    if (children.length == 1) return children.single;
    if (children.any((child) => child is CssMarginGap)) {
      return CssBlockColumn(children: children);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  static Widget? _gap(HtmlCollapsedMargin margin, {bool allowNegative = true}) {
    if (margin.isZero) return null;
    if (margin.dependsOnWidth || margin.size < 0) {
      return CssMarginGap(margin, allowNegative: allowNegative);
    }
    return margin.size > 0 ? SizedBox(height: margin.size) : null;
  }

  /// [style] without its top edge (border and padding) unless [top], and
  /// without its bottom edge unless [bottom].
  /// The background colour of a frame box with [style] that the chunk list
  /// paints for its chunks ([HtmlChunkFill]): a plain colour on its border
  /// box, square, without images, gradients, shadows or opacity, and
  /// fixed padding. Null when the box's decoration paints it.
  static Color? _sharedFill(HtmlStyle style) {
    final color = style.backgroundColor;
    if (color == null || color.a == 0 || style.visibilityHidden == true) {
      return null;
    }
    if ((style.opacity ?? 1) < 1) return null;
    if (style.backgroundImage != null ||
        (style.backgroundLayers?.images?.any((image) => image != null) ??
            false) ||
        (style.boxShadows?.isNotEmpty ?? false) ||
        cssColorClip(style) != CssBackgroundBox.borderBox) {
      return null;
    }
    final radius = cssBorderRadius(style);
    if (radius != null && radius != BorderRadius.zero) return null;
    return _fixedInsets(style) ? color : null;
  }

  static bool _fixedInsets(HtmlStyle style) {
    final padding = style.padding;
    return [padding?.top, padding?.right, padding?.bottom, padding?.left].every(
      (side) =>
          side == null || (side.unit != CssLengthUnit.percent && !side.isCalc),
    );
  }

  static Border? _sharedBorder(HtmlStyle style) {
    if (style.visibilityHidden == true || !_fixedInsets(style)) return null;
    final border = style.borders?.toBorder();
    if (border == null ||
        [border.top, border.right, border.bottom, border.left].every(
          (side) => side.style == BorderStyle.none || side.color.a == 0,
        )) {
      return null;
    }
    return border;
  }

  static CssBorders _invisibleBorders(CssBorders borders) {
    CssBorderSide? invisible(CssBorderSide? side) => side == null
        ? null
        : CssBorderSide(
            width: side.width,
            style: side.style,
            hairline: side.hairline,
            color: const Color(0x00000000),
          );
    return CssBorders(
      top: invisible(borders.top),
      right: invisible(borders.right),
      bottom: invisible(borders.bottom),
      left: invisible(borders.left),
    );
  }

  /// The padding and borders of a box with [style] around its content.
  EdgeInsets _contentInsets(HtmlStyle style) {
    final padding =
        style.padding?.resolve(
          fontSize: style.resolvedFontSize,
          rootFontSize: session.rootStyle.resolvedFontSize,
        ) ??
        EdgeInsets.zero;
    double border(CssBorderSide? side) =>
        side == null || side.style.isNone || side.width <= 0 ? 0 : side.width;
    final borders = style.borders;
    return EdgeInsets.fromLTRB(
      padding.left.clamp(0, double.infinity) + border(borders?.left),
      padding.top.clamp(0, double.infinity) + border(borders?.top),
      padding.right.clamp(0, double.infinity) + border(borders?.right),
      padding.bottom.clamp(0, double.infinity) + border(borders?.bottom),
    );
  }

  static HtmlStyle _cut(
    HtmlStyle style, {
    required bool top,
    required bool bottom,
  }) {
    if (top && bottom) return style;
    bool drawn(CssBorderSide? side) =>
        side != null && side.width > 0 && !side.style.isNone;
    bool spaced(CssLength? length) => length != null && length.value != 0;
    final padding = style.padding;
    final borders = style.borders;
    final cutTop = !top && (spaced(padding?.top) || drawn(borders?.top));
    final cutBottom =
        !bottom && (spaced(padding?.bottom) || drawn(borders?.bottom));
    if (!cutTop && !cutBottom) return style;
    const none = CssBorderSide(
      width: 0,
      color: Color(0x00000000),
      style: CssBorderStyle.none,
    );
    // Only the edges the box has are removed: a box without borders keeps
    // none (no decoration is added).
    return style.merge(
      HtmlStyle(
        padding: padding == null
            ? null
            : CssEdges(
                top: cutTop && spaced(padding.top) ? CssLength.zero : null,
                bottom: cutBottom && spaced(padding.bottom)
                    ? CssLength.zero
                    : null,
              ),
        borders: borders == null
            ? null
            : CssBorders(
                top: cutTop && drawn(borders.top) ? none : null,
                bottom: cutBottom && drawn(borders.bottom) ? none : null,
              ),
      ),
    );
  }

  /// The number of chunk widgets built.
  int chunkBuilds = 0;

  /// The widget of chunk [index]: its leaf inside its frames' boxes, after
  /// its leading gap, with the edges of the frames it opens and closes.
  Widget buildChunk(int index) {
    chunkBuilds++;
    final leaf = plan.leaves[index];
    final path = leaf.frame.path;
    final state = _ensureLeaf(index);
    final last = plan.leaves.length - 1;
    // The deepest frame shared with the chunk before.
    var c = 0;
    if (index > 0) {
      final previous = plan.leaves[index - 1].frame.path;
      while (c + 1 < path.length &&
          c + 1 < previous.length &&
          identical(path[c + 1], previous[c + 1])) {
        c++;
      }
    }
    final gap = gapBefore(index);
    Widget content = _column(
      state.children!.isEmpty ? const [SizedBox.shrink()] : state.children!,
    );
    for (var m = path.length - 1; m >= 0; m--) {
      final frame = path[m];
      final opens = frame.firstChunk == index;
      final closes = frame.lastChunk == index;
      final parts = <Widget>[];
      if (index > 0 && m == c) {
        final space = gap == null ? null : _gap(gap);
        if (space != null) parts.add(space);
      }
      HtmlCollapsedMargin insideTop = HtmlCollapsedMargin.zero;
      HtmlCollapsedMargin insideBottom = HtmlCollapsedMargin.zero;
      HtmlCollapsedMargin outsideTop = HtmlCollapsedMargin.zero;
      HtmlCollapsedMargin outsideBottom = HtmlCollapsedMargin.zero;
      if (opens || closes) {
        final (leading, empty) = _frameLeading(frame);
        final trailing = empty ? leading : _frameTrailing(frame)!;
        final own = frame.own;
        if (frame.isBody) {
          // `TreeWalk.buildRoot`: the margins that pass the body's edges
          // are drawn inside its box, the others outside.
          if (frame.shares && empty && canCollapseThrough(frame.style)) {
            if (opens) {
              insideTop = own.top
                  .collapseWith(own.bottom)
                  .collapseWith(frame._out(leading));
            }
          } else {
            final passTop = frame._passTop;
            final passBottom = frame._passBottomIfFilled && !(empty && passTop);
            if (opens) {
              insideTop = passTop
                  ? own.top.collapseWith(frame._out(leading))
                  : (empty && passBottom ? HtmlCollapsedMargin.zero : leading);
              outsideTop = passTop ? HtmlCollapsedMargin.zero : own.top;
            }
            if (closes) {
              insideBottom = passBottom
                  ? own.bottom.collapseWith(frame._out(trailing))
                  : (empty ? HtmlCollapsedMargin.zero : trailing);
              outsideBottom = passBottom
                  ? HtmlCollapsedMargin.zero
                  : own.bottom;
            }
          }
        } else if (!(frame.shares &&
            empty &&
            canCollapseThrough(frame.style))) {
          final passTop = frame._passTop;
          final passBottom = frame._passBottomIfFilled && !(empty && passTop);
          if (empty) {
            // An empty run is one margin, drawn when neither edge lets
            // it through.
            if (opens && !passTop && !passBottom) insideTop = leading;
          } else {
            if (opens && !passTop) insideTop = leading;
            if (closes && !passBottom) insideBottom = trailing;
          }
        }
      }
      if (frame.isBody) {
        // The body's inside margins never move content up (as
        // `withVerticalMargins` draws them).
        final top = _gap(insideTop, allowNegative: false);
        final bottom = _gap(insideBottom, allowNegative: false);
        content = _column([...parts, ?top, content, ?bottom]);
      } else {
        final top = _gap(insideTop);
        final bottom = _gap(insideBottom);
        content = _column([?top, ...parts, content, ?bottom]);
      }
      var boxStyle = _cut(frame.style, top: opens, bottom: closes);
      // A plain background colour is painted by the chunk list behind
      // every chunk's content, as the frame paints it once in a view.
      final fill = _sharedFill(boxStyle);
      final border = _sharedBorder(boxStyle);
      if (fill != null || border != null) {
        content = HtmlChunkFill(
          color: fill,
          border: border,
          frame: frame,
          frameDepth: m,
          insets: _contentInsets(boxStyle),
          child: content,
        );
        boxStyle = boxStyle.merge(
          HtmlStyle(
            borders: border == null
                ? null
                : _invisibleBorders(boxStyle.borders!),
            resets: {if (fill != null) 'background-color'},
          ),
        );
      }
      content = session.boxes.decorate(
        content,
        boxStyle,
        verticalMargins: false,
      );
      if (frame.isBody) {
        content = withVerticalMargins(
          content,
          top: outsideTop,
          bottom: outsideBottom,
        );
      }
    }
    // The last chunk may end with a body that collapses through; nothing
    // else is drawn after it.
    assert(index <= last);
    return content;
  }

  // --- Prefetch ---

  /// How many times [prefetchImages] walked a message; for tests.
  @visibleForTesting
  static int debugPrefetchWalks = 0;

  /// Starts loading every image the whole message would request when
  /// built, without building it: the `<img>` elements of the rendered
  /// subtree (built alone, as the image handler builds them; the sanitizer
  /// turned `<video poster>` into one), the CSS backgrounds of rendered
  /// boxes and the `list-style-image` markers of list items. Hidden
  /// subtrees and closed `<details>` are skipped. Returns the recognizers
  /// the image builds created.
  List<GestureRecognizer> prefetchImages(dom.Element body) {
    debugPrefetchWalks++;
    final fragments = session.fragmentTargets;
    session.fragmentTargets = null;
    try {
      return _prefetchImages(body);
    } finally {
      session.fragmentTargets = fragments;
    }
  }

  /// Whether consent changes a background used by the full message's
  /// colour adaptation. Resolves policy only, including lazy chunks.
  bool hasConsentingBackground(dom.Element body, HtmlImageResolver consenting) {
    final parentStyle = session.resolver.documentParentStyle(body);
    final blocked = session.imageResolver;
    for (final (element, style) in _renderedStyles(body, parentStyle)) {
      if (style.visibilityHidden == true) continue;
      bool changes(String url, HtmlImageKind kind) {
        final request = session.cssImageRequest(
          url,
          kind: kind,
          element: element,
          style: style,
        );
        return blocked.resolveRequest(request).blockedRemote &&
            consenting.resolveRequest(request).hasImage;
      }

      var changed = false;
      cssPaintLayers(
        style,
        resolveUrl: (url) {
          if (!changed) changed = changes(url, HtmlImageKind.background);
          return null;
        },
      );
      final marker = style.listStyleImage;
      if (changed ||
          (style.display == CssDisplay.listItem &&
              marker != null &&
              marker != 'none' &&
              changes(marker, HtmlImageKind.listMarker))) {
        return true;
      }
    }
    return false;
  }

  List<GestureRecognizer> _prefetchImages(dom.Element body) {
    final before = session.recognizers.length;
    final parentStyle = session.resolver.documentParentStyle(body);
    for (final (element, style) in _renderedStyles(body, parentStyle)) {
      if (element.localName == 'img') {
        session.walk.buildNode(
          element,
          _inheritedOf(element, parentStyle),
          resolvedStyle: style,
        );
        continue;
      }
      if (style.visibilityHidden != true) {
        cssPaintLayers(
          style,
          resolveUrl: (url) => session
              .resolveCssImageRequest(url, element: element, style: style)
              .provider,
        );
      }
      // The list handler resolves a marker image whatever the visibility.
      final marker = style.listStyleImage;
      if (style.display == CssDisplay.listItem &&
          marker != null &&
          marker != 'none') {
        session.resolveCssImageRequest(
          marker,
          kind: HtmlImageKind.listMarker,
          element: element,
          style: style,
        );
      }
    }
    final created = session.recognizers.sublist(before);
    session.recognizers.removeRange(before, session.recognizers.length);
    return created;
  }

  Iterable<(dom.Element, HtmlStyle)> _renderedStyles(
    dom.Element body,
    HtmlStyle parentStyle,
  ) sync* {
    final resolver = session.resolver;
    final pending = <(dom.Element, HtmlStyle)>[
      (body, resolver.resolve(body, parentStyle.inheritedOnly())),
    ];
    while (pending.isNotEmpty) {
      final (element, style) = pending.removeLast();
      if (style.display == CssDisplay.none ||
          session.quotes?.hiddenInFold(element) == true) {
        continue;
      }
      yield (element, style);
      final inherited = style.inheritedOnly();
      final tag = element.localName;
      final children = element.nodes;
      for (var i = children.length - 1; i >= 0; i--) {
        final child = children[i];
        if (child is! dom.Element) continue;
        // A closed details shows its summary only.
        if (tag == 'details' &&
            !element.attributes.containsKey('open') &&
            child.localName != 'summary') {
          continue;
        }
        pending.add((child, resolver.resolve(child, inherited)));
      }
    }
  }

  HtmlStyle _inheritedOf(dom.Element element, HtmlStyle rootParent) {
    final parent = element.parent;
    if (parent == null) return rootParent.inheritedOnly();
    final resolver = session.resolver;
    final chain = <dom.Element>[];
    dom.Element? current = parent;
    while (current != null && current.localName != 'html') {
      chain.add(current);
      current = current.parent;
    }
    var inherited = rootParent.inheritedOnly();
    for (final ancestor in chain.reversed) {
      inherited = resolver.resolve(ancestor, inherited).inheritedOnly();
    }
    return inherited;
  }
}

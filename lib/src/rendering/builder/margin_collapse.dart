import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import 'build_session.dart';
import 'predicates.dart';

/// Vertical margin collapsing between normal-flow blocks (CSS 2.1 §8.3.1).
class MarginCollapser {
  MarginCollapser(this.session);

  final BuildSession session;

  /// Blocks whose top/bottom margin moved to an ancestor by parent-child
  /// margin collapsing; they lay out with a zero margin on that side.
  final _collapsedTopMargins = <dom.Element>{};
  final _collapsedBottomMargins = <dom.Element>{};

  /// Tracks the margins of one run of sibling nodes.
  SiblingMargins siblings() => SiblingMargins._(this);

  /// For a normal-flow block with no line boxes and nothing separating its
  /// top margin from its bottom one, every margin inside collapses through
  /// it into one (CSS 2.1 §8.3.1): `<div><div style="margin:20px 0 30px">
  /// </div><div style="margin:40px 0 50px"></div></div>` is one 50px margin.
  /// Returns the largest margin of its descendants (0 if none) and adds them
  /// to [nested]; null when [node] has content or a separating box.
  double? _collapseThroughMargin(
    dom.Element node,
    HtmlStyle style,
    List<dom.Element> nested,
  ) {
    if (style.preservesWhitespace ||
        style.preservesNewlines ||
        style.overflowHidden == true ||
        (style.height?.value ?? 0) != 0 ||
        (style.minHeight?.value ?? 0) != 0 ||
        (style.padding?.top?.value ?? 0) != 0 ||
        (style.padding?.bottom?.value ?? 0) != 0 ||
        borderExtent(style.borders, false) != 0) {
      return null;
    }
    var largest = 0.0;
    for (final child in node.nodes) {
      if (child is dom.Comment) continue;
      if (child is dom.Text) {
        if (isCollapsibleWhitespaceOnly(child.text)) continue;
        return null;
      }
      if (child is! dom.Element) return null;
      final childStyle = session.resolver.resolve(child, style.inheritedOnly());
      if (childStyle.display == CssDisplay.none) continue;
      if (!isNormalFlowBlock(child, childStyle, session.registry)) return null;
      final inner = _collapseThroughMargin(child, childStyle, nested);
      if (inner == null) return null;
      // A margin an ancestor already carries (hoisted, or a whole collapsed
      // subtree) counts as zero here, as in _collapseChildMargins.
      double margin(CssLength? length, Set<dom.Element> taken) =>
          taken.contains(child)
          ? 0
          : (length?.resolve(
                      fontSize: childStyle.resolvedFontSize,
                      rootFontSize: session.config.baseFontSize,
                    ) ??
                    0)
                .clamp(0.0, double.infinity);
      for (final m in [
        inner,
        margin(childStyle.margin?.top, _collapsedTopMargins),
        margin(childStyle.margin?.bottom, _collapsedBottomMargins),
      ]) {
        if (m > largest) largest = m;
      }
      nested.add(child);
    }
    return largest;
  }

  /// The first (or last) child box of [parent] in normal flow, if it is a
  /// block whose margin may collapse with the parent's. Inline content, a
  /// table or any other box in that position stops the collapse.
  ({dom.Element element, HtmlStyle style})? _edgeFlowBlock(
    dom.Element parent,
    HtmlStyle parentStyle, {
    required bool first,
  }) {
    final nodes = first ? parent.nodes : parent.nodes.reversed;
    final inherited = parentStyle.inheritedOnly();
    for (final node in nodes) {
      if (node is dom.Comment) continue;
      if (node is dom.Text) {
        if (parentStyle.preservesWhitespace ||
            !isCollapsibleWhitespaceOnly(node.text)) {
          return null;
        }
        continue;
      }
      if (node is! dom.Element) return null;
      final style = session.resolver.resolve(node, inherited);
      if (style.display == CssDisplay.none) continue;
      return isNormalFlowBlock(node, style, session.registry)
          ? (element: node, style: style)
          : null;
    }
    return null;
  }

  /// CSS 2.1 §8.3.1: a block's top margin collapses with its first in-flow
  /// child's when no border or padding separates them (likewise the bottom
  /// margin with the last child for an auto-height block). Email markup nests
  /// paragraphs in divs and cells everywhere; adding the child margins inside
  /// the parent doubled such gaps. The collapsed (largest) margin moves to
  /// [element]; the descendants lay out with zero on that side.
  HtmlStyle _collapseChildMargins(dom.Element element, HtmlStyle style) {
    final zeroTop = _collapsedTopMargins.contains(element);
    final zeroBottom = _collapsedBottomMargins.contains(element);
    double px(CssLength? length, HtmlStyle s) =>
        length?.resolve(
          fontSize: s.resolvedFontSize,
          rootFontSize: session.config.baseFontSize,
          fallback: 0,
        ) ??
        0;
    double sidePadding(HtmlStyle s, bool top) =>
        px(top ? s.padding?.top : s.padding?.bottom, s);
    double sideBorder(HtmlStyle s, bool top) {
      final side = top ? s.borders?.top : s.borders?.bottom;
      return side == null || !side.width.isFinite || side.width <= 0
          ? 0
          : side.width;
    }

    bool separates(HtmlStyle s, {required bool top}) =>
        s.overflowHidden == true ||
        sidePadding(s, top) != 0 ||
        sideBorder(s, top) != 0 ||
        (!top &&
            ((s.height != null && !s.height!.isAuto) ||
                (s.minHeight?.value ?? 0) > 0));

    double collapse({required bool top}) {
      var margin = (top ? zeroTop : zeroBottom)
          ? 0.0
          : px(top ? style.margin?.top : style.margin?.bottom, style);
      if (margin < 0) return margin;
      var parent = element;
      var parentStyle = style;
      final collapsed = top ? _collapsedTopMargins : _collapsedBottomMargins;
      while (!separates(parentStyle, top: top)) {
        final child = _edgeFlowBlock(parent, parentStyle, first: top);
        if (child == null) break;
        // A margin an outer ancestor already took is zero here; counting it
        // again at every level of a deep div nest stacked it 25 times.
        final childMargin = collapsed.contains(child.element)
            ? 0.0
            : px(
                top ? child.style.margin?.top : child.style.margin?.bottom,
                child.style,
              );
        // Negative margins combine differently; leave them in place.
        if (childMargin < 0) break;
        if (childMargin > margin) margin = childMargin;
        collapsed.add(child.element);
        parent = child.element;
        parentStyle = child.style;
      }
      return margin;
    }

    final top = collapse(top: true);
    final bottom = collapse(top: false);
    final ownTop = px(style.margin?.top, style);
    final ownBottom = px(style.margin?.bottom, style);
    if (top == ownTop && bottom == ownBottom) return style;
    return style.merge(
      HtmlStyle(
        margin: CssEdges(
          top: CssLength(top, CssLengthUnit.px),
          bottom: CssLength(bottom, CssLengthUnit.px),
        ),
      ),
    );
  }
}

/// The margin state of one run of sibling nodes being built.
///
/// [before] adjusts a sibling's style for the margins collapsed with its
/// neighbours and descendants; [after] records the margin it leaves for the
/// next sibling; [reset] marks content (text, an anonymous table) that
/// separates two blocks' margins.
class SiblingMargins {
  SiblingMargins._(this._collapser);

  final MarginCollapser _collapser;

  double? _previousBlockBottom;
  bool _normalBlock = false;
  bool _emptyBlock = false;
  double _emptyMargin = 0;
  double _bottom = 0;

  /// The style [node] is built with after margin collapsing.
  HtmlStyle before(dom.Element node, HtmlStyle style) {
    final session = _collapser.session;
    final normalBlock = isNormalFlowBlock(node, style, session.registry);
    if (normalBlock) style = _collapser._collapseChildMargins(node, style);
    double edge(CssLength? value) =>
        (value?.resolve(
                  fontSize: style.resolvedFontSize,
                  rootFontSize: session.config.baseFontSize,
                ) ??
                0)
            .clamp(0, double.infinity);
    final nested = <dom.Element>[];
    final innerMargin = normalBlock
        ? _collapser._collapseThroughMargin(node, style, nested)
        : null;
    final emptyBlock = innerMargin != null;
    if (emptyBlock) {
      // The whole empty subtree is one collapsed margin, carried by
      // [node]; the nested blocks lay out with none of their own.
      _collapser._collapsedTopMargins.addAll(nested);
      _collapser._collapsedBottomMargins.addAll(nested);
    }
    var top = edge(style.margin?.top);
    final bottom = edge(style.margin?.bottom);
    var emptyMargin = top > bottom ? top : bottom;
    if (innerMargin != null && innerMargin > emptyMargin) {
      emptyMargin = innerMargin;
    }
    if (emptyBlock) {
      top = emptyMargin;
      style = style.merge(
        HtmlStyle(
          margin: CssEdges(
            top: CssLength(top, CssLengthUnit.px),
            bottom: CssLength.zero,
          ),
        ),
      );
    }
    if (normalBlock && _previousBlockBottom != null && top > 0) {
      // The previous block already contributes its bottom margin. Only
      // the excess of the next top margin remains after sibling collapse.
      style = style.merge(
        HtmlStyle(
          margin: CssEdges(
            top: CssLength(
              (top - _previousBlockBottom!).clamp(0, double.infinity),
              CssLengthUnit.px,
            ),
          ),
        ),
      );
    }
    _normalBlock = normalBlock;
    _emptyBlock = emptyBlock;
    _emptyMargin = emptyMargin;
    _bottom = bottom;
    return style;
  }

  /// Records the margin the block last passed to [before] leaves below it.
  void after() {
    _previousBlockBottom = _normalBlock
        ? _emptyBlock
              ? (_emptyMargin > (_previousBlockBottom ?? 0)
                    ? _emptyMargin
                    : _previousBlockBottom)
              : _bottom
        : null;
  }

  /// Content between two blocks: their margins do not adjoin.
  void reset() => _previousBlockBottom = null;
}

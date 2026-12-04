import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../builder/predicates.dart' show resolveAbsoluteLength;
import '../html_build_result.dart';
import '../html_render_context.dart';
import 'inline_selection.dart';

/// `HtmlOverflowStrategy.scrollableBlocks`: [results] (what [element]
/// built to) with each block's border box in a [HtmlBlockScroller] when the
/// element is a candidate. Margins stay outside the scroller, so they
/// collapse as before; floats, column results and inline boxes are left
/// alone.
///
/// The candidates are `<pre>` and elements whose own `white-space` is
/// `pre` or `nowrap`, tables (`<table>`, `display: table`), elements with
/// an authored `overflow-x` (or `overflow`) of `auto` or `scroll`, and
/// elements with a fixed width.
List<HtmlBuildResult> wrapScrollableBlocks(
  dom.Element element,
  HtmlRenderContext context,
  List<HtmlBuildResult> results,
) {
  if (!results.any((result) => result is BlockResult)) return results;
  if (!_isCandidate(element, context)) return results;
  final style = context.style;
  final declared = resolveAbsoluteLength(
    style.width,
    style.resolvedFontSize,
    context.config.baseFontSize,
  );
  return [
    for (final result in results)
      result is BlockResult
          ? result.mapBox(
              (box) => HtmlBlockScroller(declaredWidth: declared, child: box),
            )
          : result,
  ];
}

bool _isCandidate(dom.Element element, HtmlRenderContext context) {
  final tag = (element.localName ?? '').toLowerCase();
  if (tag == 'img' || tag == 'body' || tag == 'html') return false;
  final style = context.style;
  if (style.float != null) return false;
  if (tag == 'pre' || tag == 'table' || style.display == CssDisplay.table) {
    return true;
  }
  final whiteSpace = context.authoredValue('white-space');
  if (whiteSpace == 'pre' || whiteSpace == 'nowrap') return true;
  final overflow =
      context.authoredValue('overflow-x') ?? context.authoredValue('overflow');
  if (overflow != null &&
      (overflow.contains('auto') || overflow.contains('scroll'))) {
    return true;
  }
  final width = resolveAbsoluteLength(
    style.width,
    style.resolvedFontSize,
    context.config.baseFontSize,
  );
  return width != null && width > 0;
}

/// A block box that scrolls horizontally on its own when its content is
/// wider than the space it gets (`HtmlOverflowStrategy.scrollableBlocks`).
///
/// It lays [child] out at the larger of the space it gets and the child's
/// min-content width, and counts as zero wide for the min-content width of
/// the boxes around it (so they keep the width they have under `clip`, and
/// the innermost overflowing box scrolls). When the content fits it lays
/// out exactly like [child] alone and claims no gestures (a `Scrollable`
/// without extent refuses drags), so a host pager still pages. When it
/// overflows it pans with the devices the ambient `ScrollBehavior` drags
/// with and with horizontal wheel and trackpad scrolling, and clips the
/// content sideways. Copying the text inside keeps its structure.
class HtmlBlockScroller extends StatefulWidget {
  /// Scrolls [child] horizontally when it overflows.
  const HtmlBlockScroller({super.key, this.declaredWidth, required this.child});

  /// The block's declared fixed width (a `<table width>`), which its
  /// content is laid out at when it is wider than the space it gets.
  final double? declaredWidth;

  /// The block's border box.
  final Widget child;

  @override
  State<HtmlBlockScroller> createState() => _HtmlBlockScrollerState();
}

class _HtmlBlockScrollerState extends State<HtmlBlockScroller> {
  /// Keeps the viewport (and the content below it) when the scrollable is
  /// put around it.
  final _viewport = GlobalKey();

  /// The offset of the viewport before it scrolls.
  final _still = ViewportOffset.zero();

  /// Whether the content overflowed: from then on a [Scrollable] drives
  /// the viewport. Blocks that fit never pay for one.
  bool _scrolls = false;

  /// Whether the content overflowed and the [Scrollable] is not built yet.
  bool _upgrading = false;

  /// The block scrollers of every view that are [_upgrading].
  static int _upgradingCount = 0;

  void _setUpgrading(bool value) {
    if (value == _upgrading) return;
    _upgrading = value;
    _upgradingCount += value ? 1 : -1;
  }

  void _overflowed() {
    if (_scrolls || _upgrading) return;
    _setUpgrading(true);
    // Layout cannot build: the scrollable comes in the next frame.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_scrolls) setState(() => _scrolls = true);
    });
  }

  Widget _viewportWith(ViewportOffset offset) => _BlockScrollViewport(
    key: _viewport,
    offset: offset,
    declaredWidth: widget.declaredWidth,
    onOverflow: _overflowed,
    child: widget.child,
  );

  @override
  Widget build(BuildContext context) {
    if (!_scrolls) return _viewportWith(_still);
    _setUpgrading(false);
    return Scrollable(
      axisDirection: AxisDirection.right,
      // The scrollable's selection container sees one structured piece.
      viewportBuilder: (context, position) =>
          HtmlSelectionStructure(child: _viewportWith(position)),
    );
  }

  @override
  void dispose() {
    _setUpgrading(false);
    _still.dispose();
    super.dispose();
  }
}

/// Whether a block scroller found in the last layout that its content
/// overflows and gets its [Scrollable] in the next frame: a reveal or a
/// find made now would not scroll it yet. Internal.
bool get htmlBlockScrollersUpgrading =>
    _HtmlBlockScrollerState._upgradingCount > 0;

class _BlockScrollViewport extends SingleChildRenderObjectWidget {
  const _BlockScrollViewport({
    super.key,
    required this.offset,
    required this.declaredWidth,
    required this.onOverflow,
    super.child,
  });

  final ViewportOffset offset;
  final double? declaredWidth;
  final VoidCallback onOverflow;

  @override
  RenderBlockScrollViewport createRenderObject(BuildContext context) =>
      RenderBlockScrollViewport(offset)
        ..declaredWidth = declaredWidth
        ..onOverflow = onOverflow;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderBlockScrollViewport renderObject,
  ) {
    renderObject
      ..offset = offset
      ..declaredWidth = declaredWidth
      ..onOverflow = onOverflow;
  }
}

/// The viewport of a [HtmlBlockScroller]. Internal.
class RenderBlockScrollViewport extends RenderBox
    with RenderObjectWithChildMixin<RenderBox>
    implements RenderAbstractViewport {
  RenderBlockScrollViewport(this._offset);

  ViewportOffset _offset;

  /// The scroll position.
  ViewportOffset get offset => _offset;
  set offset(ViewportOffset value) {
    if (identical(value, _offset)) return;
    if (attached) _offset.removeListener(_scrolled);
    _offset = value;
    if (attached) _offset.addListener(_scrolled);
    markNeedsLayout();
  }

  void _scrolled() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _offset.addListener(_scrolled);
  }

  @override
  void detach() {
    _offset.removeListener(_scrolled);
    super.detach();
  }

  /// Called (during layout) when the content is wider than the box.
  VoidCallback? onOverflow;

  double? _declaredWidth;

  /// The block's declared fixed width, if any.
  double? get declaredWidth => _declaredWidth;
  set declaredWidth(double? value) {
    if (value == _declaredWidth) return;
    _declaredWidth = value;
    markNeedsLayout();
  }

  /// The width the content needs: its min-content width or its declared
  /// fixed width, whichever is larger.
  double _neededWidth() {
    final minContent = child!.getMinIntrinsicWidth(double.infinity);
    final declared = _declaredWidth;
    return declared != null && declared > minContent ? declared : minContent;
  }

  double _maxScrollExtent = 0;

  /// Whether the content is wider than the box.
  bool get overflows => _maxScrollExtent > 0;

  double get _pixels => _offset.hasPixels ? _offset.pixels : 0;

  Offset get _paintOffset => Offset(-_pixels, 0);

  /// The width the child is laid out at for [constraints]: the space it
  /// gets, or the width its content needs when that is wider.
  BoxConstraints _childConstraints(BoxConstraints constraints) {
    if (!constraints.hasBoundedWidth) return constraints;
    final available = constraints.maxWidth;
    final needed = _neededWidth();
    if (needed <= available + 0.01) return constraints;
    return constraints.copyWith(
      minWidth: math.min(constraints.minWidth, needed),
      maxWidth: needed,
    );
  }

  Size _sizeFor(BoxConstraints constraints, Size childSize) {
    final width = constraints.hasBoundedWidth
        ? math.min(childSize.width, constraints.maxWidth)
        : childSize.width;
    return constraints.constrain(Size(width, childSize.height));
  }

  // The boxes around see the content's own min-content width, so they size
  // (an auto table sharing out its columns, a float, a flex item) exactly
  // as under clip; only a box that still gets less than that scrolls.
  @override
  double computeMinIntrinsicWidth(double height) =>
      child?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      child?.getMaxIntrinsicWidth(height) ?? 0;

  double _contentWidthFor(double width) {
    if (!width.isFinite) return width;
    return math.max(width, _neededWidth());
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    final child = this.child;
    return child == null
        ? 0
        : child.getMinIntrinsicHeight(_contentWidthFor(width));
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    final child = this.child;
    return child == null
        ? 0
        : child.getMaxIntrinsicHeight(_contentWidthFor(width));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _sizeFor(
      constraints,
      child.getDryLayout(_childConstraints(constraints)),
    );
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child?.getDistanceToActualBaseline(baseline);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(_childConstraints(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      _maxScrollExtent = 0;
    } else {
      child.layout(_childConstraints(constraints), parentUsesSize: true);
      size = _sizeFor(constraints, child.size);
      _maxScrollExtent = math.max(0, child.size.width - size.width);
      if (_maxScrollExtent > 0) onOverflow?.call();
    }
    _offset.applyViewportDimension(size.width);
    _offset.applyContentDimensions(0, _maxScrollExtent);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (!overflows) {
      _clip.layer = null;
      context.paintChild(child, offset);
      return;
    }
    // Clipped sideways only: ink above and below the box still shows.
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      _clipRect,
      (context, offset) => context.paintChild(child, offset + _paintOffset),
      oldLayer: _clip.layer,
    );
  }

  Rect get _clipRect =>
      Rect.fromLTRB(0, -size.height, size.width, size.height * 2);

  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (overflows) transform.translateByDouble(-_pixels, 0, 0, 1);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject? child) =>
      overflows ? _clipRect : null;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    if (overflows && !_clipRect.contains(position)) return false;
    return result.addWithPaintOffset(
      offset: overflows ? _paintOffset : Offset.zero,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    rect ??= target.paintBounds;
    final child = this.child;
    if (target is! RenderBox || child == null) {
      return RevealedOffset(offset: _pixels, rect: rect);
    }
    final bounds = MatrixUtils.transformRect(
      target.getTransformTo(child),
      rect,
    );
    final offset = bounds.left - (size.width - bounds.width) * alignment;
    return RevealedOffset(
      offset: offset,
      rect: bounds.shift(Offset(-offset, 0)),
    );
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (!overflows || !_offset.allowImplicitScrolling) {
      super.showOnScreen(
        descendant: descendant,
        rect: rect,
        duration: duration,
        curve: curve,
      );
      return;
    }
    final shown = RenderViewportBase.showInViewport(
      descendant: descendant,
      viewport: this,
      offset: _offset,
      rect: rect,
      duration: duration,
      curve: curve,
    );
    super.showOnScreen(rect: shown, duration: duration, curve: curve);
  }

  @override
  Rect describeSemanticsClip(RenderObject child) {
    final remaining = _maxScrollExtent - _pixels;
    return Rect.fromLTRB(
      semanticBounds.left - _pixels,
      semanticBounds.top,
      semanticBounds.right + remaining,
      semanticBounds.bottom,
    );
  }
}

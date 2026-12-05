import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/html_style.dart';
import '../../widget/zoom/drag_handoff.dart';
import '../../widget/zoom/zoom_surface.dart';
import '../builder/predicates.dart' show resolveAbsoluteLength;
import '../html_build_result.dart';
import '../html_render_context.dart';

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
/// out exactly like [child] alone and takes no pointer events, so a host
/// pager still pages. When it overflows (from the layout that finds it,
/// without another build) it pans with the devices the ambient
/// `ScrollBehavior` drags with, with its physics, and with horizontal
/// wheel and trackpad scrolling, offers screen readers scrolling left and
/// right, and clips the content sideways. Copying the text inside keeps
/// its structure.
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

class _HtmlBlockScrollerState extends State<HtmlBlockScroller>
    with TickerProviderStateMixin
    implements ScrollContext {
  /// The offset of the viewport before it scrolls.
  final _still = ViewportOffset.zero();

  /// The scroll position, from the layout in which the content first
  /// overflowed on: it drives the viewport, which takes drags, wheel and
  /// trackpad scrolling itself. Blocks that fit never pay for one, and the
  /// tree does not change when one overflows (no `Scrollable` is built
  /// around the content, which cost as much as building the message again
  /// for a message of many wide tables).
  ScrollPosition? _position;

  ScrollBehavior? _behavior;
  ScrollPhysics? _physics;
  double _devicePixelRatio = 1;
  DeviceGestureSettings? _gestureSettings;
  bool _canDrag = false;

  HorizontalDragGestureRecognizer? _drag;
  Drag? _dragging;
  ScrollHoldController? _hold;

  RenderBlockScrollViewport? get _viewport {
    final object = context.findRenderObject();
    return object is RenderBlockScrollViewport ? object : null;
  }

  /// Called during layout when the content overflows: the position the
  /// viewport takes from now on.
  ScrollPosition? _overflowed() {
    final existing = _position;
    if (existing != null) return existing;
    final physics = _physics;
    if (physics == null) return null;
    return _position = _BlockScrollPosition(
      physics: physics,
      context: this,
      onOverscroll: _overscrolledOnce,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final behavior = _behavior = ScrollConfiguration.of(context);
    final physics = behavior.getScrollPhysics(context);
    final old = _position;
    if (old != null && _physics.runtimeType != physics.runtimeType) {
      // As `Scrollable` does: a new position with the new physics takes
      // over from the old one.
      _position = _BlockScrollPosition(
        physics: physics,
        context: this,
        oldPosition: old,
        onOverscroll: _overscrolledOnce,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _physics = physics;
    _devicePixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    _gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    _drag?.dispose();
    _drag = null;
  }

  /// The context the scroll notifications start from: below the
  /// overscroll indicator, which listens for them.
  BuildContext? _notificationContext;

  /// Keeps the content (its elements and render objects) when the
  /// overscroll indicator is put around it.
  final _contentKey = GlobalKey();

  /// Whether the content was scrolled past an edge: from then on the
  /// ambient `ScrollBehavior`'s overscroll indicator is built around it.
  bool _overscrolled = false;

  /// Called when the position scrolls past an edge for the first time.
  void _overscrolledOnce() {
    if (_overscrolled || !mounted) return;
    void show() {
      if (mounted && !_overscrolled) setState(() => _overscrolled = true);
    }

    // A ballistic overscroll can come in a frame's callbacks; a drag
    // comes between frames.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => show());
    } else {
      show();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content = KeyedSubtree(
      key: _contentKey,
      child: Builder(
        builder: (context) {
          _notificationContext = context;
          return widget.child;
        },
      ),
    );
    // The ambient `ScrollBehavior`'s overscroll indicator (a stretch or a
    // glow on Android), as a `Scrollable` builds it, from the first time
    // the content is scrolled past an edge (it then reacts from the next
    // pointer move on): a message of many blocks pays nothing for it
    // otherwise, and the content keeps its elements when it is put
    // around it. It sits inside the viewport, around the content, which
    // the viewport scrolls: overscroll only happens at the content's
    // ends, where they meet the viewport's, so the content stretches (or
    // glows) at the viewport's edge.
    final behavior = _behavior;
    if (_overscrolled && behavior != null) {
      content = behavior.buildOverscrollIndicator(
        context,
        content,
        const ScrollableDetails(direction: AxisDirection.right),
      );
    }
    return _BlockScrollViewport(
      offset: _position ?? _still,
      declaredWidth: widget.declaredWidth,
      onOverflow: _overflowed,
      onPointer: _pointer,
      child: content,
    );
  }

  // --- Gestures (as `Scrollable` handles them) ---

  void _pointer(PointerEvent event) {
    final position = _position;
    if (position == null) return;
    switch (event) {
      case PointerDownEvent():
        if (_canDrag) _recognizer().addPointer(event);
      case PointerPanZoomStartEvent():
        if (_canDrag) _recognizer().addPointerPanZoom(event);
      case PointerScrollEvent():
        _pointerScroll(event, position);
      case PointerScrollInertiaCancelEvent():
        position.pointerScroll(0);
      default:
    }
  }

  HorizontalDragGestureRecognizer _recognizer() {
    final behavior = _behavior!;
    final physics = _physics;
    return _drag ??=
        HtmlBlockDragRecognizer(
            supportedDevices: behavior.dragDevices,
            shouldHandOff: _shouldHandOff,
          )
          ..onDown = _dragDown
          ..onStart = _dragStart
          ..onUpdate = _dragUpdate
          ..onEnd = _dragEnd
          ..onCancel = _dragCancel
          ..minFlingDistance = physics?.minFlingDistance
          ..minFlingVelocity = physics?.minFlingVelocity
          ..maxFlingVelocity = physics?.maxFlingVelocity
          ..velocityTrackerBuilder = behavior.velocityTrackerBuilder(context)
          ..multitouchDragStrategy = behavior.getMultitouchDragStrategy(context)
          ..dragStartBehavior = DragStartBehavior.start
          ..gestureSettings = _gestureSettings;
  }

  bool _shouldHandOff(double dx) {
    final position = _position;
    if (position == null || htmlCanDragScroll(position, dx)) return false;
    if (HtmlZoomSurfaceScope.maybeOf(context)?.canPan(dx) ?? false) return true;
    final host = Scrollable.maybeOf(context, axis: Axis.horizontal)?.position;
    return host != null && htmlCanDragScroll(host, dx);
  }

  void _dragDown(DragDownDetails details) {
    _hold = _position?.hold(() => _hold = null);
  }

  void _dragStart(DragStartDetails details) {
    _dragging = _position?.drag(details, () => _dragging = null);
  }

  void _dragUpdate(DragUpdateDetails details) => _dragging?.update(details);

  void _dragEnd(DragEndDetails details) => _dragging?.end(details);

  void _dragCancel() {
    _hold?.cancel();
    _dragging?.cancel();
  }

  void _pointerScroll(PointerScrollEvent event, ScrollPosition position) {
    if (HardwareKeyboard.instance.isControlPressed &&
        (HtmlZoomSurfaceScope.maybeOf(context)?.wheelZoom ?? false)) {
      return;
    }
    final behavior = _behavior;
    final physics = _physics;
    if (behavior == null ||
        physics == null ||
        !physics.shouldAcceptUserOffset(position)) {
      return;
    }
    // A mouse wheel turned with a modifier (shift) scrolls sideways.
    final flip =
        event.kind == PointerDeviceKind.mouse &&
        HardwareKeyboard.instance.logicalKeysPressed.any(
          behavior.pointerAxisModifiers.contains,
        );
    final delta = flip ? event.scrollDelta.dy : event.scrollDelta.dx;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (delta == 0 || target == position.pixels) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final position = _position;
      if (position == null || event is! PointerScrollEvent) return;
      position.pointerScroll(
        flip ? event.scrollDelta.dy : event.scrollDelta.dx,
      );
    });
  }

  // --- ScrollContext ---

  @override
  BuildContext? get notificationContext {
    if (!mounted) return null;
    final inner = _notificationContext;
    return inner != null && inner.mounted ? inner : context;
  }

  @override
  BuildContext get storageContext => context;

  @override
  TickerProvider get vsync => this;

  @override
  AxisDirection get axisDirection => AxisDirection.right;

  @override
  double get devicePixelRatio => _devicePixelRatio;

  @override
  void setIgnorePointer(bool value) {}

  @override
  void setCanDrag(bool value) {
    if (value == _canDrag) return;
    _canDrag = value;
    if (!value) _dragCancel();
  }

  @override
  void setSemanticsActions(Set<SemanticsAction> actions) =>
      _viewport?.markNeedsSemanticsUpdate();

  @override
  void saveOffset(double offset) {}

  @override
  void dispose() {
    _drag?.dispose();
    _position?.dispose();
    _still.dispose();
    super.dispose();
  }
}

/// The scroll position of a [HtmlBlockScroller], which reports the first
/// time it scrolls past an edge ([onOverscroll]).
class _BlockScrollPosition extends ScrollPositionWithSingleContext {
  _BlockScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.onOverscroll,
  }) : super(debugLabel: 'HtmlBlockScroller');

  final VoidCallback onOverscroll;

  @override
  void didOverscrollBy(double value) {
    onOverscroll();
    super.didOverscrollBy(value);
  }
}

/// Whether a block scroller found in the last layout that its content
/// overflows and cannot scroll before the next frame: a reveal or a find
/// made now would not scroll it yet. A scroller takes its scroll position
/// in the layout that finds the overflow, so this is always false.
/// Internal.
bool get htmlBlockScrollersUpgrading => false;

class _BlockScrollViewport extends SingleChildRenderObjectWidget {
  const _BlockScrollViewport({
    required this.offset,
    required this.declaredWidth,
    required this.onOverflow,
    required this.onPointer,
    super.child,
  });

  final ViewportOffset offset;
  final double? declaredWidth;
  final ScrollPosition? Function() onOverflow;
  final void Function(PointerEvent event) onPointer;

  @override
  RenderBlockScrollViewport createRenderObject(BuildContext context) =>
      RenderBlockScrollViewport(offset)
        ..declaredWidth = declaredWidth
        ..onOverflow = onOverflow
        ..onPointer = onPointer;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderBlockScrollViewport renderObject,
  ) {
    renderObject
      ..offset = offset
      ..declaredWidth = declaredWidth
      ..onOverflow = onOverflow
      ..onPointer = onPointer;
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

  /// Called (during layout) when the content is wider than the box: the
  /// scroll position the box takes from then on, if any.
  ScrollPosition? Function()? onOverflow;

  /// Receives the pointer events on the box while it scrolls (drags, wheel
  /// and trackpad scrolling).
  void Function(PointerEvent event)? onPointer;

  @override
  bool hitTestSelf(Offset position) =>
      overflows && onPointer != null && _offset is ScrollPosition;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent ||
        event is PointerSignalEvent ||
        event is PointerPanZoomStartEvent) {
      onPointer?.call(event);
    }
  }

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
      if (_maxScrollExtent > 0) {
        // The box scrolls from this layout on: its position takes over.
        final position = onOverflow?.call();
        if (position != null && !identical(position, _offset)) {
          if (attached) _offset.removeListener(_scrolled);
          _offset = position;
          if (attached) _offset.addListener(_scrolled);
        }
      }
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
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final position = _offset;
    if (!overflows || position is! ScrollPosition || !position.hasPixels) {
      return;
    }
    // As a `Scrollable`: a node that scrolls left and right a page at a
    // time.
    config
      ..isSemanticBoundary = true
      ..hasImplicitScrolling = true
      ..scrollPosition = position.pixels
      ..scrollExtentMin = position.minScrollExtent
      ..scrollExtentMax = position.maxScrollExtent;
    final page = size.width * 0.8;
    if (position.pixels < position.maxScrollExtent) {
      config.onScrollLeft = () => position.animateTo(
        math.min(position.maxScrollExtent, position.pixels + page),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
    if (position.pixels > position.minScrollExtent) {
      config.onScrollRight = () => position.animateTo(
        math.max(position.minScrollExtent, position.pixels - page),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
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

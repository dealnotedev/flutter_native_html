import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, internal;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../config/html_render_config.dart';
import '../html_email_zoom.dart';
import '../zoom/drag_handoff.dart';
import '../zoom/zoom_animation.dart';
import '../zoom/zoom_input.dart';
import '../zoom/zoom_keyboard.dart';
import '../zoom/zoom_semantics.dart';
import '../zoom/zoom_surface.dart';

/// Visually scales a vertical email sliver without widening its layout.
@internal
class HtmlSliverZoom extends StatefulWidget {
  const HtmlSliverZoom({
    super.key,
    required this.config,
    required this.controller,
    required this.direction,
    required this.child,
  });

  final HtmlZoomConfig config;
  final HtmlZoomController controller;
  final TextDirection direction;
  final Widget child;

  @override
  State<HtmlSliverZoom> createState() => _HtmlSliverZoomState();
}

class _HtmlSliverZoomState extends State<HtmlSliverZoom>
    with TickerProviderStateMixin
    implements HtmlZoomSurface, HtmlZoomDriver {
  final _key = GlobalKey();
  final _focus = FocusNode(debugLabel: 'Email sliver zoom');
  late final AnimationController _zoom;
  late final AnimationController _pan;
  late final _touch = HtmlPinchGestureRecognizer(debugOwner: this)
    ..onUpdate = scheduleZoom;
  late final _trackpad = HtmlTrackpadPinchRecognizer(debugOwner: this)
    ..onUpdate = scheduleZoom;
  late final _drag = HtmlZoomPanRecognizer(debugOwner: this);
  late final _doubleTap =
      DoubleTapGestureRecognizer(
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
          },
          debugOwner: this,
        )
        ..onDoubleTapDown = ((details) => _lastTap = details.globalPosition)
        ..onDoubleTap = _toggle;
  Offset? _lastTap;
  Drag? _verticalDrag;
  ({double ratio, Offset from, Offset to})? _pending;
  int? _frame;
  double? _target;
  VoidCallback? _zoomTick;

  HtmlZoomController get _controller => widget.controller;
  RenderHtmlSliverZoom? get _render =>
      _key.currentContext?.findRenderObject() as RenderHtmlSliverZoom?;

  @override
  void initState() {
    super.initState();
    _zoom = AnimationController(vsync: this);
    _pan = AnimationController.unbounded(vsync: this)..addListener(_panTick);
    _controller.attachViewport(this, widget.config);
    _controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant HtmlSliverZoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _controller) {
      oldWidget.controller.removeListener(_changed);
      oldWidget.controller.detachViewport(this);
      _controller.addListener(_changed);
    }
    if (oldWidget.controller != _controller ||
        oldWidget.config != widget.config) {
      interruptZoom();
      _controller.attachViewport(this, widget.config);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.detachViewport(this);
    _verticalDrag?.cancel();
    _doubleTap.dispose();
    _drag.dispose();
    _trackpad.dispose();
    _touch.dispose();
    _pan.dispose();
    _zoom.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Rect get visibleRect => _render?.visibleRect ?? Rect.zero;

  @override
  ScrollPosition? get verticalScroll =>
      Scrollable.maybeOf(context, axis: Axis.vertical)?.position;

  @override
  bool get wheelZoom => widget.config.wheelZoom;

  @override
  RenderBox? get zoomChild => null;

  @override
  Duration get defaultZoomDuration =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : widget.config.animationDuration;

  @override
  double? get pendingZoomTarget => _target;

  @override
  bool get isZoomAnimating => _zoom.isAnimating;

  @override
  void interruptZoom() {
    _stopZoomAnimation();
    stopPan();
    if (_frame case final frame?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _frame = null;
    _pending = null;
  }

  void _stopZoomAnimation() {
    _zoom.stop();
    if (_zoomTick case final listener?) _zoom.removeListener(listener);
    _zoomTick = null;
    _target = null;
  }

  @override
  void stopPan() => _pan.stop();

  double _maximum(double scale) => _render?.maxPan(scale) ?? 0;

  double _offset(double value, double scale) =>
      value.clamp(0.0, _maximum(scale)).toDouble();

  void _reconcileOffset() {
    if (!mounted) return;
    final offset = _offset(_controller.offsetX, _controller.scale);
    if (offset == _controller.offsetX) return;
    interruptZoom();
    _controller.setViewportValue(this, _controller.scale, offset);
  }

  @override
  bool canPan(double delta) => delta < 0
      ? _controller.offsetX < _maximum(_controller.scale) - .5
      : delta > 0 && _controller.offsetX > .5;

  @override
  void panBy(double delta) => _controller.setViewportValue(
    this,
    _controller.scale,
    _offset(_controller.offsetX - delta, _controller.scale),
  );

  void _panTick() {
    final offset = _offset(_pan.value, _controller.scale);
    if (offset != _pan.value) stopPan();
    _controller.setViewportValue(this, _controller.scale, offset);
  }

  @override
  Future<void> panToOffset(double offset, Duration duration, Curve curve) {
    interruptZoom();
    final next = _offset(offset, _controller.scale);
    if (duration <= Duration.zero || next == _controller.offsetX) {
      _controller.setViewportValue(this, _controller.scale, next);
      return Future.value();
    }
    _pan.value = _controller.offsetX;
    return _pan
        .animateTo(next, duration: duration, curve: curve)
        .orCancel
        .then<void>((_) {}, onError: (Object _) {});
  }

  @override
  Future<void> scaleTo(
    double scale,
    Offset? focal,
    Duration duration,
    Curve curve, {
    double? targetOffset,
    bool followMinimum = false,
  }) {
    interruptZoom();
    final controller = _controller;
    final oldScale = controller.scale;
    final origin = focal == null ? null : _render?.localFor(focal);
    final destination = _offset(
      targetOffset ??
          (origin != null
              ? (controller.offsetX + origin.dx) * (scale / oldScale) -
                    origin.dx
              : widget.direction == TextDirection.rtl
              ? _maximum(scale)
              : 0),
      scale,
    );
    if (duration <= Duration.zero ||
        (scale == oldScale && destination == controller.offsetX)) {
      _apply(scale, destination, focal, focal);
      if (followMinimum) {
        controller.setViewportValue(this, null, controller.offsetX);
      }
      return Future.value();
    }

    final tween = HtmlZoomAnimation(
      startScale: oldScale,
      endScale: scale,
      startOffset: controller.offsetX,
      endOffset: destination,
    );
    _zoom.value = 0;
    void tick() {
      final next = tween.at(curve.transform(_zoom.value));
      _apply(next.scale, next.offset, focal, focal);
    }

    _target = scale;
    _zoomTick = tick;
    _zoom.addListener(tick);
    return _zoom.animateTo(1, duration: duration).orCancel.then<void>((_) {
      if (!identical(_zoomTick, tick)) return;
      _target = null;
      _zoomTick = null;
      _zoom.removeListener(tick);
      if (followMinimum) {
        controller.setViewportValue(this, null, controller.offsetX);
      }
    }, onError: (Object _) {});
  }

  @override
  void scheduleZoom(double ratio, Offset from, Offset to) {
    if (!ratio.isFinite || ratio <= 0) return;
    _stopZoomAnimation();
    stopPan();
    final previous = _pending;
    _pending = previous == null
        ? (ratio: ratio, from: from, to: to)
        : (
            ratio: previous.ratio * ratio,
            from: previous.from,
            to: to + (previous.to - from) * ratio,
          );
    _frame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      final pending = _pending!;
      _frame = null;
      _pending = null;
      final render = _render;
      if (render == null) return;
      final current = _controller.scale;
      final next = (current * pending.ratio)
          .clamp(_controller.minScale, _controller.maxScale)
          .toDouble();
      final from = render.localFor(pending.from);
      final to = render.localFor(pending.to);
      final nextOffset =
          (_controller.offsetX + from.dx) * next / current - to.dx;
      _apply(next, nextOffset, pending.from, pending.to);
    });
  }

  void _apply(double scale, double offset, Offset? from, Offset? to) {
    final previous = _controller.scale;
    final render = _render;
    final scroll = verticalScroll;
    final ratio = scale / previous;
    if (from != null &&
        to != null &&
        render != null &&
        render.geometry != null &&
        scroll != null &&
        scroll.hasPixels &&
        scroll.hasContentDimensions) {
      final delta = render.scrollAdjustment(ratio, from, to);
      final extent = render.geometry!.scrollExtent;
      final maximum = math.max(
        scroll.minScrollExtent,
        scroll.maxScrollExtent + extent * (ratio - 1),
      );
      final next = (scroll.pixels + delta)
          .clamp(scroll.minScrollExtent, maximum)
          .toDouble();
      if ((next - scroll.pixels).abs() > 1e-6) scroll.jumpTo(next);
    }
    _controller.setViewportValue(this, scale, _offset(offset, scale));
  }

  void _toggle() {
    final tap = _lastTap;
    final target = widget.config.doubleTapScale;
    final render = _render;
    if (tap == null || target == null || render == null) return;
    final scale = _controller.scale;
    final zoomed = _controller.isZoomed;
    final block = widget.config.smartDoubleTap
        ? render.doubleTapTarget(tap)
        : null;
    if (block != null && render.width > 16) {
      final fit = ((render.width - 16) / block.width)
          .clamp(_controller.minScale, _controller.maxScale)
          .toDouble();
      if (zoomed ? (fit - scale).abs() > scale * .05 : fit >= scale * 1.05) {
        final offset = widget.direction == TextDirection.rtl
            ? block.right * fit - render.width + 8
            : block.left * fit - 8;
        scaleTo(
          fit,
          tap,
          defaultZoomDuration,
          Curves.easeInOut,
          targetOffset: offset,
        );
        return;
      }
    }
    scaleTo(
      zoomed ? _controller.minScale : target,
      tap,
      defaultZoomDuration,
      Curves.easeInOut,
    );
  }

  void _keyAction(HtmlZoomStep step) {
    switch (step) {
      case HtmlZoomStep.zoomIn:
        _controller.zoomIn();
      case HtmlZoomStep.zoomOut:
        _controller.zoomOut();
      case HtmlZoomStep.reset:
        _controller.reset(duration: defaultZoomDuration);
    }
  }

  void _pointer(PointerEvent event) {
    switch (event) {
      case PointerDownEvent():
        interruptZoom();
        if (event.kind == PointerDeviceKind.mouse &&
            event.buttons == kPrimaryMouseButton &&
            !_focus.hasFocus) {
          _focus.requestFocus();
        }
        _touch.addPointer(event);
        if (widget.config.doubleTapScale != null) _doubleTap.addPointer(event);
        if (_maximum(_controller.scale) > .5) _drag.addPointer(event);
      case PointerPanZoomStartEvent():
        interruptZoom();
        _trackpad.addPointerPanZoom(event);
        if (_maximum(_controller.scale) > .5) _drag.addPointerPanZoom(event);
      case PointerSignalEvent():
        handleHtmlZoomSignal(context, this, event);
      default:
        break;
    }
  }

  void _onDragStart(DragStartDetails details) {
    final scroll = verticalScroll;
    if (_drag.isDiagonal &&
        scroll != null &&
        scroll.physics.shouldAcceptUserOffset(scroll)) {
      _verticalDrag = scroll.drag(details, () => _verticalDrag = null);
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    panBy(details.delta.dx);
    _verticalDrag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0, details.delta.dy),
        primaryDelta: details.delta.dy,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond;
    _verticalDrag?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(0, velocity.dy)),
        primaryVelocity: velocity.dy,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
    final maximum = _maximum(_controller.scale);
    if (maximum == 0) return;
    final view = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: maximum,
      pixels: _controller.offsetX,
      viewportDimension: visibleRect.width,
      axisDirection: AxisDirection.right,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
    );
    final simulation = const ClampingScrollPhysics().createBallisticSimulation(
      view,
      -velocity.dx,
    );
    if (simulation != null) _pan.animateWith(simulation);
  }

  HtmlZoomSemantics _semantics() {
    final label = widget.config.semanticsLabel;
    final increase = label == null ? null : _controller.stepTarget(true);
    final decrease = label == null ? null : _controller.stepTarget(false);
    final maximum = _maximum(_controller.scale);
    final offset = _controller.offsetX;
    final step = visibleRect.width * .8;
    return HtmlZoomSemantics(
      label: label,
      scale: _controller.scale,
      increaseTo: increase,
      decreaseTo: decrease,
      increase: increase == null ? null : () => _controller.zoomIn(),
      decrease: decrease == null ? null : () => _controller.zoomOut(),
      scrollLeft: offset >= maximum - .5
          ? null
          : () => panToOffset(offset + step, Duration.zero, Curves.linear),
      scrollRight: offset <= .5
          ? null
          : () => panToOffset(offset - step, Duration.zero, Curves.linear),
    );
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    final physics = behavior.getScrollPhysics(context);
    _drag
      ..canPan = canPan
      ..supportedDevices = behavior.dragDevices
      ..velocityTrackerBuilder = behavior.velocityTrackerBuilder(context)
      ..multitouchDragStrategy = behavior.getMultitouchDragStrategy(context)
      ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
      ..minFlingDistance = physics.minFlingDistance
      ..minFlingVelocity = physics.minFlingVelocity
      ..maxFlingVelocity = physics.maxFlingVelocity
      ..dragStartBehavior = DragStartBehavior.down
      ..onStart = _onDragStart
      ..onUpdate = _onDragUpdate
      ..onEnd = _onDragEnd
      ..onCancel = (() => _verticalDrag?.cancel());
    return HtmlZoomSurfaceScope(
      surface: this,
      child: HtmlZoomKeyboard(
        keyboardZoom: widget.config.keyboardZoom,
        zoom: _keyAction,
        canPan: canPan,
        pan: (dx) => panToOffset(
          _controller.offsetX - dx,
          const Duration(milliseconds: 100),
          Curves.easeInOut,
        ),
        sliverFocusNode: _focus,
        child: _ZoomSliver(
          key: _key,
          scale: _controller.scale,
          offsetX: _controller.offsetX,
          direction: widget.direction,
          semantics: _semantics(),
          onPointer: _pointer,
          onPan: panToOffset,
          onOffsetClamped: _reconcileOffset,
          child: widget.child,
        ),
      ),
    );
  }
}

typedef _PanTo = Future<void> Function(double, Duration, Curve);

class _ZoomSliver extends SingleChildRenderObjectWidget {
  const _ZoomSliver({
    super.key,
    required this.scale,
    required this.offsetX,
    required this.direction,
    required this.semantics,
    required this.onPointer,
    required this.onPan,
    required this.onOffsetClamped,
    required super.child,
  });

  final double scale;
  final double offsetX;
  final TextDirection direction;
  final HtmlZoomSemantics semantics;
  final void Function(PointerEvent) onPointer;
  final _PanTo onPan;
  final VoidCallback onOffsetClamped;

  @override
  RenderHtmlSliverZoom createRenderObject(BuildContext context) =>
      RenderHtmlSliverZoom._(
        scale,
        offsetX,
        direction,
        semantics,
        onPointer,
        onPan,
        onOffsetClamped,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlSliverZoom renderObject,
  ) {
    renderObject
      ..scale = scale
      ..offsetX = offsetX
      ..direction = direction
      ..semantics = semantics
      .._onPointer = onPointer
      .._onPan = onPan
      .._onOffsetClamped = onOffsetClamped;
  }
}

/// Proxy that divides constraints and scales geometry before transforming paint.
@internal
class RenderHtmlSliverZoom extends RenderProxySliver {
  RenderHtmlSliverZoom._(
    this._scale,
    this._offset,
    this._direction,
    this._semantics,
    this._onPointer,
    this._onPan,
    this._onOffsetClamped,
  );

  double _scale;
  double _offset;
  TextDirection _direction;
  HtmlZoomSemantics _semantics;
  void Function(PointerEvent) _onPointer;
  _PanTo _onPan;
  VoidCallback _onOffsetClamped;
  bool _clampCallbackPending = false;
  final _transformLayer = LayerHandle<TransformLayer>();

  RenderSliver? get renderedChild => child;
  double get revealScale => _visualScale;
  double get revealOffsetX => _visualOffset;
  double get width => geometry == null ? 0 : constraints.crossAxisExtent;

  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  set offsetX(double value) {
    if (_offset == value) return;
    _offset = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  set direction(TextDirection value) {
    if (_direction == value) return;
    _direction = value;
    markNeedsSemanticsUpdate();
  }

  set semantics(HtmlZoomSemantics value) {
    _semantics = value;
    markNeedsSemanticsUpdate();
  }

  double maxPan(double scale) =>
      geometry != null && constraints.axis == Axis.vertical
      ? math.max(0, (scale - 1) * width)
      : 0;

  double get _visualScale =>
      geometry != null && constraints.axis == Axis.horizontal ? 1 : _scale;
  double get _visualOffset =>
      _offset.clamp(0.0, maxPan(_visualScale)).toDouble();
  Matrix4 get _transform =>
      Matrix4.translationValues(-_visualOffset, 0, 0)
        ..multiply(Matrix4.diagonal3Values(_visualScale, _visualScale, 1));

  @override
  void performLayout() {
    final sliver = child;
    if (sliver == null) {
      geometry = SliverGeometry.zero;
      return;
    }
    final s = constraints.axis == Axis.horizontal ? 1.0 : _scale;
    final input = constraints;
    sliver.layout(
      s == 1
          ? input
          : input.copyWith(
              scrollOffset: input.scrollOffset / s,
              precedingScrollExtent: input.precedingScrollExtent / s,
              remainingPaintExtent: input.remainingPaintExtent / s,
              viewportMainAxisExtent: input.viewportMainAxisExtent / s,
              remainingCacheExtent: input.remainingCacheExtent / s,
              cacheOrigin: input.cacheOrigin / s,
              overlap: input.overlap / s,
            ),
      parentUsesSize: true,
    );
    final result = sliver.geometry!;
    if (s == 1) {
      geometry = result;
      _notifyClampedOffset();
      return;
    }
    if (result.scrollOffsetCorrection case final correction?) {
      geometry = SliverGeometry(scrollOffsetCorrection: correction * s);
      return;
    }
    geometry = result.copyWith(
      scrollExtent: result.scrollExtent * s,
      paintExtent: math.min(input.remainingPaintExtent, result.paintExtent * s),
      paintOrigin: result.paintOrigin * s,
      layoutExtent: math.min(
        input.remainingPaintExtent,
        result.layoutExtent * s,
      ),
      maxPaintExtent: result.maxPaintExtent * s,
      maxScrollObstructionExtent: result.maxScrollObstructionExtent * s,
      hitTestExtent: result.hitTestExtent * s,
      cacheExtent: result.cacheExtent * s,
      hasVisualOverflow: true,
    );
    _notifyClampedOffset();
  }

  void _notifyClampedOffset() {
    if (_offset == _visualOffset || _clampCallbackPending) return;
    _clampCallbackPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _clampCallbackPending = false;
      if (attached) _onOffsetClamped();
    });
  }

  Rect get _paintRect {
    final extent = geometry?.paintExtent ?? 0;
    return constraints.axis == Axis.vertical
        ? Rect.fromLTWH(0, 0, width, extent)
        : Rect.fromLTWH(0, 0, extent, width);
  }

  Rect get visibleRect {
    if (!attached || geometry == null) return Rect.zero;
    final viewport = RenderAbstractViewport.maybeOf(parent);
    final paint = MatrixUtils.transformRect(getTransformTo(null), _paintRect);
    if (viewport == null) return paint;
    return paint.intersect(
      MatrixUtils.transformRect(
        viewport.getTransformTo(null),
        viewport.paintBounds,
      ),
    );
  }

  Offset localFor(Offset point) {
    final transform = Matrix4.tryInvert(getTransformTo(null));
    return transform == null
        ? point
        : MatrixUtils.transformPoint(transform, point);
  }

  double scrollAdjustment(double ratio, Offset from, Offset to) {
    final start = localFor(from).dy;
    final end = localFor(to).dy;
    final direction = applyGrowthDirectionToAxisDirection(
      constraints.axisDirection,
      constraints.growthDirection,
    );
    final logicalStart = direction == AxisDirection.up
        ? _paintRect.height - start
        : start;
    final logicalEnd = direction == AxisDirection.up
        ? _paintRect.height - end
        : end;
    return (constraints.scrollOffset + logicalStart) * (ratio - 1) +
        logicalStart -
        logicalEnd;
  }

  Rect? doubleTapTarget(Offset global) {
    final local = localFor(global);
    final hits = SliverHitTestResult();
    if (!hitTestChildren(
      hits,
      mainAxisPosition: local.dy,
      crossAxisPosition: local.dx,
    )) {
      return null;
    }
    for (final entry in hits.path) {
      final box = entry.target;
      if (box is! RenderBox || box is RenderParagraph || !box.hasSize) continue;
      final sliver = child;
      if (sliver == null) return null;
      final bounds = MatrixUtils.transformRect(
        box.getTransformTo(sliver),
        Offset.zero & box.size,
      );
      if (bounds.width >= width * .3 && bounds.width <= width * .9) {
        return bounds;
      }
    }
    return null;
  }

  double panToReveal(
    Rect rect, {
    bool center = false,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final current = _visualOffset;
    final left = rect.left * _visualScale;
    final right = rect.right * _visualScale;
    if (left >= current - .5 && right <= current + width + .5) return current;
    final desired = center ? (left + right - width) / 2 : left;
    final offset = desired.clamp(0.0, maxPan(_visualScale)).toDouble();
    if (offset != current) _onPan(offset, duration, curve);
    return offset;
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (descendant != null &&
        descendant != this &&
        child != null &&
        geometry != null) {
      final target = MatrixUtils.transformRect(
        descendant.getTransformTo(child),
        rect ?? descendant.paintBounds,
      );
      panToReveal(target, duration: duration, curve: curve);
    }
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final sliver = child;
    if (sliver == null) return;
    if (_visualScale == 1 && _visualOffset == 0) {
      layer = null;
      _transformLayer.layer = null;
      context.paintChild(sliver, offset);
      return;
    }
    layer = context.pushClipRect(needsCompositing, offset, _paintRect, (
      context,
      offset,
    ) {
      _transformLayer.layer = context.pushTransform(
        needsCompositing,
        offset,
        _transform,
        (context, offset) => context.paintChild(sliver, offset),
        oldLayer: _transformLayer.layer,
      );
    }, oldLayer: layer is ClipRectLayer ? layer as ClipRectLayer : null);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final sliver = child;
    if (sliver == null) return false;
    final s = _visualScale;
    final x = _visualOffset;
    if (s == 1 && x == 0) {
      return super.hitTestChildren(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );
    }
    final transform = Matrix4.diagonal3Values(1 / s, 1 / s, 1)
      ..setTranslationRaw(x / s, 0, 0);
    return _TransformedSliverHit.wrap(result).inside(
      transform,
      () => sliver.hitTest(
        result,
        mainAxisPosition: mainAxisPosition / s,
        crossAxisPosition: (crossAxisPosition + x) / s,
      ),
    );
  }

  @override
  bool hitTestSelf({
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) => true;

  @override
  void handleEvent(PointerEvent event, covariant SliverHitTestEntry entry) {
    if (constraints.axis == Axis.vertical) _onPointer(event);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.multiply(_transform);
  }

  @override
  Rect get semanticBounds => geometry == null ? Rect.zero : _paintRect;

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      _visualScale == 1 && _visualOffset == 0 ? null : _paintRect;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..textDirection = _direction;
    if (_semantics.label case final label?) {
      config
        ..label = label
        ..value = _semantics.value ?? ''
        ..increasedValue = _semantics.increasedValue ?? ''
        ..decreasedValue = _semantics.decreasedValue ?? '';
      if (_semantics.increase case final increase?) {
        config.onIncrease = increase;
      }
      if (_semantics.decrease case final decrease?) {
        config.onDecrease = decrease;
      }
    }
    // Android maps horizontal scrolling and adjustment to the same OS actions.
    if (defaultTargetPlatform != TargetPlatform.android ||
        (_semantics.increase == null && _semantics.decrease == null)) {
      final offset = _visualOffset;
      if (offset < maxPan(_visualScale) - .5) {
        config.onScrollLeft = () =>
            _onPan(offset + width * .8, Duration.zero, Curves.linear);
      }
      if (offset > .5) {
        config.onScrollRight = () =>
            _onPan(offset - width * .8, Duration.zero, Curves.linear);
      }
    }
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    super.dispose();
  }
}

class _TransformedSliverHit extends SliverHitTestResult {
  _TransformedSliverHit.wrap(super.result) : super.wrap();

  bool inside(Matrix4 transform, bool Function() hit) {
    pushTransform(transform);
    try {
      return hit();
    } finally {
      popTransform();
    }
  }
}

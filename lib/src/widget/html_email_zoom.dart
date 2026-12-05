import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, immutable, internal;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../config/html_render_config.dart';
import 'zoom/double_tap_target.dart';
import 'zoom/drag_handoff.dart';
import 'zoom/zoom_animation.dart';
import 'zoom/zoom_input.dart';
import 'zoom/zoom_keyboard.dart';
import 'zoom/zoom_levels.dart';
import 'zoom/zoom_semantics.dart';
import 'zoom/zoom_surface.dart';

export 'zoom/zoom_keyboard.dart' show HtmlZoomIntent, HtmlZoomStep;

/// An immutable snapshot of the message's zoom, pan and zoom bounds.
@immutable
class HtmlZoomValue {
  /// Creates a snapshot with the given scale, pan and bounds.
  const HtmlZoomValue({
    this.scale = 1,
    this.offsetX = 0,
    this.minScale = 1,
    this.maxScale = double.infinity,
  });

  /// Current visual magnification.
  final double scale;

  /// Horizontal pan from the left edge, in screen pixels.
  final double offsetX;

  /// The lowest allowed scale.
  final double minScale;

  /// The highest allowed scale.
  final double maxScale;

  /// Whether the scale is above its minimum.
  bool get isZoomed => scale > minScale + 1e-3;

  /// Whether there is room to zoom in.
  bool get canZoomIn => scale < maxScale - 1e-3;

  /// Whether there is room to zoom out.
  bool get canZoomOut => isZoomed;

  @override
  bool operator ==(Object other) =>
      other is HtmlZoomValue &&
      other.scale == scale &&
      other.offsetX == offsetX &&
      other.minScale == minScale &&
      other.maxScale == maxScale;

  @override
  int get hashCode => Object.hash(scale, offsetX, minScale, maxScale);

  @override
  String toString() =>
      'HtmlZoomValue(scale: $scale, offsetX: $offsetX, '
      'minScale: $minScale, maxScale: $maxScale)';
}

/// Reads and changes the zoom state of an email with [HtmlRenderConfig.zoom].
/// One controller drives one view. Listeners receive snapshots when the
/// scale, pan or bounds change. Bound changes are reported after layout.
class HtmlZoomController extends ChangeNotifier
    implements ValueListenable<HtmlZoomValue> {
  HtmlZoomConfig? _config;
  double? _scale;
  double _offsetX = 0;
  HtmlZoomValue _lastNotification = const HtmlZoomValue();
  bool _notificationScheduled = false;
  bool _disposed = false;
  HtmlZoomDriver? _panner;

  /// The current zoom factor.
  double get scale => _scale ?? minScale;

  /// Horizontal pan from the left edge, in screen pixels.
  double get offsetX => _offsetX;

  /// The minimum scale last configured by a view, initially 1.
  double get minScale => _config?.minScale ?? 1;

  /// The maximum scale last configured by a view, initially infinite.
  double get maxScale => _config?.maxScale ?? double.infinity;

  /// Whether the scale is above its minimum.
  bool get isZoomed => value.isZoomed;

  /// Whether there is room to zoom in.
  bool get canZoomIn => value.canZoomIn;

  /// Whether there is room to zoom out.
  bool get canZoomOut => value.canZoomOut;

  /// Whether a scale animation is active.
  bool get isAnimating => _panner?.isZoomAnimating ?? false;

  @override
  HtmlZoomValue get value => HtmlZoomValue(
    scale: scale,
    offsetX: offsetX,
    minScale: minScale,
    maxScale: maxScale,
  );

  /// Returns to the minimum scale. A jump restores the starting pan.
  /// An animated reset uses the visible centre. The future also completes
  /// when the animation is interrupted or the view is detached.
  Future<void> reset({
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final panner = _panner;
    if (panner != null && duration > Duration.zero) {
      return panner.scaleTo(
        minScale,
        panner.visibleRect.center,
        duration,
        curve,
        followMinimum: true,
      );
    }
    panner?.interruptZoom();
    _set(null, 0);
    return Future<void>.value();
  }

  /// Zooms to a finite positive [scale], clamped to the current bounds.
  /// [focalPoint] is in global coordinates. Without one the document start
  /// edge stays fixed. A zero [duration] applies the change synchronously.
  /// The future also completes on interruption or detachment.
  Future<void> zoomTo(
    double scale, {
    Offset? focalPoint,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    if (!scale.isFinite || scale <= 0) {
      throw ArgumentError.value(scale, 'scale', 'must be finite and positive');
    }
    if (focalPoint != null && !focalPoint.isFinite) {
      throw ArgumentError.value(focalPoint, 'focalPoint', 'must be finite');
    }
    final target = _clampScale(scale);
    final panner = _panner;
    if (panner != null) {
      return panner.scaleTo(target, focalPoint, duration, curve);
    }
    _set(target, 0);
    return Future<void>.value();
  }

  /// Steps up to the next configured stop, around [focalPoint] or the
  /// visible centre. If [duration] is omitted, uses the view's setting and
  /// honours reduced motion. The future also completes on interruption.
  Future<void> zoomIn({
    Offset? focalPoint,
    Duration? duration,
    Curve curve = Curves.easeInOut,
  }) => _step(true, focalPoint, duration, curve);

  /// Steps down to the previous configured stop, around [focalPoint] or the
  /// visible centre. If [duration] is omitted, uses the view's setting and
  /// honours reduced motion. The future also completes on interruption.
  Future<void> zoomOut({
    Offset? focalPoint,
    Duration? duration,
    Curve curve = Curves.easeInOut,
  }) => _step(false, focalPoint, duration, curve);

  /// The next stop from the current scale. Internal, for zoom semantics.
  @internal
  double? stepTarget(bool increase, {double? from}) => htmlZoomStepTarget(
    from ?? scale,
    minScale,
    maxScale,
    _config?.zoomLevels ?? HtmlZoomConfig.defaultZoomLevels,
    increase: increase,
  );

  Future<void> _step(
    bool increase,
    Offset? focalPoint,
    Duration? duration,
    Curve curve,
  ) {
    if (focalPoint != null && !focalPoint.isFinite) {
      throw ArgumentError.value(focalPoint, 'focalPoint', 'must be finite');
    }
    final panner = _panner;
    final target = stepTarget(increase, from: panner?.pendingZoomTarget);
    if (target == null) return Future<void>.value();
    return zoomTo(
      target,
      focalPoint: focalPoint ?? panner?.visibleRect.center,
      duration: duration ?? panner?.defaultZoomDuration ?? Duration.zero,
      curve: curve,
    );
  }

  double _clampScale(double scale) =>
      scale.clamp(minScale, maxScale).toDouble();

  /// Pans to a horizontal offset, as used by find and fragment reveal.
  @internal
  Future<void> panTo(
    double offsetX, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final panner = _panner;
    if (panner != null) return panner.panToOffset(offsetX, duration, curve);
    _set(_scale, math.max(0, offsetX));
    return Future<void>.value();
  }

  void _set(double? scale, double offsetX) {
    if (_disposed) return;
    _scale = scale == null ? null : _clampScale(scale);
    _offsetX = offsetX;
    if (_panner != null &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      _notifyAfterFrame();
    } else {
      _notifyValue();
    }
  }

  void _notifyValue() {
    final snapshot = value;
    if (_disposed || snapshot == _lastNotification) return;
    _lastNotification = snapshot;
    notifyListeners();
  }

  void _configure(HtmlZoomConfig config) {
    assert(!config.animationDuration.isNegative);
    final previous = value;
    _config = config;
    if (_scale case final requested?) _scale = _clampScale(requested);
    if (previous.scale != scale) _offsetX = 0;
    if (previous != value) _notifyAfterFrame();
  }

  void _notifyAfterFrame() {
    if (_notificationScheduled) return;
    _notificationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notificationScheduled = false;
      _notifyValue();
    });
  }

  /// Applies viewport limits, binding the controller to its driver.
  @internal
  void attachViewport(HtmlZoomDriver driver, HtmlZoomConfig config) {
    if (_panner != null && !identical(driver, _panner)) {
      _panner!.interruptZoom();
    }
    _panner = driver;
    _configure(config);
  }

  /// Detaches a driver while retaining the last viewport's scale and bounds.
  @internal
  void detachViewport(HtmlZoomDriver driver) {
    if (!identical(driver, _panner)) return;
    driver.interruptZoom();
    _panner = null;
  }

  /// Publishes a scale and offset supplied by the attached viewport.
  @internal
  void setViewportValue(HtmlZoomDriver driver, double? scale, double offsetX) {
    if (identical(driver, _panner)) _set(scale, offsetX);
  }

  /// Cancels a viewport animation while preserving its current scale and pan.
  @internal
  void interruptViewportAnimation() => _panner?.interruptZoom();

  @override
  void dispose() {
    _disposed = true;
    _panner?.interruptZoom();
    super.dispose();
  }
}

/// Pinch-to-zoom for a message body that lives inside the host's scroll
/// view. The zoomed body reports its scaled height, so the host's vertical
/// scroll keeps working with one finger; two fingers zoom around their focal
/// point, one finger scrolls horizontally while zoomed, and a double tap toggles
/// between [HtmlZoomConfig.minScale] and [HtmlZoomConfig.doubleTapScale].
/// Links and text selection hit-test through the transform.
class HtmlEmailZoom extends StatefulWidget {
  const HtmlEmailZoom({
    super.key,
    required this.config,
    this.controller,
    required this.child,
  });

  final HtmlZoomConfig config;
  final HtmlZoomController? controller;
  final Widget child;

  @override
  State<HtmlEmailZoom> createState() => _HtmlEmailZoomState();
}

class _HtmlEmailZoomState extends State<HtmlEmailZoom>
    with TickerProviderStateMixin
    implements HtmlZoomSurface, HtmlZoomDriver {
  HtmlZoomController? _internal;
  HtmlZoomController get _controller =>
      widget.controller ?? (_internal ??= HtmlZoomController());

  final _boxKey = GlobalKey();
  ({double ratio, Offset from, Offset to})? _pendingZoom;
  int? _zoomFrame;
  late final _fling = AnimationController.unbounded(vsync: this)
    ..addListener(_applyFling);
  late final _animation = AnimationController(vsync: this);
  double? _flingScale;
  double? _stepTarget;
  Drag? _verticalDrag;
  bool _diagonalDrag = false;

  Offset? _doubleTapAt;

  @override
  Duration get defaultZoomDuration =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : widget.config.animationDuration;

  @override
  double? get pendingZoomTarget => _stepTarget;

  @override
  bool get isZoomAnimating => _animation.isAnimating;

  void _interrupt() {
    _animation.stop();
    _activeTick = null;
    _stepTarget = null;
    _fling.stop();
    _cancelZoomFrame();
  }

  @override
  void interruptZoom() => _interrupt();

  @override
  void stopPan() => _fling.stop();

  /// Animates to an absolute scale, retaining a focal point or the start edge.
  @override
  Future<void> scaleTo(
    double scale,
    Offset? focal,
    Duration duration,
    Curve curve, {
    double? targetOffset,
    bool followMinimum = false,
  }) {
    _interrupt();
    final box = _box;
    final controller = _controller;
    if (box == null || !box.hasSize) {
      controller._set(followMinimum ? null : scale, 0);
      return Future<void>.value();
    }
    final startScale = controller.scale;
    final local = focal == null ? null : box.globalToLocal(focal);
    final wanted =
        targetOffset ??
        (local != null
            ? (local.dx + controller.offsetX) * scale / startScale - local.dx
            : Directionality.maybeOf(context) == TextDirection.rtl
            ? box.maxOffsetAtScale(scale)
            : 0.0);
    final endOffset = _clampOffset(wanted, scale);
    if (duration <= Duration.zero ||
        (startScale == scale && controller.offsetX == endOffset)) {
      _applyScale(scale, endOffset, focal);
      if (followMinimum) controller._set(null, controller.offsetX);
      return Future<void>.value();
    }
    final animation = HtmlZoomAnimation(
      startScale: startScale,
      endScale: scale,
      startOffset: controller.offsetX,
      endOffset: endOffset,
    );
    _animation.value = 0;
    _stepTarget = scale;
    void tick() {
      // A superseded animation's future clears its own listener. Skip any
      // intervening ticks while that cleanup is queued.
      if (!identical(_activeTick, tick)) return;
      final frame = animation.at(curve.transform(_animation.value));
      _applyScale(frame.scale, frame.offset, focal);
    }

    _activeTick = tick;
    _animation.addListener(tick);
    return _animation
        .animateTo(1, duration: duration)
        .orCancel
        .then<void>((_) {
          if (!identical(_activeTick, tick)) return;
          _stepTarget = null;
          if (followMinimum) controller._set(null, controller.offsetX);
        }, onError: (Object _) {})
        .whenComplete(() {
          if (mounted) _animation.removeListener(tick);
          if (identical(_activeTick, tick)) _activeTick = null;
        });
  }

  VoidCallback? _activeTick;

  void _applyScale(double scale, double offset, Offset? focal) {
    final box = _box;
    if (box == null || !box.hasSize) return;
    final current = _controller.scale;
    final localY = focal == null ? null : box.globalToLocal(focal).dy;
    _controller._set(scale, _clampOffset(offset, scale));
    final scroll = verticalScroll;
    if (localY != null &&
        scroll != null &&
        scroll.hasPixels &&
        scroll.hasContentDimensions &&
        scale != current) {
      _scrollAround(
        scroll,
        box,
        box.heightAtScale(scale) - box.size.height,
        localY * (scale / current - 1),
      );
    }
  }

  void _reconcileViewport() {
    if (!mounted) return;
    final controller = _controller;
    final offset = _clampOffset(controller.offsetX, controller.scale);
    if (offset != controller.offsetX) {
      _fling.stop();
      controller._set(controller.scale, offset);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.attachViewport(this, widget.config);
    _controller.addListener(_changed);
  }

  /// Pans to [offsetX] for a reveal (see [HtmlZoomController.panTo]).
  @override
  Future<void> panToOffset(double offsetX, Duration duration, Curve curve) {
    final scale = _controller.scale;
    final target = _clampOffset(offsetX, scale);
    _interrupt();
    if (duration == Duration.zero || target == _controller.offsetX) {
      _controller._set(scale, target);
      return Future.value();
    }
    _flingScale = scale;
    _fling.value = _controller.offsetX;
    return _fling
        .animateTo(target, duration: duration, curve: curve)
        .orCancel
        .then<void>((_) {}, onError: (Object _) {});
  }

  @override
  void didUpdateWidget(covariant HtmlEmailZoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.controller ?? _internal;
    if (!identical(old, _controller)) {
      old?.removeListener(_changed);
      _controller.addListener(_changed);
      old?.detachViewport(this);
    }
    if (!identical(old, _controller) || oldWidget.config != widget.config) {
      _interrupt();
      _controller.attachViewport(this, widget.config);
    }
  }

  @override
  void dispose() {
    _interrupt();
    _verticalDrag?.cancel();
    _controller.detachViewport(this);
    _fling.dispose();
    _animation.dispose();
    _controller.removeListener(_changed);
    _internal?.dispose();
    super.dispose();
  }

  void _changed() {
    _cancelZoomFrame();
    if (_fling.isAnimating &&
        (_controller.scale != _flingScale ||
            _controller.offsetX != _fling.value)) {
      _fling.stop();
    }
    setState(() {});
  }

  void _cancelZoomFrame() {
    final frame = _zoomFrame;
    if (frame != null) WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    _zoomFrame = null;
    _pendingZoom = null;
  }

  _RenderEmailZoom? get _box =>
      _boxKey.currentContext?.findRenderObject() as _RenderEmailZoom?;

  double _clampOffset(double offsetX, double scale) =>
      offsetX.clamp(0.0, _box?.maxOffsetAtScale(scale) ?? 0.0).toDouble();

  @override
  ScrollPosition? get verticalScroll =>
      Scrollable.maybeOf(context, axis: Axis.vertical)?.position;

  @override
  RenderBox? get zoomChild => _box?.child;

  @override
  bool get wheelZoom => widget.config.wheelZoom;

  @override
  Rect get visibleRect {
    final box = _box;
    if (box == null || !box.hasSize) return Rect.zero;
    final frame = View.of(context);
    final bounds = Offset.zero & (frame.physicalSize / frame.devicePixelRatio);
    final globalBox = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final viewport = RenderAbstractViewport.maybeOf(box.parent);
    final clip = viewport == null
        ? bounds
        : bounds.intersect(
            MatrixUtils.transformRect(
              viewport.getTransformTo(null),
              viewport.paintBounds,
            ),
          );
    final visible = globalBox.intersect(clip);
    return visible.isEmpty ? globalBox : visible;
  }

  @override
  void scheduleZoom(double ratio, Offset from, Offset to) {
    if (!ratio.isFinite || ratio <= 0) return;
    _animation.stop();
    _activeTick = null;
    _stepTarget = null;
    _fling.stop();
    final pending = _pendingZoom;
    // Compose movement from both fingers before applying the zoom limits.
    // A pair moving in parallel may momentarily change span between events.
    _pendingZoom = pending == null
        ? (ratio: ratio, from: from, to: to)
        : (
            ratio: pending.ratio * ratio,
            from: pending.from,
            to: to + (pending.to - from) * ratio,
          );
    _zoomFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      _zoomFrame = null;
      final zoom = _pendingZoom!;
      _pendingZoom = null;
      _zoomAround(zoom.ratio, zoom.from, zoom.to);
    });
  }

  /// Moves the content under [previousFocal] to [focal] while scaling.
  void _zoomAround(double requestedRatio, Offset previousFocal, Offset focal) {
    final box = _box;
    if (box == null || !box.hasSize) return;
    final currentScale = _controller.scale;
    final scale = _controller._clampScale(currentScale * requestedRatio);
    final ratio = scale / currentScale;
    final from = box.globalToLocal(previousFocal);
    final to = box.globalToLocal(focal);
    final x = (from.dx + _controller.offsetX) * ratio - to.dx;
    final scroll = verticalScroll;
    _controller._set(scale, _clampOffset(x, scale));
    if (scroll != null && scroll.hasPixels && scroll.hasContentDimensions) {
      _scrollAround(
        scroll,
        box,
        box.heightAtScale(scale) - box.size.height,
        from.dy * ratio - to.dy,
      );
    }
  }

  void _scrollAround(
    ScrollPosition scroll,
    _RenderEmailZoom box,
    double heightChange,
    double delta,
  ) {
    // A reversed viewport positions the body from its bottom edge.
    final correction = scroll.axisDirection == AxisDirection.up
        ? heightChange - delta
        : delta;
    final min = scroll.minScrollExtent;
    var trailingEdge = scroll.maxScrollExtent;
    if (heightChange != 0 && trailingEdge == min) {
      // A non-scrolling viewport can have unused space. Recover the
      // unclamped trailing edge before adding the new body height.
      final viewport = RenderAbstractViewport.maybeOf(box.parent);
      if (viewport case RenderObjectWithChildMixin<RenderBox>(:final child?)) {
        trailingEdge = viewport!.getOffsetToReveal(child, 1).offset;
      } else if (viewport is RenderViewport &&
          identical(viewport.offset, scroll) &&
          viewport.center == viewport.firstChild &&
          viewport.childCount == 1 &&
          viewport.anchor == 0) {
        final extent = viewport.firstChild?.geometry?.scrollExtent;
        if (extent != null) trailingEdge = extent - scroll.viewportDimension;
      }
    }
    final max = math.max(min, trailingEdge + heightChange);
    final pixels = (scroll.pixels + correction).clamp(min, max).toDouble();
    if (pixels == scroll.pixels) return;
    // Update before layout so the new scale and scroll offset paint together.
    scroll.jumpTo(pixels);
    // A short or lazy viewport can report a different extent after layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(scroll, verticalScroll) ||
          !scroll.outOfRange) {
        return;
      }
      scroll.jumpTo(
        scroll.pixels
            .clamp(scroll.minScrollExtent, scroll.maxScrollExtent)
            .toDouble(),
      );
    });
  }

  @override
  bool canPan(double dx) {
    final maximum = _box?.maxOffsetAtScale(_controller.scale) ?? 0;
    final offset = _controller.offsetX;
    return dx < 0 ? offset < maximum - 0.5 : dx > 0 && offset > 0.5;
  }

  @override
  void panBy(double dx) {
    final scale = _controller.scale;
    _controller._set(scale, _clampOffset(_controller.offsetX - dx, scale));
  }

  void _startFling(DragEndDetails details) {
    final box = _box;
    if (box == null || !box.hasSize) return;
    final scale = _controller.scale;
    final maxOffset = box.maxOffsetAtScale(scale);
    if (maxOffset == 0) return;
    final metrics = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: maxOffset,
      pixels: _controller.offsetX,
      viewportDimension: box.size.width,
      axisDirection: AxisDirection.right,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
    );
    final simulation = const ClampingScrollPhysics().createBallisticSimulation(
      metrics,
      -details.velocity.pixelsPerSecond.dx,
    );
    if (simulation == null) return;
    _flingScale = scale;
    _fling.animateWith(simulation);
  }

  void _applyFling() {
    final scale = _controller.scale;
    final offset = _clampOffset(_fling.value, scale);
    if (offset != _fling.value) _fling.stop();
    _controller._set(scale, offset);
  }

  void _doubleTap() {
    final at = _doubleTapAt;
    final target = widget.config.doubleTapScale;
    if (at == null || target == null) return;
    final scale = _controller.scale;
    final minimum = widget.config.minScale;
    final zoomed = _controller.isZoomed;
    final child = zoomChild;
    final box = _box;
    final block = widget.config.smartDoubleTap && child != null
        ? htmlZoomDoubleTapTarget(child, at)
        : null;
    if (block != null && box != null && box.size.width > 16) {
      final fit = _controller._clampScale((box.size.width - 16) / block.width);
      if (zoomed ? (fit - scale).abs() > scale * 0.05 : fit >= scale * 1.05) {
        final rtl = Directionality.maybeOf(context) == TextDirection.rtl;
        final offset = rtl
            ? block.right * fit - box.size.width + 8
            : block.left * fit - 8;
        scaleTo(
          fit,
          at,
          defaultZoomDuration,
          Curves.easeInOut,
          targetOffset: offset,
        );
        return;
      }
    }
    scaleTo(
      zoomed ? minimum : target,
      at,
      defaultZoomDuration,
      Curves.easeInOut,
    );
  }

  void _keyboardZoom(HtmlZoomStep step) {
    switch (step) {
      case HtmlZoomStep.zoomIn:
        _controller.zoomIn();
      case HtmlZoomStep.zoomOut:
        _controller.zoomOut();
      case HtmlZoomStep.reset:
        _controller.reset(duration: defaultZoomDuration);
    }
  }

  void _dragStarted(
    HtmlZoomPanRecognizer recognizer,
    DragStartDetails details,
  ) {
    _diagonalDrag = recognizer.isDiagonal;
    final scroll = verticalScroll;
    if (_diagonalDrag &&
        scroll != null &&
        scroll.physics.shouldAcceptUserOffset(scroll)) {
      _verticalDrag = scroll.drag(details, () => _verticalDrag = null);
    }
  }

  void _dragUpdated(DragUpdateDetails details) {
    panBy(details.delta.dx);
    final dy = details.delta.dy;
    _verticalDrag?.update(
      DragUpdateDetails(
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0, dy),
        primaryDelta: dy,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
  }

  void _dragEnded(DragEndDetails details) {
    final vy = details.velocity.pixelsPerSecond.dy;
    _verticalDrag?.end(
      DragEndDetails(
        velocity: Velocity(pixelsPerSecond: Offset(0, vy)),
        primaryVelocity: vy,
        globalPosition: details.globalPosition,
        localPosition: details.localPosition,
      ),
    );
    _startFling(details);
  }

  void _dragCancelled() => _verticalDrag?.cancel();

  @override
  Widget build(BuildContext context) {
    final zoomed = _controller.scale > 1.0001;
    final behavior = ScrollConfiguration.of(context);
    final physics = behavior.getScrollPhysics(context);
    final gestures = <Type, GestureRecognizerFactory>{
      HtmlPinchGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HtmlPinchGestureRecognizer>(
            () => HtmlPinchGestureRecognizer(debugOwner: this),
            (recognizer) => recognizer.onUpdate = scheduleZoom,
          ),
      HtmlTrackpadPinchRecognizer:
          GestureRecognizerFactoryWithHandlers<HtmlTrackpadPinchRecognizer>(
            () => HtmlTrackpadPinchRecognizer(debugOwner: this),
            (recognizer) => recognizer.onUpdate = scheduleZoom,
          ),
      if (widget.config.doubleTapScale != null)
        DoubleTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
              // Touch and stylus only: a mouse double-click keeps selecting
              // a word instead of competing with selection for the zoom.
              () => DoubleTapGestureRecognizer(
                debugOwner: this,
                supportedDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.invertedStylus,
                },
              ),
              (recognizer) => recognizer
                ..onDoubleTapDown = (details) {
                  _doubleTapAt = details.globalPosition;
                }
                ..onDoubleTap = _doubleTap,
            ),
      // Only while zoomed: otherwise horizontal swipes belong to the host
      // (e.g. paging between messages).
      if (zoomed)
        HtmlZoomPanRecognizer:
            GestureRecognizerFactoryWithHandlers<HtmlZoomPanRecognizer>(
              () => HtmlZoomPanRecognizer(debugOwner: this),
              (recognizer) => recognizer
                ..canPan = canPan
                ..supportedDevices = behavior.dragDevices
                ..velocityTrackerBuilder = behavior.velocityTrackerBuilder(
                  context,
                )
                ..multitouchDragStrategy = behavior.getMultitouchDragStrategy(
                  context,
                )
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..minFlingDistance = physics.minFlingDistance
                ..minFlingVelocity = physics.minFlingVelocity
                ..maxFlingVelocity = physics.maxFlingVelocity
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = ((details) => _dragStarted(recognizer, details))
                ..onUpdate = _dragUpdated
                ..onEnd = _dragEnded
                ..onCancel = _dragCancelled,
            ),
    };
    Widget body = _EmailZoomBox(
      key: _boxKey,
      scale: _controller.scale,
      offsetX: _controller.offsetX,
      onViewportChanged: _reconcileViewport,
      onRevealPan: panToOffset,
      child: RepaintBoundary(
        child: Semantics(container: true, child: widget.child),
      ),
    );
    if (widget.config.semanticsLabel case final label?) {
      final increase = _controller.stepTarget(true);
      final decrease = _controller.stepTarget(false);
      body = HtmlZoomControl(
        semantics: HtmlZoomSemantics(
          label: label,
          scale: _controller.scale,
          increaseTo: increase,
          decreaseTo: decrease,
          increase: increase == null ? null : () => _controller.zoomIn(),
          decrease: decrease == null ? null : () => _controller.zoomOut(),
        ),
        child: body,
      );
    }
    body = RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: gestures,
      child: body,
    );
    return HtmlZoomSurfaceScope(
      surface: this,
      child: HtmlZoomKeyboard(
        keyboardZoom: widget.config.keyboardZoom,
        zoom: _keyboardZoom,
        canPan: canPan,
        pan: (dx) => panToOffset(
          _controller.offsetX - dx,
          const Duration(milliseconds: 100),
          Curves.easeInOut,
        ),
        child: Listener(
          onPointerDown: (_) => _interrupt(),
          onPointerPanZoomStart: (_) => _interrupt(),
          onPointerSignal: (event) =>
              handleHtmlZoomSignal(context, this, event),
          child: body,
        ),
      ),
    );
  }
}

class _EmailZoomBox extends SingleChildRenderObjectWidget {
  const _EmailZoomBox({
    super.key,
    required this.scale,
    required this.offsetX,
    required this.onViewportChanged,
    required this.onRevealPan,
    super.child,
  });

  final double scale;
  final double offsetX;
  final VoidCallback onViewportChanged;
  final _RevealPan onRevealPan;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEmailZoom(scale, offsetX, onViewportChanged)
        ..onRevealPan = onRevealPan;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderEmailZoom)
      ..scale = scale
      ..offsetX = offsetX
      ..onViewportChanged = onViewportChanged
      ..onRevealPan = onRevealPan;
  }
}

typedef _RevealPan =
    Future<void> Function(double offsetX, Duration duration, Curve curve);

/// The pinch-zoomed body of a view, as a reveal (a find match, a fragment
/// target, `showOnScreen`) sees it. Internal.
@internal
abstract interface class HtmlZoomRevealBox implements RenderBox {
  /// The zoom factor.
  double get revealScale;

  /// How far the zoomed body is panned from its left edge.
  double get revealOffsetX;

  /// Pans so that [rect] (in the coordinates of the unscaled body) shows:
  /// not at all when it is fully visible, else centred ([center]) or with
  /// its left edge at the view's left edge, clamped to the zoomed width.
  /// Returns the new pan offset.
  double revealHorizontally(
    Rect rect, {
    required bool center,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  });
}

/// Lays the body out at the host's width, paints it scaled and panned, and
/// reports the scaled height so the host's scroll view grows with the zoom.
class _RenderEmailZoom extends RenderProxyBox implements HtmlZoomRevealBox {
  _RenderEmailZoom(this._scale, this._offsetX, this.onViewportChanged);

  VoidCallback onViewportChanged;
  _RevealPan? onRevealPan;
  final _zoomLayer = LayerHandle<TransformLayer>();

  @override
  double get revealScale => _scale;

  @override
  double get revealOffsetX => _paintOffset;

  @override
  double revealHorizontally(
    Rect rect, {
    required bool center,
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    final current = _paintOffset;
    if (!hasSize) return current;
    final left = rect.left * _scale;
    final right = rect.right * _scale;
    final width = size.width;
    if (left >= current - 0.5 && right <= current + width + 0.5) {
      return current;
    }
    final wanted = center ? (left + right) / 2 - width / 2 : left;
    final target = wanted.clamp(0.0, maxOffsetAtScale(_scale)).toDouble();
    if (target != current) onRevealPan?.call(target, duration, curve);
    return target;
  }

  /// Pans to show the requested rect inside the zoomed body (keyboard
  /// focus, accessibility), then asks the ancestors to show it where it
  /// lands.
  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    final child = this.child;
    if (descendant == null ||
        identical(descendant, this) ||
        child == null ||
        !hasSize) {
      super.showOnScreen(
        descendant: descendant,
        rect: rect,
        duration: duration,
        curve: curve,
      );
      return;
    }
    final local = MatrixUtils.transformRect(
      descendant.getTransformTo(child),
      rect ?? descendant.paintBounds,
    );
    final offset = revealHorizontally(
      local,
      center: false,
      duration: duration,
      curve: curve,
    );
    final shown = Rect.fromLTRB(
      local.left * _scale - offset,
      local.top * _scale,
      local.right * _scale - offset,
      local.bottom * _scale,
    );
    super.showOnScreen(
      descendant: this,
      rect: shown,
      duration: duration,
      curve: curve,
    );
  }

  bool _reconcileScheduled = false;

  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    if (hasSize &&
        (child?.hasSize ?? true) &&
        heightAtScale(value) == size.height) {
      markNeedsPaint();
    } else {
      markNeedsLayout();
    }
    markNeedsSemanticsUpdate();
  }

  double _offsetX;
  set offsetX(double value) {
    if (value == _offsetX) return;
    _offsetX = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  double maxOffsetAtScale(double scale) => hasSize
      ? math.max(0.0, (child?.size.width ?? 0) * scale - size.width)
      : 0;

  double heightAtScale(double scale) =>
      constraints.constrainHeight((child?.size.height ?? 0) * scale);

  double get _paintOffset =>
      _offsetX.clamp(0.0, maxOffsetAtScale(_scale)).toDouble();

  bool get _identity => _scale == 1 && _paintOffset == 0;

  Matrix4 get _transform =>
      Matrix4.translationValues(-_paintOffset, 0, 0)
        ..multiply(Matrix4.diagonal3Values(_scale, _scale, 1));

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width, child.size.height * _scale),
    );
    if (_offsetX != _paintOffset && !_reconcileScheduled) {
      _reconcileScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _reconcileScheduled = false;
        if (attached) onViewportChanged();
      });
    }
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final childSize = child.getDryLayout(constraints);
    return constraints.constrain(
      Size(childSize.width, childSize.height * _scale),
    );
  }

  // The body is painted scaled from the top, so its baseline scales too.
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final result = child?.getDistanceToActualBaseline(baseline);
    return result == null ? null : result * _scale;
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final result = child?.getDryBaseline(constraints, baseline);
    return result == null ? null : result * _scale;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(width) * _scale;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(width) * _scale;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (_identity) {
      // Release the clip and transform layers of a previous zoomed paint.
      layer = null;
      _zoomLayer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    // The zoomed body is wider than the screen: show only the panned slice.
    layer = context.pushClipRect(needsCompositing, offset, Offset.zero & size, (
      context,
      offset,
    ) {
      _zoomLayer.layer = context.pushTransform(
        needsCompositing,
        offset,
        _transform,
        (context, offset) => context.paintChild(child, offset),
        oldLayer: _zoomLayer.layer,
      );
    }, oldLayer: layer is ClipRectLayer ? layer as ClipRectLayer : null);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    if (_identity) return child.hitTest(result, position: position);
    if (!(Offset.zero & size).contains(position)) return false;
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (!_identity) transform.multiply(_transform);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      _identity ? null : Offset.zero & size;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config.isSemanticBoundary = true;
    if (!hasSize) return;
    final offset = _paintOffset;
    final max = maxOffsetAtScale(_scale);
    final delta = size.width * 0.8;
    if (offset < max - 0.5) {
      config.onScrollLeft = () => onRevealPan?.call(
        math.min(offset + delta, max),
        Duration.zero,
        Curves.linear,
      );
    }
    if (offset > 0.5) {
      config.onScrollRight = () => onRevealPan?.call(
        math.max(0, offset - delta),
        Duration.zero,
        Curves.linear,
      );
    }
  }

  @override
  void dispose() {
    _zoomLayer.layer = null;
    super.dispose();
  }
}

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'zoom_surface.dart';

/// Lets the innermost interested surface consume wheel or scale input.
void handleHtmlZoomSignal(
  BuildContext context,
  HtmlZoomSurface surface,
  PointerSignalEvent event,
) {
  final resolver = GestureBinding.instance.pointerSignalResolver;
  switch (event) {
    case PointerScaleEvent(:final position, :final scale):
      if (!surface.wheelZoom || !scale.isFinite || scale <= 0) return;
      resolver.register(
        event,
        (_) => surface.scheduleZoom(scale, position, position),
      );
    case PointerScrollEvent(:final position, :final scrollDelta, :final kind):
      final dy = scrollDelta.dy;
      if (HardwareKeyboard.instance.isControlPressed) {
        if (!surface.wheelZoom || dy == 0) return;
        resolver.register(event, (_) {
          final ratio = math.exp(-dy / kDefaultMouseScrollToScaleFactor);
          surface.scheduleZoom(ratio, position, position);
        });
        return;
      }
      final modifiers = ScrollConfiguration.of(context).pointerAxisModifiers;
      final flip =
          kind == PointerDeviceKind.mouse &&
          HardwareKeyboard.instance.logicalKeysPressed.any(modifiers.contains);
      final dx = flip ? dy : scrollDelta.dx;
      if (!surface.canPan(-dx)) return;
      resolver.register(event, (_) {
        surface.interruptZoom();
        surface.panBy(-dx);
        final scroll = surface.verticalScroll;
        if (!flip &&
            dy != 0 &&
            scroll != null &&
            scroll.physics.shouldAcceptUserOffset(scroll)) {
          scroll.pointerScroll(
            scroll.axisDirection == AxisDirection.up ? -dy : dy,
          );
        }
      });
    case PointerScrollInertiaCancelEvent():
      surface.stopPan();
  }
}

/// Accepts a trackpad pinch only after its cumulative scale leaves the
/// dead zone. A pan-only sequence stays with the host's drag recognizer.
class HtmlTrackpadPinchRecognizer extends OneSequenceGestureRecognizer {
  HtmlTrackpadPinchRecognizer({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.trackpad});

  void Function(double ratio, Offset from, Offset to)? onUpdate;
  int? _pointer;
  bool _accepted = false;
  bool _pinching = false;
  double _lastScale = 1;
  Offset _lastFocal = Offset.zero;
  PointerPanZoomUpdateEvent? _pending;

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) =>
      _pointer == null && super.isPointerPanZoomAllowed(event);

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    super.addAllowedPointerPanZoom(event);
    startTrackingPointer(event.pointer, event.transform);
    _pointer = event.pointer;
    _lastFocal = event.position;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (_pointer != event.pointer) return;
    if (event case PointerPanZoomUpdateEvent(:final scale)) {
      if (!scale.isFinite || scale <= 0) return;
      if (!_pinching && scale >= 1 / 1.05 && scale <= 1.05) return;
      _pinching = true;
      if (_accepted) {
        _apply(event);
      } else {
        _pending = event;
        resolvePointer(event.pointer, GestureDisposition.accepted);
      }
    } else if (event is PointerPanZoomEndEvent || event is PointerCancelEvent) {
      if (!_accepted) {
        resolvePointer(event.pointer, GestureDisposition.rejected);
      }
      if (_pointer != null) _clear(event.pointer);
    }
  }

  void _apply(PointerPanZoomUpdateEvent event) {
    final focal = event.position + event.pan;
    onUpdate?.call(event.scale / _lastScale, _lastFocal, focal);
    _lastScale = event.scale;
    _lastFocal = focal;
  }

  @override
  void acceptGesture(int pointer) {
    if (_pointer != pointer) return;
    _accepted = true;
    if (_pending case final event?) _apply(event);
    _pending = null;
  }

  @override
  void rejectGesture(int pointer) {
    if (_pointer == pointer) _clear(pointer);
  }

  void _clear(int pointer) {
    stopTrackingPointer(pointer);
    _pointer = null;
    _accepted = false;
    _pinching = false;
    _lastScale = 1;
    _pending = null;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'trackpad pinch';
}

/// Recognises only two-finger pinches. A single finger never wins, so the
/// host's vertical scroll (and taps) keep the one-finger gestures.
class HtmlPinchGestureRecognizer extends OneSequenceGestureRecognizer {
  HtmlPinchGestureRecognizer({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.touch});

  void Function(double ratio, Offset previousFocal, Offset focal)? onUpdate;

  final _points = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _points[event.pointer] = event.position;
    // Claim both arenas on the second touch, before either axis drag can win.
    if (_points.length >= 2) resolve(GestureDisposition.accepted);
  }

  @override
  void handleNonAllowedPointer(PointerDownEvent event) {}

  @override
  void handleEvent(PointerEvent event) {
    if (!_points.containsKey(event.pointer)) return;
    if (event is PointerMoveEvent) {
      _move(event);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      resolvePointer(event.pointer, GestureDisposition.rejected);
      _stopPointer(event.pointer);
    }
  }

  void _move(PointerMoveEvent event) {
    final first = _points.entries.first;
    final second = _points.length >= 2 ? _points.entries.elementAt(1) : null;
    _points[event.pointer] = event.position;
    if (second == null ||
        (event.pointer != first.key && event.pointer != second.key)) {
      return;
    }
    final span = (first.value - second.value).distance;
    final a = _points[first.key]!;
    final b = _points[second.key]!;
    // Use consecutive positions of the same pair. A replacement pointer
    // starts from its own position and keeps the scale already on screen.
    if (span > 0) {
      onUpdate?.call(
        (a - b).distance / span,
        (first.value + second.value) / 2,
        (a + b) / 2,
      );
    }
  }

  @override
  void rejectGesture(int pointer) {
    _stopPointer(pointer);
    resolvePointer(pointer, GestureDisposition.rejected);
  }

  void _stopPointer(int pointer) {
    _points.remove(pointer);
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'pinch';
}

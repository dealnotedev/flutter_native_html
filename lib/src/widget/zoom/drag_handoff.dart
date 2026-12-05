import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Whether a horizontal content drag can move the scroll position.
bool htmlCanDragScroll(ScrollPosition position, double dx) {
  if (!position.hasPixels ||
      !position.hasContentDimensions ||
      !position.physics.shouldAcceptUserOffset(position)) {
    return false;
  }
  final delta = position.axisDirection == AxisDirection.left ? dx : -dx;
  return delta > 0
      ? position.pixels < position.maxScrollExtent - 0.5
      : delta < 0 && position.pixels > position.minScrollExtent + 0.5;
}

/// Decides whether to give a horizontal drag to an enclosing viewport
/// when the initial motion reaches the usual drag threshold.
class HtmlBlockDragRecognizer extends HorizontalDragGestureRecognizer {
  HtmlBlockDragRecognizer({
    super.supportedDevices,
    required this.shouldHandOff,
  }) {
    onlyAcceptDragOnThreshold = true;
  }

  final bool Function(double dx) shouldHandOff;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    if (!super.hasSufficientGlobalDistanceToAccept(
      pointerDeviceKind,
      deviceTouchSlop,
    )) {
      return false;
    }
    if (shouldHandOff(globalDistanceMoved)) {
      resolve(GestureDisposition.rejected);
      return false;
    }
    return true;
  }
}

/// Claims diagonal and horizontal gestures that a zoom surface can move.
/// A vertical gesture stays with the host's ordinary scroll recognizer.
class HtmlZoomPanRecognizer extends PanGestureRecognizer {
  HtmlZoomPanRecognizer({super.debugOwner}) {
    onlyAcceptDragOnThreshold = true;
  }

  bool Function(double dx)? canPan;
  bool isDiagonal = false;
  final _motion = <int, Offset>{};

  @override
  void handleEvent(PointerEvent event) {
    final delta = switch (event) {
      PointerMoveEvent() => event.delta,
      PointerPanZoomUpdateEvent() => event.panDelta,
      _ => null,
    };
    if (delta != null) {
      final movement = (_motion[event.pointer] ?? Offset.zero) + delta;
      _motion[event.pointer] = movement;
      if (movement.distance > computeHitSlop(event.kind, gestureSettings) &&
          globalDistanceMoved <= computeHitSlop(event.kind, gestureSettings)) {
        final dx = movement.dx.abs();
        final dy = movement.dy.abs();
        if (dy >= 2 * dx || !(canPan?.call(movement.dx) ?? false)) {
          resolvePointer(event.pointer, GestureDisposition.rejected);
          return;
        }
        isDiagonal = dx < 2 * dy;
      }
    }
    super.handleEvent(event);
    if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _motion.remove(event.pointer);
    }
  }

  @override
  void rejectGesture(int pointer) {
    _motion.remove(pointer);
    super.rejectGesture(pointer);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved > computeHitSlop(pointerDeviceKind, gestureSettings);
}

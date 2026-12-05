import 'package:flutter/widgets.dart';

/// Operations input handlers can share between a box and a sliver zoom.
abstract interface class HtmlZoomSurface {
  Rect get visibleRect;
  RenderBox? get zoomChild;
  ScrollPosition? get verticalScroll;
  bool get wheelZoom;
  bool canPan(double delta);
  void panBy(double delta);
  void scheduleZoom(double ratio, Offset from, Offset to);
  void interruptZoom();
  void stopPan();
}

/// Lets the controller drive a box or sliver without owning its layout.
abstract interface class HtmlZoomDriver {
  Rect get visibleRect;
  Duration get defaultZoomDuration;
  double? get pendingZoomTarget;
  bool get isZoomAnimating;
  void interruptZoom();
  Future<void> scaleTo(
    double scale,
    Offset? focal,
    Duration duration,
    Curve curve, {
    double? targetOffset,
    bool followMinimum = false,
  });
  Future<void> panToOffset(double offset, Duration duration, Curve curve);
}

/// Exposes a zoom surface to nested block scrollers and selection.
class HtmlZoomSurfaceScope extends InheritedWidget {
  const HtmlZoomSurfaceScope({
    super.key,
    required this.surface,
    required super.child,
  });

  final HtmlZoomSurface surface;

  static HtmlZoomSurface? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HtmlZoomSurfaceScope>()?.surface;

  @override
  bool updateShouldNotify(HtmlZoomSurfaceScope oldWidget) =>
      !identical(surface, oldWidget.surface);
}

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../controller/capture.dart';

/// Paints a lazy offscreen viewport and advances through it one tile at a
/// time. The pipeline prepares layers without submitting anything to a view.
Future<bool> captureHtmlSliver({
  required BuildContext context,
  required double width,
  required HtmlCaptureSession capture,
  required Widget Function(ScrollController scroll) build,
  required double? Function() messageExtent,
  required bool Function() hasPendingImages,
  required bool Function() stillCurrent,
}) async {
  final view = View.maybeOf(context);
  if (view == null || !width.isFinite || width <= 0) return false;
  final tile = capture.tileHeightFor(width);
  if (tile <= 0) return false;
  final viewportSize = Size(width, tile);
  final boundary = RenderRepaintBoundary();
  final focus = FocusManager();
  final scroll = _CaptureScrollController();
  final widgets = BuildOwner(focusManager: focus);
  final pipeline = PipelineOwner();
  final render = RenderView(
    view: view,
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(viewportSize),
      physicalConstraints: BoxConstraints.tight(viewportSize),
    ),
    child: boundary,
  );
  pipeline.rootNode = render;
  render.prepareInitialFrame();
  RenderObjectToWidgetElement<RenderBox>? element;

  void frame() {
    widgets.buildScope(element!);
    pipeline.flushLayout();
    pipeline.flushCompositingBits();
    pipeline.flushPaint();
    widgets.finalizeTree();
  }

  try {
    final inherited = InheritedTheme.captureAll(
      context,
      Localizations.override(
        context: context,
        child: MediaQuery(
          data: MediaQuery.maybeOf(context) ?? MediaQueryData.fromView(view),
          child: DefaultSelectionStyle(
            selectionColor: DefaultSelectionStyle.of(context).selectionColor,
            cursorColor: DefaultSelectionStyle.of(context).cursorColor,
            mouseCursor: DefaultSelectionStyle.of(context).mouseCursor,
            child: Directionality(
              textDirection: Directionality.of(context),
              child: build(scroll),
            ),
          ),
        ),
      ),
    );
    element = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: inherited,
    ).attachToRenderTree(widgets);
    frame();

    var top = 0.0;
    while (stillCurrent() && scroll.hasClients) {
      final extent = messageExtent();
      if (extent == null) return false;
      if (top >= extent - 0.0001) return top > 0;
      final position = scroll.position;
      void seek() {
        final offset = top
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if (offset != position.pixels) position.jumpTo(offset);
        frame();
      }

      seek();
      final decode = Stopwatch()..start();
      while (hasPendingImages() &&
          stillCurrent() &&
          decode.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        if (!stillCurrent()) break;
        seek();
      }
      if (!stillCurrent()) return false;
      // Newly measured chunks can change the estimated scroll extent.
      seek();
      final exact = messageExtent();
      if (exact == null) return false;
      if (top >= exact - 0.0001) return top > 0;
      final inViewport = math.max(0.0, top - position.pixels);
      final height = math.min(tile - inViewport, exact - top);
      if (height <= 0) return false;
      // The tile takes only the message, cropping the last viewport when
      // its scroll position was clamped at the end of the document.
      // ignore: invalid_use_of_protected_member
      final layer = boundary.layer;
      if (layer is! OffsetLayer) return false;
      final delivered = await capture.deliver(
        layer,
        Rect.fromLTWH(0, inViewport, width, height),
        stillCurrent: stillCurrent,
      );
      if (!delivered) return false;
      top += height;
    }
    return false;
  } finally {
    if (element != null) {
      RenderObjectToWidgetAdapter<RenderBox>(
        container: boundary,
      ).attachToRenderTree(widgets, element);
      widgets.buildScope(element);
      widgets.finalizeTree();
    }
    pipeline.rootNode = null;
    render.child = null;
    boundary.dispose();
    render.dispose();
    pipeline.dispose();
    scroll.dispose();
    focus.dispose();
  }
}

class _CaptureScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _CaptureScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _CaptureScrollPosition extends ScrollPositionWithSingleContext {
  _CaptureScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  @override
  void jumpTo(double value) {
    // The capture pipeline has no app scroll-notification context.
    if (value != pixels) forcePixels(value);
  }
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Paints a lazy offscreen viewport and advances through it one tile at a
/// time. The pipeline prepares layers without submitting anything to a view.
Future<List<ui.Image>> captureHtmlSliver({
  required BuildContext context,
  required double width,
  required double pixelRatio,
  required double maxTileHeight,
  required Widget Function(ScrollController scroll) build,
  required double? Function() messageExtent,
  required bool Function() hasPendingImages,
  required bool Function() stillCurrent,
}) async {
  final view = View.maybeOf(context);
  if (view == null ||
      !width.isFinite ||
      width <= 0 ||
      !pixelRatio.isFinite ||
      pixelRatio <= 0 ||
      !maxTileHeight.isFinite ||
      maxTileHeight <= 0) {
    return const [];
  }
  final tile = math.max(1.0, (maxTileHeight / pixelRatio).floorToDouble());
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
  final images = <ui.Image>[];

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
      if (extent == null || top >= extent - 0.0001) break;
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
      if (!stillCurrent()) break;
      // Newly measured chunks can change the estimated scroll extent.
      seek();
      final exact = messageExtent();
      if (exact == null || top >= exact - 0.0001) break;
      final inViewport = math.max(0.0, top - position.pixels);
      final height = math.min(tile - inViewport, exact - top);
      if (height <= 0) break;
      // The tile takes only the message, cropping the last viewport when
      // its scroll position was clamped at the end of the document.
      // ignore: invalid_use_of_protected_member
      final layer = boundary.layer;
      if (layer is! OffsetLayer) break;
      images.add(
        await layer.toImage(
          Rect.fromLTWH(0, inViewport, width, height),
          pixelRatio: pixelRatio,
        ),
      );
      top += height;
    }
    if (stillCurrent()) return images;
    for (final image in images) {
      image.dispose();
    }
    return const [];
  } catch (_) {
    for (final image in images) {
      image.dispose();
    }
    rethrow;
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

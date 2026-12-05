import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../rendering/layout/inline_selection.dart';
import '../zoom/zoom_surface.dart';

/// Extends an active selection by scrolling a viewport outside the message.
class HtmlSelectionAutoScroll extends StatefulWidget {
  const HtmlSelectionAutoScroll({super.key, required this.child});

  final Widget child;

  @override
  State<HtmlSelectionAutoScroll> createState() =>
      _HtmlSelectionAutoScrollState();
}

class _HtmlSelectionAutoScrollState extends State<HtmlSelectionAutoScroll> {
  late final _delegate = _AutoScrollDelegate(context);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerUp: (_) => _delegate.stop(),
    onPointerCancel: (_) => _delegate.stop(),
    child: SelectionContainer(delegate: _delegate, child: widget.child),
  );

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }
}

class _AutoScrollDelegate extends HtmlSelectionDelegate {
  _AutoScrollDelegate(this.context);

  final BuildContext context;
  static const _stepDuration = Duration(microseconds: 33333);
  EdgeDraggingAutoScroller? _scroller;
  Timer? _stopTimer;
  Timer? _panTimer;

  @override
  SelectionResult handleSelectionEdgeUpdate(SelectionEdgeUpdateEvent event) {
    final result = super.handleSelectionEdgeUpdate(event);
    final point = event.globalPosition;
    if (!point.isFinite) return result;
    final vertical = _scrollVertically(point);
    final horizontal = _panHorizontally(point);
    _stopTimer?.cancel();
    if (!vertical && !horizontal) return result;
    // Selection handles can live in an overlay. On release, the region
    // stops delivering edge events even when our Listener cannot see the up.
    _stopTimer = Timer(_stepDuration, stop);
    return SelectionResult.pending;
  }

  bool _scrollVertically(Offset point) {
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    final box = scrollable?.context.findRenderObject();
    if (scrollable == null || box is! RenderBox || !box.hasSize) {
      _scroller?.stopAutoScroll();
      return false;
    }
    final local = box.globalToLocal(point);
    if (local.dy >= 0 && local.dy <= box.size.height) {
      _scroller?.stopAutoScroll();
      return false;
    }
    if (!identical(_scroller?.scrollable, scrollable)) {
      _scroller?.stopAutoScroll();
      _scroller = EdgeDraggingAutoScroller(scrollable, velocityScalar: 30);
    }
    final target = Rect.fromCenter(center: point, width: 0, height: 0);
    _scroller!.startAutoScrollIfNecessary(target);
    return _scroller!.scrolling;
  }

  bool _panHorizontally(Offset point) {
    final surface = HtmlZoomSurfaceScope.maybeOf(context);
    if (surface == null) return false;
    final visible = surface.visibleRect;
    final dx = point.dx < visible.left
        ? visible.left - point.dx
        : point.dx > visible.right
        ? visible.right - point.dx
        : 0.0;
    if (!surface.canPan(dx)) return false;
    if (_panTimer?.isActive ?? false) return true;
    surface.panBy(dx.clamp(-20, 20).toDouble());
    _panTimer = Timer(_stepDuration, () {});
    return true;
  }

  void stop() {
    _stopTimer?.cancel();
    _panTimer?.cancel();
    _scroller?.stopAutoScroll();
  }

  @override
  SelectionResult handleClearSelection(ClearSelectionEvent event) {
    stop();
    return super.handleClearSelection(event);
  }

  @override
  SelectionResult handleSelectAll(SelectAllSelectionEvent event) {
    stop();
    return super.handleSelectAll(event);
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

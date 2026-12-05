import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../rendering/layout/block_overflow_scroll.dart'
    show RenderBlockScrollViewport;
import '../html_email_zoom.dart' show HtmlZoomRevealBox;
import '../sliver/sliver_zoom.dart' show RenderHtmlSliverZoom;

/// How a reveal places its rect.
enum HtmlRevealMode {
  /// Nothing moves along an axis where the rect is fully visible; otherwise
  /// the rect is centred along that axis (Chrome's find,
  /// `ScrollIntoViewIfNeeded` with `CenterIfNeeded`).
  centerIfNeeded,

  /// The rect's top goes to the top of every vertical scrollable (a
  /// fragment navigation); horizontally only its start edge is revealed.
  top,
}

/// The scrollables a view's reveals may move: the ones inside the message
/// (the horizontal scroller of `HtmlOverflowStrategy.horizontalScroll` and
/// the block scrollers of `scrollableBlocks`), which report themselves
/// through scroll notifications, and the host's around the view.
class HtmlRevealScrollables {
  final _inner = <ScrollableState>{};

  /// Remembers the scrollable that sent [notification] from inside the
  /// message.
  void note(Notification notification) {
    final context = switch (notification) {
      ScrollNotification(:final context) => context,
      ScrollMetricsNotification(:final context) => context,
      _ => null,
    };
    if (context == null || !context.mounted) return;
    final state = context.findAncestorStateOfType<ScrollableState>();
    if (state != null) _inner.add(state);
  }

  /// The scrollables by the render object of their `Scrollable`: the inner
  /// ones still mounted and the host's above [viewContext].
  Map<RenderObject, ScrollableState> byRenderObject(BuildContext viewContext) {
    final result = <RenderObject, ScrollableState>{};
    _inner.removeWhere((state) => !state.mounted);
    for (final state in _inner) {
      final box = state.context.findRenderObject();
      if (box != null) result[box] = state;
    }
    var outer = viewContext.findAncestorStateOfType<ScrollableState>();
    while (outer != null) {
      final box = outer.context.findRenderObject();
      if (box != null) result[box] = outer;
      outer = outer.context.findAncestorStateOfType<ScrollableState>();
    }
    return result;
  }

  /// Forgets the inner scrollables (a new build of the message).
  void clear() => _inner.clear();
}

/// Reveals [rect] (in [target]'s coordinates): every enclosing scrollable
/// in [scrollables] and the pinch-zoom pan move as [mode] says, innermost
/// first, over [duration] with [curve] (jumps for [Duration.zero]).
///
/// Above [viewRoot] (the view's outermost render object) only vertical
/// scrollables move, so a host's horizontal pager keeps its page.
/// Completes when every movement has.
Future<void> revealRect({
  required RenderObject target,
  required Rect rect,
  required RenderObject viewRoot,
  required Map<RenderObject, ScrollableState> scrollables,
  required HtmlRevealMode mode,
  Duration duration = Duration.zero,
  Curve curve = Curves.easeInOut,
}) {
  if (!target.attached) return Future.value();
  final moves = <Future<void>>[];
  var insideView = true;
  var r = rect;
  RenderObject child = target;
  var parent = child.parent;
  while (parent != null) {
    if (parent is HtmlZoomRevealBox && insideView) {
      final zoom = parent;
      // The zoom's child is the unscaled body: [r] is in its coordinates.
      final offset = zoom.revealHorizontally(
        r,
        center: mode == HtmlRevealMode.centerIfNeeded,
        duration: duration,
        curve: curve,
      );
      final scale = zoom.revealScale;
      r = Rect.fromLTRB(
        r.left * scale - offset,
        r.top * scale,
        r.right * scale - offset,
        r.bottom * scale,
      );
    } else {
      final zoom = parent is RenderHtmlSliverZoom && insideView ? parent : null;
      final desired = zoom?.panToReveal(
        r,
        center: mode == HtmlRevealMode.centerIfNeeded,
        duration: duration,
        curve: curve,
      );
      final transform = Matrix4.identity();
      parent.applyPaintTransform(child, transform);
      r = MatrixUtils.transformRect(transform, r);
      if (zoom != null && desired != null) {
        r = r.shift(Offset(zoom.revealOffsetX - desired, 0));
      }
    }
    final scrollable = scrollables[parent];
    if (parent is RenderBlockScrollViewport && parent.hasSize) {
      // A block scroller moves through its own position, also before its
      // scrollable has told the view about itself.
      final offset = parent.offset;
      if (offset is ScrollPosition) {
        r = _scroll(
          offset,
          AxisDirection.right,
          parent,
          r,
          mode: mode,
          allowHorizontal: insideView,
          duration: duration,
          curve: curve,
          moves: moves,
        );
      }
    } else if (scrollable != null && parent is RenderBox && parent.hasSize) {
      r = _scroll(
        scrollable.position,
        scrollable.axisDirection,
        parent,
        r,
        mode: mode,
        allowHorizontal: insideView,
        duration: duration,
        curve: curve,
        moves: moves,
      );
    }
    if (identical(parent, viewRoot)) insideView = false;
    child = parent;
    parent = child.parent;
  }
  return Future.wait(moves).then((_) {});
}

/// Scrolls [position] (scrolling towards [axisDirection], its viewport or
/// `Scrollable` rendering as [box], [r] in its coordinates) to reveal [r];
/// returns [r] where it lands.
Rect _scroll(
  ScrollPosition position,
  AxisDirection axisDirection,
  RenderBox box,
  Rect r, {
  required HtmlRevealMode mode,
  required bool allowHorizontal,
  required Duration duration,
  required Curve curve,
  required List<Future<void>> moves,
}) {
  final axis = axisDirectionToAxis(axisDirection);
  if (axis == Axis.horizontal && !allowHorizontal) return r;
  if (!position.hasPixels || !position.hasContentDimensions) return r;
  final vertical = axis == Axis.vertical;
  final extent = vertical ? box.size.height : box.size.width;
  final lead = vertical ? r.top : r.left;
  final trail = vertical ? r.bottom : r.right;
  double shift;
  if (mode == HtmlRevealMode.top && vertical) {
    shift = lead;
  } else if (mode == HtmlRevealMode.top) {
    // Only the start edge needs to show.
    if (lead >= -0.5 && lead <= extent + 0.5) return r;
    shift = lead;
  } else {
    if (lead >= -0.5 && trail <= extent + 0.5) return r;
    shift = (lead + trail) / 2 - extent / 2;
  }
  final reversed =
      axisDirection == AxisDirection.up || axisDirection == AxisDirection.left;
  final target = (position.pixels + (reversed ? -shift : shift))
      .clamp(position.minScrollExtent, position.maxScrollExtent)
      .toDouble();
  final applied = target - position.pixels;
  if (applied.abs() < 0.01) return r;
  if (duration == Duration.zero) {
    position.jumpTo(target);
  } else {
    moves.add(position.animateTo(target, duration: duration, curve: curve));
  }
  final moved = reversed ? -applied : applied;
  return r.shift(vertical ? Offset(0, -moved) : Offset(-moved, 0));
}

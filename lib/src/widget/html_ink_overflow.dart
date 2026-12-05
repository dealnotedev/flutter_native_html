import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A render box whose ink (the padding, border and background of its inline
/// boxes) may extend outside its bounds. Internal.
@internal
abstract interface class HtmlInkOverflow implements RenderBox {
  /// The rectangle its ink covers, in its own coordinates, when part of it
  /// lies outside its bounds; null when all of it lies inside.
  Rect? get inkOverflowRect;
}

/// The ink overflow of the message's inline boxes (links and padded spans)
/// at the view's top and bottom edges. Internal: the outermost widget of
/// `HtmlEmailView` when it neither scrolls horizontally nor zooms.
///
/// The layout size of the view does not change. Inline boxes whose ink
/// extends outside their own bounds register here
/// ([RenderHtmlInkOverflowScope.register]); [HtmlInkOverflowClip] extends
/// the view's clip vertically by them, so they are drawn as Chrome draws
/// them, and a position in that strip that the view's parent offers to the
/// view reaches the link drawn there.
///
/// Flutter routes a pointer only through render boxes whose bounds contain
/// it, so the strip is tappable only when the view's parent is larger
/// there (a `Padding`, a `Column`, a scroll view with spare viewport). A
/// host that sizes the view tightly never offers those positions.
@internal
class HtmlInkOverflowScope extends SingleChildRenderObjectWidget {
  /// Creates a scope around [child].
  const HtmlInkOverflowScope({super.key, super.child});

  @override
  RenderHtmlInkOverflowScope createRenderObject(BuildContext context) =>
      RenderHtmlInkOverflowScope();
}

/// The render object of [HtmlInkOverflowScope]. Internal.
@internal
class RenderHtmlInkOverflowScope extends RenderProxyBox {
  final _sources =
      <HtmlInkOverflow, bool Function(BoxHitTestResult, Offset)?>{};
  final _clips = <RenderHtmlInkOverflowClip>{};

  /// The nearest scope above [node], or null.
  static RenderHtmlInkOverflowScope? of(RenderObject node) {
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      if (parent is RenderHtmlInkOverflowScope) return parent;
    }
    return null;
  }

  /// The registered boxes (for tests).
  @visibleForTesting
  Iterable<HtmlInkOverflow> get debugSources => _sources.keys;

  /// Registers [source], whose ink extends outside its bounds, unless an
  /// overflow clip of the message (any clip between it and this scope other
  /// than the view's [HtmlInkOverflowClip]) cuts that ink anyway.
  void register(
    HtmlInkOverflow source, {
    bool Function(BoxHitTestResult, Offset)? hitTestInk,
  }) {
    if (_clippedBelow(source)) {
      unregister(source);
      return;
    }
    final wasRegistered = _sources.containsKey(source);
    _sources[source] = hitTestInk;
    if (!wasRegistered) _changed();
  }

  /// Unregisters [source].
  void unregister(HtmlInkOverflow source) {
    if (!_sources.containsKey(source)) return;
    _sources.remove(source);
    _changed();
  }

  bool _clippedBelow(RenderObject source) {
    for (var node = source.parent; node != null; node = node.parent) {
      if (identical(node, this)) return false;
      if (node is RenderHtmlInkOverflowClip) continue;
      if (node is RenderClipRect ||
          node is RenderClipRRect ||
          node is RenderClipOval ||
          node is RenderClipPath) {
        return true;
      }
    }
    return true;
  }

  void _changed() {
    for (final clip in _clips) {
      clip.markNeedsPaint();
    }
  }

  /// The vertical extent of the registered ink in [target]'s coordinates
  /// (a box between this scope and the sources): the union of their ink
  /// rectangles below [target], or null when there is none.
  Rect? inkBoundsIn(RenderObject target) {
    Rect? bounds;
    for (final source in _sources.keys) {
      final rect = source.inkOverflowRect;
      if (rect == null || !source.attached || !_isBelow(source, target)) {
        continue;
      }
      final mapped = MatrixUtils.transformRect(
        source.getTransformTo(target),
        rect,
      );
      bounds = bounds == null ? mapped : bounds.expandToInclude(mapped);
    }
    return bounds;
  }

  static bool _isBelow(RenderObject node, RenderObject ancestor) {
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      if (identical(parent, ancestor)) return true;
    }
    return false;
  }

  /// Tries ink outside this box after a neighbouring chunk's ordinary hit.
  bool hitTestOverflow(BoxHitTestResult result, Offset position) {
    if (position.dx < 0 || position.dx >= size.width) return false;
    if (size.contains(position)) return false;
    return _hitUnreachable(result, position, includeTapBands: true);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      // Ink a box draws beyond one of its parents (a block link that
      // negative margins pull past its parent's content box) is not
      // reached through that parent: it is tested first, as it is drawn
      // over the parent.
      if (_hitUnreachable(result, position)) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
      return super.hitTest(result, position: position);
    }
    // Above or below the view: only the ink of a registered box, and never
    // beside the view.
    if (position.dx < 0 || position.dx >= size.width) return false;
    for (final source in _sources.keys.toList().reversed) {
      final rect = source.inkOverflowRect;
      if (rect == null || !source.attached || !_isBelow(source, this)) {
        continue;
      }
      final transform = source.getTransformTo(this);
      if (!MatrixUtils.transformRect(transform, rect).contains(position)) {
        continue;
      }
      final inverse = Matrix4.tryInvert(transform);
      if (inverse == null) continue;
      final hit = result.addWithRawTransform(
        transform: inverse,
        position: position,
        hitTest: (result, local) => source.hitTest(result, position: local),
      );
      if (hit) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
    }
    return false;
  }
}

extension on RenderHtmlInkOverflowScope {
  /// Hit tests the registered boxes whose ink covers [position] (in this
  /// scope's coordinates) where the normal routing cannot reach it: a box
  /// between them and this scope does not contain it.
  bool _hitUnreachable(
    BoxHitTestResult result,
    Offset position, {
    bool includeTapBands = false,
  }) {
    for (final source in _sources.keys.toList().reversed) {
      final rect = source.inkOverflowRect;
      if (rect == null || !source.attached) continue;
      final path = <RenderObject>[];
      var below = false;
      for (RenderObject? node = source; node != null; node = node.parent) {
        if (identical(node, this)) {
          below = true;
          break;
        }
        path.add(node);
      }
      if (!below) continue;
      final transform = source.getTransformTo(this);
      if (!MatrixUtils.transformRect(transform, rect).contains(position)) {
        continue;
      }
      // Reachable when every box on the way contains the position.
      var reachable = true;
      for (final node in path.skip(1)) {
        if (node is! RenderBox || !node.hasSize) continue;
        final local = MatrixUtils.transformPoint(
          Matrix4.tryInvert(node.getTransformTo(this)) ?? Matrix4.identity(),
          position,
        );
        if (!node.size.contains(local)) {
          reachable = false;
          break;
        }
      }
      if (reachable) continue;
      // A box on the way that takes no pointers keeps them from the ink.
      if (path.any(
        (node) =>
            node is RenderIgnorePointer && node.ignoring ||
            node is RenderAbsorbPointer && node.absorbing ||
            node is RenderOffstage && node.offstage,
      )) {
        continue;
      }
      final inverse = Matrix4.tryInvert(transform);
      if (inverse == null) continue;
      final hit = result.addWithRawTransform(
        transform: inverse,
        position: position,
        hitTest: (result, local) {
          final hitTestInk = includeTapBands ? _sources[source] : null;
          return hitTestInk?.call(result, local) ??
              source.hitTest(result, position: local);
        },
      );
      if (!hit) continue;
      // The boxes on the way take the hit too, innermost first, as the
      // normal routing adds them: a link's listener among them reports it.
      for (final node in path.skip(1)) {
        if (node is! RenderBox) continue;
        final inverse = Matrix4.tryInvert(node.getTransformTo(this));
        if (inverse == null) continue;
        result.addWithRawTransform(
          transform: inverse,
          position: position,
          hitTest: (result, local) {
            result.add(BoxHitTestEntry(node, local));
            return true;
          },
        );
      }
      return true;
    }
    return false;
  }
}

/// The view's clip: its bounds, extended vertically (never horizontally)
/// by the ink of the inline boxes registered with the enclosing
/// [HtmlInkOverflowScope]. Without a scope it clips like a `ClipRect`.
/// Internal.
@internal
class HtmlInkOverflowClip extends SingleChildRenderObjectWidget {
  /// Clips [child] to its bounds and the registered ink above and below.
  const HtmlInkOverflowClip({super.key, super.child});

  @override
  RenderHtmlInkOverflowClip createRenderObject(BuildContext context) =>
      RenderHtmlInkOverflowClip();
}

/// The render object of [HtmlInkOverflowClip]. Internal.
///
/// A [RenderClipRect] (with a hard edge) whose rectangle is [clipRect], so
/// tools that look for clips in the render tree (tests, layout probes)
/// see the view's clip as one.
@internal
class RenderHtmlInkOverflowClip extends RenderClipRect {
  /// Creates the view's clip.
  RenderHtmlInkOverflowClip() : super(clipBehavior: Clip.hardEdge);

  RenderHtmlInkOverflowScope? _scope;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scope = RenderHtmlInkOverflowScope.of(this);
    _scope?._clips.add(this);
  }

  @override
  void detach() {
    _scope?._clips.remove(this);
    _scope = null;
    super.detach();
  }

  /// The rectangle painting is clipped to, in this box's coordinates.
  Rect get clipRect {
    final bounds = Offset.zero & size;
    final ink = _scope?.inkBoundsIn(this);
    if (ink == null) return bounds;
    return Rect.fromLTRB(
      0,
      math.min(0, ink.top),
      size.width,
      math.max(size.height, ink.bottom),
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => clipRect;

  @override
  bool get alwaysNeedsCompositing => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      layer = null;
      return;
    }
    // Paints the child itself: RenderClipRect.paint would push a second
    // clip with the same layer.
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      clipRect,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as ClipRectLayer?,
    );
  }

  @override
  void dispose() {
    layer = null;
    super.dispose();
  }
}

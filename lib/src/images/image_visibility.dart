import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'image_view_scope.dart';

/// Where a view's images are relative to the nearest scroll view's
/// viewport, deciding which ones decode and which release their bitmaps
/// (see `HtmlImageLoading`).
///
/// Evaluated at most once per frame, after a scroll, a layout or a zoom
/// change. The images' offsets inside the message are measured after a
/// layout and cached; a scroll or zoom only moves the message as a whole,
/// so it costs one transform, not a walk per image.
class HtmlImageVisibility {
  /// Creates the tracker of [scope]'s images.
  HtmlImageVisibility(this.scope);

  /// The view's images.
  final HtmlImageViewScope scope;

  final _boxes = <HtmlImageSlotHandle, RenderBox>{};
  final _offsets = <HtmlImageSlotHandle, Rect>{};
  final _distances = <HtmlImageSlotHandle, double>{};
  final _decoding = <HtmlImageSlotHandle>{};
  final _budgetEvictions = <HtmlImageSlotHandle>{};
  RenderBox? _root;
  ScrollableState? _scrollable;
  bool _offsetsDirty = true;
  bool _scheduled = false;
  bool _disposed = false;

  /// After memory pressure only visible images decode, until the reader
  /// scrolls.
  bool _holdOffscreen = false;

  /// How many times the images were evaluated (for tests).
  @visibleForTesting
  int debugEvaluations = 0;

  /// Whether the view has a scroll view around it. Without one every image
  /// counts as visible.
  bool get hasViewport => _scrollable != null;

  /// The message's root box, the frame of the cached offsets.
  set root(RenderBox? value) {
    if (identical(value, _root)) return;
    _root = value;
    markLayout();
  }

  /// The nearest scroll view around the message.
  set scrollable(ScrollableState? value) {
    if (identical(value, _scrollable)) return;
    _scrollable?.position.removeListener(_scrolled);
    _scrollable = value;
    value?.position.addListener(_scrolled);
    schedule();
  }

  void _scrolled() {
    _holdOffscreen = false;
    _budgetEvictions.clear();
    schedule();
  }

  /// The distance (logical px) of [slot] from the viewport when last
  /// evaluated, 0 when it is visible or unknown.
  double distanceOf(HtmlImageSlotHandle slot) => _distances[slot] ?? 0;

  /// Whether [slot] is near enough to decode right away (no viewport, or
  /// known to be within the decode distance).
  bool isNear(HtmlImageSlotHandle slot) {
    if (_scrollable == null) return true;
    final distance = _distances[slot];
    return distance != null && distance <= scope.loading.decodeDistance;
  }

  /// Tracks [slot], laid out as [box]. [decoding] tells whether the image
  /// decodes already (it started without waiting for the viewport).
  void register(
    HtmlImageSlotHandle slot,
    RenderBox box, {
    required bool decoding,
  }) {
    _boxes[slot] = box;
    if (decoding) _decoding.add(slot);
    _offsetsDirty = true;
    schedule();
  }

  /// Stops tracking [slot].
  void forget(HtmlImageSlotHandle slot) {
    _boxes.remove(slot);
    _offsets.remove(slot);
    _distances.remove(slot);
    _decoding.remove(slot);
    _budgetEvictions.remove(slot);
  }

  /// Something was laid out again: the cached offsets are stale.
  void markLayout() {
    _offsetsDirty = true;
    _budgetEvictions.clear();
    schedule();
  }

  /// Evaluates the images after the current frame.
  void schedule() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        _evaluate();
      })
      ..ensureVisualUpdate();
  }

  /// Releases every decoded image outside the viewport (memory pressure).
  void releaseOffscreen() {
    _holdOffscreen = true;
    _evaluate(force: true);
    for (final slot in List.of(_boxes.keys)) {
      if (slot.defersDecode && (_distances[slot] ?? 0) > 0) {
        _release(slot);
      }
    }
  }

  void _release(HtmlImageSlotHandle slot) {
    if (_decoding.remove(slot)) slot.setReleased(true);
  }

  void _decode(HtmlImageSlotHandle slot) {
    if (_decoding.add(slot)) slot.setReleased(false);
  }

  void _evaluate({bool force = false}) {
    if (_disposed || scope.disposed) return;
    debugEvaluations++;
    final root = _root;
    final scrollable = _scrollable;
    final viewportBox = scrollable?.context.findRenderObject();
    final hasViewport =
        root != null &&
        root.attached &&
        viewportBox is RenderBox &&
        viewportBox.attached &&
        viewportBox.hasSize;
    if (hasViewport && (_offsetsDirty || force)) {
      _offsetsDirty = false;
      for (final MapEntry(key: slot, value: box) in _boxes.entries) {
        if (!box.attached || !box.hasSize) continue;
        _offsets[slot] = MatrixUtils.transformRect(
          box.getTransformTo(root),
          Offset.zero & box.size,
        );
      }
    }
    Rect? viewport;
    Matrix4? toViewport;
    if (hasViewport) {
      toViewport = root.getTransformTo(viewportBox);
      viewport = Offset.zero & viewportBox.size;
    }
    final loading = scope.loading;
    final decodeDistance = _holdOffscreen ? 0.0 : loading.decodeDistance;
    for (final slot in List.of(_boxes.keys)) {
      var distance = 0.0;
      final offset = _offsets[slot];
      if (viewport != null && toViewport != null && offset != null) {
        final rect = MatrixUtils.transformRect(toViewport, offset);
        final dy = math.max(
          rect.top - viewport.bottom,
          viewport.top - rect.bottom,
        );
        final dx = math.max(
          rect.left - viewport.right,
          viewport.left - rect.right,
        );
        // A box with no paint transform (a sliver's kept-alive child is
        // painted nowhere) measures NaN: it is far away.
        distance = rect.isFinite
            ? math.max(0, math.max(dx, dy))
            : double.infinity;
      }
      _distances[slot] = distance;
      if (!slot.defersDecode) continue;
      // Between the two distances an image keeps its state.
      if (!loading.deferDecoding ||
          (distance <= decodeDistance &&
              (distance == 0 || !_budgetEvictions.contains(slot)))) {
        _decode(slot);
      } else if (distance > loading.releaseDistance) {
        _release(slot);
      }
    }
    _applyBudget(loading.maxDecodedBytes);
  }

  /// Releases the images farthest from the viewport (never visible ones)
  /// until the decoded bytes fit [budget].
  void _applyBudget(int? budget) {
    if (budget == null) return;
    var total = 0;
    final candidates = <HtmlImageSlotHandle>[];
    for (final slot in _boxes.keys) {
      if (!_decoding.contains(slot)) continue;
      total += slot.decodedBytes;
      if (slot.defersDecode && (_distances[slot] ?? 0) > 0) {
        candidates.add(slot);
      }
    }
    if (total <= budget) return;
    candidates.sort(
      (a, b) => (_distances[b] ?? 0).compareTo(_distances[a] ?? 0),
    );
    for (final slot in candidates) {
      if (total <= budget) break;
      total -= slot.decodedBytes;
      _budgetEvictions.add(slot);
      _release(slot);
    }
  }

  /// Stops listening.
  void dispose() {
    _disposed = true;
    _scrollable?.position.removeListener(_scrolled);

    _scrollable = null;
    _boxes.clear();
    _offsets.clear();
    _distances.clear();
    _decoding.clear();
    _budgetEvictions.clear();
  }
}

/// Marks the root of a view's message for [HtmlImageVisibility]: image
/// offsets are cached relative to it, and its layout invalidates them. It
/// also finds the nearest scroll view.
class HtmlImageRoot extends StatefulWidget {
  /// Tracks the images of [scope] below [child].
  const HtmlImageRoot({super.key, required this.scope, required this.child});

  /// The view's images.
  final HtmlImageViewScope scope;

  /// The message.
  final Widget child;

  @override
  State<HtmlImageRoot> createState() => _HtmlImageRootState();
}

class _HtmlImageRootState extends State<HtmlImageRoot> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.scope.visibility.scrollable = Scrollable.maybeOf(context);
  }

  @override
  void didUpdateWidget(covariant HtmlImageRoot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scope, widget.scope)) {
      widget.scope.visibility.scrollable = Scrollable.maybeOf(context);
    }
  }

  @override
  Widget build(BuildContext context) =>
      _ImageRootBox(scope: widget.scope, child: widget.child);
}

class _ImageRootBox extends SingleChildRenderObjectWidget {
  const _ImageRootBox({required this.scope, required super.child});

  final HtmlImageViewScope scope;

  @override
  _RenderImageRoot createRenderObject(BuildContext context) =>
      _RenderImageRoot(scope);

  @override
  void updateRenderObject(BuildContext context, _RenderImageRoot renderObject) {
    renderObject.scope = scope;
  }
}

class _RenderImageRoot extends RenderProxyBox {
  _RenderImageRoot(this._scope);

  HtmlImageViewScope _scope;
  set scope(HtmlImageViewScope value) {
    if (identical(value, _scope)) return;
    _scope = value;
    if (attached) value.visibility.root = this;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scope.visibility.root = this;
  }

  @override
  void detach() {
    _scope.visibility.root = null;
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _scope.visibility.markLayout();
  }
}

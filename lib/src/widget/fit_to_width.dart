import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Shrinks an oversized email to fit a narrow viewport, the way a mobile mail
/// client (or a mobile browser's viewport) presents one: the child is laid out
/// at its natural content width, then the whole thing is scaled down to the
/// available width. Content that already fits is left at scale 1.
///
/// [declaredWidthHint] is the widest fixed-pixel width resolved after `@media`.
/// The render object combines it with the child's minimum intrinsic width. The
/// latter captures compound layouts (for example 300px + 300px columns) and
/// unbreakable content, while ordinary wrapping text remains viewport-sized.
/// After layout the painted extent is checked as well, so content that paints
/// past its measured width (for example a fixed-width cell inside a shrunk
/// table) is scaled down once more instead of being cut off.
///
/// With [scaleDown] false the child is never scaled: it is laid out at
/// `max(viewportWidth, required width)` so that an enclosing horizontal
/// scroll view can pan across content wider than the viewport.
class FitToWidth extends SingleChildRenderObjectWidget {
  const FitToWidth({
    super.key,
    required this.declaredWidthHint,
    this.minScale = 0.5,
    this.textScaleFactor = 1,
    this.scaleDown = true,
    this.viewportWidth,
    this.onLayout,
    required Widget super.child,
  });

  final double declaredWidthHint;

  /// Lower bound for readable text. When the natural layout would require a
  /// smaller scale, the child is re-laid out at `viewport / minScale` so its
  /// painted extent still fits instead of becoming unreachable overflow.
  final double minScale;

  /// The reader's text magnification at the message's base font size.
  final double textScaleFactor;

  /// Whether oversized content is scaled down (fit to width) or laid out at
  /// its natural width for horizontal panning.
  final bool scaleDown;

  /// The visible width when the incoming constraints are unbounded (inside a
  /// horizontal scroll view). Null uses the incoming maximum width.
  final double? viewportWidth;

  /// Called after each layout (never for intrinsic or dry layouts) with
  /// the paint scale and the width the content needs.
  final FitToWidthLayoutCallback? onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderFitToWidth(declaredWidthHint, minScale, scaleDown, viewportWidth)
        ..textScaleFactor = textScaleFactor
        ..onLayout = onLayout;

  @override
  void updateRenderObject(BuildContext context, RenderFitToWidth renderObject) {
    renderObject
      ..declaredWidthHint = declaredWidthHint
      ..minScale = minScale
      ..textScaleFactor = textScaleFactor
      ..scaleDown = scaleDown
      ..viewportWidth = viewportWidth
      ..onLayout = onLayout;
  }
}

/// Receives the paint [scale] of a [FitToWidth] layout and the
/// [naturalWidth] its content needs.
typedef FitToWidthLayoutCallback =
    void Function(double scale, double naturalWidth);

class RenderFitToWidth extends RenderProxyBox {
  RenderFitToWidth(
    this._declaredWidthHint,
    this._minScale, [
    this._scaleDown = true,
    this._viewportWidth,
  ]);

  double _declaredWidthHint;
  set declaredWidthHint(double value) {
    if (value == _declaredWidthHint) return;
    _declaredWidthHint = value;
    markNeedsLayout();
  }

  double _minScale;
  set minScale(double value) {
    if (value == _minScale) return;
    _minScale = value;
    markNeedsLayout();
  }

  double _textScaleFactor = 1;
  set textScaleFactor(double value) {
    if (value == _textScaleFactor) return;
    _textScaleFactor = value;
    markNeedsLayout();
  }

  bool _scaleDown;
  set scaleDown(bool value) {
    if (value == _scaleDown) return;
    _scaleDown = value;
    markNeedsLayout();
  }

  double? _viewportWidth;
  set viewportWidth(double? value) {
    if (value == _viewportWidth) return;
    _viewportWidth = value;
    markNeedsLayout();
  }

  double _scale = 1.0;

  /// The current paint scale (1 when the content fits).
  double get scale => _scale;

  /// The width the content needs, as of the last layout: its minimum
  /// intrinsic width (or the declared-width hint) or its painted extent,
  /// whichever is wider.
  double get naturalWidth => _naturalWidth;
  double _naturalWidth = 0;

  /// Called after each layout with [scale] and [naturalWidth].
  FitToWidthLayoutCallback? onLayout;

  /// How often the child's minimum intrinsic width was computed. Intrinsics
  /// are cached until the child's subtree lays out again.
  @visibleForTesting
  int debugRequiredWidthComputations = 0;

  double? _requiredWidthCache;

  @override
  void markNeedsLayout() {
    // A descendant relayout (for example an image that finished loading)
    // reaches this box through the intrinsic cache; recompute then only.
    _requiredWidthCache = null;
    super.markNeedsLayout();
  }

  double _requiredWidth(RenderBox child) {
    final cached = _requiredWidthCache;
    if (cached != null) return cached;
    debugRequiredWidthComputations++;
    var intrinsic = 0.0;
    try {
      intrinsic = child.getMinIntrinsicWidth(double.infinity);
    } on FlutterError {
      // A custom handler may return a widget that does not support intrinsic
      // dimensions (LayoutBuilder is the common example). The declared-width
      // hint remains a safe fallback in that case.
    }
    if (!intrinsic.isFinite || intrinsic < 0) intrinsic = 0;
    return _requiredWidthCache = intrinsic > _declaredWidthHint
        ? intrinsic
        : _declaredWidthHint;
  }

  double _available(BoxConstraints constraints) =>
      constraints.hasBoundedWidth || _viewportWidth == null
      ? constraints.maxWidth
      : _viewportWidth!;

  double _minimumScaleFor(double available) =>
      _textScaleFactor <= 1 || !available.isFinite || available <= 0
      ? _minScale
      : math.max(
          _minScale,
          math.min(
            _minScale * _textScaleFactor,
            available / math.max(_declaredWidthHint, available),
          ),
        );

  ({double width, double scale}) _fit(RenderBox child, double available) {
    if (!available.isFinite) return (width: available, scale: 1);
    final required = _requiredWidth(child);
    if (!_scaleDown) {
      return (width: math.max(available, required), scale: 1);
    }
    if (required <= available + 0.5) return (width: available, scale: 1);
    final scale = available / required;
    final floor = _minimumScaleFor(available);
    return scale < floor
        ? (width: available / floor, scale: floor)
        : (width: required, scale: scale);
  }

  double _intrinsicHeight(double width, {required bool minimum}) {
    final child = this.child;
    if (child == null) return 0;
    final fit = _fit(child, width);
    final height = minimum
        ? child.getMinIntrinsicHeight(fit.width)
        : child.getMaxIntrinsicHeight(fit.width);
    return height * fit.scale;
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final child = this.child;
    if (child == null) return 0;
    final required = _requiredWidth(child);
    // Scaled content fits any width down to the minimum scale.
    return _scaleDown ? required * _minScale : required;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final child = this.child;
    if (child == null) return 0;
    return math.max(
      child.getMaxIntrinsicWidth(height),
      _scaleDown ? 0.0 : _requiredWidth(child),
    );
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, minimum: true);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, minimum: false);

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      _scale = 1.0;
      _naturalWidth = 0;
      onLayout?.call(_scale, _naturalWidth);
      return;
    }
    final available = _available(constraints);
    final fit = _fit(child, available);
    _scale = fit.scale;
    if (!_scaleDown) {
      child.layout(
        BoxConstraints(
          minWidth: fit.width.isFinite ? fit.width : 0,
          maxWidth: fit.width,
        ),
        parentUsesSize: true,
      );
      size = constraints.constrain(child.size);
      _naturalWidth = available.isFinite
          ? math.max(_requiredWidth(child), child.size.width)
          : child.size.width;
      onLayout?.call(_scale, _naturalWidth);
      return;
    }
    if (_scale == 1 && fit.width == constraints.maxWidth) {
      child.layout(constraints, parentUsesSize: true);
    } else {
      child.layout(BoxConstraints(maxWidth: fit.width), parentUsesSize: true);
    }
    var natural = available.isFinite ? _requiredWidth(child) : child.size.width;
    if (available.isFinite) {
      // The minimum intrinsic width can undercount what is painted (a
      // fixed-width box inside a shrunk cell, a nowrap run). Scale once more
      // so the painted extent fits as well, down to the minimum scale.
      final painted = _paintedRight(child);
      final extent = math.max(painted, child.size.width);
      if (extent * _scale > available + 0.5) {
        _scale = math.max(
          _minimumScaleFor(available),
          math.min(_scale, available / extent),
        );
      }
      if (_scale < 1 && extent > natural) natural = extent;
    }
    _naturalWidth = natural;
    size = constraints.constrain(
      Size(
        _scale == 1 ? child.size.width : constraints.maxWidth,
        child.size.height * _scale,
      ),
    );
    onLayout?.call(_scale, _naturalWidth);
  }

  /// The right edge of everything [root] paints, in its own coordinates.
  double _paintedRight(RenderBox root) {
    var right = 0.0;
    // Descendant sizes may only be read by their parents during layout;
    // a layout callback permits this read-only measurement in debug builds.
    invokeLayoutCallback<BoxConstraints>((_) {
      right = measurePaintedRight(root);
    });
    return right;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    final available = _available(constraints);
    final fit = _fit(child, available);
    if (!_scaleDown) {
      return constraints.constrain(
        child.getDryLayout(
          BoxConstraints(
            minWidth: fit.width.isFinite ? fit.width : 0,
            maxWidth: fit.width,
          ),
        ),
      );
    }
    if (fit.scale == 1) return child.getDryLayout(constraints);
    final childSize = child.getDryLayout(BoxConstraints(maxWidth: fit.width));
    return constraints.constrain(
      Size(constraints.maxWidth, childSize.height * fit.scale),
    );
  }

  // The child is painted scaled from the top-left corner, so its baseline
  // scales with it.
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final result = child?.getDistanceToActualBaseline(baseline);
    return result == null ? null : result * _scale;
  }

  // Mirrors computeDryLayout.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final child = this.child;
    if (child == null) return null;
    final fit = _fit(child, _available(constraints));
    if (!_scaleDown) {
      return child.getDryBaseline(
        BoxConstraints(
          minWidth: fit.width.isFinite ? fit.width : 0,
          maxWidth: fit.width,
        ),
        baseline,
      );
    }
    if (fit.scale == 1) return child.getDryBaseline(constraints, baseline);
    final result = child.getDryBaseline(
      BoxConstraints(maxWidth: fit.width),
      baseline,
    );
    return result == null ? null : result * fit.scale;
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1.0);

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (_scale == 1.0) {
      // Release the transform layer of a previous scaled paint.
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    if (_scale == 1.0) {
      return child.hitTest(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_scale != 1.0) transform.multiply(_transform);
  }
}

/// Excludes [child] from the minimum intrinsic width that [FitToWidth] scales
/// by, for content that shrinks to any width on its own (for example a
/// scale-down placeholder of a blocked image).
class FitToWidthMinContentExempt extends SingleChildRenderObjectWidget {
  const FitToWidthMinContentExempt({super.key, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMinContentExempt();
}

class _RenderMinContentExempt extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  // The child's baseline or none (RenderProxyBox treats none as unsupported
  // in debug builds).
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => child?.getDryBaseline(constraints, baseline);
}

/// The right edge of what [root] and its laid-out descendants paint, in
/// [root]'s coordinates, honouring paint transforms and clips.
///
/// Non-wrapping paragraphs count their full line width, which may exceed
/// their box. Offstage and fully transparent subtrees are skipped.
double measurePaintedRight(RenderBox root) {
  var right = root.hasSize ? root.size.width : 0.0;
  void visit(RenderObject node, Matrix4 transform, Rect? clip) {
    if (node is RenderOffstage && node.offstage ||
        node is RenderOpacity && node.opacity == 0) {
      return;
    }
    if (node is RenderBox && node.hasSize) {
      var bounds = Offset.zero & node.size;
      if (node is RenderParagraph && !node.softWrap) {
        final width = node.getMaxIntrinsicWidth(double.infinity);
        if (width > bounds.width) {
          bounds = Rect.fromLTWH(0, 0, width, bounds.height);
        }
      }
      var rect = MatrixUtils.transformRect(transform, bounds);
      if (clip != null) rect = rect.intersect(clip);
      if (!rect.isEmpty && rect.isFinite && rect.right > right) {
        right = rect.right;
      }
    }
    node.visitChildren((child) {
      final local = node.describeApproximatePaintClip(child);
      var childClip = clip;
      if (local != null) {
        final inRoot = MatrixUtils.transformRect(transform, local);
        childClip = clip == null ? inRoot : clip.intersect(inRoot);
      }
      final childTransform = transform.clone();
      node.applyPaintTransform(child, childTransform);
      visit(child, childTransform, childClip);
    });
  }

  root.visitChildren((child) {
    final transform = Matrix4.identity();
    root.applyPaintTransform(child, transform);
    final local = root.describeApproximatePaintClip(child);
    visit(child, transform, local);
  });
  return right;
}

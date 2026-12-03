/// Paints one CSS background layer: sizes the image (`background-size`),
/// places it in the positioning area (`background-origin`,
/// `background-position`), tiles it (`background-repeat`, with `space` and
/// `round`) and clips it to the painting area (`background-clip`).
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../css/css_background_values.dart';
import 'box_geometry.dart';
import 'css_gradient_shader.dart';

/// The most tiles one layer draws one by one (`space`, gradients); a
/// pathological tiny tile on a huge box stops there.
const int maxCssBackgroundTiles = 4096;

/// Where a layer's tiles go: the tile size, the first tile's position and
/// the step between tiles on each axis (null when the axis does not
/// repeat). Exposed for tests.
@immutable
class CssLayerTiling {
  /// A tiling of [tile]-sized tiles at [origin].
  const CssLayerTiling({
    required this.tile,
    required this.origin,
    this.stepX,
    this.stepY,
  });

  /// The size of one tile.
  final Size tile;

  /// The top-left corner of the positioned tile.
  final Offset origin;

  /// The horizontal distance between tiles, or null for one column.
  final double? stepX;

  /// The vertical distance between tiles, or null for one row.
  final double? stepY;

  /// The tile rectangles that intersect [area], at most
  /// [maxCssBackgroundTiles].
  List<Rect> tilesIn(Rect area) {
    List<double> positions(
      double origin,
      double? step,
      double from,
      double to,
      double size,
    ) {
      if (step == null || step <= 0) return [origin];
      final first = origin - ((origin - from) / step).ceil() * step;
      return [
        for (var at = first; at < to; at += step)
          if (at + size > from) at,
      ];
    }

    final xs = positions(origin.dx, stepX, area.left, area.right, tile.width);
    final ys = positions(origin.dy, stepY, area.top, area.bottom, tile.height);
    final result = <Rect>[];
    for (final y in ys) {
      for (final x in xs) {
        if (result.length >= maxCssBackgroundTiles) return result;
        final rect = Rect.fromLTWH(x, y, tile.width, tile.height);
        if (rect.overlaps(area)) result.add(rect);
      }
    }
    return result;
  }

  @override
  String toString() => 'CssLayerTiling($tile at $origin, step: $stepX, $stepY)';
}

/// The tiling of [layer] in [positioningArea] for an image of [intrinsic]
/// size (null for a gradient), or null when it paints nothing.
CssLayerTiling? cssLayerTiling(
  CssBackgroundLayer layer,
  Rect positioningArea,
  Size? intrinsic,
) {
  final area = positioningArea.size;
  var tile = layer.size.resolve(area, intrinsic);
  final repeat = layer.repeat;
  // `round`: rescale so a whole number of tiles fills the area; an `auto`
  // other side keeps the image's ratio.
  final autoHeight = layer.size.keyword == null && layer.size.height == null;
  final autoWidth = layer.size.keyword == null && layer.size.width == null;
  if (repeat.x == CssRepeat.round && tile.width > 0 && area.width > 0) {
    final count = math.max(1, (area.width / tile.width).round());
    final width = area.width / count;
    final height = repeat.y != CssRepeat.round && autoHeight
        ? tile.height * width / tile.width
        : tile.height;
    tile = Size(width, height);
  }
  if (repeat.y == CssRepeat.round && tile.height > 0 && area.height > 0) {
    final count = math.max(1, (area.height / tile.height).round());
    final height = area.height / count;
    final width = repeat.x != CssRepeat.round && autoWidth
        ? tile.width * height / tile.height
        : tile.width;
    tile = Size(width, height);
  }
  if (tile.width <= 0 ||
      tile.height <= 0 ||
      !tile.width.isFinite ||
      !tile.height.isFinite) {
    return null;
  }
  var origin = layer.position.place(positioningArea, tile);
  double? step(
    CssRepeat mode,
    double extent,
    double size,
    void Function(double start) anchor,
  ) {
    switch (mode) {
      case CssRepeat.noRepeat:
        return null;
      case CssRepeat.repeat || CssRepeat.round:
        return size;
      case CssRepeat.space:
        final count = (extent / size).floor();
        if (count < 2) return null;
        anchor(0);
        return size + (extent - count * size) / (count - 1);
    }
  }

  final stepX = step(repeat.x, area.width, tile.width, (_) {
    origin = Offset(positioningArea.left, origin.dy);
  });
  final stepY = step(repeat.y, area.height, tile.height, (_) {
    origin = Offset(origin.dx, positioningArea.top);
  });
  return CssLayerTiling(tile: tile, origin: origin, stepX: stepX, stepY: stepY);
}

/// Paints [layer] clipped to [paintingArea], positioned in
/// [positioningArea]: [gradient] or [image] (at [imageScale] image pixels
/// per logical pixel).
void paintCssBackgroundLayer(
  Canvas canvas,
  CssBackgroundLayer layer, {
  required RRect paintingArea,
  required Rect positioningArea,
  CssGradient? gradient,
  ui.Image? image,
  double imageScale = 1,
}) {
  if (layer.clip == CssBackgroundBox.text) return;
  final paint = paintingArea.outerRect;
  if (paint.isEmpty) return;
  final Size? intrinsic;
  if (image != null) {
    if (image.width <= 0 || image.height <= 0 || imageScale <= 0) return;
    intrinsic = Size(image.width / imageScale, image.height / imageScale);
  } else if (gradient != null) {
    intrinsic = null;
  } else {
    return;
  }
  final tiling = cssLayerTiling(layer, positioningArea, intrinsic);
  if (tiling == null) return;
  canvas.save();
  clipToShape(canvas, paintingArea);
  if (image != null) {
    _paintImage(canvas, image, tiling, paint);
  } else {
    _paintGradient(canvas, gradient!, tiling, paint);
  }
  canvas.restore();
}

void _paintImage(
  Canvas canvas,
  ui.Image image,
  CssLayerTiling tiling,
  Rect area,
) {
  final tile = tiling.tile;
  final repeatX = tiling.stepX != null;
  final repeatY = tiling.stepY != null;
  final spaced =
      (repeatX && tiling.stepX! != tile.width) ||
      (repeatY && tiling.stepY! != tile.height);
  final source = Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );
  // Smooth sampling: backgrounds are scaled to the device pixel ratio.
  final paint = Paint()..filterQuality = FilterQuality.medium;
  if (!repeatX && !repeatY) {
    canvas.drawImageRect(image, source, tiling.origin & tile, paint);
    return;
  }
  if (spaced) {
    for (final rect in tiling.tilesIn(area)) {
      canvas.drawImageRect(image, source, rect, paint);
    }
    return;
  }
  // One draw call for any number of tiles: an image shader repeated on the
  // repeating axes, the draw rectangle limited to the tile on the others.
  final matrix = Matrix4.identity()
    ..translateByDouble(tiling.origin.dx, tiling.origin.dy, 0, 1)
    ..scaleByDouble(tile.width / image.width, tile.height / image.height, 1, 1);
  paint.shader = ui.ImageShader(
    image,
    repeatX ? ui.TileMode.repeated : ui.TileMode.clamp,
    repeatY ? ui.TileMode.repeated : ui.TileMode.clamp,
    matrix.storage,
    filterQuality: FilterQuality.medium,
  );
  final rect = Rect.fromLTRB(
    repeatX ? area.left : tiling.origin.dx,
    repeatY ? area.top : tiling.origin.dy,
    repeatX ? area.right : tiling.origin.dx + tile.width,
    repeatY ? area.bottom : tiling.origin.dy + tile.height,
  ).intersect(area);
  if (rect.isEmpty) return;
  canvas.drawRect(rect, paint);
}

void _paintGradient(
  Canvas canvas,
  CssGradient gradient,
  CssLayerTiling tiling,
  Rect area,
) {
  final local = Offset.zero & tiling.tile;
  Color? solid;
  final shader = cssGradientShader(
    gradient,
    local,
    solidColor: (color) => solid = color,
  );
  if (shader == null && solid == null) return;
  final paint = Paint();
  if (shader != null) {
    paint.shader = shader;
  } else {
    paint.color = solid!;
  }
  for (final rect in tiling.tilesIn(area)) {
    final visible = rect.intersect(area);
    if (visible.isEmpty) continue;
    canvas.save();
    canvas.translate(rect.left, rect.top);
    canvas.drawRect(visible.shift(-rect.topLeft), paint);
    canvas.restore();
  }
}

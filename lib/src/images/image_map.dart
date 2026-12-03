import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../widget/html_image.dart';

/// The shape of an image map `<area>`, in CSS px of the image.
sealed class HtmlAreaShape {
  const HtmlAreaShape();

  /// Whether the point [x], [y] (CSS px of the image) is inside.
  bool contains(double x, double y);

  /// Parses an area's `shape` and `coords`, or null when they are invalid.
  static HtmlAreaShape? parse(String? shape, String? coords) {
    final kind = (shape ?? 'rect').trim().toLowerCase();
    final numbers = htmlParseCoords(coords ?? '');
    switch (kind) {
      case '' || 'rect' || 'rectangle':
        if (numbers.length < 4) return null;
        return _Rect(
          Rect.fromLTRB(
            math.min(numbers[0], numbers[2]),
            math.min(numbers[1], numbers[3]),
            math.max(numbers[0], numbers[2]),
            math.max(numbers[1], numbers[3]),
          ),
        );
      case 'circle' || 'circ':
        if (numbers.length < 3 || numbers[2] < 0) return null;
        return _Circle(Offset(numbers[0], numbers[1]), numbers[2]);
      case 'poly' || 'polygon':
        if (numbers.length < 6) return null;
        return _Polygon([
          for (var i = 0; i + 1 < numbers.length; i += 2)
            Offset(numbers[i], numbers[i + 1]),
        ]);
      case 'default':
        return const _Everywhere();
    }
    return null;
  }
}

class _Rect extends HtmlAreaShape {
  const _Rect(this.rect);
  final Rect rect;

  @override
  bool contains(double x, double y) =>
      x >= rect.left && x < rect.right && y >= rect.top && y < rect.bottom;
}

class _Circle extends HtmlAreaShape {
  const _Circle(this.center, this.radius);
  final Offset center;
  final double radius;

  @override
  bool contains(double x, double y) =>
      (Offset(x, y) - center).distanceSquared <= radius * radius;
}

class _Polygon extends HtmlAreaShape {
  const _Polygon(this.points);
  final List<Offset> points;

  // Even-odd ray casting.
  @override
  bool contains(double x, double y) {
    var inside = false;
    for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
      final a = points[i];
      final b = points[j];
      if ((a.dy > y) != (b.dy > y) &&
          x < (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy) + a.dx) {
        inside = !inside;
      }
    }
    return inside;
  }
}

class _Everywhere extends HtmlAreaShape {
  const _Everywhere();

  @override
  bool contains(double x, double y) => true;
}

/// Parses `coords` with HTML's "rules for parsing a list of floating-point
/// numbers": separators are spaces, commas and semicolons, and each number
/// is read leniently (garbage after a number is ignored, garbage without
/// one is 0).
List<double> htmlParseCoords(String input) {
  final numbers = <double>[];
  final separators = RegExp(r'[\s,;]+');
  for (final token in input.trim().split(separators)) {
    if (token.isEmpty) continue;
    final match = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)').firstMatch(token);
    numbers.add(match == null ? 0 : double.parse(match[0]!));
  }
  return numbers;
}

final _maps = Expando<Map<String, dom.Element?>>('image maps');

/// The `<map>` an `<img usemap="#name">` uses: the first one named exactly
/// `name`, else the first whose name matches ASCII case-insensitively, else
/// the first whose `id` is `name`. Memoized per document.
dom.Element? htmlImageMapFor(dom.Element image) {
  final usemap = image.attributes['usemap']?.trim();
  if (usemap == null || !usemap.startsWith('#') || usemap.length < 2) {
    return null;
  }
  final name = usemap.substring(1);
  dom.Node root = image;
  while (root.parent != null) {
    root = root.parent!;
  }
  final cache = _maps[root] ??= {};
  if (cache.containsKey(name)) return cache[name];
  final maps = <dom.Element>[];
  void collect(dom.Node node) {
    for (final child in node.nodes) {
      if (child is! dom.Element) continue;
      if ((child.localName ?? '').toLowerCase() == 'map') maps.add(child);
      collect(child);
    }
  }

  collect(root);
  final lower = name.toLowerCase();
  final found =
      maps.where((m) => m.attributes['name'] == name).firstOrNull ??
      maps
          .where((m) => m.attributes['name']?.toLowerCase() == lower)
          .firstOrNull ??
      maps.where((m) => m.attributes['id'] == name).firstOrNull;
  cache[name] = found;
  return found;
}

/// One `<area>` of an image map, ready to render.
class HtmlImageMapArea {
  /// Describes an area.
  const HtmlImageMapArea(this.shape, this.child);

  /// Where it is, in CSS px of the image.
  final HtmlAreaShape shape;

  /// What handles it: a link box for an area with `href`, else a region
  /// that swallows taps.
  final Widget child;
}

/// The areas of an image map over an image: each covers its shape, the first
/// containing a point wins, and points outside every area reach the image.
///
/// Coordinates are CSS px of the image's [cssSize] (its declared size, else
/// its natural size from [runtime]), scaled to the rendered box. Desktop
/// browsers do not scale image maps; this view does because it shrinks
/// wide images into narrow columns.
class HtmlImageMapLayer extends StatelessWidget {
  /// Puts [areas] over [child], inside [insets] (its padding and border).
  const HtmlImageMapLayer({
    super.key,
    required this.areas,
    required this.insets,
    required this.cssSize,
    required this.runtime,
    required this.child,
  });

  /// The areas in tree order.
  final List<HtmlImageMapArea> areas;

  /// The image's padding and border.
  final EdgeInsets insets;

  /// The declared size, when both sides are known.
  final Size? cssSize;

  /// Where the natural size becomes known.
  final HtmlImageRuntime runtime;

  /// The image.
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      // Hit testing goes from the last child to the first: the first area
      // is on top.
      for (final area in areas.reversed)
        Positioned(
          left: insets.left,
          top: insets.top,
          right: insets.right,
          bottom: insets.bottom,
          child: _AreaRegion(
            shape: area.shape,
            cssSize: cssSize,
            runtime: runtime,
            child: area.child,
          ),
        ),
    ],
  );
}

/// A region that swallows taps: an area without `href`.
class HtmlInertArea extends StatelessWidget {
  /// Creates the region.
  const HtmlInertArea({super.key});

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    gestures: {
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (recognizer) => recognizer.onTap = () {},
          ),
    },
    child: const SizedBox.expand(),
  );
}

class _AreaRegion extends SingleChildRenderObjectWidget {
  const _AreaRegion({
    required this.shape,
    required this.cssSize,
    required this.runtime,
    required super.child,
  });

  final HtmlAreaShape shape;
  final Size? cssSize;
  final HtmlImageRuntime runtime;

  @override
  _RenderAreaRegion createRenderObject(BuildContext context) =>
      _RenderAreaRegion(shape, cssSize, runtime);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAreaRegion renderObject,
  ) {
    renderObject
      ..shape = shape
      ..cssSize = cssSize
      ..runtime = runtime;
  }
}

class _RenderAreaRegion extends RenderProxyBox {
  _RenderAreaRegion(this.shape, this.cssSize, this.runtime);

  HtmlAreaShape shape;
  Size? cssSize;
  HtmlImageRuntime runtime;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final css = cssSize ?? runtime.naturalSize ?? size;
    if (css.isEmpty || size.isEmpty) return false;
    final x = position.dx * css.width / size.width;
    final y = position.dy * css.height / size.height;
    if (!shape.contains(x, y)) return false;
    return super.hitTest(result, position: position);
  }
}

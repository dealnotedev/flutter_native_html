/// Computed values of the CSS background, box-shadow and outline
/// properties: background layers with their images (URLs and gradients),
/// sizes, positions, repeats, origins and clips; box shadows; outlines.
///
/// Lengths are computed: font-relative and viewport units are px, and
/// percentages are kept for the painter to resolve against the box.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'css_length.dart';
import 'html_style.dart';

/// A CSS `<image>` of a background layer: a [CssUrlImage] or a
/// [CssGradient].
@immutable
sealed class CssImage {
  const CssImage();

  /// This image with every colour it paints passed through [transform]:
  /// the colour stops of a gradient; a URL image has none.
  ///
  /// This is the single colour hook of background images. A colour policy
  /// (dark mode) transforms gradients by calling it with the same function
  /// it applies to background colours.
  CssImage mapColors(Color Function(Color color) transform);
}

/// A `url()` image.
@immutable
final class CssUrlImage extends CssImage {
  /// An image loaded from [url].
  const CssUrlImage(this.url);

  /// The URL as written (resolved by the image policy when painted).
  final String url;

  @override
  CssUrlImage mapColors(Color Function(Color color) transform) => this;

  @override
  bool operator ==(Object other) => other is CssUrlImage && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => 'CssUrlImage($url)';
}

/// One entry of a gradient's colour stop list: a colour stop, or an
/// interpolation hint ([isHint]) between two colour stops.
@immutable
final class CssGradientStop {
  /// A colour stop of [color], at [position] when given.
  const CssGradientStop(Color this.color, [this.position]);

  /// An interpolation hint at [position]: the point between the neighbouring
  /// stops where their colours mix half and half.
  const CssGradientStop.hint(CssLength this.position) : color = null;

  /// The stop's colour; null for a hint.
  final Color? color;

  /// The stop's position along the gradient ray: px or a percentage of its
  /// length (a math function may mix both), or null when the author gave
  /// none. Conic gradient positions are percentages of a full turn (angles
  /// are converted).
  final CssLength? position;

  /// Whether this is an interpolation hint rather than a colour stop.
  bool get isHint => color == null;

  /// This stop with its colour passed through [transform].
  CssGradientStop mapColor(Color Function(Color color) transform) =>
      color == null ? this : CssGradientStop(transform(color!), position);

  @override
  bool operator ==(Object other) =>
      other is CssGradientStop &&
      other.color == color &&
      other.position == position;

  @override
  int get hashCode => Object.hash(color, position);

  @override
  String toString() => isHint
      ? 'hint($position)'
      : '($color${position == null ? '' : ' $position'})';
}

/// A CSS gradient image: [CssLinearGradient], [CssRadialGradient] or
/// [CssConicGradient].
@immutable
sealed class CssGradient extends CssImage {
  const CssGradient({required this.stops, this.repeating = false});

  /// The colour stops and hints in source order. A stop written with two
  /// positions is two stops of the same colour.
  final List<CssGradientStop> stops;

  /// Whether this is a `repeating-*` gradient.
  final bool repeating;

  /// The colours of the stops (hints left out), in order.
  List<Color> get colors => [
    for (final stop in stops)
      if (stop.color != null) stop.color!,
  ];

  /// [stops] with every colour passed through [transform].
  @protected
  List<CssGradientStop> mappedStops(Color Function(Color color) transform) =>
      List.unmodifiable([for (final stop in stops) stop.mapColor(transform)]);

  @override
  CssGradient mapColors(Color Function(Color color) transform);
}

/// A point of a box: a share of its width and height plus px offsets
/// (`-webkit-gradient` points such as `left 10`, `50% 0`).
@immutable
final class CssBoxPoint {
  /// The point [x] of the width plus [dx] px, [y] of the height plus [dy].
  const CssBoxPoint(this.x, this.y, {this.dx = 0, this.dy = 0});

  /// Shares of the box's width and height.
  final double x, y;

  /// Px offsets.
  final double dx, dy;

  /// The point in [rect].
  Offset resolve(Rect rect) =>
      Offset(rect.left + x * rect.width + dx, rect.top + y * rect.height + dy);

  @override
  bool operator ==(Object other) =>
      other is CssBoxPoint &&
      other.x == x &&
      other.y == y &&
      other.dx == dx &&
      other.dy == dy;

  @override
  int get hashCode => Object.hash(x, y, dx, dy);

  @override
  String toString() => 'CssBoxPoint($x+${dx}px, $y+${dy}px)';
}

/// A `linear-gradient()` (also its `repeating-` and legacy `-webkit-`
/// forms).
@immutable
final class CssLinearGradient extends CssGradient {
  /// A gradient along [angle] degrees, or towards [corner], or along
  /// [line].
  const CssLinearGradient({
    required super.stops,
    super.repeating,
    this.angle = 180,
    this.corner,
    this.line,
  });

  /// The gradient line from its start to its end point, when the gradient
  /// names them: a legacy `-webkit-linear-gradient(left top, ...)` runs
  /// from that corner to the opposite one, and `-webkit-gradient(linear,
  /// ...)` between its two points. The stops are placed along it; [angle]
  /// and [corner] are then not used for painting.
  final (CssBoxPoint, CssBoxPoint)? line;

  /// The direction in degrees, CSS convention: 0 points up (`to top`) and
  /// angles turn clockwise, so 90 is `to right` and 180 (the default) `to
  /// bottom`. Ignored when [corner] is set.
  final double angle;

  /// `to <corner>`, as the corner's alignment (`to top right` is
  /// [Alignment.topRight]), or null for an [angle]. The angle of a corner
  /// gradient depends on the box: it is perpendicular to the diagonal that
  /// joins the two neighbouring corners.
  final Alignment? corner;

  /// The direction in degrees for a box of [size].
  double angleFor(Size size) {
    final corner = this.corner;
    if (corner == null) return angle;
    // Pointing into the corner's quadrant, perpendicular to the diagonal
    // through the two other corners: tan(angle) = height / width.
    final base = size.width <= 0 && size.height <= 0
        ? 45.0
        : _degrees(math.atan2(size.height, size.width));
    return switch ((corner.x > 0, corner.y > 0)) {
      (true, false) => base, // top right
      (true, true) => 180 - base, // bottom right
      (false, true) => 180 + base, // bottom left
      (false, false) => 360 - base, // top left
    };
  }

  @override
  CssLinearGradient mapColors(Color Function(Color color) transform) =>
      CssLinearGradient(
        stops: mappedStops(transform),
        repeating: repeating,
        angle: angle,
        corner: corner,
        line: line,
      );

  @override
  bool operator ==(Object other) =>
      other is CssLinearGradient &&
      other.repeating == repeating &&
      other.angle == angle &&
      other.corner == corner &&
      other.line == line &&
      listEquals(other.stops, stops);

  @override
  int get hashCode =>
      Object.hash(repeating, angle, corner, line, Object.hashAll(stops));

  @override
  String toString() =>
      'CssLinearGradient(${corner ?? '${angle}deg'}, $stops'
      '${repeating ? ', repeating' : ''})';
}

/// The ending shape of a radial gradient.
enum CssRadialShape {
  /// A circle.
  circle,

  /// An axis-aligned ellipse.
  ellipse,
}

/// A radial gradient's size keyword: which side or corner of the box the
/// ending shape meets.
enum CssRadialExtent {
  /// `closest-side`.
  closestSide,

  /// `closest-corner`.
  closestCorner,

  /// `farthest-side`.
  farthestSide,

  /// `farthest-corner` (the default).
  farthestCorner,
}

/// A `radial-gradient()` (also its `repeating-` and legacy `-webkit-`
/// forms).
@immutable
final class CssRadialGradient extends CssGradient {
  /// A gradient of [shape] around [center], sized by [extent] or by the
  /// explicit radii [radiusX] and [radiusY].
  const CssRadialGradient({
    required super.stops,
    super.repeating,
    this.shape = CssRadialShape.ellipse,
    this.extent = CssRadialExtent.farthestCorner,
    this.radiusX,
    this.radiusY,
    this.center = CssBackgroundPosition.center,
  });

  /// The ending shape.
  final CssRadialShape shape;

  /// The size keyword, or null when the size is explicit ([radiusX]).
  final CssRadialExtent? extent;

  /// The explicit horizontal radius (the circle's radius), or null.
  final CssLength? radiusX;

  /// The explicit vertical radius of an ellipse, or null.
  final CssLength? radiusY;

  /// The centre (`at <position>`), relative to the gradient box.
  final CssBackgroundPosition center;

  @override
  CssRadialGradient mapColors(Color Function(Color color) transform) =>
      CssRadialGradient(
        stops: mappedStops(transform),
        repeating: repeating,
        shape: shape,
        extent: extent,
        radiusX: radiusX,
        radiusY: radiusY,
        center: center,
      );

  @override
  bool operator ==(Object other) =>
      other is CssRadialGradient &&
      other.repeating == repeating &&
      other.shape == shape &&
      other.extent == extent &&
      other.radiusX == radiusX &&
      other.radiusY == radiusY &&
      other.center == center &&
      listEquals(other.stops, stops);

  @override
  int get hashCode => Object.hash(
    repeating,
    shape,
    extent,
    radiusX,
    radiusY,
    center,
    Object.hashAll(stops),
  );

  @override
  String toString() =>
      'CssRadialGradient(${shape.name} ${extent?.name ?? '$radiusX $radiusY'}'
      ' at $center, $stops${repeating ? ', repeating' : ''})';
}

/// A `conic-gradient()` (also its `repeating-` form).
@immutable
final class CssConicGradient extends CssGradient {
  /// A gradient turning around [center], starting at [from] degrees.
  const CssConicGradient({
    required super.stops,
    super.repeating,
    this.from = 0,
    this.center = CssBackgroundPosition.center,
  });

  /// The starting angle in degrees, clockwise from up.
  final double from;

  /// The centre (`at <position>`), relative to the gradient box.
  final CssBackgroundPosition center;

  @override
  CssConicGradient mapColors(Color Function(Color color) transform) =>
      CssConicGradient(
        stops: mappedStops(transform),
        repeating: repeating,
        from: from,
        center: center,
      );

  @override
  bool operator ==(Object other) =>
      other is CssConicGradient &&
      other.repeating == repeating &&
      other.from == from &&
      other.center == center &&
      listEquals(other.stops, stops);

  @override
  int get hashCode =>
      Object.hash(repeating, from, center, Object.hashAll(stops));

  @override
  String toString() =>
      'CssConicGradient(from ${from}deg at $center, $stops'
      '${repeating ? ', repeating' : ''})';
}

/// A computed `background-position` (also a gradient's `at <position>`):
/// an [alignment] of the image in the free space, then a fixed [offset].
///
/// Percentages are alignments (`0%` is -1, `50%` is 0, `100%` is 1) and
/// lengths are offsets from the named edge, so `right 10px top 20%` is the
/// alignment (1, -0.6) and the offset (-10, 0).
@immutable
final class CssBackgroundPosition {
  /// A position at [alignment], moved by [offset].
  const CssBackgroundPosition(this.alignment, [this.offset = Offset.zero]);

  /// `0% 0%`, the initial value.
  static const topLeft = CssBackgroundPosition(Alignment.topLeft);

  /// `center`.
  static const center = CssBackgroundPosition(Alignment.center);

  /// Where the image sits in the free space, -1 to 1 on each axis.
  final Alignment alignment;

  /// A fixed shift in logical px applied after [alignment].
  final Offset offset;

  /// The image's top-left corner when an image of [size] is positioned in
  /// [area].
  Offset place(Rect area, Size size) => Offset(
    area.left + (area.width - size.width) * (alignment.x + 1) / 2 + offset.dx,
    area.top + (area.height - size.height) * (alignment.y + 1) / 2 + offset.dy,
  );

  /// The point this position names in [box] (a gradient's centre).
  Offset pointIn(Rect box) => place(box, Size.zero);

  @override
  bool operator ==(Object other) =>
      other is CssBackgroundPosition &&
      other.alignment == alignment &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(alignment, offset);

  @override
  String toString() =>
      'CssBackgroundPosition($alignment${offset == Offset.zero ? '' : ', $offset'})';
}

/// The `cover` and `contain` keywords of `background-size`.
enum CssBackgroundSizeKeyword {
  /// `cover`: the smallest size that covers the positioning area.
  cover,

  /// `contain`: the largest size that fits in the positioning area.
  contain,
}

/// A computed `background-size`: [keyword], or a [width] and [height] where
/// null is `auto`.
@immutable
final class CssBackgroundSize {
  /// An explicit size; a null side is `auto`.
  const CssBackgroundSize({this.width, this.height}) : keyword = null;

  /// `cover` or `contain`.
  const CssBackgroundSize.keyword(CssBackgroundSizeKeyword this.keyword)
    : width = null,
      height = null;

  /// `auto`, the initial value.
  static const auto = CssBackgroundSize();

  /// `cover`.
  static const cover = CssBackgroundSize.keyword(
    CssBackgroundSizeKeyword.cover,
  );

  /// `contain`.
  static const contain = CssBackgroundSize.keyword(
    CssBackgroundSizeKeyword.contain,
  );

  /// `cover` or `contain`, or null for an explicit size.
  final CssBackgroundSizeKeyword? keyword;

  /// The width (px or a percentage of the positioning area), or null for
  /// `auto`.
  final CssLength? width;

  /// The height (px or a percentage of the positioning area), or null for
  /// `auto`.
  final CssLength? height;

  /// The size of an image of [intrinsic] size (null for an image without
  /// one, such as a gradient) in a positioning area of [area] size.
  Size resolve(Size area, Size? intrinsic) {
    final ratio =
        intrinsic != null && intrinsic.width > 0 && intrinsic.height > 0
        ? intrinsic.width / intrinsic.height
        : null;
    switch (keyword) {
      case CssBackgroundSizeKeyword.cover || CssBackgroundSizeKeyword.contain:
        if (ratio == null) return area;
        final byWidth = Size(area.width, area.width / ratio);
        final byHeight = Size(area.height * ratio, area.height);
        final cover = keyword == CssBackgroundSizeKeyword.cover;
        final widthCovers = byWidth.height >= area.height;
        return cover == widthCovers ? byWidth : byHeight;
      case null:
        break;
    }
    double? side(CssLength? length, double base) {
      if (length == null || length.isAuto) return null;
      final px = length.resolve(
        fontSize: 16,
        rootFontSize: 16,
        percentBase: base,
        fallback: 0,
      );
      return px == null || px.isNaN ? 0 : (px < 0 ? 0 : px);
    }

    final w = side(width, area.width);
    final h = side(height, area.height);
    if (w != null && h != null) return Size(w, h);
    if (w != null) {
      return Size(
        w,
        ratio != null ? w / ratio : intrinsic?.height ?? area.height,
      );
    }
    if (h != null) {
      return Size(
        ratio != null ? h * ratio : intrinsic?.width ?? area.width,
        h,
      );
    }
    return intrinsic ?? area;
  }

  @override
  bool operator ==(Object other) =>
      other is CssBackgroundSize &&
      other.keyword == keyword &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(keyword, width, height);

  @override
  String toString() => keyword != null
      ? 'CssBackgroundSize(${keyword!.name})'
      : 'CssBackgroundSize(${width ?? 'auto'} ${height ?? 'auto'})';
}

/// How a background image repeats along one axis.
enum CssRepeat {
  /// Tiles repeat to fill the painting area.
  repeat,

  /// As many whole tiles as fit are spread out, the first and last touching
  /// the edges.
  space,

  /// Tiles are rescaled so a whole number of them fits.
  round,

  /// A single tile.
  noRepeat,
}

/// A computed `background-repeat` of one layer: the repeat of each axis.
@immutable
final class CssBackgroundRepeatStyle {
  /// Repeats [x] horizontally and [y] vertically.
  const CssBackgroundRepeatStyle(this.x, this.y);

  /// `repeat`, the initial value.
  static const repeat = CssBackgroundRepeatStyle(
    CssRepeat.repeat,
    CssRepeat.repeat,
  );

  /// `no-repeat`.
  static const noRepeat = CssBackgroundRepeatStyle(
    CssRepeat.noRepeat,
    CssRepeat.noRepeat,
  );

  /// The horizontal repeat.
  final CssRepeat x;

  /// The vertical repeat.
  final CssRepeat y;

  /// The closest legacy [CssBackgroundRepeat] value (`space` and `round`
  /// repeat).
  CssBackgroundRepeat get legacy =>
      switch ((x != CssRepeat.noRepeat, y != CssRepeat.noRepeat)) {
        (true, true) => CssBackgroundRepeat.repeat,
        (true, false) => CssBackgroundRepeat.repeatX,
        (false, true) => CssBackgroundRepeat.repeatY,
        (false, false) => CssBackgroundRepeat.noRepeat,
      };

  @override
  bool operator ==(Object other) =>
      other is CssBackgroundRepeatStyle && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'CssBackgroundRepeatStyle(${x.name}, ${y.name})';
}

/// A box of the CSS box model, as `background-origin` and `background-clip`
/// name it.
enum CssBackgroundBox {
  /// The border box (the initial `background-clip`).
  borderBox,

  /// The padding box (the initial `background-origin`).
  paddingBox,

  /// The content box.
  contentBox,

  /// `background-clip: text`: the background shows through the text only.
  /// Not painted (the text keeps its colour).
  text,
}

/// The computed background layer lists of an element: one entry per layer,
/// the first layer on top, for each of the `background-*` properties.
///
/// Every list is null when its property is not set on the element, so
/// [merge] cascades each property separately. The number of layers is the
/// length of [images]; shorter lists of the other properties repeat
/// ([layers]).
@immutable
final class CssBackgroundLayers {
  /// Background layer lists; a null list leaves its property unset.
  const CssBackgroundLayers({
    this.images,
    this.positions,
    this.sizes,
    this.repeats,
    this.origins,
    this.clips,
  });

  /// `background-image`: an image per layer, null for `none`.
  final List<CssImage?>? images;

  /// `background-position`.
  final List<CssBackgroundPosition>? positions;

  /// `background-size`.
  final List<CssBackgroundSize>? sizes;

  /// `background-repeat`.
  final List<CssBackgroundRepeatStyle>? repeats;

  /// `background-origin`.
  final List<CssBackgroundBox>? origins;

  /// `background-clip`.
  final List<CssBackgroundBox>? clips;

  /// Whether no list is set.
  bool get isEmpty =>
      images == null &&
      positions == null &&
      sizes == null &&
      repeats == null &&
      origins == null &&
      clips == null;

  /// Cascades [other] over these lists: each list [other] sets wins.
  CssBackgroundLayers merge(CssBackgroundLayers? other) {
    if (other == null || other.isEmpty) return this;
    if (isEmpty) return other;
    return CssBackgroundLayers(
      images: other.images ?? images,
      positions: other.positions ?? positions,
      sizes: other.sizes ?? sizes,
      repeats: other.repeats ?? repeats,
      origins: other.origins ?? origins,
      clips: other.clips ?? clips,
    );
  }

  /// These lists with [images] replaced (null unsets it).
  CssBackgroundLayers withImages(List<CssImage?>? images) =>
      CssBackgroundLayers(
        images: images,
        positions: positions,
        sizes: sizes,
        repeats: repeats,
        origins: origins,
        clips: clips,
      );

  /// The layers, first (top) layer first, for the given [images] (by
  /// default this element's own). The other lists repeat to the number of
  /// images, and an unset list gives its property's initial value.
  List<CssBackgroundLayer> layers([List<CssImage?>? images]) {
    final list = images ?? this.images;
    if (list == null || list.isEmpty) return const [];
    T at<T>(List<T>? values, int i, T initial) =>
        values == null || values.isEmpty ? initial : values[i % values.length];
    return [
      for (var i = 0; i < list.length; i++)
        CssBackgroundLayer(
          image: list[i],
          position: at(positions, i, CssBackgroundPosition.topLeft),
          size: at(sizes, i, CssBackgroundSize.auto),
          repeat: at(repeats, i, CssBackgroundRepeatStyle.repeat),
          origin: at(origins, i, CssBackgroundBox.paddingBox),
          clip: at(clips, i, CssBackgroundBox.borderBox),
        ),
    ];
  }

  /// The `background-clip` of the bottom layer, which also clips the
  /// background colour, for [layerCount] layers.
  CssBackgroundBox colorClip(int layerCount) {
    final values = clips;
    if (values == null || values.isEmpty) return CssBackgroundBox.borderBox;
    final last = layerCount <= 0 ? 0 : layerCount - 1;
    return values[last % values.length];
  }

  /// These lists with every colour of their images passed through
  /// [transform] (see [CssImage.mapColors]).
  CssBackgroundLayers mapColors(Color Function(Color color) transform) {
    final images = this.images;
    if (images == null) return this;
    return withImages(
      List.unmodifiable([
        for (final image in images) image?.mapColors(transform),
      ]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CssBackgroundLayers &&
      listEquals(other.images, images) &&
      listEquals(other.positions, positions) &&
      listEquals(other.sizes, sizes) &&
      listEquals(other.repeats, repeats) &&
      listEquals(other.origins, origins) &&
      listEquals(other.clips, clips);

  @override
  int get hashCode => Object.hash(
    images == null ? null : Object.hashAll(images!),
    positions == null ? null : Object.hashAll(positions!),
    sizes == null ? null : Object.hashAll(sizes!),
    repeats == null ? null : Object.hashAll(repeats!),
    origins == null ? null : Object.hashAll(origins!),
    clips == null ? null : Object.hashAll(clips!),
  );

  @override
  String toString() =>
      'CssBackgroundLayers(images: $images, positions: $positions, '
      'sizes: $sizes, repeats: $repeats, origins: $origins, clips: $clips)';
}

/// One background layer with all its properties ([CssBackgroundLayers.layers]).
@immutable
final class CssBackgroundLayer {
  /// A layer painting [image].
  const CssBackgroundLayer({
    required this.image,
    this.position = CssBackgroundPosition.topLeft,
    this.size = CssBackgroundSize.auto,
    this.repeat = CssBackgroundRepeatStyle.repeat,
    this.origin = CssBackgroundBox.paddingBox,
    this.clip = CssBackgroundBox.borderBox,
  });

  /// The image, or null for `none` (the layer paints nothing).
  final CssImage? image;

  /// `background-position`.
  final CssBackgroundPosition position;

  /// `background-size`.
  final CssBackgroundSize size;

  /// `background-repeat`.
  final CssBackgroundRepeatStyle repeat;

  /// `background-origin`: the positioning area.
  final CssBackgroundBox origin;

  /// `background-clip`: the painting area.
  final CssBackgroundBox clip;

  @override
  bool operator ==(Object other) =>
      other is CssBackgroundLayer &&
      other.image == image &&
      other.position == position &&
      other.size == size &&
      other.repeat == repeat &&
      other.origin == origin &&
      other.clip == clip;

  @override
  int get hashCode => Object.hash(image, position, size, repeat, origin, clip);

  @override
  String toString() =>
      'CssBackgroundLayer($image, $position, $size, $repeat, '
      '${origin.name}, ${clip.name})';
}

/// One computed `box-shadow`.
@immutable
final class CssBoxShadow {
  /// A shadow of [color] moved by [offset], blurred by [blur] and grown by
  /// [spread]; inside the padding box when [inset].
  const CssBoxShadow({
    required this.color,
    this.offset = Offset.zero,
    this.blur = 0,
    this.spread = 0,
    this.inset = false,
  });

  /// The shadow's colour.
  final Color color;

  /// The horizontal and vertical offset in logical px.
  final Offset offset;

  /// The blur radius in logical px (never negative): the shadow edge is a
  /// Gaussian blur with a standard deviation of half of it.
  final double blur;

  /// The spread distance in logical px: positive grows the shadow shape,
  /// negative shrinks it.
  final double spread;

  /// Whether this is an inner (`inset`) shadow.
  final bool inset;

  /// This shadow with its colour passed through [transform].
  CssBoxShadow mapColor(Color Function(Color color) transform) => CssBoxShadow(
    color: transform(color),
    offset: offset,
    blur: blur,
    spread: spread,
    inset: inset,
  );

  @override
  bool operator ==(Object other) =>
      other is CssBoxShadow &&
      other.color == color &&
      other.offset == offset &&
      other.blur == blur &&
      other.spread == spread &&
      other.inset == inset;

  @override
  int get hashCode => Object.hash(color, offset, blur, spread, inset);

  @override
  String toString() =>
      'CssBoxShadow(${inset ? 'inset ' : ''}$offset, blur: $blur, '
      'spread: $spread, $color)';
}

/// A computed outline (`outline-style`, `outline-width`, `outline-color`
/// and `outline-offset`).
@immutable
final class CssOutline {
  /// An outline of [style], [width] and [color], [offset] px outside the
  /// border box.
  const CssOutline({
    this.style = CssBorderStyle.none,
    this.width = 3,
    this.color = const Color(0xff000000),
    this.offset = 0,
  });

  /// The line style; `none` and `hidden` draw nothing.
  final CssBorderStyle style;

  /// The line width in logical px.
  final double width;

  /// The line colour.
  final Color color;

  /// The gap between the border box and the outline in logical px; negative
  /// values move the outline inside the box.
  final double offset;

  /// Whether this outline draws anything.
  bool get isVisible => !style.isNone && width > 0 && color.a > 0;

  /// This outline with its colour passed through [transform].
  CssOutline mapColor(Color Function(Color color) transform) => CssOutline(
    style: style,
    width: width,
    color: transform(color),
    offset: offset,
  );

  @override
  bool operator ==(Object other) =>
      other is CssOutline &&
      other.style == style &&
      other.width == width &&
      other.color == color &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(style, width, color, offset);

  @override
  String toString() =>
      'CssOutline(${style.name} $width $color, offset: $offset)';
}

double _degrees(double radians) => radians * 180 / math.pi;

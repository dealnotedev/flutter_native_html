import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_native_html/src/css/css_background_parser.dart';
import 'package:flutter_native_html/src/css/email_color_transform.dart';
import 'package:flutter_native_html/src/css/css_values.dart';
import 'package:flutter_native_html/src/rendering/paint/css_gradient_shader.dart';
import 'package:flutter_test/flutter_test.dart';

// Gradient syntax as Chrome 159 accepts it (checked with CSS.supports), and
// the stop positions CSS Images 3/4 give the stops on a gradient ray.

const _red = Color(0xffff0000);
const _blue = Color(0xff0000ff);
const _lime = Color(0xff00ff00);
const _yellow = Color(0xffffff00);

CssGradient? _parse(
  String value, [
  CssBackgroundContext context = CssBackgroundContext.syntax,
]) {
  final component = CssValues.single(value);
  if (component == null) return null;
  final image = CssBackgroundParser.image(value, component, context);
  return image is CssGradient ? image : null;
}

CssGradient _gradient(
  String value, [
  CssBackgroundContext context = CssBackgroundContext.syntax,
]) {
  final gradient = _parse(value, context);
  expect(gradient, isNotNull, reason: value);
  return gradient!;
}

/// The resolved stop offsets (px) and colours on a ray of [length].
List<(double, Color)> _stops(String value, double length) => [
  for (final stop in resolveCssColorStops(
    _gradient(value).stops,
    length,
    hints: false,
  ))
    (stop.offset, stop.color),
];

void main() {
  group('linear-gradient directions', () {
    test('defaults to bottom', () {
      final gradient = _gradient('linear-gradient(red, blue)');
      expect(gradient, isA<CssLinearGradient>());
      expect((gradient as CssLinearGradient).angle, 180);
      expect(gradient.corner, isNull);
      expect(gradient.repeating, isFalse);
    });

    test('angles in deg, grad, rad, turn, zero and calc()', () {
      double angle(String direction) =>
          (_gradient('linear-gradient($direction, red, blue)')
                  as CssLinearGradient)
              .angle;
      expect(angle('45deg'), 45);
      expect(angle('100grad'), closeTo(90, 1e-9));
      expect(angle('${math.pi / 2}rad'), closeTo(90, 1e-9));
      expect(angle('0.25turn'), 90);
      expect(angle('0'), 0);
      expect(angle('-90deg'), -90);
      expect(angle('calc(45deg + 5deg)'), 50);
    });

    test('to sides and to corners', () {
      CssLinearGradient of(String direction) =>
          _gradient('linear-gradient($direction, red, blue)')
              as CssLinearGradient;
      expect(of('to top').angle, 0);
      expect(of('to right').angle, 90);
      expect(of('to bottom').angle, 180);
      expect(of('to left').angle, 270);
      expect(of('to top right').corner, Alignment.topRight);
      expect(of('to left bottom').corner, Alignment.bottomLeft);
      // The corner angle is perpendicular to the other diagonal: 45deg in a
      // square, atan(100/200) = 26.57deg in a 200x100 box (Chrome draws
      // `to top right` there with the line through the top-left and
      // bottom-right corners at 50%).
      expect(of('to top right').angleFor(const Size(100, 100)), 45);
      expect(
        of('to top right').angleFor(const Size(200, 100)),
        closeTo(26.565, 1e-3),
      );
      expect(
        of('to bottom right').angleFor(const Size(200, 100)),
        closeTo(153.435, 1e-3),
      );
      expect(
        of('to bottom left').angleFor(const Size(200, 100)),
        closeTo(206.565, 1e-3),
      );
      expect(
        of('to top left').angleFor(const Size(200, 100)),
        closeTo(333.435, 1e-3),
      );
    });

    test('the legacy -webkit- syntax names the start and turns '
        'counter-clockwise from the right', () {
      CssLinearGradient of(String direction) =>
          _gradient('-webkit-linear-gradient($direction, red, blue)')
              as CssLinearGradient;
      expect(of('top').angle, 180);
      expect(of('left').angle, 90);
      expect(of('bottom').angle, 0);
      expect(of('right').angle, 270);
      // -webkit 30deg points up-right: standard 60deg.
      expect(of('30deg').angle, 60);
      expect(of('top left').corner, Alignment.bottomRight);
      expect(of('right bottom').corner, Alignment.topLeft);
      final repeating = _gradient(
        '-webkit-repeating-linear-gradient(top, red, blue 10px)',
      );
      expect(repeating.repeating, isTrue);
    });

    test('-webkit-gradient(linear) between two keyword points', () {
      final vertical =
          _gradient(
                '-webkit-gradient(linear, left top, left bottom, '
                'from(#ff0000), to(#0000ff))',
              )
              as CssLinearGradient;
      expect(vertical.angle, 180);
      expect(
        _stops(
          '-webkit-gradient(linear, left top, left bottom, '
          'from(red), color-stop(0.25, lime), to(blue))',
          200,
        ),
        [(0.0, _red), (50.0, _lime), (200.0, _blue)],
      );
      final diagonal =
          _gradient(
                '-webkit-gradient(linear, left top, right bottom, '
                'from(red), to(blue))',
              )
              as CssLinearGradient;
      expect(diagonal.corner, Alignment.bottomRight);
    });

    test('an interpolation colour space is accepted', () {
      expect(_parse('linear-gradient(in oklab, red, blue)'), isNotNull);
      final both =
          _gradient('linear-gradient(to right in oklch longer hue, red, blue)')
              as CssLinearGradient;
      expect(both.angle, 90);
    });
  });

  group('colour stop positions (CSS Images 3 fix-up)', () {
    test('unpositioned stops spread evenly', () {
      // Chrome: red 0, yellow 33.3%, lime 66.7%, blue 100%.
      expect(_stops('linear-gradient(red, yellow, lime, blue)', 300), [
        (0.0, _red),
        (100.0, _yellow),
        (200.0, _lime),
        (300.0, _blue),
      ]);
    });

    test('percentages and lengths resolve against the ray', () {
      expect(_stops('linear-gradient(red 10%, blue 90%)', 200), [
        (20.0, _red),
        (180.0, _blue),
      ]);
      expect(_stops('linear-gradient(red 20px, blue calc(100% - 20px))', 200), [
        (20.0, _red),
        (180.0, _blue),
      ]);
    });

    test('font-relative positions are computed with the element font', () {
      final gradient = _gradient(
        'linear-gradient(red 1em, blue 2rem)',
        const CssBackgroundContext(fontSize: 10, rootFontSize: 20),
      );
      final stops = resolveCssColorStops(gradient.stops, 100);
      expect([for (final stop in stops) stop.offset], [10, 40]);
    });

    test('a position before an earlier one moves up to it', () {
      // Chrome draws a hard edge at 40%.
      expect(_stops('linear-gradient(red 40%, blue 20%)', 100), [
        (40.0, _red),
        (40.0, _blue),
      ]);
    });

    test('a stop with two positions is two stops', () {
      expect(_stops('linear-gradient(red 0 50%, blue)', 100), [
        (0.0, _red),
        (50.0, _red),
        (100.0, _blue),
      ]);
    });

    test('unpositioned stops between positioned ones', () {
      expect(_stops('linear-gradient(red 20%, yellow, lime, blue 80%)', 100), [
        (20.0, _red),
        (40.0, _yellow),
        (60.0, _lime),
        (80.0, _blue),
      ]);
    });

    test('an interpolation hint bends the transition', () {
      final gradient = _gradient('linear-gradient(red, 25%, blue)');
      expect(gradient.stops[1].isHint, isTrue);
      final stops = resolveCssColorStops(gradient.stops, 100);
      expect(stops.first, const CssResolvedStop(0, _red));
      expect(stops.last, const CssResolvedStop(100, _blue));
      // Half of each colour at the hint.
      final middle = colorAt(stops, 25);
      expect(middle.r, closeTo(0.5, 0.02));
      expect(middle.b, closeTo(0.5, 0.02));
    });

    test('a single colour stop is valid and solid', () {
      final gradient = _gradient('linear-gradient(red)');
      expect(gradient.colors, [_red]);
    });
  });

  group('radial and conic gradients', () {
    test('shape, size and position', () {
      final circle =
          _gradient('radial-gradient(circle at 25% 75%, red, blue)')
              as CssRadialGradient;
      expect(circle.shape, CssRadialShape.circle);
      expect(circle.extent, CssRadialExtent.farthestCorner);
      expect(circle.center.alignment, const Alignment(-0.5, 0.5));

      final explicit =
          _gradient('radial-gradient(20px 30px, red, blue)')
              as CssRadialGradient;
      expect(explicit.shape, CssRadialShape.ellipse);
      expect(explicit.extent, isNull);
      expect(explicit.radiusX, const CssLength(20, CssLengthUnit.px));
      expect(explicit.radiusY, const CssLength(30, CssLengthUnit.px));

      final radius =
          _gradient('radial-gradient(20px, red, blue)') as CssRadialGradient;
      expect(radius.shape, CssRadialShape.circle);

      final side =
          _gradient('radial-gradient(closest-side, red, blue)')
              as CssRadialGradient;
      final geometry = cssGradientGeometry(
        side,
        const Rect.fromLTWH(0, 0, 200, 100),
      )!;
      expect(geometry.center, const Offset(100, 50));
      expect(geometry.radiusX, 100);
      expect(geometry.radiusY, 50);
    });

    test('farthest-corner ellipse keeps the farthest-side ratio', () {
      final geometry = cssGradientGeometry(
        _gradient('radial-gradient(red, blue)'),
        const Rect.fromLTWH(0, 0, 200, 100),
      )!;
      // sqrt(2) times the half sides: 141.42 x 70.71.
      expect(geometry.radiusX, closeTo(141.421, 1e-3));
      expect(geometry.radiusY, closeTo(70.711, 1e-3));
    });

    test('legacy -webkit-radial-gradient', () {
      final cover =
          _gradient('-webkit-radial-gradient(center, ellipse cover, red, blue)')
              as CssRadialGradient;
      expect(cover.extent, CssRadialExtent.farthestCorner);
      expect(cover.center.alignment, Alignment.center);
      final contain =
          _gradient(
                '-webkit-radial-gradient(50% 50%, circle contain, red, blue)',
              )
              as CssRadialGradient;
      expect(contain.shape, CssRadialShape.circle);
      expect(contain.extent, CssRadialExtent.closestSide);
    });

    test('conic positions are fractions of a turn', () {
      final conic =
          _gradient(
                'conic-gradient(from 90deg at 10% 20%, red 0deg, blue 0.5turn)',
              )
              as CssConicGradient;
      expect(conic.from, 90);
      expect(conic.center.alignment, const Alignment(-0.8, -0.6));
      final stops = resolveCssColorStops(conic.stops, 1);
      expect([for (final stop in stops) stop.offset], [0, 0.5]);
      final repeating = _gradient(
        'repeating-conic-gradient(red 0 10%, blue 10% 20%)',
      );
      expect(repeating.repeating, isTrue);
      expect(repeating.stops, hasLength(4));
    });
  });

  group('repeating gradients', () {
    test('a repeating linear gradient repeats its stop span', () {
      final geometry = cssGradientGeometry(
        _gradient(
          'repeating-linear-gradient(90deg, red 0 10px, blue 10px 20px)',
        ),
        const Rect.fromLTWH(0, 0, 200, 50),
      )!;
      expect(geometry.repeating, isTrue);
      expect(geometry.start.dx, closeTo(0, 1e-9));
      expect(geometry.start.dy, closeTo(25, 1e-9));
      expect(geometry.end.dx, closeTo(20, 1e-9));
    });

    test('a zero-length repeating gradient is its average colour', () {
      final geometry = cssGradientGeometry(
        _gradient('repeating-linear-gradient(red 10px, blue 10px)'),
        const Rect.fromLTWH(0, 0, 100, 100),
      )!;
      final solid = geometry.solid!;
      expect(solid.r, closeTo(0.5, 1e-6));
      expect(solid.b, closeTo(0.5, 1e-6));
    });
  });

  group('linear geometry', () {
    test('the gradient line spans the box along the angle', () {
      final horizontal = cssGradientGeometry(
        _gradient('linear-gradient(90deg, red, blue)'),
        const Rect.fromLTWH(0, 0, 200, 100),
      )!;
      expect(horizontal.start.dx, closeTo(0, 1e-9));
      expect(horizontal.start.dy, closeTo(50, 1e-9));
      expect(horizontal.end.dx, closeTo(200, 1e-9));
      // 45deg in a 100px square: the line is 100 * (sin 45 + cos 45) long
      // so that the corners get the first and last colours.
      final diagonal = cssGradientGeometry(
        _gradient('linear-gradient(45deg, red, blue)'),
        const Rect.fromLTWH(0, 0, 100, 100),
      )!;
      expect(
        (diagonal.end - diagonal.start).distance,
        closeTo(100 * math.sqrt2, 1e-9),
      );
    });

    test('a transparent stop takes its neighbour hue (premultiplied)', () {
      final stops = premultipliedStops(
        resolveCssColorStops(
          _gradient('linear-gradient(red, transparent)').stops,
          100,
        ),
      );
      expect(stops.last.color, _red.withValues(alpha: 0));
    });
  });

  test('colour hook transforms every stop', () {
    final gradient = _gradient('linear-gradient(red, 30%, lime 50%, blue)');
    final seen = <Color>[];
    final mapped = gradient.mapColors((color) {
      seen.add(color);
      return const Color(0xff123456);
    });
    expect(seen, [_red, _lime, _blue]);
    expect(mapped.colors, everyElement(const Color(0xff123456)));
    expect(mapped.stops[1].isHint, isTrue);
  });

  test('the dark-mode transform adapts every stop as a surface', () {
    final layers = CssBackgroundLayers(
      images: [_gradient('linear-gradient(#fff, #f5f5f5)'), null],
    );
    const transform = EmailColorTransform();
    final adapted = transform.backgroundLayers(layers)!;
    final colors = (adapted.images![0]! as CssGradient).colors;
    expect(colors, [
      transform.surface(const Color(0xffffffff)),
      transform.surface(const Color(0xfff5f5f5)),
    ]);
    expect(colors.first.computeLuminance(), lessThan(0.18));
    expect(adapted.images![1], isNull);
  });

  test('a huge stop list with hints is not multiplied', () {
    // 3000 stops alternating with hints and alpha changes: the smoothing
    // stops (16 per hint, 8 per alpha change) would make 70,000 stops.
    final stops = [
      for (var i = 0; i < 3000; i++) ...[
        if (i > 0) '${i * 0.03 - 0.01}%',
        i.isEven ? 'rgba(255,0,0,${i % 7 / 7})' : 'blue ${i * 0.03}%',
      ],
    ].join(',');
    final gradient = _gradient('linear-gradient($stops)');
    final resolved = premultipliedStops(
      resolveCssColorStops(gradient.stops, 1000),
    );
    expect(resolved.length, lessThan(2 * 3000 + 2));
  });

  group('invalid gradients (rejected by Chrome)', () {
    for (final value in [
      'linear-gradient(0% red, blue)',
      'linear-gradient(10% red 20%, blue)',
      'linear-gradient(red, 50%, 60%, blue)',
      'linear-gradient(50%, red, blue)',
      'linear-gradient(red, blue, 50%)',
      'linear-gradient(45, red, blue)',
      'linear-gradient(to left right, red, blue)',
      'linear-gradient(red, blue,)',
      'radial-gradient(circle 20%, red, blue)',
      'radial-gradient(ellipse 20px, red, blue)',
      '-webkit-linear-gradient(to bottom, red, blue)',
      '-webkit-linear-gradient(center, red, blue)',
      '-webkit-conic-gradient(red, blue)',
      '-moz-linear-gradient(top, red, blue)',
      '-webkit-gradient(radial, 0 0, 0, 0 0, 10, from(red), to(blue))',
    ]) {
      test(value, () => expect(_parse(value), isNull));
    }
  });
}

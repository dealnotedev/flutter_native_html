import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The colours around a colour that an [HtmlColorTransform] adapts.
///
/// Both backdrops are opaque: the colour the element is painted over,
/// composited from every background below it. [sourceBackdrop] is the
/// author's original (light) presentation, [backdrop] the adapted one.
/// When they are equal the surroundings were not changed (an author dark
/// surface, or a bitmap the colours were preserved for), and the colour
/// usually needs no change either.
@immutable
class HtmlColorContext {
  /// Creates the context of one colour.
  const HtmlColorContext({
    required this.canvas,
    required this.sourceBackdrop,
    required this.backdrop,
  });

  /// The dark canvas of the adapted message
  /// (`HtmlRenderConfig.darkBackgroundColor`): the colour the page's white
  /// becomes.
  final Color canvas;

  /// The opaque colour behind the adapted colour in the original
  /// presentation. For a background colour, the backdrop of its parent; for
  /// text and borders, their element's own composited background.
  final Color sourceBackdrop;

  /// The opaque colour behind the adapted colour in the adapted
  /// presentation, in the same place as [sourceBackdrop].
  final Color backdrop;

  /// Whether the backdrop kept its original colour.
  bool get backdropUnchanged => sameColor(sourceBackdrop, backdrop);

  /// Whether [a] and [b] paint the same 8-bit colour.
  static bool sameColor(Color a, Color b) =>
      (a.r - b.r).abs() < 0.5 / 255 &&
      (a.g - b.g).abs() < 0.5 / 255 &&
      (a.b - b.b).abs() < 0.5 / 255 &&
      (a.a - b.a).abs() < 0.5 / 255;

  @override
  bool operator ==(Object other) =>
      other is HtmlColorContext &&
      other.canvas == canvas &&
      other.sourceBackdrop == sourceBackdrop &&
      other.backdrop == backdrop;

  @override
  int get hashCode => Object.hash(canvas, sourceBackdrop, backdrop);

  @override
  String toString() =>
      'HtmlColorContext(canvas: $canvas, sourceBackdrop: $sourceBackdrop, '
      'backdrop: $backdrop)';
}

/// A strategy that adapts the colours of a light message for a dark canvas
/// (`HtmlEmailColorMode.dark`, and simple messages in
/// `HtmlEmailColorMode.auto`). See `HtmlRenderConfig.colorTransform`.
///
/// The renderer walks the message from the root down and asks the
/// transform for every colour it paints: [background] for background
/// colours and gradient stops, [text] for text and decoration colours, and
/// [border] for border and outline colours. Each call receives the
/// author's original colour together with the original and the adapted
/// backdrop ([HtmlColorContext]), so a transform never sees a colour it
/// already adapted. Image pixels never reach it.
///
/// Implementations must be pure (the same arguments give the same colour)
/// and should have value equality: the configuration compares transforms
/// with `==`, and a different transform rebuilds the message.
///
/// The default is [HtmlOklabColorTransform]. Extend this class (rather than
/// implement it) so that members added later get default implementations.
@immutable
abstract class HtmlColorTransform {
  /// Const constructor for subclasses.
  const HtmlColorTransform();

  /// The adapted background colour for [color], painted over
  /// [HtmlColorContext.backdrop]; its original was painted over
  /// [HtmlColorContext.sourceBackdrop]. A translucent colour may come back
  /// with another alpha.
  Color background(Color color, HtmlColorContext context);

  /// The adapted colour of text (and its decorations) drawn in [color] over
  /// the backdrops of [context]. [largeText] is WCAG large-scale text (at
  /// least 24 px, or 18.66 px bold), which needs less contrast.
  Color text(Color color, HtmlColorContext context, {bool largeText = false});

  /// The adapted colour of a border or outline drawn in [color] over the
  /// backdrops of [context] (the element's own background).
  Color border(Color color, HtmlColorContext context);
}

/// The default [HtmlColorTransform]: a perceptual remap in the OKLab colour
/// space.
///
/// - **Backgrounds** lighter than a fold point (about the lightness of
///   `#757575`) have their lightness inverted onto a ramp that starts at
///   the canvas: the page's white becomes the canvas, and light and mid
///   fills (cards, chips, buttons, rules drawn as backgrounds) keep a
///   lightness step above it in the order of their original distance from
///   white. Hue is kept and chroma reduced ([surfaceChroma]). Darker
///   colours are already dark-mode surfaces and are kept. A fill keeps at
///   least [minimumSurfaceStep] of lightness from the surface around it
///   when it differed from it originally. Translucent colours are judged
///   by the colour they composite to, and given an alpha that reproduces
///   the adapted composite.
/// - **Yellow highlights** (`<mark>`, highlighter yellow) stay light, dimmed
///   to [highlightLightness] of their lightness, and keep their dark text.
/// - **Text** keeps its polarity against its surface: dark text on an
///   inverted surface becomes light, with one monotonic lightness map, so
///   primary text stays more prominent than muted text and fine print. The
///   least prominent text still reaches [textContrast] (or
///   [largeTextContrast]) with a 10% margin, and primary text reaches about
///   7:1 and more. Translucent text whose lightness alone cannot reach the
///   contrast becomes more opaque. Text with almost no contrast against its
///   original surface (below 1.2:1, intentionally invisible) keeps that low
///   contrast.
/// - **Borders** darker than their surface become lighter than the adapted
///   surface by the same perceptual step, so hairlines stay subtle and
///   strong rules stay strong; borders lighter than their surface follow
///   the background ramp.
/// - Colours over a backdrop that kept its original colour are kept, unless
///   text falls below the contrast floor.
@immutable
class HtmlOklabColorTransform extends HtmlColorTransform {
  /// Creates the transform. Contrasts are WCAG 2 ratios.
  const HtmlOklabColorTransform({
    this.textContrast = 4.5,
    this.largeTextContrast = 3.0,
    this.surfaceChroma = 0.6,
    this.minimumSurfaceStep = 0.035,
    this.highlightLightness = 0.82,
    this.textLightness = 0.93,
  }) : assert(textContrast >= 1 && textContrast <= 21),
       assert(largeTextContrast >= 1 && largeTextContrast <= 21),
       assert(surfaceChroma >= 0 && surfaceChroma <= 1),
       assert(minimumSurfaceStep >= 0 && minimumSurfaceStep <= 0.2),
       assert(highlightLightness > 0 && highlightLightness <= 1),
       assert(textLightness > 0 && textLightness <= 1);

  /// The contrast every adapted text reaches against its adapted surface
  /// (WCAG AA for body text by default).
  final double textContrast;

  /// The contrast large text (at least 24 px, or 18.66 px bold) reaches.
  final double largeTextContrast;

  /// The share of their chroma that inverted backgrounds keep. Saturated
  /// light colours become muted dark tints rather than heavy dark blocks.
  final double surfaceChroma;

  /// The smallest OKLab lightness difference an adapted background keeps
  /// from the surface around it when the original colours differed by at
  /// least as much (smaller original steps are kept as they were).
  final double minimumSurfaceStep;

  /// The share of its lightness a yellow highlight keeps.
  final double highlightLightness;

  /// The OKLab lightness that the most prominent text (black on white)
  /// reaches on the canvas. 0.93 is about `#e6e6e6`.
  final double textLightness;

  /// The neutral luminance above which white text no longer reaches 4.5:1:
  /// surfaces at most this light stay dark-mode surfaces.
  static const double _darkSurfaceLuminance = 1.05 / 4.5 - 0.05;

  /// Text with less contrast than this against its original surface is
  /// treated as intentionally invisible.
  static const double _invisibleContrast = 1.2;

  /// The share of the contrast floor the least prominent text gets on top.
  static const double _contrastMargin = 1.1;

  /// The OKLab lightness of a neutral at [_darkSurfaceLuminance]: the fold
  /// point of the background ramp.
  static final double _foldLightness = math
      .pow(_darkSurfaceLuminance, 1 / 3)
      .toDouble();

  @override
  Color background(Color color, HtmlColorContext context) {
    if (color.a == 0) return color;
    final source = Color.alphaBlend(color, context.sourceBackdrop);
    final canvas = _Oklab.of(context.canvas);
    final original = _Oklab.of(source);
    var adapted = _surface(source, original, canvas);
    final inverted = !identical(adapted, original);
    var changed = inverted;
    // Keep the step to the surface around it.
    final around = _Oklab.of(context.sourceBackdrop);
    final behind = _Oklab.of(context.backdrop);
    final step = original.l - around.l;
    final adaptedHighlight = _isHighlight(original);
    if (step.abs() >= 0.008 && !adaptedHighlight) {
      final required = math.min(step.abs(), minimumSurfaceStep);
      final delta = adapted.l - behind.l;
      if (delta.abs() < required) {
        var direction = delta.abs() > 0.002
            ? delta.sign
            : (inverted ? -step.sign : step.sign);
        var lightness = behind.l + direction * required;
        if (lightness < 0 || lightness > _foldLightness) {
          direction = -direction;
          lightness = behind.l + direction * required;
        }
        adapted = adapted.withLightness(lightness.clamp(0.0, 1.0));
        changed = true;
      }
    }
    // A dark-mode surface already: kept exactly.
    if (!changed && (color.a >= 1 || context.backdropUnchanged)) return color;
    var result = changed ? adapted.toColor() : source;
    if (!adaptedHighlight && inverted) {
      result = _capLuminance(adapted, _darkSurfaceLuminance);
    }
    if (color.a >= 1) {
      // An exact canvas for the page's white keeps the canvas seamless.
      return _same(adapted, canvas) ? context.canvas : result;
    }
    return _overBackdrop(result, color.a, context.backdrop);
  }

  /// [source] (opaque, [original] in OKLab) on the dark ramp: [original]
  /// itself when it is a dark-mode surface already.
  _Oklab _surface(Color source, _Oklab original, _Oklab canvas) {
    if (_isHighlight(original)) {
      return original.scaled(
        lightness: original.l * highlightLightness,
        chroma: 0.8,
      );
    }
    // White text reaches 4.5:1 on it: a dark surface (or a brand colour
    // made for white text) already.
    if (source.computeLuminance() <= _darkSurfaceLuminance) return original;
    final fold = _foldLightness;
    final scale = math.max(0.2, (fold - canvas.l) / (1 - fold));
    final lightness = canvas.l + (1 - original.l).clamp(0.0, 1.0) * scale;
    // Neutral fills take the canvas's tint; colours keep their hue with
    // less chroma.
    return _Oklab(
      lightness,
      canvas.a + original.a * surfaceChroma,
      canvas.b + original.b * surfaceChroma,
    );
  }

  /// Yellow highlighter colours: light, saturated, yellow hue.
  static bool _isHighlight(_Oklab color) {
    if (color.l < 0.82 || color.chroma < 0.09) return false;
    final hue = color.hue;
    return hue >= 75 && hue <= 125;
  }

  @override
  Color text(Color color, HtmlColorContext context, {bool largeText = false}) {
    if (color.a == 0) return color;
    final floor = largeText ? largeTextContrast : textContrast;
    final source = Color.alphaBlend(color, context.sourceBackdrop);
    final sourceContrast = contrast(source, context.sourceBackdrop);
    final backdrop = context.backdrop;
    if (sourceContrast < _invisibleContrast) {
      return _keepInvisible(color, source, context);
    }
    if (context.backdropUnchanged) {
      if (contrast(Color.alphaBlend(color, backdrop), backdrop) >= floor) {
        return color;
      }
      return _reach(color, backdrop, floor * _contrastMargin);
    }
    final original = _Oklab.of(source);
    final around = _Oklab.of(context.sourceBackdrop);
    final lighter = original.l > around.l;
    final white = contrast(const Color(0xffffffff), backdrop);
    final black = contrast(const Color(0xff000000), backdrop);
    // The polarity with more room, unless the text's own polarity reaches
    // the floor already: a white button label stays white on a fill near
    // the mid-grey cap instead of flipping to black for a hair more
    // contrast while the fills around it keep white labels.
    final lightText = lighter
        ? white >= black || white >= floor
        : !(black >= white || black >= floor);
    final aim = floor * _contrastMargin;
    final Color result;
    if (lightText == lighter) {
      // Already light on dark (or dark on light): the text keeps its own
      // colour while it is readable.
      result = contrast(source, backdrop) >= floor
          ? source
          : _reach(source, backdrop, aim);
    } else {
      final _Oklab adapted;
      final distance = (around.l - original.l).abs();
      // 0 for text barely visible originally, 1 for black on white.
      final prominence =
          ((distance - 0.15) / (around.l - 0.15).clamp(0.05, 1.0)).clamp(
            0.0,
            1.0,
          );
      final least = _lightnessFor(original, backdrop, aim, upward: lightText);
      if (lightText) {
        final most = math.max(least, textLightness);
        adapted = original.withLightness(least + (most - least) * prominence);
      } else {
        const most = 0.1;
        final top = math.min(least, most);
        adapted = original.withLightness(least - (least - top) * prominence);
      }
      final mapped = adapted.toColor();
      result = contrast(mapped, backdrop) < aim
          ? _reach(mapped, backdrop, aim)
          : mapped;
    }
    if (color.a >= 1) return identical(result, source) ? color : result;
    return _overBackdrop(result, color.a, backdrop);
  }

  /// Text that was (nearly) invisible on its original surface stays as
  /// visible on the adapted one: the same lightness step from it.
  Color _keepInvisible(Color color, Color source, HtmlColorContext context) {
    final original = _Oklab.of(source);
    final around = _Oklab.of(context.sourceBackdrop);
    final behind = _Oklab.of(context.backdrop);
    final inverted = behind.l < around.l - 0.1;
    final step = (original.l - around.l) * (inverted ? -1 : 1);
    final adapted = _Oklab(
      (behind.l + step).clamp(0.0, 1.0),
      behind.a + (original.a - around.a) * surfaceChroma,
      behind.b + (original.b - around.b) * surfaceChroma,
    ).toColor();
    return color.a >= 1
        ? adapted
        : _overBackdrop(adapted, color.a, context.backdrop);
  }

  @override
  Color border(Color color, HtmlColorContext context) {
    if (color.a == 0 || context.backdropUnchanged) return color;
    final source = Color.alphaBlend(color, context.sourceBackdrop);
    final original = _Oklab.of(source);
    final around = _Oklab.of(context.sourceBackdrop);
    final behind = _Oklab.of(context.backdrop);
    final step = original.l - around.l;
    final _Oklab adapted;
    if (step.abs() < 0.004) {
      // An invisible border stays invisible.
      adapted = behind;
    } else {
      final lightSurface =
          contrast(const Color(0xff000000), context.backdrop) >
          contrast(const Color(0xffffffff), context.backdrop);
      if (step > 0 && !lightSurface) {
        // Lighter than its surface: a fill, on the background ramp.
        adapted = _surface(source, original, _Oklab.of(context.canvas));
      } else {
        // Darker lines become lighter lines with the same perceptual step
        // on the narrower dark range; on a light surface they stay darker.
        final range = (1 - _Oklab.of(context.canvas).l).clamp(0.3, 1.0);
        final lightness = lightSurface
            ? behind.l + step
            : math.min(behind.l + step.abs() * range, 0.85);
        adapted = original.scaled(lightness: lightness, chroma: 0.9);
      }
    }
    final result = adapted.toColor();
    if (color.a >= 1) return result;
    return _overBackdrop(result, color.a, context.backdrop);
  }

  /// [color] moved in lightness (keeping hue) until it reaches [target]
  /// contrast against [backdrop], toward white or black, whichever gets
  /// there; at the extreme, made more opaque.
  static Color _reach(Color color, Color backdrop, double target) {
    final alpha = color.a;
    final opaque = Color.alphaBlend(color, backdrop);
    final original = _Oklab.of(opaque);
    final up =
        contrast(const Color(0xffffffff), backdrop) >=
        contrast(const Color(0xff000000), backdrop);
    final lightness = _lightnessFor(original, backdrop, target, upward: up);
    final adapted = original.withLightness(lightness).toColor();
    return alpha >= 1 ? adapted : _overBackdrop(adapted, alpha, backdrop);
  }

  /// The OKLab lightness closest to [color]'s own (moving [upward] or down)
  /// at which [color]'s hue and chroma reach [target] contrast against
  /// [backdrop], or the extreme when none does.
  static double _lightnessFor(
    _Oklab color,
    Color backdrop,
    double target, {
    required bool upward,
  }) {
    final start = _Oklab.of(backdrop).l;
    final end = upward ? 1.0 : 0.0;
    if (contrast(color.withLightness(end).toColor(), backdrop) < target) {
      return end;
    }
    var near = start, far = end;
    for (var i = 0; i < 18; i++) {
      final mid = (near + far) / 2;
      if (contrast(color.withLightness(mid).toColor(), backdrop) < target) {
        near = mid;
      } else {
        far = mid;
      }
    }
    return far;
  }

  /// [color] darkened (keeping hue) until its luminance is at most [max].
  static Color _capLuminance(_Oklab color, double max) {
    var result = color.toColor();
    if (result.computeLuminance() <= max) return result;
    var low = 0.0, high = color.l;
    for (var i = 0; i < 16; i++) {
      final mid = (low + high) / 2;
      if (color.withLightness(mid).toColor().computeLuminance() > max) {
        high = mid;
      } else {
        low = mid;
      }
    }
    return color.withLightness(low).toColor();
  }

  /// A colour with at least [alpha] that, composited over [backdrop],
  /// paints [composite] (or as close as the gamut allows).
  static Color _overBackdrop(Color composite, double alpha, Color backdrop) {
    var needed = alpha;
    for (final (target, behind) in [
      (composite.r, backdrop.r),
      (composite.g, backdrop.g),
      (composite.b, backdrop.b),
    ]) {
      if (target > behind && behind < 1) {
        needed = math.max(needed, (target - behind) / (1 - behind));
      } else if (target < behind && behind > 0) {
        needed = math.max(needed, (behind - target) / behind);
      }
    }
    needed = needed.clamp(alpha, 1.0);
    double channel(double target, double behind) =>
        (behind + (target - behind) / needed).clamp(0.0, 1.0);
    return Color.from(
      alpha: needed,
      red: channel(composite.r, backdrop.r),
      green: channel(composite.g, backdrop.g),
      blue: channel(composite.b, backdrop.b),
    );
  }

  static bool _same(_Oklab a, _Oklab b) =>
      (a.l - b.l).abs() < 1e-4 &&
      (a.a - b.a).abs() < 1e-4 &&
      (a.b - b.b).abs() < 1e-4;

  /// The WCAG 2 contrast ratio of [foreground] composited over the opaque
  /// [background].
  static double contrast(Color foreground, Color background) {
    final a = Color.alphaBlend(foreground, background).computeLuminance();
    final b = background.computeLuminance();
    return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlOklabColorTransform &&
      other.runtimeType == runtimeType &&
      other.textContrast == textContrast &&
      other.largeTextContrast == largeTextContrast &&
      other.surfaceChroma == surfaceChroma &&
      other.minimumSurfaceStep == minimumSurfaceStep &&
      other.highlightLightness == highlightLightness &&
      other.textLightness == textLightness;

  @override
  int get hashCode => Object.hash(
    runtimeType,
    textContrast,
    largeTextContrast,
    surfaceChroma,
    minimumSurfaceStep,
    highlightLightness,
    textLightness,
  );

  @override
  String toString() =>
      'HtmlOklabColorTransform(textContrast: $textContrast, '
      'largeTextContrast: $largeTextContrast, surfaceChroma: $surfaceChroma, '
      'minimumSurfaceStep: $minimumSurfaceStep, '
      'highlightLightness: $highlightLightness, '
      'textLightness: $textLightness)';
}

/// An opaque colour in OKLab (Björn Ottosson, 2020).
/// Raises contrast by moving OKLab lightness, keeping the input hue.
@internal
Color htmlRaiseColorContrast(Color color, Color backdrop, double floor) =>
    HtmlOklabColorTransform._reach(
      color,
      backdrop,
      floor * HtmlOklabColorTransform._contrastMargin,
    );

@immutable
class _Oklab {
  const _Oklab(this.l, this.a, this.b);

  factory _Oklab.of(Color color) {
    final r = _linear(color.r), g = _linear(color.g), b = _linear(color.b);
    final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return _Oklab(
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    );
  }

  final double l;
  final double a;
  final double b;

  double get chroma => math.sqrt(a * a + b * b);

  /// The hue angle in degrees, 0 to 360.
  double get hue {
    final degrees = math.atan2(b, a) * 180 / math.pi;
    return degrees < 0 ? degrees + 360 : degrees;
  }

  _Oklab withLightness(double lightness) => _Oklab(lightness, a, b);

  /// This colour at [lightness] (its own by default) with [chroma] of its
  /// chroma.
  _Oklab scaled({double? lightness, double chroma = 1}) =>
      _Oklab(lightness ?? l, a * chroma, b * chroma);

  /// The sRGB colour, with chroma reduced (hue and lightness kept) when
  /// this one is outside the sRGB gamut.
  Color toColor() {
    final direct = _rgb(l, a, b);
    if (direct != null) return direct;
    var low = 0.0, high = 1.0;
    for (var i = 0; i < 14; i++) {
      final mid = (low + high) / 2;
      if (_rgb(l, a * mid, b * mid) == null) {
        high = mid;
      } else {
        low = mid;
      }
    }
    return _rgb(l, a * low, b * low, clamp: true)!;
  }

  static Color? _rgb(double l, double a, double b, {bool clamp = false}) {
    final l_ = l + 0.3963377774 * a + 0.2158037573 * b;
    final m_ = l - 0.1055613458 * a - 0.0638541728 * b;
    final s_ = l - 0.0894841775 * a - 1.2914855480 * b;
    final ll = l_ * l_ * l_, mm = m_ * m_ * m_, ss = s_ * s_ * s_;
    final r = 4.0767416621 * ll - 3.3077115913 * mm + 0.2309699292 * ss;
    final g = -1.2684380046 * ll + 2.6097574011 * mm - 0.3413193965 * ss;
    final bl = -0.0041960863 * ll - 0.7034186147 * mm + 1.7076147010 * ss;
    const epsilon = 1e-4;
    if (!clamp &&
        (r < -epsilon ||
            g < -epsilon ||
            bl < -epsilon ||
            r > 1 + epsilon ||
            g > 1 + epsilon ||
            bl > 1 + epsilon)) {
      return null;
    }
    return Color.from(
      alpha: 1,
      red: _encoded(r.clamp(0.0, 1.0)),
      green: _encoded(g.clamp(0.0, 1.0)),
      blue: _encoded(bl.clamp(0.0, 1.0)),
    );
  }

  static double _linear(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

  static double _encoded(double c) => c <= 0.0031308
      ? 12.92 * c
      : 1.055 * math.pow(c, 1 / 2.4).toDouble() - 0.055;

  static double _cbrt(double x) =>
      x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble();
}

/// How `<img>` pixels are presented in a message adapted to the dark canvas
/// (see `HtmlRenderConfig.darkImageTreatment`). The pixels themselves are
/// never inverted.
///
/// - [backplateColor] paints a light plate behind images that sat on a light
///   surface the transform darkened, so a transparent logo with dark ink
///   (on a light page originally) stays visible. Opaque images cover the
///   plate completely.
/// - [photoDimming] darkens photos (JPEG images) by that share, so bright
///   photos do not glare on the dark canvas.
///
/// An image opts out with the [optOutAttribute] (`data-html-dark-image=
/// "original"`), or with `color-scheme: only light` on it or an ancestor
/// (see `HtmlLightOnlyPolicy`). Images in messages shown with their
/// author's own dark styles are never treated.
@immutable
class HtmlDarkImageTreatment {
  /// Creates a treatment.
  const HtmlDarkImageTreatment({
    this.backplateColor,
    this.backplateRadius = 2,
    this.photoDimming = 0,
  }) : assert(photoDimming >= 0 && photoDimming < 1),
       assert(backplateRadius >= 0);

  /// No treatment: images are shown as they are. The default.
  static const HtmlDarkImageTreatment none = HtmlDarkImageTreatment();

  /// A light backplate (`#f2f2f2`) behind images on darkened surfaces, and
  /// photos dimmed by 15%.
  static const HtmlDarkImageTreatment recommended = HtmlDarkImageTreatment(
    backplateColor: Color(0xfff2f2f2),
    photoDimming: 0.15,
  );

  /// The attribute that keeps an image's original presentation: an `<img>`
  /// with `data-html-dark-image="original"` (or `"none"`) is not treated.
  static const String optOutAttribute = 'data-html-dark-image';

  /// The colour of the plate behind images on darkened surfaces; null for
  /// none.
  final Color? backplateColor;

  /// The corner radius of the plate, in logical px.
  final double backplateRadius;

  /// The share (0 to 1) by which photos are darkened.
  final double photoDimming;

  /// Whether this treatment changes nothing.
  bool get isNone => backplateColor == null && photoDimming == 0;

  @override
  bool operator ==(Object other) =>
      other is HtmlDarkImageTreatment &&
      other.backplateColor == backplateColor &&
      other.backplateRadius == backplateRadius &&
      other.photoDimming == photoDimming;

  @override
  int get hashCode =>
      Object.hash(backplateColor, backplateRadius, photoDimming);

  @override
  String toString() =>
      'HtmlDarkImageTreatment(backplateColor: $backplateColor, '
      'backplateRadius: $backplateRadius, photoDimming: $photoDimming)';
}

/// How a message is presented in the view (see [HtmlEmailColorDecision]).
enum HtmlEmailColorTreatment {
  /// The author's light presentation: white canvas, dark default text.
  original,

  /// The author's own dark presentation: the message's `color-scheme`
  /// (CSS or `<meta name="color-scheme">`) includes `dark`, so its dark
  /// styles apply on the dark canvas and are not transformed.
  authorDark,

  /// The author's `@media (prefers-color-scheme: dark)` rules apply, but
  /// the canvas stays light because the message does not declare a dark
  /// `color-scheme` (as in Chrome).
  authorDarkRules,

  /// The colours were adapted to the dark canvas by the
  /// `HtmlRenderConfig.colorTransform`. Image pixels are untouched.
  adapted,
}

/// Why the view chose a [HtmlEmailColorTreatment].
enum HtmlEmailColorReason {
  /// `HtmlEmailColorMode.original`.
  originalMode,

  /// Auto mode with a light host appearance.
  lightAppearance,

  /// The message's `color-scheme` includes `dark`.
  authorColorScheme,

  /// The message's `prefers-color-scheme: dark` rules style its content.
  authorDarkRules,

  /// The sender opted out of dark adaptation (`color-scheme: only light`)
  /// and `HtmlRenderConfig.lightOnlyPolicy` honours it.
  senderPrefersLight,

  /// Auto mode adapted a simple message (text, quotes, signature logos and
  /// layout tables without colourful backgrounds).
  simpleMessage,

  /// Auto mode kept a designed message light (colourful or image
  /// backgrounds, large or unsized images, fixed boxes wider than a
  /// signature's).
  complexMessage,

  /// A custom handler that does not support automatic dark adaptation
  /// (`HtmlElementHandler.supportsAutoDarkMode`) renders part of the
  /// message.
  customHandler,

  /// `HtmlEmailColorMode.dark` adapted the message.
  forcedDark,

  /// The colour analysis ran out of its selector budget; the message keeps
  /// its light presentation.
  selectorBudget,
}

/// What a sender's `color-scheme: only light` means to the view (see
/// `HtmlRenderConfig.lightOnlyPolicy`).
///
/// The keyword is the CSS Color Adjust opt-out from a user agent's
/// automatic darkening. On the root (or in `<meta name="color-scheme">`) it
/// covers the message; on an element inside the message it covers that
/// element and its descendants.
enum HtmlLightOnlyPolicy {
  /// Honoured in auto mode: the message keeps its light presentation. A
  /// forced dark mode adapts the message anyway, keeping the original
  /// colours of elements inside it that opt out themselves. The default.
  honorInAuto,

  /// Honoured in every mode: a forced dark mode keeps the message light
  /// too, and elements inside an adapted message that opt out keep their
  /// original colours.
  honor,

  /// Ignored: the message is treated like any other, and opted-out
  /// elements are adapted with it.
  ignore,
}

/// The colour presentation the view chose for a message, reported through
/// `HtmlRenderConfig.onColorDecision`.
///
/// A host can use it to show a "View original colours" toggle only when a
/// message was [HtmlEmailColorTreatment.adapted], or to match its chrome to
/// [canvasColor] when a message stays light inside a dark app.
@immutable
class HtmlEmailColorDecision {
  /// Creates a decision.
  const HtmlEmailColorDecision({
    required this.treatment,
    required this.reason,
    this.authorSupportsDark = false,
    this.senderPrefersLight = false,
    required this.canvasColor,
  });

  /// How the message is presented.
  final HtmlEmailColorTreatment treatment;

  /// Why.
  final HtmlEmailColorReason reason;

  /// Whether the message supplies dark styles of its own: a `color-scheme`
  /// that includes `dark`, or `prefers-color-scheme: dark` rules. Only
  /// known when the view looked for them (a dark appearance or a forced dark
  /// mode); false otherwise.
  final bool authorSupportsDark;

  /// Whether the message declares `color-scheme: only light`. Only known
  /// when the view looked for it (a dark appearance or a forced dark mode).
  final bool senderPrefersLight;

  /// The colour of the message's canvas: the root element's background
  /// composited over the view's canvas.
  final Color canvasColor;

  /// Whether the colours were transformed.
  bool get adapted => treatment == HtmlEmailColorTreatment.adapted;

  /// Whether the message is shown on a dark canvas.
  bool get isDark => canvasColor.computeLuminance() < 0.18;

  @override
  bool operator ==(Object other) =>
      other is HtmlEmailColorDecision &&
      other.treatment == treatment &&
      other.reason == reason &&
      other.authorSupportsDark == authorSupportsDark &&
      other.senderPrefersLight == senderPrefersLight &&
      other.canvasColor == canvasColor;

  @override
  int get hashCode => Object.hash(
    treatment,
    reason,
    authorSupportsDark,
    senderPrefersLight,
    canvasColor,
  );

  @override
  String toString() =>
      'HtmlEmailColorDecision($treatment, $reason, '
      'authorSupportsDark: $authorSupportsDark, '
      'senderPrefersLight: $senderPrefersLight, canvasColor: $canvasColor)';
}

/// Receives the colour decision of a message (see
/// `HtmlRenderConfig.onColorDecision`).
typedef HtmlEmailColorDecisionCallback =
    void Function(HtmlEmailColorDecision decision);

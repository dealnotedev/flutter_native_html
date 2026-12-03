import 'package:flutter/painting.dart';

import '../config/html_color_transform.dart';
import 'css_background_values.dart';

/// The colour adaptation of one dark build: the host's
/// [HtmlColorTransform] with the build's dark canvas, applied after the
/// author cascade. Images and geometry are untouched.
///
/// Every colour is adapted from the author's original colour, with the
/// original (light) and the adapted backdrop behind it, so nothing is
/// adapted twice. Results are memoized for the build: messages repeat the
/// same few colours on the same few surfaces.
class EmailColorTransform {
  EmailColorTransform({
    this.darkBackgroundColor = const Color(0xff181818),
    this.strategy = const HtmlOklabColorTransform(),
  });

  /// The canvas the page's white becomes.
  final Color darkBackgroundColor;

  /// The host's transform.
  final HtmlColorTransform strategy;

  final _memo = <(int, Color, Color, Color), Color>{};

  /// The source canvas: what an element without backgrounds is painted on
  /// in the original presentation.
  static const Color sourceCanvas = Color(0xffffffff);

  /// The attributes Outlook.com's dark mode adds to the message (original
  /// style colour and background, original attribute colour and
  /// background). An adapted build emulates them on the root and `body`, so
  /// the author's `[data-ogsc] .x { … }` corrections apply, and keeps the
  /// colours they set.
  static const Set<String> clientDarkMarkers = {
    'data-ogsc',
    'data-ogsb',
    'data-ogac',
    'data-ogab',
  };

  HtmlColorContext _context(Color sourceBackdrop, Color? backdrop) =>
      HtmlColorContext(
        canvas: darkBackgroundColor,
        sourceBackdrop: sourceBackdrop,
        backdrop: backdrop ?? darkBackgroundColor,
      );

  Color _cached(
    int kind,
    Color color,
    Color sourceBackdrop,
    Color? backdrop,
    Color Function(HtmlColorContext context) adapt,
  ) {
    final behind = backdrop ?? darkBackgroundColor;
    return _memo[(kind, color, sourceBackdrop, behind)] ??= adapt(
      _context(sourceBackdrop, behind),
    );
  }

  /// [color] adapted as a background painted over [backdrop] (the canvas by
  /// default), which was [sourceBackdrop] originally.
  Color surface(
    Color color, {
    Color sourceBackdrop = sourceCanvas,
    Color? backdrop,
  }) => _cached(
    0,
    color,
    sourceBackdrop,
    backdrop,
    (context) => strategy.background(color, context),
  );

  /// [color] adapted as text over [background], which was
  /// [sourceBackground] originally.
  Color foreground(
    Color color,
    Color background, {
    Color sourceBackground = sourceCanvas,
    bool largeText = false,
  }) => _cached(
    largeText ? 2 : 1,
    color,
    sourceBackground,
    background,
    (context) => strategy.text(color, context, largeText: largeText),
  );

  /// [color] adapted as a border or outline over [background], which was
  /// [sourceBackground] originally.
  Color border(
    Color color,
    Color background, {
    Color sourceBackground = sourceCanvas,
  }) => _cached(
    3,
    color,
    sourceBackground,
    background,
    (context) => strategy.border(color, context),
  );

  /// [layers] with every gradient colour stop adapted like a background
  /// colour ([surface]) over [backdrop]. This is the single colour hook for
  /// background images: URL images are left as they are.
  CssBackgroundLayers? backgroundLayers(
    CssBackgroundLayers? layers, {
    Color sourceBackdrop = sourceCanvas,
    Color? backdrop,
  }) => layers?.mapColors(
    (color) =>
        surface(color, sourceBackdrop: sourceBackdrop, backdrop: backdrop),
  );
}

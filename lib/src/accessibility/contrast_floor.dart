import 'package:flutter/painting.dart';

import '../config/html_accessibility_config.dart';
import '../config/html_color_transform.dart';

/// The text-only contrast adjustment for the reader's high-contrast mode.
class HtmlContrastFloor {
  const HtmlContrastFloor(this.config);

  final HtmlAccessibilityConfig config;

  Color apply(
    Color color,
    Color background, {
    required Color sourceColor,
    required Color sourceBackground,
    required bool large,
  }) {
    if (color.a == 0 ||
        HtmlOklabColorTransform.contrast(
              Color.alphaBlend(sourceColor, sourceBackground),
              sourceBackground,
            ) <
            1.2) {
      return color;
    }
    final target = large
        ? config.highContrastLargeTextContrast
        : config.highContrastTextContrast;
    if (HtmlOklabColorTransform.contrast(
          Color.alphaBlend(color, background),
          background,
        ) >=
        target) {
      return color;
    }
    return htmlRaiseColorContrast(color, background, target);
  }
}

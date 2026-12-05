import 'package:flutter/widgets.dart';

import '../config/html_accessibility_config.dart';

/// Whether message images should play after displaying their first frame.
bool htmlImageAnimationsPaused(
  BuildContext context,
  HtmlImageAnimation policy,
  bool? prefersReducedMotion,
) {
  final tickerActive = TickerMode.valuesOf(context).enabled;
  return !tickerActive ||
      switch (policy) {
        HtmlImageAnimation.never => true,
        HtmlImageAnimation.always => false,
        HtmlImageAnimation.followPlatform =>
          prefersReducedMotion ??
              MediaQuery.maybeDisableAnimationsOf(context) ??
              false,
      };
}

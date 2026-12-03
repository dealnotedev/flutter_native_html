import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';
import 'package:html/dom.dart' as dom;

import '../config/html_render_config.dart';
import '../css/css_selector.dart';
import '../css/css_stylesheet.dart';
import '../css/html_style.dart';
import '../css/style_resolver.dart';
import '../parsing/html_email_parser.dart';

/// A shared decision for rendering and pre-layout analysis at the same width.
class EmailColorPolicy {
  const EmailColorPolicy(
    this.brightness, {
    this.adapt = false,
    this.canvas = const Color(0xffffffff),
    Color? text,
  }) : _text = text; // ignore: prefer_initializing_formals

  /// The `prefers-color-scheme` the author's media queries see.
  final Brightness brightness;
  final bool adapt;
  final Color canvas;
  final Color? _text;

  /// Default text color (CSS `CanvasText` of the canvas's scheme).
  Color get text =>
      _text ??
      (brightness == Brightness.dark
          ? const Color(0xffeeeeee)
          : const Color(0xff000000));
}

/// Decides the colour policy of [document] at [width].
///
/// The walk has a selector budget of its own ([matchContext], or a fresh one
/// sized by [HtmlRenderConfig.maxCssMatchVisits]) so the analysis can never
/// exhaust the budget of the render pass that follows it. When the budget is
/// exhausted the policy falls back to the light presentation (or to the
/// adapted dark one when dark mode is forced), so dark mode never rejects a
/// message that light mode renders.
///
/// [media] supplies the host's media features (its width is replaced by
/// [width]); without it, only [HtmlRenderConfig.mediaFeatures] is known.
EmailColorPolicy resolveEmailColorPolicy(
  ParsedEmail document, {
  required double width,
  required HtmlRenderConfig config,
  Brightness brightness = Brightness.light,
  CssMatchContext? matchContext,
  CssMediaEnvironment? media,
}) {
  final preferred = switch (config.colorMode) {
    HtmlEmailColorMode.original => Brightness.light,
    HtmlEmailColorMode.dark => Brightness.dark,
    HtmlEmailColorMode.auto => config.brightness ?? brightness,
  };
  if (preferred == Brightness.light) {
    return const EmailColorPolicy(Brightness.light);
  }
  final force = config.colorMode == HtmlEmailColorMode.dark;
  final adapted = EmailColorPolicy(
    Brightness.dark,
    adapt: true,
    canvas: config.darkBackgroundColor,
  );
  try {
    return _resolveDarkPolicy(
      document,
      width: width,
      config: config,
      force: force,
      adapted: adapted,
      matchContext:
          matchContext ?? CssMatchContext(maxVisits: config.maxCssMatchVisits),
      media:
          media ??
          CssMediaEnvironment.resolve(
            width: width,
            overrides: config.mediaFeatures,
          ),
    );
  } on CssMatchLimitException {
    return force ? adapted : const EmailColorPolicy(Brightness.light);
  }
}

/// Whether [stylesheet] has a rule that applies only to a dark scheme at
/// [width] (in [environment], when given). Without one, no element can carry
/// dark-only styles. Constant time after the first call per environment.
bool hasDarkOnlyRules(
  CssStylesheet stylesheet,
  double width, {
  CssMediaEnvironment? environment,
}) => stylesheet.hasDarkOnlyRules(
  (environment ?? CssMediaEnvironment.fallback(width)).copyWith(width: width),
);

EmailColorPolicy _resolveDarkPolicy(
  ParsedEmail document, {
  required double width,
  required HtmlRenderConfig config,
  required bool force,
  required EmailColorPolicy adapted,
  required CssMatchContext matchContext,
  required CssMediaEnvironment media,
}) {
  final dark = EmailColorPolicy(
    Brightness.dark,
    canvas: config.darkBackgroundColor,
  );

  final base = HtmlStyle(
    fontSize: config.baseFontSize,
    color: const Color(0xff000000),
  );
  final resolver = StyleResolver(
    stylesheet: document.stylesheet,
    rootStyle: base,
    availableWidth: width,
    brightness: Brightness.dark,
    matchContext: matchContext,
    media: media,
    // A policy decided on partial styles is not trusted: fall back below.
    degradeOnMatchLimit: false,
    documentColorScheme: document.colorScheme,
  );
  final scheme = (resolver.colorSchemeFor(document.root) ?? '')
      .toLowerCase()
      .split(RegExp(r'\s+'));
  // `color-scheme: dark` (or the meta) opts the canvas in: dark canvas and
  // light default text, as a browser renders it.
  if (scheme.contains('dark')) return dark;
  // A forced dark mode adapts every remaining outcome the same way (author
  // dark rules apply and the remaining colors are adapted on top), so the
  // document walk below cannot change its decision.
  if (force) return adapted;
  // Only `@media (prefers-color-scheme: dark)` rules: the author's dark
  // rules apply, but the canvas keeps its light scheme (CSS Color Adjust;
  // Chrome keeps it white). Such rules often only swap a logo or even set
  // `color:#000`, which a dark canvas would make unreadable.
  const mediaOnly = EmailColorPolicy(Brightness.dark, text: Color(0xff000000));
  final darkRules = hasDarkOnlyRules(
    document.stylesheet,
    width,
    environment: media,
  );
  var simple = config.handlers.isEmpty;
  var hasText = false;
  final html = document.root.parent;
  if (darkRules && html != null && resolver.hasDarkStylesFor(html)) {
    return mediaOnly;
  }
  if (html != null && !_simpleStyle(resolver.resolve(html, base))) {
    simple = false;
  }
  final rootParent = resolver.documentParentStyle(document.root);
  final pending = <(dom.Element, HtmlStyle)>[
    if (rootParent.display != CssDisplay.none) (document.root, rootParent),
  ];
  while (pending.isNotEmpty) {
    // Complex mail without dark-only rules keeps its light presentation;
    // nothing later in the walk can change that.
    if (!simple && !darkRules) break;
    final (element, inherited) = pending.removeLast();
    final style = resolver.resolve(element, inherited.inheritedOnly());
    // Visibility itself may be the theme switch (light/dark logo variants).
    if (darkRules && resolver.hasDarkStylesFor(element)) {
      return mediaOnly;
    }
    if (style.display == CssDisplay.none || style.visibilityHidden == true) {
      continue;
    }
    if (!_simpleStyle(style) ||
        const {'table', 'img', 'picture'}.contains(element.localName)) {
      simple = false;
    }
    for (final child in element.nodes) {
      if (child is dom.Element) {
        pending.add((child, style));
      } else if (child is dom.Text && child.data.trim().isNotEmpty) {
        hasText = true;
      }
    }
  }
  final onlyLight = scheme.contains('only') && scheme.contains('light');
  if (simple && hasText && !onlyLight) return adapted;
  return const EmailColorPolicy(Brightness.light);
}

bool _simpleStyle(HtmlStyle style) {
  final background = style.backgroundColor;
  return style.backgroundImage == null &&
      (background == null ||
          background.a == 0 ||
          HSLColor.fromColor(background).saturation < 0.15) &&
      style.width == null &&
      style.minWidth == null &&
      style.maxWidth == null &&
      style.height == null &&
      style.minHeight == null &&
      style.maxHeight == null &&
      style.float == null &&
      style.display != CssDisplay.flex;
}
